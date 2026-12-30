// Document / selection formatting providers and their feature services.
//
// Modelled after Upstream `contrib/format/browser/format.ts` and
// `formatActions.ts`:
//  * `FormattingConflicts.select` picks one provider from the ordered list
//    (a host selector may pick another provider or cancel the request);
//    without a selector the first (highest-priority) provider is used, which
//    is what `editor.api.ts` installs for the standalone editor;
//  * document formatting considers both document and range providers, with
//    range providers acting as synthetic document formatters (deduplicated by
//    extension id when the provider exposes one);
//  * selection formatting merges touching/intersecting ranges, supports the
//    optional `provideDocumentRangesFormattingEdits` plural method, and
//    recomputes merged ranges when two ranges yield intersecting edits.
//
// A provider returns text edits in model coordinates; the caller (controller
// command/UI) applies them as one undo step. Providers may poll the supplied
// token while working; `provideFormatting` returns `null` when the token is
// cancelled.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoTextEdit {
  const MonacoTextEdit({required this.range, required this.newText});

  final Range range;
  final String newText;
}

/// Formatting options passed to formatting providers.
///
/// Mirrors upstream `FormattingOptions` (`tabSize`, `insertSpaces`); the
/// defaults match the editor defaults used elsewhere in this package.
class MonacoFormattingOptions {
  const MonacoFormattingOptions({this.tabSize = 4, this.insertSpaces = true});

  /// Size of a tab in spaces.
  final int tabSize;

  /// Whether spaces are preferred over tabs.
  final bool insertSpaces;
}

/// `FormattingMode` (upstream `contrib/format/browser/format.ts`).
enum FormattingMode {
  /// Triggered by an explicit command; the caller adds undo stops.
  explicit,

  /// Triggered by format-on-type / format-on-paste; edits join the open undo
  /// group and no undo stops are added.
  silent,
}

/// `FormattingKind`.
enum FormattingKind { file, selection }

/// A host-provided conflict resolver. Receives the ordered provider list and
/// returns the provider to use, or `null` to cancel formatting.
typedef FormattingProviderSelector =
    Future<Object?> Function(
      List<Object> formatters,
      Document document,
      FormattingMode mode,
      FormattingKind kind,
    );

/// `FormattingConflicts`: picks one formatter out of the ordered candidates.
///
/// Upstream keeps a linked list of selectors where the newest registered
/// selector wins; `editor.api.ts` registers a default selector returning
/// `formatter[0]`. This port keeps the same order and uses "first provider" as
/// the fallback when no selector is registered.
class FormattingConflicts {
  static final List<FormattingProviderSelector> _selectors =
      <FormattingProviderSelector>[];

  /// Registers a selector. The most recently registered selector is consulted
  /// first. Dispose the returned callback to remove it.
  static MonacoDisposable setFormatterSelector(
    FormattingProviderSelector selector,
  ) {
    _selectors.insert(0, selector);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _selectors.remove(selector);
    };
  }

  /// Returns the selected formatter, or `null` when there are no candidates or
  /// the selector cancelled the request.
  static Future<T?> select<T extends Object>(
    List<T> formatters,
    Document document,
    FormattingMode mode,
    FormattingKind kind,
  ) async {
    if (formatters.isEmpty) return null;
    if (_selectors.isEmpty) return formatters.first;
    final Object? selected = await _selectors.first(
      List<Object>.of(formatters),
      document,
      mode,
      kind,
    );
    if (selected == null) return null;
    return selected as T;
  }

  /// Visible for tests: currently registered selector count.
  static int get selectorCount => _selectors.length;
}

/// Optional identity for a formatting provider. When both a document and a
/// range provider expose the same non-null [extensionId], the range provider is
/// not added as a synthetic document formatter (upstream
/// `getRealAndSyntheticDocumentFormattersOrdered`).
abstract interface class FormattingProviderIdentity {
  String? get extensionId;
}

abstract interface class DocumentFormattingProvider {
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  );
}

abstract interface class DocumentRangeFormattingProvider {
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  );
}

/// Optional plural range-formatting method (upstream
/// `provideDocumentRangesFormattingEdits`). When a selected provider implements
/// this, the range service calls it once with all normalized ranges instead of
/// once per range; overlapping-edit merging is then the provider's job.
abstract interface class DocumentRangesFormattingProvider {
  Future<List<MonacoTextEdit>?> provideDocumentRangesFormattingEdits(
    Document model,
    List<Range> ranges,
    CancellationToken token,
  );
}

/// Wraps a range provider as a document formatter for `formatDocument`.
class RangeAsDocumentFormattingProvider implements DocumentFormattingProvider {
  RangeAsDocumentFormattingProvider(this.provider);

