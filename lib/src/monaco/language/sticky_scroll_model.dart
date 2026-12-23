// Sticky-scroll model: `StickyRange`, `StickyElement`, `StickyModel` and the
// candidate-provider chain that builds them.
//
// Ported from VS Code (commit bfbf12b35b9):
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollElement.ts`
//    (the three model classes);
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollModelProvider.ts`
//    (`StickyModelProvider`, the outline -> folding -> indentation candidate
//    chain selected by `editor.stickyScroll.defaultModel`, and the model
//    builders for each provider);
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollProvider.ts`
//    (`StickyLineCandidateProvider.getCandidateStickyLinesIntersecting`, the
//    depth-first walk that turns a model into sticky line candidates).
//
// Upstream keeps one candidate provider per model kind and walks them in the
// configured order, keeping the first VALID model. Every provider's model is
// stamped with the document version it was computed for, and a result that
// arrives after a newer request (or after the request was cancelled) is
// dropped (`this._modelPromise !== modelPromise` upstream).
//
// The outline provider groups matching document-symbol providers exactly like
// `OutlineModel.create` + `_compact`: every provider in the single ordered
// provider list gets its own group with the id `root/provider_<index>` and the
// label `provider.displayName ?? 'Unknown Outline Provider'`, empty (or
// failing) providers are dropped, one remaining group is compacted into the
// root, and several remaining groups are resolved by
// `_stickyModelFromOutlineModel` (keep the previously chosen
// `outlineProviderId` while its group exists, otherwise pick the group whose
// elements sum the most `range.endLineNumber - selectionRange.startLineNumber`
// lines). See [StickyOutlineGroup], [selectStickyOutlineGroup] and
// [StickyModelFromOutlineProvider].
//
// Port differences (documented):
//  * `DocumentSymbolService` has two registries (`registry` for hierarchical
//    symbols, `symbolInformationRegistry` for legacy flat `SymbolInformation`)
//    where upstream 1.148 has one `documentSymbolProvider` registry (the
//    extension-host adapter normalises flat `SymbolInformation[]` results to
//    `DocumentSymbol[]` before they reach it). `DocumentSymbolService
//    .orderedOutlineProviders` merges both port registries into one list with
//    upstream `_compareByScoreAndTime` semantics: higher priority (selector
//    score) first, equal priorities later registration first (the two
//    registries share one registration clock). The outline provider consumes
//    that list, so group order, `root/provider_<index>` ids, retry detection
//    and the selection tie-break follow the same ordering as upstream. The
//    group index counts every matching provider, so empty/failing providers
//    leave gaps in the ids like upstream. The port has no `isBuiltin` selector
//    flag, so upstream's builtin de-prioritisation step has no counterpart.
//  * `DocumentSymbolProvider.displayName?: string` is not declared by the
//    port's provider interfaces; `DocumentSymbolService
//    .orderedOutlineProviders` reads a provider's `displayName` getter
//    structurally and the outline provider applies upstream's
//    `?? 'Unknown Outline Provider'` fallback (`null`/absent only; `''` is
//    kept). Upstream assigns the label in the extension host
//    (`extHostLanguageFeatures.ts:2316`
//    `(metadata.label) || _extLabel(extension)`), so the port also accepts a
//    registration label (`LanguageFeatureRegistry.register(label:)`,
//    `DocumentSymbolService.registerDocumentSymbolProvider(..., label:)`,
//    `DocumentSymbolService.labelResolver`); registration label > extension
//    label > provider `displayName` > null, resolved by
//    `documentSymbolProviderLabel`.
//  * `OutlineModel.create` cancels an internal token and retries when the
//    ordered provider list changes while providers are still running. The
//    outline provider mirrors that retry itself (`computeOutlineGroups`); the
//    editor additionally re-queries on the registry `onDidChange`, like
//    upstream's `documentSymbolProvider.onDidChange(() => this.update())`.
//  * The folding-model provider is VALID whenever a folding source exists
//    (`isProviderValid`), even when that source returns zero ranges: upstream
//    `StickyModelFromCandidateFoldingProvider.isModelValid` only rejects
//    `null`, so an empty `FoldingRegions` result builds a valid empty sticky
//    model and the chain stops instead of falling through to indentation.
//    The port's sticky chain has no folding-range provider of its own: the
//    view passes `isProviderValid` true when the host supplied an explicit
//    range list or a matching `FoldingRangeService` provider exists. An empty
//    host list means "this editor has no folding source" (INVALID, try
//    indentation).
//  * The indentation model is always VALID (upstream `IndentRangeProvider`
//    never returns null): zero scopes produce a valid empty sticky model.
//    It is computed from the latest document content each time the chain runs
//    (no stale scope snapshot); the editor recomputes on content/language/tab
//    size changes and refreshes the sticky model after an edit. It is
//    computed directly from line indentation (`computeIndentationScopes`)
//    because the port has no `IndentRangeProvider`.
import 'dart:async';

import '../controller/monaco_editor_controller.dart';
import '../textbuffer/folding_model.dart';
import 'document_symbol.dart';
import 'language_features.dart';

/// Upstream `StickyRange`: the line span a sticky element covers.
///
/// `endLineNumber` follows the same convention as the provider that built the
/// model (outline models store the symbol's inclusive `range.endLineNumber`,
/// folding models store the fold end plus one).
class StickyRange {
  const StickyRange(this.startLineNumber, this.endLineNumber);

