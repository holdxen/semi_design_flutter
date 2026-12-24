// Folding-range providers and the service that aggregates them.
//
// Mirrors upstream `collectSyntaxRanges` (syntaxRangeProvider.ts): every
// matching provider is queried; ranges are kept only when they describe a
// foldable span inside the document (`start > 0`, `end > start`,
// `end <= lineCount`); failures are ignored and each provider contributes at
// most one range per start line (the highest-priority provider wins), which is
// how the upstream ranges collector resolves equal start lines.
import '../controller/monaco_editor_controller.dart';
// `computeIndentLevel` is the upstream `common/model/utils.ts` export that
// `IndentRangeProvider.computeRanges` uses (`model.line.test.ts` asserts it
// directly); it currently lives in the editor-view indent-guide layer.
import '../editor_view/layers/indent_guides_layer.dart' show computeIndentLevel;
import '../language/language_configuration.dart';
import '../textbuffer/document.dart';
import '../textbuffer/folding_model.dart' show FoldingRegionKind;
import 'language_features.dart';

/// Mirrors upstream `FoldingRangeKind`; the static values are `comment`,
/// `imports` and `region`.
enum FoldingRangeKind {
  comment('comment'),
  imports('imports'),
  region('region');

  const FoldingRangeKind(this.value);

  /// The upstream `FoldingRangeKind.value` string.
  final String value;

  /// Upstream `FoldingRangeKind.fromValue`; `null` for an unknown value.
  static FoldingRangeKind? fromValue(String? value) {
    if (value == null) return null;
    for (final FoldingRangeKind kind in FoldingRangeKind.values) {
      if (kind.value == value) return kind;
    }
    return null;
  }
}

/// Maps a provider range kind onto the view-side [`FoldingRegionKind`].
FoldingRegionKind? foldingRegionKindOf(FoldingRangeKind? kind) {
  switch (kind) {
    case null:
      return null;
    case FoldingRangeKind.comment:
      return FoldingRegionKind.comment;
    case FoldingRangeKind.imports:
      return FoldingRegionKind.imports;
    case FoldingRangeKind.region:
      return FoldingRegionKind.region;
  }
}

/// Mirrors upstream `FoldingRange`. Line numbers are 1-based and inclusive.
class MonacoFoldingRange {
  const MonacoFoldingRange({
    required this.startLine,
    required this.endLine,
    this.kind,
  });

  /// One-based start line of the folded area.
  final int startLine;

  /// One-based end line of the folded area.
  final int endLine;

  final FoldingRangeKind? kind;
}

abstract interface class FoldingRangeProvider {
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  );
}