  final DocumentRangeFormattingProvider provider;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) {
    final Range fullRange = Range(
      1,
      1,
      model.getLineCount(),
      model.getLineMaxColumn(model.getLineCount()),
    );
    return provider.provideDocumentRangeFormattingEdits(model, fullRange, token);
  }

  @override
  String toString() =>
      'RangeAsDocumentFormattingProvider(${provider.runtimeType})';
}

class DocumentFormattingService {
  DocumentFormattingService([
    LanguageFeatureRegistry<DocumentFormattingProvider>? registry,
    DocumentRangeFormattingService? rangeFormattingService,
  ]) : registry =
           registry ?? LanguageFeatureRegistry<DocumentFormattingProvider>(),
       _rangeFormattingService = rangeFormattingService;

  final LanguageFeatureRegistry<DocumentFormattingProvider> registry;
  final DocumentRangeFormattingService? _rangeFormattingService;

  /// Ordered document formatters for [languageId]: all document formatters
  /// followed by range formatters wrapped as synthetic document formatters.
  ///
  /// When [candidate] is supplied both registries are walked with the
  /// candidate-aware API — the port counterpart of upstream
  /// `documentFormattingEditProvider.ordered(model)` /
  /// `documentRangeFormattingEditProvider.ordered(model)`
  /// (`format.ts:44,53`), which scores the model's URI, synchronization state
  /// and notebook info (`languageFeatureRegistry.ts:171-203`) instead of only
  /// comparing language ids. Without [candidate] the legacy language-id-only
  /// [LanguageFeatureRegistry.providersFor] walk is kept for callers that have
  /// no controller (tests, LSP bindings).
  List<DocumentFormattingProvider> documentFormattersFor(
    String languageId, {
    DocumentRangeFormattingService? rangeFormattingService,
    LanguageFeatureCandidate? candidate,
  }) {
    final Iterable<DocumentFormattingProvider> documentProviders =
        candidate != null
        ? registry.providersForCandidate(candidate)
        : registry.providersFor(languageId);
    final List<DocumentFormattingProvider> result =
        <DocumentFormattingProvider>[...documentProviders];
    final Set<String> seenExtensionIds = <String>{};
    for (final DocumentFormattingProvider provider in result) {
      final Object identity = provider;
      if (identity is FormattingProviderIdentity &&
          identity.extensionId != null) {
        seenExtensionIds.add(identity.extensionId!);
      }
    }
    final DocumentRangeFormattingService? rangeService =
        rangeFormattingService ?? _rangeFormattingService;
    if (rangeService != null) {
      final Iterable<DocumentRangeFormattingProvider> rangeProviders =
          candidate != null
          ? rangeService.registry.providersForCandidate(candidate)
          : rangeService.registry.providersFor(languageId);
      for (final DocumentRangeFormattingProvider provider in rangeProviders) {
        final Object identity = provider;
        if (identity is FormattingProviderIdentity &&
            identity.extensionId != null &&
            seenExtensionIds.contains(identity.extensionId)) {
          continue;
        }
        result.add(RangeAsDocumentFormattingProvider(provider));
      }
    }
    return result;
  }