  final int startLineNumber;
  final int endLineNumber;

  /// Upstream `compareRanges`: start ascending, then end descending.
  static int compare(StickyRange a, StickyRange b) {
    if (a.startLineNumber != b.startLineNumber) {
      return a.startLineNumber - b.startLineNumber;
    }
    return b.endLineNumber - a.endLineNumber;
  }

  @override
  String toString() => 'StickyRange($startLineNumber, $endLineNumber)';
}

/// Upstream `StickyElement`: one scope header plus its nested scopes.
class StickyElement {
  StickyElement({this.range, List<StickyElement>? children, this.parent})
    : children = children ?? <StickyElement>[];

  /// Line span of the scope; null for the synthetic root element.
  final StickyRange? range;

  /// Nested scopes, sorted by start line (`StickyRange.compare`).
  final List<StickyElement> children;

  /// Enclosing scope, or null for the root.
  final StickyElement? parent;

  bool get isRoot => range == null;

  @override
  String toString() =>
      'StickyElement(${range ?? 'root'}, ${children.length} children)';
}

/// Upstream `StickyModel`: the root element plus the document state it was
/// computed for.
class StickyModel {
  const StickyModel({
    required this.versionId,
    required this.languageId,
    this.element,
    this.outlineProviderId,
  });

  /// `TextModel.getVersionId()` at the time the model was built
  /// (`new StickyModel(textModel.uri, textModel.getVersionId(), ...)`).
  final int versionId;

  /// Language id of the model that produced the outline tree.
  final String languageId;

  /// Root element; null when the model was cleared.
  final StickyElement? element;

  /// Upstream `outlineProviderId`: the outline provider group the model came
  /// from (`root/provider_<index>`), or null when only one outline group was
  /// available and compacted (unless a previous id was carried over, like
  /// upstream's `_stickyModelFromOutlineModel` else branch).
  final String? outlineProviderId;

  /// Upstream `StickyModelFromCandidateOutlineProvider.isModelValid`:
  /// an outline model is usable only when its root has children. Folding and
  /// indentation models are valid when non-null even with no scopes (upstream
  /// `StickyModelFromCandidateFoldingProvider.isModelValid` is
  /// `model !== null`), so the provider chain does not use this getter for
  /// them; each candidate provider returns null only for INVALID.
  bool get isValid => element != null && element!.children.isNotEmpty;

  @override
  String toString() =>
      'StickyModel(v$versionId, $languageId, '
      '${element?.children.length ?? 0} root scopes)';
}

/// Upstream `StickyModelCandidateProvider` status:
/// `VALID` keeps the model, `INVALID` tries the next provider, `CANCELED`
/// aborts the chain.
enum StickyModelStatus { valid, invalid, canceled }

/// One sticky line candidate (`StickyLineCandidate` upstream).
class StickyLineCandidate {
  const StickyLineCandidate({
    required this.startLineNumber,
    required this.endLineNumber,
    required this.top,
    required this.height,
  });

  /// Model line of the scope header (the sticky line rendered).
  final int startLineNumber;

  /// Last model line the candidate covers, already reduced by one like
  /// upstream (`startLineNumber, endLineNumber - 1`); the widget state stores
  /// `endLineNumber + 1` as the scope's end line.
  final int endLineNumber;

  /// Vertical offset of the sticky row when the scope header is scrolled past
  /// the viewport top (one line height per nesting level).
  final double top;

  final double height;

  @override
  String toString() =>
      'StickyLineCandidate($startLineNumber, $endLineNumber, top: $top)';
}

/// `editor.stickyScroll.defaultModel` -> candidate chain
/// (`ModelProvider` enum upstream).
enum StickyModelKind { outlineModel, foldingProviderModel, indentationModel }

/// Normalises a configured `defaultModel` value; unknown values are returned
/// as null, which upstream maps to "no candidate providers" (the switch falls
/// through without registering one).
StickyModelKind? stickyModelKindOf(String defaultModel) {
  switch (defaultModel.trim()) {
    case 'outlineModel':
      return StickyModelKind.outlineModel;
    case 'foldingProviderModel':
      return StickyModelKind.foldingProviderModel;
    case 'indentationModel':
      return StickyModelKind.indentationModel;
    default:
      return null;
  }
}

// ---------------------------------------------------------------------------
// Model builders
// ---------------------------------------------------------------------------

/// Upstream `OutlineGroup` as seen by `_stickyModelFromOutlineModel`: the
/// top-level symbols returned by one matching provider.
class StickyOutlineGroup {
  const StickyOutlineGroup({
    required this.id,
    required this.order,
    required this.symbols,
    this.displayName = unknownOutlineProviderLabel,
  });

  /// Upstream `OutlineGroup.id`: `TreeElement.findId` under the root builds
  /// `root/provider_N` from the provider's index N in the merged ordered
  /// provider list. The index counts every matching provider (including
  /// providers that returned no symbols).
  final String id;

  /// Position in the ordered provider list (`OutlineGroup.order`).
  final int order;

  /// The provider's top-level symbols, still in the provider's own order.
  final List<DocumentSymbol> symbols;

