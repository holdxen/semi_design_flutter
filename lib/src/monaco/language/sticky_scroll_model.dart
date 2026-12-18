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
// Port differences (documented):
//  * `DocumentSymbolService` merges every matching provider into one sorted
//    tree, so the upstream `OutlineModel.children` provider groups and the
//    "pick the group covering the most lines / keep the preferred provider id"
//    selection have no counterpart; `outlineProviderId` is always null.
//  * The folding-model provider reports INVALID when the host supplied no
//    folding regions. Upstream treats an empty `FoldingRegions` result as a
//    valid (empty) model, which would then suppress the indentation model;
//    the port has no folding-range provider of its own, so an empty list means
//    "this editor has no folding source" and the chain continues.
//  * The indentation model is computed directly from line indentation
//    (`computeIndentationScopes`) because the port has no `IndentRangeProvider`.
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
  /// from. The port's merged symbol service has no provider groups.
  final String? outlineProviderId;

  /// Upstream `StickyModelFromCandidateOutlineProvider.isModelValid`:
  /// a model is usable only when its root has children.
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

/// Upstream `StickyModelFromCandidateOutlineProvider._stickyModelFromOutlineModel`
/// restricted to the single-provider-group case: the root element holds the
/// top-level symbols sorted by `StickyRange.compare`, each converted recursively.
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
StickyElement stickyElementFromIndentationScopes(List<StickyRange> scopes) {
  final StickyElement root = StickyElement();
  StickyElement parent = root;
  for (final StickyRange scope in scopes) {
    final StickyElement child = StickyElement(range: scope, parent: parent);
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
  });

  final StickyModel model;

  /// Current document line count; upstream validates each element range with
  /// `textModel.isValidRange`.
  final int lineCount;

  /// Sticky row height (upstream `getLineHeightForPosition`).
  final double lineHeight;

  /// Candidates intersecting [range], ordered by nesting depth like upstream's
  /// depth-first walk. The caller applies the `maxLineCount` cap and hidden
  /// range filtering.
  List<StickyLineCandidate> getCandidateStickyLinesIntersecting(
    StickyRange range,
  ) {
    final StickyElement? element = model.element;
    if (element == null) return const <StickyLineCandidate>[];
    final List<StickyLineCandidate> result = <StickyLineCandidate>[];
    _collect(range, element, result, 0.0, -1);
    return result;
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
/// `DocumentSymbolService` (`OutlineModel.create(documentSymbolProvider, ...)`).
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

  @override
  Future<StickyModel?> computeStickyModel(CancellationToken token) async {
    _stickyModel = null;
    if (token.isCancelled) return null;
    final List<DocumentSymbol> symbols = await service.provideSymbols(
      controller: controller,
      token: token,
    );
    if (token.isCancelled) return null;
    final StickyElement element = stickyOutlineElementFromSymbols(symbols);
    if (element.children.isEmpty) return null;
    final StickyModel model = StickyModel(
      versionId: controller.model.getVersionId(),
      languageId: controller.languageId,
      element: element,
    );
    _stickyModel = model;
    return model;
  }
}

/// `StickyModelFromCandidateFoldingProvider` / indentation variant: a model
/// built from a folding range set.
class StickyModelFromFoldingProvider extends StickyModelCandidateProvider {
  StickyModelFromFoldingProvider({
    required this.regions,
    required this.versionId,
    required this.languageId,
  });

  final List<FoldingRegion> Function() regions;
  final int Function() versionId;
  final String Function() languageId;

  StickyModel? _stickyModel;

  @override
  StickyModel? get stickyModel => _stickyModel;

  @override
  Future<StickyModel?> computeStickyModel(CancellationToken token) async {
    _stickyModel = null;
    if (token.isCancelled) return null;
    return buildModelFromRegions(regions());
  }

  /// Builds and records the model from [regions]; also used by the view's
  /// synchronous fallback while the async chain is still running.
  StickyModel? buildModelFromRegions(List<FoldingRegion> regions) {
    if (regions.isEmpty) return null;
    final StickyElement element = stickyElementFromFoldingRegions(regions);
    if (element.children.isEmpty) return null;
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
  StickyModel? buildModelFromScopes(List<StickyRange> scopes) {
    if (scopes.isEmpty) return null;
    final StickyElement element = stickyElementFromIndentationScopes(scopes);
    if (element.children.isEmpty) return null;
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
      if (candidate == null || !candidate.isValid) continue;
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