class FoldingRangeService {
  FoldingRangeService([LanguageFeatureRegistry<FoldingRangeProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<FoldingRangeProvider>();

  final LanguageFeatureRegistry<FoldingRangeProvider> registry;

  /// Upstream `collectSyntaxRanges` (`syntaxRangeProvider.ts:66-93`):
  /// queries every matching provider once, keeps only foldable ranges inside
  /// the document, and resolves equal start lines by provider order.
  ///
  /// The return value distinguishes the two upstream outcomes of
  /// `SyntaxRangeProvider.compute` (syntaxRangeProvider.ts:48-61) when it has
  /// **no** fallback range provider (which is how the sticky folding candidate
  /// constructs it, `stickyScrollModelProvider.ts:407`):
  ///
  ///  * `null` — no provider returned a range array: every matching provider
  ///    returned `null`, failed, or was skipped by cancellation. Upstream
  ///    `collectSyntaxRanges` keeps `rangeData === null`, `compute` returns
  ///    `null`, and `StickyModelFromCandidateFoldingProvider.isModelValid`
  ///    (`model !== null`) rejects it -> INVALID -> the sticky chain falls
  ///    through to indentation.
  ///  * a list, possibly empty — at least one provider returned an array.
  ///    `collectSyntaxRanges` initialises `rangeData = []` for any array
  ///    result, even an empty one or one whose ranges are all impossible;
  ///    `sanitizeRanges([])` still returns an empty `FoldingRegions`, which is
  ///    VALID. Mixed `null` + array results therefore take the array result
  ///    (an empty array makes the empty, valid folding model).
  ///
  /// This is the source-validity API for sticky scroll; the normal folding
  /// model keeps using [provideFoldingRanges] (which maps `null` to `[]`, the
  /// port's previous behaviour).
  Future<List<MonacoFoldingRange>?> provideFoldingRangesOrNull({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final int lineCount = controller.model.getLineCount();
    final List<FoldingRangeProvider> providers = registry.providersFor(
      controller.languageId,
    );
    bool anyProviderReturnedArray = false;
    final List<({MonacoFoldingRange range, int rank})> candidates =
        <({MonacoFoldingRange range, int rank})>[];
    for (int rank = 0; rank < providers.length; rank++) {
      if (effectiveToken.isCancelled) break;
      final FoldingRangeProvider provider = providers[rank];
      try {
        final List<MonacoFoldingRange>? ranges = await provider
            .provideFoldingRanges(controller.model, effectiveToken);
        // Upstream `collectSyntaxRanges`: a cancelled provider result is
        // ignored before `rangeData` is touched, and only an array result
        // (including an empty one) initialises `rangeData`.
        if (ranges == null || effectiveToken.isCancelled) continue;
        anyProviderReturnedArray = true;
        for (final MonacoFoldingRange range in ranges) {
          // Upstream filters impossible ranges before they reach the folding
          // model: `r.start > 0 && r.end > r.start && r.end <= nLines`.
          if (range.startLine > 0 &&
              range.endLine > range.startLine &&
              range.endLine <= lineCount) {
            candidates.add((range: range, rank: rank));
          }
        }
      } catch (_) {
        continue;
      }
    }
    if (!anyProviderReturnedArray) return null;
    // Upstream sorts by start line and then by provider rank.
    candidates.sort((
      ({MonacoFoldingRange range, int rank}) a,
      ({MonacoFoldingRange range, int rank}) b,
    ) {
      final int byStart = a.range.startLine.compareTo(b.range.startLine);
      if (byStart != 0) return byStart;
      return a.rank.compareTo(b.rank);
    });
    final List<MonacoFoldingRange> result = <MonacoFoldingRange>[];
    for (final ({MonacoFoldingRange range, int rank}) candidate in candidates) {
      // Equal start lines: the ranges collector keeps only the first entry
      // (the highest-priority provider).
      if (result.isNotEmpty &&
          result.last.startLine == candidate.range.startLine) {
        continue;
      }
      result.add(candidate.range);
    }
    return result;
  }

  /// Merged folding ranges for the editor's folding model.
  ///
  /// Upstream's normal `SyntaxRangeProvider` is constructed with the
  /// `IndentRangeProvider` fallback (`folding.ts:289`), so an all-null provider
  /// set would yield indentation ranges; this port's folding path has always
  /// produced `[]` for that case, which this method keeps. The nullable
  /// variant [provideFoldingRangesOrNull] exposes the distinction for the
  /// sticky folding candidate, which has no indentation fallback.
  Future<List<MonacoFoldingRange>> provideFoldingRanges({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async =>
      await provideFoldingRangesOrNull(controller: controller, token: token) ??
      const <MonacoFoldingRange>[];
}

/// Upstream `IndentRangeProvider` (`contrib/folding/browser/indentRangeProvider.ts`).
///
/// `FoldingController.getRangeProvider` always keeps an indentation provider
/// as the fallback (`this.rangeProvider = indentRangeProvider; // fallback`):
/// it is used when `editor.foldingStrategy` is `indentation` and when no
/// `FoldingRangeProvider` matches the model.
///
/// The port has no `foldingRules` in its `LanguageConfiguration`, so this is
/// upstream `computeRanges(model, offSide: false)` without `markers` (off-side
/// languages and `#region` marker folds remain open gaps).
class IndentRangeProvider {
  const IndentRangeProvider(
    this.model, {
    required this.tabSize,
    this.foldingRules,
  });

  final Document model;

  /// Upstream `model.getOptions().tabSize`; the controller exposes the
  /// detected/configured tab size as `MonacoEditorController.tabSize`.
  final int tabSize;

  /// `LanguageConfiguration.foldingRules` (`languageConfiguration.ts`): the
  /// off-side rule and region markers for this language. Null keeps the
  /// default (offSide: false, no markers) — the port's previous behaviour.
  final FoldingRules? foldingRules;

  /// Upstream `IndentRangeProvider.compute`; 1-based inclusive ranges ordered
  /// by start line (the upstream collector reverses its bottom-up insertion).
  List<MonacoFoldingRange> compute() => computeIndentRanges(
    model,
    tabSize: tabSize,
    foldingRules: foldingRules,
  );
}

/// Upstream `computeRanges` from `indentRangeProvider.ts` with `offSide: false`
/// and no folding markers.
///
/// The document is walked bottom-up: a region is opened by the line directly
/// above the first line whose indent is smaller than the one it closed, and it
/// ends one line above the line that ended it. `computeIndentLevel` returns
/// `-1` for whitespace-only lines, which are skipped — that is why blank lines
/// stay inside the enclosing block — and tabs expand to the next `tabSize`
/// stop. A region that would cover a single line is dropped.
///
/// Returned ranges are 1-based, inclusive and ordered by start line.
List<MonacoFoldingRange> computeIndentRanges(
  Document model, {
  required int tabSize,
  FoldingRules? foldingRules,
}) {
  final int lineCount = model.getLineCount();
  // Regions are collected bottom-up and reversed at the end, exactly like
  // upstream `RangesCollector.insertFirst` + `toIndentRanges`.
  final List<MonacoFoldingRange> collected = <MonacoFoldingRange>[];
  // Mirrors the upstream sentinel `{ indent: -1, endAbove: lineCount + 1 }`:
  // it keeps at least one entry on the stack and makes the top-level block
  // end at the document's last line.
  final List<_IndentRegion> previousRegions = <_IndentRegion>[
    _IndentRegion(indent: -1, endAbove: lineCount + 1),
  ];
  // `foldingRules.offSide` (`languageConfiguration.ts`): when true, empty
  // lines belong to the NEXT block (the off-side rule); when false they
  // belong to the previous block (the port's previous behaviour — skip them).
  final bool offSide = foldingRules?.offSide ?? false;
  for (int line = lineCount; line > 0; line--) {
    final int indent = computeIndentLevel(model.getLineContent(line), tabSize);
    if (indent == -1 && !offSide) continue; // whitespace-only: stays in the block above
    _IndentRegion previous = previousRegions.last;
    if (previous.indent > indent) {
      // Discard every region with a larger indent (upstream `previousRegions.pop()`).
      do {
        previousRegions.removeLast();
        previous = previousRegions.last;
      } while (previous.indent > indent);

      final int endLineNumber = previous.endAbove - 1;
      if (endLineNumber - line >= 1) {
        // Needs at least one body line.
        collected.add(
          MonacoFoldingRange(startLine: line, endLine: endLineNumber),
        );
      }
    }
    if (previous.indent == indent) {
      previous.endAbove = line;
    } else {
      // A deeper block starts here.
      previousRegions.add(
        _IndentRegion(indent: indent, endAbove: line),
      );
    }
  }

  // `foldingRules.markers` (`languageConfiguration.ts`): region markers
  // (`#region` / `#endregion`) produce additional foldable ranges,
  // independent of indentation. Upstream `MarkerRangeProvider` walks the
  // document top-down, opening a region on a start-marker line and closing
  // it on the next end-marker line.
  final FoldingMarkers? markers = foldingRules?.markers;
  if (markers != null) {
    final RegExp startRe = RegExp(markers.start);
    final RegExp endRe = RegExp(markers.end);
    int? openLine;
    for (int line = 1; line <= lineCount; line++) {
      final String content = model.getLineContent(line);
      if (openLine == null) {
        if (startRe.hasMatch(content)) {
          openLine = line;
        }
      } else {
        final int? currentOpen = openLine;
        if (endRe.hasMatch(content) && currentOpen != null) {
          final int endLine = line;
          if (endLine - currentOpen >= 1) {
            collected.add(
              MonacoFoldingRange(startLine: currentOpen, endLine: endLine),
            );
          }
          openLine = null;
        }
      }
    }
  }
  return collected.reversed.toList(growable: false);
}

/// One open block while scanning bottom-up (upstream `PreviousRegion`).
class _IndentRegion {
  _IndentRegion({required this.indent, required this.endAbove});

  /// Indent columns of the block opener (upstream `indent`; `-1` for the
  /// sentinel).
  final int indent;

  /// Line above which the block currently ends (upstream `endAbove`).
  int endAbove;
}

/// Upstream `RangesCollector.add`'s nesting level for each range, in the
/// collector's 0-based convention (level `0` = top level).
///
/// A range is one level deeper than the innermost range that contains it.
/// Upstream derives the same numbers while collecting (`_nestingLevels`) and
/// `FoldingModel.getRegionsInside` re-derives them with a level stack; both
/// only need the sorted-by-start-line order this collector guarantees.
List<int> foldingRangeNestingLevels(List<MonacoFoldingRange> ranges) {
  final List<int> levels = <int>[];
  final List<MonacoFoldingRange> stack = <MonacoFoldingRange>[];
  for (final MonacoFoldingRange range in ranges) {
    while (stack.isNotEmpty &&
        !(stack.last.startLine <= range.startLine &&
            stack.last.endLine >= range.endLine)) {
      stack.removeLast();
    }
    levels.add(stack.length);
    stack.add(range);
  }
  return levels;
}

/// Mirrors upstream `RangesCollector.toIndentRanges` when the provider
/// produced more ranges than `editor.foldingMaximumRegions` allows.
///
/// The shallow levels are kept entirely; the deepest level that crosses the
/// limit is filled until exactly `limit` ranges are kept. Upstream leaves the
/// deeper levels out rather than keeping the innermost folds, which is what
/// makes a truncated document still usable (the outer scopes stay foldable).
///
/// A non-positive [limit] keeps nothing, which is also what upstream's
/// `RangesLimitReporter` + collector produce (`length <= limit` is false and
/// the deepest allowed level has no entries left).
List<MonacoFoldingRange> limitFoldingRanges(
  List<MonacoFoldingRange> ranges,
  int limit,
) {
  if (ranges.length <= limit) return ranges;
  final List<int> levels = foldingRangeNestingLevels(ranges);
  final Map<int, int> counts = <int, int>{};
  for (final int level in levels) {
    counts[level] = (counts[level] ?? 0) + 1;
  }
  int entries = 0;
  int maxLevel = counts.isEmpty
      ? 0
      : counts.keys.reduce((int a, int b) => a > b ? a : b) + 1;
  for (int level = 0; level < maxLevel; level++) {
    final int count = counts[level] ?? 0;
    if (count == 0) continue;
    if (count + entries > limit) {
      maxLevel = level;
      break;
    }
    entries += count;
  }
  final List<MonacoFoldingRange> kept = <MonacoFoldingRange>[];
  for (int i = 0; i < ranges.length; i++) {
    final int level = levels[i];
    if (level < maxLevel || (level == maxLevel && entries++ < limit)) {
      kept.add(ranges[i]);
    }
  }
  return kept;
}