  /// Upstream `OutlineGroup.label`, built by `OutlineModel.create` as
  /// `provider.displayName ?? 'Unknown Outline Provider'`
  /// (`outlineModel.ts:204`). An empty display name is kept as-is, because
  /// upstream only coalesces null (`??`), not falsy strings.
  final String displayName;

  /// Upstream spelling of [displayName] (`OutlineGroup.label`).
  String get label => displayName;

  bool get isEmpty => symbols.isEmpty;
}

/// Upstream `OutlineGroup` display-name fallback
/// (`provider.displayName ?? 'Unknown Outline Provider'`).
const String unknownOutlineProviderLabel = 'Unknown Outline Provider';

/// Upstream `_findSumOfRangesOfGroup`: for every outline element in
/// [symbols] (and recursively every child, whether or not the sticky builder
/// would keep it) add `range.endLineNumber -
/// selectionRange.startLineNumber`. Spans that overlap between a parent and
/// its children are counted once per element.
int stickyOutlineGroupRangeSum(List<DocumentSymbol> symbols) {
  int sum = 0;
  for (final DocumentSymbol symbol in symbols) {
    sum += symbol.range.endLineNumber - symbol.selectionRange.startLineNumber;
    sum += stickyOutlineGroupRangeSum(symbol.children);
  }
  return sum;
}

/// Result of upstream `_stickyModelFromOutlineModel`: the selected top-level
/// outline elements plus the `outlineProviderId` to stamp on the model.
class StickyOutlineSelection {
  const StickyOutlineSelection({required this.symbols, this.providerId});

  final List<DocumentSymbol> symbols;
  final String? providerId;
}

/// Upstream `_stickyModelFromOutlineModel`'s group selection (the element
/// conversion itself is [stickyOutlineElementFromSymbols]).
///
/// [groups] are the non-empty outline groups in provider order. The result
/// mirrors `OutlineModel._compact` plus the two branches of upstream:
///  * no non-empty group: nothing to build (a caller treats the outline model
///    as INVALID);
///  * exactly one non-empty group: `OutlineModel._compact` adopts its elements
///    into the root, so the else branch of `_stickyModelFromOutlineModel` is
///    taken. That branch returns the incoming `preferredProvider` unchanged,
///    which is why [preferredProviderId] is carried into the result even
///    though the selected elements may come from a different group;
///  * several groups: keep the group whose `id == preferredProviderId` if it
///    still exists; otherwise take the group with the largest
///    [stickyOutlineGroupRangeSum] (first group wins ties, since upstream
///    only replaces the optimum for a strictly greater sum) and use its id.
StickyOutlineSelection selectStickyOutlineGroup({
  required List<StickyOutlineGroup> groups,
  String? preferredProviderId,
}) {
  final List<StickyOutlineGroup> nonEmpty = <StickyOutlineGroup>[
    for (final StickyOutlineGroup group in groups)
      if (group.symbols.isNotEmpty) group,
  ];
  if (nonEmpty.isEmpty) {
    return const StickyOutlineSelection(symbols: <DocumentSymbol>[]);
  }
  if (nonEmpty.length == 1) {
    return StickyOutlineSelection(
      symbols: nonEmpty.single.symbols,
      providerId: preferredProviderId,
    );
  }
  for (final StickyOutlineGroup group in nonEmpty) {
    if (group.id == preferredProviderId) {
      return StickyOutlineSelection(
        symbols: group.symbols,
        providerId: group.id,
      );
    }
  }
  int maxTotalSumOfRanges = -1;
  StickyOutlineGroup? optimal;
  for (final StickyOutlineGroup group in nonEmpty) {
    final int totalSumOfRanges = stickyOutlineGroupRangeSum(group.symbols);
    if (totalSumOfRanges > maxTotalSumOfRanges) {
      optimal = group;
      maxTotalSumOfRanges = totalSumOfRanges;
    }
  }
  return StickyOutlineSelection(
    symbols: optimal!.symbols,
    providerId: optimal.id,
  );
}

/// Upstream `StickyModelFromCandidateOutlineProvider._stickyModelFromOutlineModel`
/// element conversion: the root element holds the selected group's top-level
/// symbols sorted by `StickyRange.compare`, each converted recursively.
StickyElement stickyOutlineElementFromSymbols(List<DocumentSymbol> symbols) {
  final List<DocumentSymbol> sorted = <DocumentSymbol>[...symbols];
  sorted.sort(
    (DocumentSymbol a, DocumentSymbol b) => StickyRange.compare(
      StickyRange(a.range.startLineNumber, a.range.endLineNumber),
      StickyRange(b.range.startLineNumber, b.range.endLineNumber),
    ),
  );
  return StickyElement(
    children: <StickyElement>[
      for (final DocumentSymbol symbol in sorted)
        _stickyElementFromOutlineSymbol(
          symbol,
          symbol.selectionRange.startLineNumber,
        ),
    ],
  );
}