  /// `formatDocumentWithSelectedProvider`: selects one provider through
  /// [FormattingConflicts], calls it once, and returns its non-empty edits.
  /// Returns `null` when there is no provider, the selector cancels, the token
  /// is cancelled, the provider throws, or it returns no edits.
  Future<List<MonacoTextEdit>?> provideFormatting({
    required MonacoEditorController controller,
    CancellationToken? token,
    FormattingMode mode = FormattingMode.explicit,
    DocumentRangeFormattingService? rangeFormattingService,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<DocumentFormattingProvider> providers = documentFormattersFor(
      controller.languageId,
      rangeFormattingService: rangeFormattingService,
      candidate: controller.languageFeatureCandidate,
    );
    if (providers.isEmpty || effectiveToken.isCancelled) return null;
    final DocumentFormattingProvider? selected =
        await FormattingConflicts.select<DocumentFormattingProvider>(
      providers,
      controller.model,
      mode,
      FormattingKind.file,
    );
    if (selected == null || effectiveToken.isCancelled) return null;
    try {
      final List<MonacoTextEdit>? edits =
          await selected.provideDocumentFormattingEdits(
        controller.model,
        effectiveToken,
      );
      if (effectiveToken.isCancelled) return null;
      if (edits == null || edits.isEmpty) return null;
      return edits;
    } catch (_) {
      return null;
    }
  }

  /// `getDocumentFormattingEditsUntilResult`: tries every ordered formatter
  /// until one returns non-empty edits, skipping failures. Used by API-style
  /// callers that want a fallback chain rather than conflict selection.
  Future<List<MonacoTextEdit>?> provideFormattingUntilResult({
    required MonacoEditorController controller,
    CancellationToken? token,
    DocumentRangeFormattingService? rangeFormattingService,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<DocumentFormattingProvider> providers = documentFormattersFor(
      controller.languageId,
      rangeFormattingService: rangeFormattingService,
      candidate: controller.languageFeatureCandidate,
    );
    for (final DocumentFormattingProvider provider in providers) {
      if (effectiveToken.isCancelled) return null;
      try {
        final List<MonacoTextEdit>? edits =
            await provider.provideDocumentFormattingEdits(
          controller.model,
          effectiveToken,
        );
        if (edits != null && edits.isNotEmpty && !effectiveToken.isCancelled) {
          return edits;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}

class DocumentRangeFormattingService {
  DocumentRangeFormattingService([
    LanguageFeatureRegistry<DocumentRangeFormattingProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<DocumentRangeFormattingProvider>();

  final LanguageFeatureRegistry<DocumentRangeFormattingProvider> registry;

  /// `formatDocumentRangesWithProvider`: selects one provider through
  /// [FormattingConflicts] and formats [ranges] (or the single [range]).
  ///
  /// The ranges are sorted and touching/intersecting ranges are merged before
  /// the provider is called. If two ranges produce intersecting edits the
  /// service merges those ranges and asks the provider again (upstream
  /// `hasIntersectingEdit` loop). The optional plural
  /// [DocumentRangesFormattingProvider] method is invoked once with all ranges.
  Future<List<MonacoTextEdit>?> provideFormatting({
    required MonacoEditorController controller,
    Range? range,
    List<Range>? ranges,
    CancellationToken? token,
    FormattingMode mode = FormattingMode.explicit,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<Range> input = ranges ?? <Range>[if (range != null) range];
    if (input.isEmpty || effectiveToken.isCancelled) return null;
    // Upstream `formatDocumentRangesWithProvider` asks
    // `documentRangeFormattingEditProvider.ordered(model)` (`format.ts:393`),
    // which is candidate-scored; the language-id-only `providersFor` kept
    // scheme/glob/unsynchronized registrations out of the ordered list.
    final List<DocumentRangeFormattingProvider> providers = registry
        .providersForCandidate(controller.languageFeatureCandidate);
    if (providers.isEmpty) return null;
    final DocumentRangeFormattingProvider? selected =
        await FormattingConflicts.select<DocumentRangeFormattingProvider>(
      providers,
      controller.model,
      mode,
      FormattingKind.selection,
    );
    if (selected == null || effectiveToken.isCancelled) return null;

    // Make sure ranges don't overlap nor touch each other.
    final List<Range> normalizedRanges = <Range>[];
    for (final Range candidate in List<Range>.of(input)
      ..sort(_compareRangeStarts)) {
      if (normalizedRanges.isNotEmpty &&
          _areIntersectingOrTouching(normalizedRanges.last, candidate)) {
        normalizedRanges[normalizedRanges.length - 1] = _plusRange(
          normalizedRanges.last,
          candidate,
        );
      } else {
        normalizedRanges.add(candidate);
      }
    }

    Future<List<MonacoTextEdit>?> computeEdits(Range target) async {
      try {
        return await selected.provideDocumentRangeFormattingEdits(
          controller.model,
          target,
          effectiveToken,
        );
      } catch (_) {
        return null;
      }
    }

    final List<List<MonacoTextEdit>> rawEditsList =
        <List<MonacoTextEdit>>[];
    try {
      if (selected is DocumentRangesFormattingProvider) {
        final List<MonacoTextEdit>? result =
            await (selected as DocumentRangesFormattingProvider)
                .provideDocumentRangesFormattingEdits(
          controller.model,
          List<Range>.of(normalizedRanges),
          effectiveToken,
        );
        if (effectiveToken.isCancelled) return null;
        rawEditsList.add(result ?? const <MonacoTextEdit>[]);
      } else {
        for (final Range target in normalizedRanges) {
          if (effectiveToken.isCancelled) return null;
          rawEditsList.add(await computeEdits(target) ?? const <MonacoTextEdit>[]);
        }
        // Merge ranges that produce intersecting edits and recompute until no
        // pair intersects (upstream restarts the scan after every merge).
        while (true) {
          bool merged = false;
          for (int i = 0; i < normalizedRanges.length && !merged; i++) {
            for (int j = i + 1; j < normalizedRanges.length; j++) {
              if (effectiveToken.isCancelled) return null;
              if (!_hasIntersectingEdits(rawEditsList[i], rawEditsList[j])) {
                continue;
              }
              final Range mergedRange = _plusRange(
                normalizedRanges[i],
                normalizedRanges[j],
              );
              final List<MonacoTextEdit> edits =
                  await computeEdits(mergedRange) ?? const <MonacoTextEdit>[];
              normalizedRanges.removeAt(j);
              normalizedRanges.removeAt(i);
              rawEditsList.removeAt(j);
              rawEditsList.removeAt(i);
              normalizedRanges.add(mergedRange);
              rawEditsList.add(edits);
              merged = true;
              break;
            }
          }
          if (!merged) break;
        }
      }
      if (effectiveToken.isCancelled) return null;
      final List<MonacoTextEdit> allEdits = <MonacoTextEdit>[
        for (final List<MonacoTextEdit> raw in rawEditsList) ...raw,
      ];
      if (allEdits.isEmpty) return null;
      return allEdits;
    } catch (_) {
      return null;
    }
  }
}

int _comparePositions(int l1, int c1, int l2, int c2) {
  if (l1 != l2) return l1.compareTo(l2);
  return c1.compareTo(c2);
}

int _compareRangeStarts(Range a, Range b) {
  final int start = _comparePositions(
    a.startLineNumber,
    a.startColumn,
    b.startLineNumber,
    b.startColumn,
  );
  if (start != 0) return start;
  final int end = _comparePositions(
    a.endLineNumber,
    a.endColumn,
    b.endLineNumber,
    b.endColumn,
  );
  return end;
}

/// Upstream `Range.areIntersectingOrTouching`.
bool _areIntersectingOrTouching(Range a, Range b) {
  if (a.endLineNumber < b.startLineNumber ||
      (a.endLineNumber == b.startLineNumber &&
          a.endColumn < b.startColumn)) {
    return false;
  }
  if (b.endLineNumber < a.startLineNumber ||
      (b.endLineNumber == a.startLineNumber &&
          b.endColumn < a.startColumn)) {
    return false;
  }
  return true;
}

/// Upstream `Range.plusRange`.
Range _plusRange(Range a, Range b) {
  final int startLine;
  final int startColumn;
  if (b.startLineNumber < a.startLineNumber) {
    startLine = b.startLineNumber;
    startColumn = b.startColumn;
  } else if (b.startLineNumber == a.startLineNumber) {
    startLine = b.startLineNumber;
    startColumn = b.startColumn < a.startColumn
        ? b.startColumn
        : a.startColumn;
  } else {
    startLine = a.startLineNumber;
    startColumn = a.startColumn;
  }
  final int endLine;
  final int endColumn;
  if (b.endLineNumber > a.endLineNumber) {
    endLine = b.endLineNumber;
    endColumn = b.endColumn;
  } else if (b.endLineNumber == a.endLineNumber) {
    endLine = b.endLineNumber;
    endColumn = b.endColumn > a.endColumn ? b.endColumn : a.endColumn;
  } else {
    endLine = a.endLineNumber;
    endColumn = a.endColumn;
  }
  return Range(startLine, startColumn, endLine, endColumn);
}

bool _hasIntersectingEdits(
  List<MonacoTextEdit> a,
  List<MonacoTextEdit> b,
) {
  if (a.isEmpty || b.isEmpty) return false;
  // Quick exit if the merged range of `a` does not intersect any edit of `b`.
  Range mergedA = a.first.range;
  for (final MonacoTextEdit edit in a.skip(1)) {
    mergedA = _plusRange(mergedA, edit.range);
  }
  if (!b.any((MonacoTextEdit edit) => _rangesIntersect(mergedA, edit.range))) {
    return false;
  }
  for (final MonacoTextEdit edit in a) {
    for (final MonacoTextEdit other in b) {
      if (_rangesIntersect(edit.range, other.range)) return true;
    }
  }
  return false;
}

bool _rangesIntersect(Range a, Range b) {
  final int startLine = a.startLineNumber > b.startLineNumber
      ? a.startLineNumber
      : b.startLineNumber;
  final int startColumn;
  if (a.startLineNumber < b.startLineNumber) {
    startColumn = b.startColumn;
  } else if (a.startLineNumber == b.startLineNumber) {
    startColumn = a.startColumn > b.startColumn
        ? a.startColumn
        : b.startColumn;
  } else {
    startColumn = a.startColumn;
  }
  final int endLine = a.endLineNumber < b.endLineNumber
      ? a.endLineNumber
      : b.endLineNumber;
  final int endColumn;
  if (a.endLineNumber > b.endLineNumber) {
    endColumn = b.endColumn;
  } else if (a.endLineNumber == b.endLineNumber) {
    endColumn = a.endColumn < b.endColumn ? a.endColumn : b.endColumn;
  } else {
    endColumn = a.endColumn;
  }
  if (startLine > endLine) return false;
  if (startLine == endLine && startColumn > endColumn) return false;
  return true;
}