/// Upstream `_stickyModelFromOutlineElement`:
///  * a child is skipped when its selection and full range end on the same
///    line (it has no body to stick);
///  * a child that starts on its parent's start line is flattened into the
///    parent (one-line wrappers such as `class A { ... }` do not add a row);
///  * the element range is `[selectionRange.startLineNumber,
///    range.endLineNumber]` and children are sorted by `StickyRange.compare`.
StickyElement _stickyElementFromOutlineSymbol(
  DocumentSymbol symbol,
  int previousStartLine,
) {
  final List<StickyElement> children = <StickyElement>[];
  for (final DocumentSymbol child in symbol.children) {
    if (child.selectionRange.startLineNumber == child.range.endLineNumber) {
      continue;
    }
    if (child.selectionRange.startLineNumber != previousStartLine) {
      children.add(
        _stickyElementFromOutlineSymbol(
          child,
          child.selectionRange.startLineNumber,
        ),
      );
    } else {
      for (final DocumentSymbol grandChild in child.children) {
        children.add(
          _stickyElementFromOutlineSymbol(
            grandChild,
            child.selectionRange.startLineNumber,
          ),
        );
      }
    }
  }
  children.sort(
    (StickyElement a, StickyElement b) =>
        StickyRange.compare(a.range!, b.range!),
  );
  return StickyElement(
    range: StickyRange(
      symbol.selectionRange.startLineNumber,
      symbol.range.endLineNumber,
    ),
    children: children,
  );
}

/// Upstream `StickyModelFromCandidateFoldingProvider._fromFoldingRegions`:
/// every fold region becomes a child of its enclosing region (or of the root),
/// with the range `[startLine, endLine + 1]` (the folding model's end line is
/// inclusive, the sticky model's is not).
StickyElement stickyElementFromFoldingRegions(List<FoldingRegion> regions) {
  final StickyElement root = StickyElement();
  final List<StickyElement> ordered = <StickyElement>[];
  final List<int> open = <int>[];
  for (int i = 0; i < regions.length; i++) {
    final FoldingRegion region = regions[i];
    while (open.isNotEmpty && regions[open.last].endLine < region.startLine) {
      open.removeLast();
    }
    final StickyElement parent = open.isEmpty ? root : ordered[open.last];
    final StickyElement child = StickyElement(
      range: StickyRange(region.startLine, region.endLine + 1),
      parent: parent,
    );
    parent.children.add(child);
    ordered.add(child);
    open.add(i);
  }
  return root;
}

/// Indentation model: `scopes` are nested (`startLine` ascending, each scope
/// containing the next), so they form a single chain below the root.
///
/// `scopes` come from [computeIndentationScopes], which stands in for upstream
/// `IndentRangeProvider` + `FoldingRegions`: `endLineNumber` is the last line
/// of the indented block, inclusive. Upstream feeds those folding regions
/// through `_fromFoldingRegions`, which stores the sticky range as
/// `[startLine, endLine + 1]`; this builder applies the same half-open
/// conversion so the candidate provider (`endLineNumber - 1`) and
/// `findScrollWidgetState` (`end + 1`) see the same scope boundary as the
/// folding model.
StickyElement stickyElementFromIndentationScopes(List<StickyRange> scopes) {
  final StickyElement root = StickyElement();
  StickyElement parent = root;
  for (final StickyRange scope in scopes) {
    final StickyElement child = StickyElement(
      range: StickyRange(scope.startLineNumber, scope.endLineNumber + 1),
      parent: parent,
    );
    parent.children.add(child);
    parent = child;
  }
  return root;
}

/// Indentation-based scope detection, standing in for
/// `IndentRangeProvider` + `FoldingRegions` (see the file header).
///
/// A scope starts on a non-blank line whose next non-blank line is more
/// indented, and ends on the last non-blank line still more indented than the
/// header. Scopes that would not hide at least one line end (`endLine <=
/// startLine + 1`) are dropped like short folding ranges are, and ranges are
/// returned in ascending start order so they nest.
List<StickyRange> computeIndentationScopes(
  List<String> lines, {
  required int tabSize,
}) {
  final int lineCount = lines.length;
  if (lineCount <= 1) return const <StickyRange>[];
  final List<int?> indents = List<int?>.filled(lineCount + 1, null);
  for (int line = 1; line <= lineCount; line++) {
    final String content = lines[line - 1];
    if (content.trim().isEmpty) continue;
    indents[line] = _indentOf(content, tabSize);
  }
  final List<StickyRange> scopes = <StickyRange>[];
  for (int line = 1; line < lineCount; line++) {
    final int? indent = indents[line];
    if (indent == null) continue;
    int next = line + 1;
    while (next <= lineCount && indents[next] == null) {
      next++;
    }
    if (next > lineCount || indents[next]! <= indent) continue;
    int end = next;
    for (int scan = next; scan <= lineCount; scan++) {
      final int? scanIndent = indents[scan];
      if (scanIndent == null) continue;
      if (scanIndent <= indent) break;
      end = scan;
    }
    if (end <= line + 1) continue;
    scopes.add(StickyRange(line, end));
  }
  return scopes;
}

int _indentOf(String content, int tabSize) {
  int width = 0;
  for (int i = 0; i < content.length; i++) {
    final int code = content.codeUnitAt(i);
    if (code == 0x20) {
      width++;
    } else if (code == 0x09) {
      width += tabSize - (width % tabSize);
    } else {
      break;
    }
  }
  return width;
}

// ---------------------------------------------------------------------------
// Candidate collection
// ---------------------------------------------------------------------------

/// Upstream `StickyLineCandidateProvider.getCandidateStickyLinesIntersecting`
/// plus the depth-first walk of `getCandidateStickyLinesIntersectingFromStickyModel`.
class StickyLineCandidateProvider {
  const StickyLineCandidateProvider({
    required this.model,
    required this.lineCount,
    required this.lineHeight,
    this.hiddenRanges = const <StickyRange>[],
  });

  final StickyModel model;

  /// Current document line count; upstream validates each element range with
  /// `textModel.isValidRange`.
  final int lineCount;

  /// Sticky row height (upstream `getLineHeightForPosition`).
  final double lineHeight;

  /// Upstream `editor._getViewModel()?.getHiddenAreas()`: the hidden model
  /// ranges of the editor's fold projection. The caller (the view) supplies
  /// them; every collapsed fold region hides `startLine + 1 .. endLine`.
  final List<StickyRange> hiddenRanges;

  /// Candidates intersecting [range], ordered by nesting depth like upstream's
  /// depth-first walk. Candidates inside a hidden range are filtered out here,
  /// *before* the caller's viewport test and `maxLineCount` cap, like upstream
  /// `getCandidateStickyLinesIntersecting` -> `filterHiddenRanges`.
  List<StickyLineCandidate> getCandidateStickyLinesIntersecting(
    StickyRange range,
  ) {
    final StickyElement? element = model.element;
    if (element == null) return const <StickyLineCandidate>[];
    final List<StickyLineCandidate> result = <StickyLineCandidate>[];
    _collect(range, element, result, 0.0, -1);
    return _filterHiddenRanges(result);
  }

  /// Upstream `StickyLineCandidateProvider.filterHiddenRanges`: drops a
  /// candidate when a hidden range contains it, keeping only candidates that
  /// start before the hidden area; the `end + 1` allowance mirrors
  /// `candidate.endLineNumber <= hiddenRange.endLineNumber + 1`.
  List<StickyLineCandidate> _filterHiddenRanges(
    List<StickyLineCandidate> candidates,
  ) {
    if (hiddenRanges.isEmpty) return candidates;
    return <StickyLineCandidate>[
      for (final StickyLineCandidate candidate in candidates)
        if (!hiddenRanges.any(
          (StickyRange hidden) =>
              candidate.startLineNumber >= hidden.startLineNumber &&
              candidate.endLineNumber <= hidden.endLineNumber + 1,
        ))
          candidate,
    ];
  }

  void _collect(
    StickyRange range,
    StickyElement node,
    List<StickyLineCandidate> result,
    double top,
    int lastStartLine,
  ) {
    if (node.children.isEmpty) return;
    int lastLine = lastStartLine;
    final List<int> starts = <int>[
      for (final StickyElement child in node.children)
        if (child.range != null) child.range!.startLineNumber,
    ];
    if (starts.isEmpty) return;
    // Upstream binary-searches the child start lines and widens the result by
    // one slot on each side (`updateIndex`).
    final int lowerBound = _updateIndex(
      _binarySearch(starts, range.startLineNumber),
    );
    final int upperBound = _updateIndex(
      _binarySearch(starts, range.endLineNumber),
    );
    for (int i = lowerBound; i <= upperBound; i++) {
      if (i < 0 || i >= node.children.length) continue;
      final StickyElement child = node.children[i];
      final StickyRange? childRange = child.range;
      if (childRange == null) continue;
      final int start = childRange.startLineNumber;
      final int end = childRange.endLineNumber;
      if (end > start + 1 &&
          range.startLineNumber <= end + 1 &&
          start - 1 <= range.endLineNumber &&
          start != lastLine &&
          _isValidRange(childRange)) {
        lastLine = start;
        result.add(
          StickyLineCandidate(
            startLineNumber: start,
            endLineNumber: end - 1,
            top: top,
            height: lineHeight,
          ),
        );
        _collect(range, child, result, top + lineHeight, start);
      }
    }
  }

  /// Upstream `isValidRange(new Range(start, 1, end, 1))`.
  ///
  /// The port allows the stored end to be `lineCount + 1`: folding model
  /// ranges are `[start, foldEnd + 1]`, and a fold that reaches the document's
  /// last line would otherwise invalidate the whole folding model. The
  /// candidate itself (`end - 1`) stays inside the document.
  bool _isValidRange(StickyRange range) =>
      range.startLineNumber >= 1 &&
      range.endLineNumber <= lineCount + 1 &&
      range.startLineNumber <= range.endLineNumber;

  static int _binarySearch(List<int> values, int key) {
    int low = 0;
    int high = values.length - 1;
    while (low <= high) {
      final int middle = (low + high) >> 1;
      final int value = values[middle];
      if (value < key) {
        low = middle + 1;
      } else if (value > key) {
        high = middle - 1;
      } else {
        return middle;
      }
    }
    return -low - 1;
  }

  static int _updateIndex(int index) {
    if (index == -1) return 0;
    if (index < 0) return -index - 2;
    return index;
  }
}

// ---------------------------------------------------------------------------
// Candidate providers
// ---------------------------------------------------------------------------

/// Upstream `StickyModelCandidateProvider`: one model source in the chain.
abstract class StickyModelCandidateProvider {
  /// Last model this provider produced (`stickyModel` upstream).
  StickyModel? get stickyModel;

  /// Computes a candidate model. Returns null when the provider is INVALID
  /// (the chain then tries the next provider); cancellation is reported by the
  /// token and checked by [StickyModelProvider.update].
  Future<StickyModel?> computeStickyModel(CancellationToken token);

  /// Always called by [StickyModelProvider.dispose].
  void dispose() {}
}

/// `StickyModelFromCandidateOutlineProvider`: document symbols from
/// `DocumentSymbolService`, grouped per provider like
/// `OutlineModel.create(documentSymbolProvider, ...)` and selected like
/// `_stickyModelFromOutlineModel`.
class StickyModelFromOutlineProvider extends StickyModelCandidateProvider {
  StickyModelFromOutlineProvider({
    required this.service,
    required this.controller,
  });

  final DocumentSymbolService service;
  final MonacoEditorController controller;

  StickyModel? _stickyModel;

  @override
  StickyModel? get stickyModel => _stickyModel;

  /// The non-empty outline groups for the current document in upstream
  /// provider order (`DocumentSymbolService.orderedOutlineProviders`, the port
  /// counterpart of upstream's single `LanguageFeatureRegistry.ordered` list),
  /// i.e. the non-empty `OutlineGroup`s in `OutlineModel.children` before
  /// `_compact`.
  ///
  /// Group ids are `root/provider_<index>` (`TreeElement.findId` under the
  /// root). The index counts every matching provider, so a provider returning
  /// `null`, an empty list or throwing leaves a gap in the ids, like upstream
  /// where the empty group is removed from `_groups` after ids were assigned.
  /// Each group's [StickyOutlineGroup.displayName] is the provider's
  /// `displayName`, or [unknownOutlineProviderLabel] when it has none.
  ///
  /// Upstream `OutlineModel.create` links an internal cancellation token to
  /// the caller's and cancels it when the ordered provider list changes while
  /// the providers are still running; once the running batch settles it
  /// retries with the new list (recursively, so every change triggers another
  /// batch). The loop here mirrors that retry: a registry change that leaves
  /// the ordered list unchanged does not cancel the batch.
  Future<List<StickyOutlineGroup>> computeOutlineGroups(
    CancellationToken token,
  ) async {
    if (token.isCancelled) return const <StickyOutlineGroup>[];
    while (true) {
      if (token.isCancelled) return const <StickyOutlineGroup>[];
      // Upstream `const provider = registry.ordered(textModel)`: one list
      // ordered by selector score (priority) descending, equal priorities
      // later registration first. `orderedOutlineProviders` merges the port's
      // hierarchical and legacy registries into that single list.
      final List<OutlineProviderEntry> providers = service
          .orderedOutlineProviders(controller.languageId);
      // Upstream captures the ordered provider list up front and compares it
      // to the live list on every registry change (`equals(newProvider,
      // provider)`): object identity and order both matter.
      bool providerListChanged() => !_sameProviderList(
        providers,
        service.orderedOutlineProviders(controller.languageId),
      );
      // `const cts = new CancellationTokenSource(token)` upstream.
      final CancellationTokenSource batchToken = CancellationTokenSource(token);
      final List<MonacoDisposable> subscriptions = <MonacoDisposable>[
        service.registry.onDidChange(() {
          if (!batchToken.isCancelled && providerListChanged()) {
            batchToken.cancel();
          }
        }),
        service.symbolInformationRegistry.onDidChange(() {
          if (!batchToken.isCancelled && providerListChanged()) {
            batchToken.cancel();
          }
        }),
      ];
      try {
        final List<Future<StickyOutlineGroup>> pending =
            <Future<StickyOutlineGroup>>[
              for (final OutlineProviderEntry entry in providers)
                _groupFor(entry, batchToken.token),
            ];
        if (pending.isEmpty) {
          // Upstream: `Promise.all([]).then(...)` compacts the empty result;
          // no provider ran and the retry condition is false.
          return const <StickyOutlineGroup>[];
        }
        // The caller's token still races the whole batch (a cancelled request
        // resolves without waiting for a provider that ignores cancellation).
        // The internal token deliberately does not race: upstream waits for
        // the running providers to settle before retrying with the new list.
        final List<StickyOutlineGroup>? groups = await _raceCancellation(
          Future.wait(pending),
          token,
        );
        if (groups == null || token.isCancelled) {
          return const <StickyOutlineGroup>[];
        }
        if (batchToken.isCancelled) {
          // Upstream `cts.token.isCancellationRequested && !token.isCancellationRequested`
          // -> `OutlineModel.create(registry, textModel, token)` again.
          continue;
        }
        return <StickyOutlineGroup>[
          for (final StickyOutlineGroup group in groups)
            if (group.symbols.isNotEmpty) group,
        ];
      } finally {
        for (final MonacoDisposable subscription in subscriptions) {
          subscription();
        }
        batchToken.dispose(cancel: false);
      }
    }
  }

  Future<StickyOutlineGroup> _hierarchicalGroup(
    OutlineProviderEntry entry,
    CancellationToken token,
  ) async {
    final String id = 'root/provider_${entry.index}';
    final String label = entry.displayName ?? unknownOutlineProviderLabel;
    try {
      final List<DocumentSymbol>? symbols =
          await (entry.provider as DocumentSymbolProvider)
              .provideDocumentSymbols(controller.model, token);
      return StickyOutlineGroup(
        id: id,
        order: entry.index,
        symbols: symbols ?? const <DocumentSymbol>[],
        displayName: label,
      );
    } catch (_) {
      // `OutlineModel.create` catches provider failures and drops the group.
      return StickyOutlineGroup(
        id: id,
        order: entry.index,
        symbols: const <DocumentSymbol>[],
        displayName: label,
      );
    }
  }

  Future<StickyOutlineGroup> _legacyGroup(
    OutlineProviderEntry entry,
    CancellationToken token,
  ) async {
    final String id = 'root/provider_${entry.index}';
    final String label = entry.displayName ?? unknownOutlineProviderLabel;
    try {
      // The flat result is normalised into a tree through
      // `DocumentSymbolService.provideSymbols`, so the port keeps the
      // `containerName` nesting in one place (upstream does the same
      // conversion while building its OutlineModel).
      final DocumentSymbolService scoped = DocumentSymbolService();
      scoped.symbolInformationRegistry.register(
        selector: LanguageSelector.language(controller.languageId),
        provider: entry.provider as SymbolInformationProvider,
      );
      final List<DocumentSymbol> symbols = await scoped.provideSymbols(
        controller: controller,
        token: token,
      );
      return StickyOutlineGroup(
        id: id,
        order: entry.index,
        symbols: symbols,
        displayName: label,
      );
    } catch (_) {
      return StickyOutlineGroup(
        id: id,
        order: entry.index,
        symbols: const <DocumentSymbol>[],
        displayName: label,
      );
    }
  }

  Future<StickyOutlineGroup> _groupFor(
    OutlineProviderEntry entry,
    CancellationToken token,
  ) {
    return entry.isLegacy
        ? _legacyGroup(entry, token)
        : _hierarchicalGroup(entry, token);
  }

  @override
  Future<StickyModel?> computeStickyModel(CancellationToken token) async {
    if (token.isCancelled) {
      // Upstream `computeStickyModel`: cancellation before the provider runs
      // reports INVALID, which clears the previous model.
      _stickyModel = null;
      return null;
    }
    // Upstream passes `this._stickyModel?.outlineProviderId` as
    // `preferredProvider`, i.e. the previous model, before this run replaces
    // it.
    final String? preferredProviderId = _stickyModel?.outlineProviderId;
    final List<StickyOutlineGroup> groups = await computeOutlineGroups(token);
    if (token.isCancelled) {
      // Upstream returns CANCELED without clearing the previous model.
      return null;
    }
    final StickyOutlineSelection selection = selectStickyOutlineGroup(
      groups: groups,
      preferredProviderId: preferredProviderId,
    );
    if (selection.symbols.isEmpty) {
      // Upstream `_invalid()`: an outline model without children is INVALID
      // and clears the previously selected provider id.
      _stickyModel = null;
      return null;
    }
    final StickyElement element = stickyOutlineElementFromSymbols(
      selection.symbols,
    );
    if (element.children.isEmpty) {
      _stickyModel = null;
      return null;
    }
    final StickyModel model = StickyModel(
      versionId: controller.model.getVersionId(),
      languageId: controller.languageId,
      element: element,
      outlineProviderId: selection.providerId,
    );
    _stickyModel = model;
    return model;
  }
}

/// Upstream `equals(newProvider, provider)` on the ordered provider arrays
/// (`OutlineModel.create`'s registry listener): length, order and object
/// identity must all match for the provider list to count as unchanged.
///
/// [OutlineProviderEntry] carries the port's hierarchical/legacy tag next to
/// the provider object, so that tag is compared too; `displayName` and `index`
/// are not part of upstream's provider array equality.
bool _sameProviderList(
  List<OutlineProviderEntry> a,
  List<OutlineProviderEntry> b,
) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].isLegacy != b[i].isLegacy ||
        !identical(a[i].provider, b[i].provider)) {
      return false;
    }
  }
  return true;
}

/// `createCancelablePromise` / `raceCancellationError` behavior: resolves to
/// null as soon as [token] is cancelled, even if the provider future never
/// completes. A late provider result or error is attached to and ignored.
Future<T?> _raceCancellation<T>(Future<T> future, CancellationToken token) {
  if (token.isCancelled) return Future<T?>.value(null);
  final Completer<T?> completer = Completer<T?>();
  late final MonacoDisposable dispose;
  dispose = token.onCancellationRequested(() {
    if (!completer.isCompleted) completer.complete(null);
  });
  future.then<void>(
    (T value) {
      dispose();
      if (!completer.isCompleted) completer.complete(value);
    },
    onError: (Object error, StackTrace stackTrace) {
      dispose();
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    },
  );
  return completer.future;
}

/// `StickyModelFromCandidateFoldingProvider` / indentation variant: a model
/// built from a folding range set.
class StickyModelFromFoldingProvider extends StickyModelCandidateProvider {
  StickyModelFromFoldingProvider({
    required this.regions,
    required this.versionId,
    required this.languageId,
    this.isProviderValid,
  });

  final List<FoldingRegion> Function() regions;
  final int Function() versionId;
  final String Function() languageId;

  /// Upstream `StickyModelFromCandidateFoldingProvider.isProviderValid`: does
  /// this editor have a folding source at all (a syntax folding-range
  /// provider, or the port's explicit host range list)? A missing source is
  /// INVALID; a source that returns zero ranges is still VALID (`isModelValid`
  /// upstream only rejects `null`). Null treats the source as present.
  final bool Function()? isProviderValid;

  StickyModel? _stickyModel;

  @override
  StickyModel? get stickyModel => _stickyModel;

  @override
  Future<StickyModel?> computeStickyModel(CancellationToken token) async {
    _stickyModel = null;
    if (token.isCancelled) return null;
    // Upstream `computeStickyModel`: `!this.isProviderValid()` -> `_invalid()`
    // (clears the previous model) and the chain tries the next provider.
    if (isProviderValid != null && !isProviderValid!()) return null;
    return buildModelFromRegions(regions());
  }

  /// Builds and records the model from [regions]; also used by the view's
  /// synchronous fallback while the async chain is still running.
  ///
  /// Zero regions are a valid empty model (upstream `_fromFoldingRegions`
  /// returns the synthetic root with no children and `isModelValid` only
  /// checks `model !== null`).
  StickyModel? buildModelFromRegions(List<FoldingRegion> regions) {
    final StickyElement element = stickyElementFromFoldingRegions(regions);
    final StickyModel model = StickyModel(
      versionId: versionId(),
      languageId: languageId(),
      element: element,
    );
    _stickyModel = model;
    return model;
  }
}

/// `StickyModelFromCandidateIndentationFoldingProvider`.
class StickyModelFromIndentationProvider extends StickyModelCandidateProvider {
  StickyModelFromIndentationProvider({
    required this.scopes,
    required this.versionId,
    required this.languageId,
  });

  final List<StickyRange> Function() scopes;
  final int Function() versionId;
  final String Function() languageId;

  StickyModel? _stickyModel;

  @override
  StickyModel? get stickyModel => _stickyModel;

  @override
  Future<StickyModel?> computeStickyModel(CancellationToken token) async {
    _stickyModel = null;
    if (token.isCancelled) return null;
    return buildModelFromScopes(scopes());
  }

  /// Builds and records the model from indentation [scopes].
  ///
  /// Upstream `StickyModelFromCandidateIndentationFoldingProvider` wraps
  /// `IndentRangeProvider.compute`, which always resolves to a
  /// `FoldingRegions` (never null); zero scopes are therefore a valid empty
  /// model, not INVALID.
  StickyModel? buildModelFromScopes(List<StickyRange> scopes) {
    final StickyElement element = stickyElementFromIndentationScopes(scopes);
    final StickyModel model = StickyModel(
      versionId: versionId(),
      languageId: languageId(),
      element: element,
    );
    _stickyModel = model;
    return model;
  }
}

// ---------------------------------------------------------------------------
// Provider chain
// ---------------------------------------------------------------------------

/// Upstream `StickyModelProvider`: consults the candidate providers in the
/// order selected by `editor.stickyScroll.defaultModel` and keeps the first
/// VALID model.
class StickyModelProvider {
  StickyModelProvider({
    required this.defaultModel,
    StickyModelCandidateProvider? outline,
    StickyModelCandidateProvider? folding,
    StickyModelCandidateProvider? indentation,
  }) {
    // Upstream's switch falls through each case, so `outlineModel` registers
    // all three providers and `indentationModel` only the indentation one.
    switch (stickyModelKindOf(defaultModel)) {
      case StickyModelKind.outlineModel:
        if (outline != null) _providers.add(outline);
        if (folding != null) _providers.add(folding);
        if (indentation != null) _providers.add(indentation);
        break;
      case StickyModelKind.foldingProviderModel:
        if (folding != null) _providers.add(folding);
        if (indentation != null) _providers.add(indentation);
        break;
      case StickyModelKind.indentationModel:
        if (indentation != null) _providers.add(indentation);
        break;
      case null:
        break;
    }
  }

  /// The configured `editor.stickyScroll.defaultModel` value.
  final String defaultModel;

  final List<StickyModelCandidateProvider> _providers =
      <StickyModelCandidateProvider>[];

  StickyModel? _model;

  /// Incremented for every [update]; a result from an older generation is
  /// dropped (`this._modelPromise !== modelPromise` upstream).
  int _generation = 0;

  /// Candidate providers in chain order.
  List<StickyModelCandidateProvider> get providers =>
      List<StickyModelCandidateProvider>.unmodifiable(_providers);

  /// Last model the chain produced (null when every provider was INVALID).
  StickyModel? get model => _model;

  /// Runs the chain for [token]. Returns the first VALID model, or null when
  /// none is valid or when a newer update/cancellation superseded this one.
  Future<StickyModel?> update(CancellationToken token) async {
    final int generation = ++_generation;
    for (final StickyModelCandidateProvider provider in _providers) {
      final StickyModel? candidate = await provider.computeStickyModel(token);
      if (generation != _generation || token.isCancelled) return null;
      // Upstream `StickyModelCandidateProvider.computeStickyModel` applies
      // `isModelValid` to the *provider model* (outline: root has children;
      // folding: `FoldingRegions !== null`). A folding/indentation result
      // with zero scopes is a valid empty model and stops the chain, so the
      // only INVALID outcome here is a null candidate.
      if (candidate == null) continue;
      _model = candidate;
      return candidate;
    }
    _model = null;
    return null;
  }

  void dispose() {
    for (final StickyModelCandidateProvider provider in _providers) {
      provider.dispose();
    }
    _providers.clear();
    _model = null;
  }
}
