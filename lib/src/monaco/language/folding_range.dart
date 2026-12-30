// Folding-range providers and the service that aggregates them.
//
// Mirrors upstream `collectSyntaxRanges` + `sanitizeRanges`
// (`contrib/folding/browser/syntaxRangeProvider.ts:66-93,91-210`): every
// matching provider is queried; ranges are kept only when they describe a
// foldable span inside the document (`start > 0`, `end > start`,
// `end <= lineCount`); failures are ignored; the surviving ranges are sorted
// by start line and provider rank, equal start lines keep only the first
// range, crossing ranges are sanitized by the upstream collector and the
// provider's `editor.foldingMaximumRegions` limit is applied inside that
// collector (nesting-level histogram, syntaxRangeProvider.ts:125-168).
import '../controller/monaco_editor_controller.dart';
// `computeIndentLevel` is the upstream `common/model/utils.ts` export that
// `IndentRangeProvider.computeRanges` uses (`model.line.test.ts` asserts it
// directly); it currently lives in the editor-view indent-guide layer.
import '../editor_view/layers/indent_guides_layer.dart' show computeIndentLevel;
import '../language/language_configuration.dart';
import '../textbuffer/document.dart';
import '../textbuffer/folding_model.dart' show FoldingRegionKind;
import 'language_features.dart';

/// Upstream `FoldingRangeKind`; the static values are `comment`,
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

/// Mirrors upstream `FoldingRange` (`common/languages.ts`) plus the
/// `IFoldingRangeData.rank` field the syntax provider attaches
/// (`syntaxRangeProvider.ts:14-16,80`). Line numbers are 1-based and inclusive.
class MonacoFoldingRange {
  const MonacoFoldingRange({
    required this.startLine,
    required this.endLine,
    this.kind,
    this.rank = 0,
  });

  /// One-based start line of the folded area.
  final int startLine;

  /// One-based end line of the folded area.
  final int endLine;

  final FoldingRangeKind? kind;

  /// Provider rank (`IFoldingRangeData.rank`): the index of the provider in
  /// the ordered provider list. `sanitizeRanges` sorts equal start lines by
  /// this rank; ranges created by a user/host default to `0`.
  final int rank;
}

/// Upstream `collectSyntaxRanges` per-range filter
/// (`syntaxRangeProvider.ts:79`): `r.start > 0 && r.end > r.start &&
/// r.end <= nLines`.
bool isValidFoldingRange(MonacoFoldingRange range, int lineCount) =>
    range.startLine > 0 &&
    range.endLine > range.startLine &&
    range.endLine <= lineCount;

abstract interface class FoldingRangeProvider {
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  );
}

/// Upstream `RangesLimitReporter.limit` / `editor.foldingMaximumRegions`
/// default (`common/config/editorOptions.ts` default 5000; also
/// `MAX_FOLDING_REGIONS_FOR_INDENT_DEFAULT`, indentRangeProvider.ts:14).
const int maxFoldingRegionsDefault = 5000;

/// Alias of [maxFoldingRegionsDefault] for the indentation provider's default
/// (`foldingRangesLimitDefault.limit`, indentRangeProvider.ts:121-124).
const int maxFoldingRegionsForIndentDefault = maxFoldingRegionsDefault;

/// Upstream `MAX_FOLDING_REGIONS` (`foldingRanges.ts:33`): `FoldingRegions`
/// refuses more entries.
const int maxFoldingRegions = 0xFFFF;

/// Upstream `MAX_LINE_NUMBER` (`foldingRanges.ts:34`): both collectors drop
/// ranges past this line.
const int maxFoldingLineNumber = 0xFFFFFF;

class FoldingRangeService {
  FoldingRangeService([LanguageFeatureRegistry<FoldingRangeProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<FoldingRangeProvider>();

  final LanguageFeatureRegistry<FoldingRangeProvider> registry;

  /// Upstream `SyntaxRangeProvider.compute` (`syntaxRangeProvider.ts:48-59`)
  /// -> `collectSyntaxRanges` (:66-93) -> `sanitizeRanges` (:172-210):
  /// queries every matching provider once, filters impossible ranges, then
  /// sorts by start line and provider rank, resolves equal start lines, and
  /// applies the collector's nesting-level limit (`foldingMaximumRegions`).
  ///
  /// The return value distinguishes the two upstream outcomes of
  /// `SyntaxRangeProvider.compute` when it has **no** fallback range provider
  /// (which is how the sticky folding candidate constructs it,
  /// `stickyScrollModelProvider.ts:407`):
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
  /// [foldingMaximumRegions] is upstream `RangesLimitReporter.limit`
  /// (`editor.foldingMaximumRegions`; default 5000). `SemiCodeEditor` must
  /// pass its option here to avoid double-limiting; this method defaults to
  /// upstream's default when a caller does not know the editor options.
  ///
  /// This is the source-validity API for sticky scroll; the normal folding
  /// model keeps using [provideFoldingRanges] (which maps `null` to `[]`, the
  /// port's previous behaviour).
  Future<List<MonacoFoldingRange>?> provideFoldingRangesOrNull({
    required MonacoEditorController controller,
    CancellationToken? token,
    int foldingMaximumRegions = maxFoldingRegionsDefault,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final int lineCount = controller.model.getLineCount();
    // Candidate-scoring selection: upstream `FoldingController
    // .getFoldingRangeProviders` asks `foldingRangeProvider.ordered(model)`
    // (`folding.ts:79`), i.e. the score-ordered list the `SyntaxRangeProvider`
    // then walks with `rank` = its index (`syntaxRangeProvider.ts:66-93`).
    // The candidate carries the host `documentUri` (stand-in for `model.uri`)
    // and the model's buffer length (`shouldSynchronizeModel`,
    // `model.ts:1629-1633`), so glob / relative-pattern / `scheme` selectors
    // and the 50 MB sync gate now score here; plain `languages` selectors
    // keep scoring 10 exactly as before. [rank] below stays the index in this
    // upstream-ordered list.
    final List<FoldingRangeProvider> providers = registry
        .providersForCandidate(controller.languageFeatureCandidate);
    bool anyProviderReturnedArray = false;
    final List<MonacoFoldingRange> candidates = <MonacoFoldingRange>[];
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
          if (!isValidFoldingRange(range, lineCount)) continue;
          // `IFoldingRangeData` = the provider range plus its provider rank.
          candidates.add(
            MonacoFoldingRange(
              startLine: range.startLine,
              endLine: range.endLine,
              kind: range.kind,
              rank: rank,
            ),
          );
        }
      } catch (_) {
        continue;
      }
    }
    if (!anyProviderReturnedArray) return null;
    // Upstream `sanitizeRanges` (syntaxRangeProvider.ts:172-210): sort by
    // start line then rank, equal-start dedupe, crossing/overlap
    // sanitization and the collector's nesting-level limit.
    return sanitizeFoldingRanges(candidates, limit: foldingMaximumRegions);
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
    int foldingMaximumRegions = maxFoldingRegionsDefault,
  }) async =>
      await provideFoldingRangesOrNull(
        controller: controller,
        token: token,
        foldingMaximumRegions: foldingMaximumRegions,
      ) ??
      const <MonacoFoldingRange>[];
}

/// Upstream `IndentRangeProvider` (`contrib/folding/browser/indentRangeProvider.ts`).
///
/// `FoldingController.getRangeProvider` always keeps an indentation provider
/// as the fallback (`this.rangeProvider = indentRangeProvider; // fallback`):
/// it is used when `editor.foldingStrategy` is `indentation` and when no
/// `FoldingRangeProvider` matches the model.
///
/// The port's `LanguageConfiguration` carries `foldingRules` (off-side rule
/// and region markers, including the markers' regex flags); [compute] is
/// upstream `computeRanges(model, offSide, markers, foldingRangesLimit)`.
class IndentRangeProvider {
  const IndentRangeProvider(
    this.model, {
    required this.tabSize,
    this.foldingRules,
    this.foldingMaximumRegions = maxFoldingRegionsForIndentDefault,
  });

  final Document model;

  /// Upstream `model.getOptions().tabSize`; the controller exposes the
  /// detected/configured tab size as `MonacoEditorController.tabSize`.
  final int tabSize;

  /// `LanguageConfiguration.foldingRules` (`languageConfiguration.ts`): the
  /// off-side rule and region markers for this language. Null keeps the
  /// default (offSide: false, no markers).
  final FoldingRules? foldingRules;

  /// Upstream `RangesLimitReporter.limit` (`editor.foldingMaximumRegions`),
  /// forwarded to the collector inside [computeIndentRanges].
  final int foldingMaximumRegions;

  /// Upstream `IndentRangeProvider.compute`; 1-based inclusive ranges ordered
  /// by start line (the upstream collector reverses its bottom-up insertion).
  List<MonacoFoldingRange> compute() => computeIndentRanges(
    model,
    tabSize: tabSize,
    foldingRules: foldingRules,
    foldingMaximumRegions: foldingMaximumRegions,
  );
}

/// Upstream `computeRanges` (`contrib/folding/browser/indentRangeProvider.ts:
/// 126-225`), including the region-marker branch and the `RangesCollector`
/// internal limit branch.
///
/// The document is walked bottom-up: a region is opened by the line directly
/// above the first line whose indent is smaller than the one it closed, and it
/// ends one line above the line that ended it. `computeIndentLevel` returns
/// `-1` for whitespace-only lines, which are skipped — that is why blank lines
/// stay inside the enclosing block — and tabs expand to the next `tabSize`
/// stop. A region that would cover a single line is dropped.
///
/// Region markers: when `markers.start` and `markers.end` have the same
/// (canonical JS) flags, upstream combines them into one alternation regex
/// `(${start.source})|(?:${end.source})` and uses `exec` from `lastIndex = 0`
/// (group 1 means a start match); otherwise the two patterns are tested
/// separately. A start marker closes the marker regions above it and records a
/// range including the end marker (lines past `MAX_LINE_NUMBER` are dropped);
/// an end marker pushes an `indent: -2` marker; a start marker with no end
/// marker below it is treated as a regular line. `g` (global) / `y` (sticky)
/// flags are handled with upstream's per-line `lastIndex = 0` reset: Dart's
/// stateless [RegExp] cannot leak `lastIndex` across lines or documents, and
/// `y` is emulated by requiring the match to start at index 0.
///
/// `foldingMaximumRegions` is upstream `RangesLimitReporter.limit`
/// (`editor.foldingMaximumRegions`): when more ranges were collected, the
/// collector keeps the shallowest start-line indentation levels and fills the
/// boundary level in ascending start order (see [FoldingRangesCollector]).
/// `editor.foldingMaximumRegions: 0` therefore yields no ranges.
///
/// Returned ranges are 1-based, inclusive and ordered by start line.
List<MonacoFoldingRange> computeIndentRanges(
  Document model, {
  required int tabSize,
  FoldingRules? foldingRules,
  int foldingMaximumRegions = maxFoldingRegionsForIndentDefault,
}) => _computeIndentRanges(
  model.getLineCount(),
  model.getLineContent,
  tabSize: tabSize,
  foldingRules: foldingRules,
  foldingMaximumRegions: foldingMaximumRegions,
);

/// The same upstream `computeRanges` scanner over a plain line list (one entry
/// per line, `lines[line - 1] == model.getLineContent(line)`).
///
/// This is the line-based entry point the sticky indentation provider
/// (`computeIndentationScopes` in `sticky_scroll_model.dart`) can delegate to
/// to share the markers' flag handling and the collector limit with the
/// folding path: the returned inclusive `(startLine, endLine)` ranges map 1:1
/// onto sticky's inclusive `StickyRange(startLine, endLine)`.
List<MonacoFoldingRange> computeIndentRangesFromLines(
  List<String> lines, {
  required int tabSize,
  FoldingRules? foldingRules,
  int foldingMaximumRegions = maxFoldingRegionsForIndentDefault,
}) => _computeIndentRanges(
  lines.length,
  (int line) => lines[line - 1],
  tabSize: tabSize,
  foldingRules: foldingRules,
  foldingMaximumRegions: foldingMaximumRegions,
);

List<MonacoFoldingRange> _computeIndentRanges(
  int lineCount,
  String Function(int lineNumber) lineContent, {
  required int tabSize,
  FoldingRules? foldingRules,
  int foldingMaximumRegions = maxFoldingRegionsForIndentDefault,
}) {
  final FoldingRangesCollector result = FoldingRangesCollector(
    limit: foldingMaximumRegions,
  );
  final bool offSide = foldingRules?.offSide ?? false;
  final FoldingMarkers? markers = foldingRules?.markers;
  final _FoldingMarkerMatcher? markerMatcher = markers == null
      ? null
      : _FoldingMarkerMatcher(markers);
  // Mirrors the upstream sentinel `{ indent: -1, endAbove: lineCount + 1,
  // line: lineCount + 1 }`: it keeps at least one entry on the stack and makes
  // the top-level block end at the document's last line.
  final List<_PreviousRegion> previousRegions = <_PreviousRegion>[
    _PreviousRegion(indent: -1, endAbove: lineCount + 1, line: lineCount + 1),
  ];
  for (int line = lineCount; line > 0; line--) {
    final String content = lineContent(line);
    final int indent = computeIndentLevel(content, tabSize);
    _PreviousRegion previous = previousRegions.last;
    if (indent == -1) {
      if (offSide) {
        // For off-side languages empty lines are associated to the previous
        // block; the next block is already written to the results, so this
        // only impacts the end position of the block before.
        previous.endAbove = line;
      }
      continue; // only whitespace
    }
    bool isStartMatch = false;
    bool isEndMatch = false;
    if (markerMatcher != null) {
      final _MarkerMatchKind? match = markerMatcher.match(content);
      if (match != null) {
        isStartMatch = match == _MarkerMatchKind.start;
        isEndMatch = !isStartMatch;
      }
    }
    if (isStartMatch || isEndMatch) {
      if (isStartMatch) {
        // Discard all regions until the folding pattern.
        int i = previousRegions.length - 1;
        while (i > 0 && previousRegions[i].indent != -2) {
          i--;
        }
        if (i > 0) {
          previousRegions.removeRange(i + 1, previousRegions.length);
          previous = previousRegions[i];
          // New folding range from pattern, includes the end line.
          result.insertFirst(line, previous.line, indent);
          previous.line = line;
          previous.indent = indent;
          previous.endAbove = line;
          continue;
        }
        // No end marker found; treat the line as a regular line.
      } else {
        // End pattern match.
        previousRegions.add(
          _PreviousRegion(indent: -2, endAbove: line, line: line),
        );
        continue;
      }
    }
    if (previous.indent > indent) {
      // Discard all regions with a larger indent.
      do {
        previousRegions.removeLast();
        previous = previousRegions.last;
      } while (previous.indent > indent);
      // New folding range.
      final int endLineNumber = previous.endAbove - 1;
      if (endLineNumber - line >= 1) {
        // Needs at least one body line.
        result.insertFirst(line, endLineNumber, indent);
      }
    }
    if (previous.indent == indent) {
      previous.endAbove = line;
    } else {
      // New region with a bigger indent.
      previousRegions.add(
        _PreviousRegion(indent: indent, endAbove: line, line: line),
      );
    }
  }
  return result.toIndentRangesFromLineContent(lineContent, tabSize: tabSize);
}

/// One open block while scanning bottom-up (upstream `PreviousRegion`).
class _PreviousRegion {
  _PreviousRegion({
    required this.indent,
    required this.endAbove,
    required this.line,
  });

  /// Indent columns of the block opener (upstream `indent`; `-1` for the
  /// sentinel, `-2` for a marker region).
  int indent;

  /// Line above which the block currently ends (upstream `endAbove`).
  int endAbove;

  /// Start line of the region; only used for marker regions (upstream
  /// `line`).
  int line;
}

/// Upstream `RangesCollector` of `indentRangeProvider.ts:38-112`, "public only
/// for testing".
///
/// Regions are inserted bottom-up by [insertFirst] and reversed by
/// [toIndentRanges]. When more than [limit] regions were collected,
/// `toIndentRanges` keeps the shallowest start-line indentation levels: every
/// region whose start-line indent is below `maxIndent`, plus as many
/// `maxIndent` regions as still fit (`maxIndent` is found with the
/// `_indentOccurrences` histogram, and each start-line indent is recomputed
/// from the line content rather than looked up in the histogram — upstream's
/// limit branch, including its `indent < 1000` histogram guard).
///
/// Unlike [limitFoldingRanges] (the port-side tree-nesting truncation used for
/// host lists), this limit is applied *while collecting* from the
/// indentation data, so it is the upstream `IndentRangeProvider` path.
class FoldingRangesCollector {
  FoldingRangesCollector({this.limit = maxFoldingRegionsForIndentDefault});

  /// `foldingRangesLimit.limit`: the editor's `editor.foldingMaximumRegions`.
  final int limit;

  final List<int> _startIndexes = <int>[];
  final List<int> _endIndexes = <int>[];
  final List<int> _indentOccurrences = <int>[];
  int _length = 0;

  /// Number of inserted regions (upstream `this._length`).
  int get length => _length;

  /// Upstream `RangesCollector.insertFirst`: appends one region in bottom-up
  /// collection order. Regions past `MAX_LINE_NUMBER` are dropped, and
  /// indentation values at or above 1000 are not counted in the histogram
  /// (`if (indent < 1000)`).
  void insertFirst(int startLineNumber, int endLineNumber, int indent) {
    if (startLineNumber > maxFoldingLineNumber ||
        endLineNumber > maxFoldingLineNumber) {
      return;
    }
    final int index = _length;
    if (index == _startIndexes.length) {
      _startIndexes.add(startLineNumber);
      _endIndexes.add(endLineNumber);
    } else {
      _startIndexes[index] = startLineNumber;
      _endIndexes[index] = endLineNumber;
    }
    _length++;
    if (indent >= 0 && indent < 1000) {
      while (_indentOccurrences.length <= indent) {
        _indentOccurrences.add(0);
      }
      _indentOccurrences[indent] = _indentOccurrences[indent] + 1;
    }
  }

  /// Upstream `RangesCollector.toIndentRanges(model)`: the collected regions
  /// in ascending start order. [tabSize] is the model's `tabSize` option
  /// (used to recompute start-line indents in the limit branch).
  List<MonacoFoldingRange> toIndentRanges(
    Document model, {
    required int tabSize,
  }) => toIndentRangesFromLineContent(model.getLineContent, tabSize: tabSize);

  /// The same upstream `toIndentRanges(model)` over a `getLineContent`
  /// callback (the line-list scanner passes `lines[line - 1]`).
  List<MonacoFoldingRange> toIndentRangesFromLineContent(
    String Function(int lineNumber) lineContent, {
    required int tabSize,
  }) {
    final int effectiveLimit = limit < 0 ? 0 : limit;
    if (_length <= effectiveLimit) {
      final List<MonacoFoldingRange> result = <MonacoFoldingRange>[];
      for (int i = _length - 1; i >= 0; i--) {
        result.add(
          MonacoFoldingRange(
            startLine: _startIndexes[i],
            endLine: _endIndexes[i],
          ),
        );
      }
      return result;
    }
    int entries = 0;
    int maxIndent = _indentOccurrences.length;
    for (int i = 0; i < _indentOccurrences.length; i++) {
      final int n = _indentOccurrences[i];
      if (n == 0) continue;
      if (n + entries > effectiveLimit) {
        maxIndent = i;
        break;
      }
      entries += n;
    }
    final List<MonacoFoldingRange> result = <MonacoFoldingRange>[];
    for (int i = _length - 1; i >= 0; i--) {
      final int startIndex = _startIndexes[i];
      final int indent = computeIndentLevel(lineContent(startIndex), tabSize);
      if (indent < maxIndent ||
          (indent == maxIndent && entries++ < effectiveLimit)) {
        result.add(
          MonacoFoldingRange(startLine: startIndex, endLine: _endIndexes[i]),
        );
      }
    }
    return result;
  }
}

/// Upstream `RangesCollector.add`'s nesting level for each range, in the
/// collector's 0-based convention (level `0` = top level).
///
/// This is the port-side approximation of the syntax provider's
/// `_nestingLevels` (a containment stack over an already sorted list) used by
/// [limitFoldingRanges]; upstream derives the real nesting while sanitizing
/// (`sanitizeFoldingRanges`). Both only need the sorted-by-start-line order
/// this collector guarantees.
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
///
/// This helper is the port-side tree-nesting approximation that
/// `SemiCodeEditor` applies post-hoc; upstream's actual syntax-provider
/// truncation happens inside `sanitizeRanges`' collector
/// ([sanitizeFoldingRanges]), which assigns the collector nesting level while
/// sanitizing. See the wiring report in the wave151 task notes for replacing
/// the semi post-limit with this helper.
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

/// Upstream `sanitizeRanges(rangeData, foldingRangesLimit)`
/// (`contrib/folding/browser/syntaxRangeProvider.ts:172-210`): the pure
/// equivalent for ranges coming from folding-range providers or an explicit
/// host list standing in for them.
///
///  1. **Optional collect filter.** When [lineCount] is given, impossible
///     ranges are dropped first, exactly like `collectSyntaxRanges`
///     (`syntaxRangeProvider.ts:79`): `start > 0`, `end > start`,
///     `end <= lineCount`. Without [lineCount] this helper is the bare
///     `sanitizeRanges` step (the collector still drops ranges past
///     [maxFoldingLineNumber], `syntaxRangeProvider.ts:111`).
///  2. **Sort** by start line, then provider [MonacoFoldingRange.rank], then
///     original order (the sort is stable, matching the JS `Array.sort`
///     upstream relies on).
///  3. **Walk the sorted list** with the upstream `top` / `previous` stack:
///     equal start lines are deduped (only the first range after the sort is
///     added); a range contained in `top` becomes the new top at nesting
///     level `previous.length`; a range that crosses `top`'s end boundary
///     (starts inside it but ends after it) is kept at `top`'s nesting level
///     without replacing `top`; a range starting after `top` ends pops the
///     stack until an enclosing previous range (or none) is found and starts
///     a new sibling/ancestor child at that level. Overlapping ranges that
///     start before the previous range ends therefore never replace it.
///  4. **Truncate inside the collector** (`syntaxRangeProvider.ts:125-168`):
///     when more than [limit] ranges were added, nesting levels below 30 are
///     counted in a histogram; every level shallower than the boundary level
///     is kept whole, then the boundary level is filled in ascending start
///     order until [limit] ranges are kept. `limit <= 0` keeps nothing.
///
/// The input iterable is not modified (upstream sorts `rangeData` in place;
/// this pure helper works on a copy). Kinds survive sanitation and
/// truncation; [MonacoFoldingRange.rank] is also carried through so a caller
/// that assigned ranks to its input list (e.g. the host explicit-list path)
/// can map the kept ranges back to the original entries. Returned ranges are
/// ordered by start line.
List<MonacoFoldingRange> sanitizeFoldingRanges(
  Iterable<MonacoFoldingRange> rangeData, {
  int limit = maxFoldingRegionsDefault,
  int? lineCount,
}) {
  final List<MonacoFoldingRange> filtered = lineCount == null
      ? rangeData.toList(growable: false)
      : <MonacoFoldingRange>[
          for (final MonacoFoldingRange range in rangeData)
            if (isValidFoldingRange(range, lineCount)) range,
        ];
  // `rangeData.sort((d1, d2) => start diff || rank diff)` plus the original
  // index as the final tie-break so the order is deterministic (JS sorts are
  // stable).
  final List<({MonacoFoldingRange range, int index})> indexed =
      <({MonacoFoldingRange range, int index})>[
        for (int i = 0; i < filtered.length; i++)
          (range: filtered[i], index: i),
      ];
  indexed.sort((
    ({MonacoFoldingRange range, int index}) a,
    ({MonacoFoldingRange range, int index}) b,
  ) {
    final int byStart = a.range.startLine.compareTo(b.range.startLine);
    if (byStart != 0) return byStart;
    final int byRank = a.range.rank.compareTo(b.range.rank);
    if (byRank != 0) return byRank;
    return a.index.compareTo(b.index);
  });

  final _SyntaxRangesCollector collector = _SyntaxRangesCollector(limit: limit);
  MonacoFoldingRange? top;
  final List<MonacoFoldingRange> previous = <MonacoFoldingRange>[];
  for (final ({MonacoFoldingRange range, int index}) entry in indexed) {
    final MonacoFoldingRange range = entry.range;
    if (top == null) {
      top = range;
      collector.add(
        range.startLine,
        range.endLine,
        range.kind,
        previous.length,
        range.rank,
      );
      continue;
    }
    final MonacoFoldingRange currentTop = top;
    if (range.startLine <= currentTop.startLine) {
      // Equal start line (sorting guarantees it is not smaller): upstream
      // adds nothing, so only the first range for a start line survives.
      continue;
    }
    if (range.endLine <= currentTop.endLine) {
      // Contained in `top`: descend one level.
      previous.add(currentTop);
      top = range;
      collector.add(
        range.startLine,
        range.endLine,
        range.kind,
        previous.length,
        range.rank,
      );
      continue;
    }
    if (range.startLine > currentTop.endLine) {
      // Starts after `top` ends: pop until an ancestor containing the start
      // is found (or the stack is empty).
      MonacoFoldingRange? popped = top;
      do {
        popped = previous.isEmpty ? null : previous.removeLast();
      } while (popped != null && range.startLine > popped.endLine);
      top = popped;
      if (top != null) previous.add(top);
      top = range;
    }
    // Else: the range crosses `top`'s end boundary (starts inside it, ends
    // after it). Upstream adds it at the current `previous.length` level and
    // leaves `top`/`previous` untouched.
    collector.add(
      range.startLine,
      range.endLine,
      range.kind,
      previous.length,
      range.rank,
    );
  }
  return collector.toIndentRanges();
}

/// Upstream `RangesCollector` of `syntaxRangeProvider.ts:91-170` (the syntax
/// collector): adds ranges in sanitized (ascending start) order, keeps a
/// per-nesting-level histogram for levels `< 30`, and truncates by nesting
/// level when more than [limit] ranges were added.
class _SyntaxRangesCollector {
  _SyntaxRangesCollector({required this.limit});

  final int limit;

  final List<int> _startIndexes = <int>[];
  final List<int> _endIndexes = <int>[];
  final List<int> _nestingLevels = <int>[];
  final List<int> _nestingLevelCounts = <int>[];
  final List<FoldingRangeKind?> _kinds = <FoldingRangeKind?>[];
  final List<int> _ranks = <int>[];
  int _length = 0;

  void add(
    int startLineNumber,
    int endLineNumber,
    FoldingRangeKind? kind,
    int nestingLevel,
    int rank,
  ) {
    if (startLineNumber > maxFoldingLineNumber ||
        endLineNumber > maxFoldingLineNumber) {
      return;
    }
    final int index = _length;
    if (index == _startIndexes.length) {
      _startIndexes.add(startLineNumber);
      _endIndexes.add(endLineNumber);
      _nestingLevels.add(nestingLevel);
      _kinds.add(kind);
      _ranks.add(rank);
    } else {
      _startIndexes[index] = startLineNumber;
      _endIndexes[index] = endLineNumber;
      _nestingLevels[index] = nestingLevel;
      _kinds[index] = kind;
      _ranks[index] = rank;
    }
    _length++;
    if (nestingLevel >= 0 && nestingLevel < 30) {
      while (_nestingLevelCounts.length <= nestingLevel) {
        _nestingLevelCounts.add(0);
      }
      _nestingLevelCounts[nestingLevel] = _nestingLevelCounts[nestingLevel] + 1;
    }
  }

  List<MonacoFoldingRange> toIndentRanges() {
    final int effectiveLimit = limit < 0 ? 0 : limit;
    if (_length <= effectiveLimit) {
      return <MonacoFoldingRange>[
        for (int i = 0; i < _length; i++)
          MonacoFoldingRange(
            startLine: _startIndexes[i],
            endLine: _endIndexes[i],
            kind: _kinds[i],
            rank: _ranks[i],
          ),
      ];
    }
    int entries = 0;
    int maxLevel = _nestingLevelCounts.length;
    for (int i = 0; i < _nestingLevelCounts.length; i++) {
      final int n = _nestingLevelCounts[i];
      if (n == 0) continue;
      if (n + entries > effectiveLimit) {
        maxLevel = i;
        break;
      }
      entries += n;
    }
    final List<MonacoFoldingRange> kept = <MonacoFoldingRange>[];
    for (int i = 0; i < _length; i++) {
      final int level = _nestingLevels[i];
      if (level < maxLevel ||
          (level == maxLevel && entries++ < effectiveLimit)) {
        kept.add(
          MonacoFoldingRange(
            startLine: _startIndexes[i],
            endLine: _endIndexes[i],
            kind: _kinds[i],
            rank: _ranks[i],
          ),
        );
      }
    }
    return kept;
  }
}

/// What one line matched in the upstream `computeRanges` marker branch.
enum _MarkerMatchKind { start, end }

/// Upstream `computeRanges`' marker regex handling
/// (`indentRangeProvider.ts:130-140,159-177`):
///
/// ```ts
/// if (markers) {
///   if (markers.start.flags === markers.end.flags) {
///     pattern = new RegExp(`(${markers.start.source})|(?:${markers.end.source})`, markers.start.flags);
///   } else {
///     startPattern = markers.start;
///     endPattern = markers.end;
///   }
/// }
/// ```
///
/// followed by a `lastIndex = 0` reset before every `exec`/`test` call. JS
/// `g`/`y` regexes are stateful (`lastIndex`); because upstream resets
/// `lastIndex` for every line, Dart's stateless [RegExp] gives the same
/// per-line answer: `g` is ignored, `y` requires the match at index 0,
/// `i`/`m`/`s`/`u` map to Dart's options, `v` maps to Unicode and `d` is
/// ignored (match indices are not read). Reusing the same [FoldingMarkers]
/// for several lines or documents therefore cannot leak state.
class _FoldingMarkerMatcher {
  _FoldingMarkerMatcher(FoldingMarkers markers) {
    final String startFlags = _canonicalJsRegExpFlags(
      markers.startFlags,
      'FoldingMarkers.startFlags',
    );
    final String endFlags = _canonicalJsRegExpFlags(
      markers.endFlags,
      'FoldingMarkers.endFlags',
    );
    if (startFlags == endFlags) {
      _combined = _compileMarkerRegExp(
        '(${markers.start})|(?:${markers.end})',
        startFlags,
      );
      _combinedSticky = startFlags.contains('y');
    } else {
      _start = _compileMarkerRegExp(markers.start, startFlags);
      _end = _compileMarkerRegExp(markers.end, endFlags);
      _startSticky = startFlags.contains('y');
      _endSticky = endFlags.contains('y');
    }
  }

  RegExp? _combined;
  RegExp? _start;
  RegExp? _end;
  bool _combinedSticky = false;
  bool _startSticky = false;
  bool _endSticky = false;

  _MarkerMatchKind? match(String line) {
    final RegExp? combined = _combined;
    if (combined != null) {
      final RegExpMatch? m = _firstMatch(
        combined,
        line,
        sticky: _combinedSticky,
      );
      if (m == null) return null;
      // Group 1 is the wrapped start alternative `(${start.source})`.
      return m.group(1) != null ? _MarkerMatchKind.start : _MarkerMatchKind.end;
    }
    if (_firstMatch(_start!, line, sticky: _startSticky) != null) {
      return _MarkerMatchKind.start;
    }
    if (_firstMatch(_end!, line, sticky: _endSticky) != null) {
      return _MarkerMatchKind.end;
    }
    return null;
  }

  /// `pattern.lastIndex = 0; pattern.exec(line)` / `.test(line)`.
  static RegExpMatch? _firstMatch(
    RegExp pattern,
    String line, {
    required bool sticky,
  }) {
    final RegExpMatch? match = pattern.firstMatch(line);
    if (match == null) return null;
    // JS `y` (sticky): the match must start at `lastIndex`, reset to 0 before
    // each line. Dart has no sticky mode; a match found later in the line is
    // rejected, while a match at 0 is the JS sticky result.
    if (sticky && match.start != 0) return null;
    return match;
  }
}

/// JS `RegExp.prototype.flags` canonical order (alphabetical: `dgimsuvy`).
const String _jsRegExpFlagOrder = 'dgimsuvy';

/// Validates a JS flag string and returns it in canonical `.flags` order so
/// `startFlags == endFlags` matches upstream's `start.flags === end.flags`
/// comparison (e.g. `/x/ig.flags === 'gi'`).
String _canonicalJsRegExpFlags(String flags, String name) {
  for (int i = 0; i < flags.length; i++) {
    final String flag = flags[i];
    if (!_jsRegExpFlagOrder.contains(flag)) {
      throw FormatException('$name: invalid regular expression flag "$flag"');
    }
    if (flags.indexOf(flag) != i) {
      throw FormatException('$name: duplicate regular expression flag "$flag"');
    }
  }
  if (flags.contains('u') && flags.contains('v')) {
    throw FormatException('$name: the u and v flags cannot be combined');
  }
  final StringBuffer canonical = StringBuffer();
  for (int i = 0; i < _jsRegExpFlagOrder.length; i++) {
    final String flag = _jsRegExpFlagOrder[i];
    if (flags.contains(flag)) canonical.write(flag);
  }
  return canonical.toString();
}

/// Compiles a JS-flavoured marker regex with the Dart-compatible subset of
/// its flags (`i`, `m`, `s`, `u`/`v`; `g`/`d`/`y` are handled by
/// [_FoldingMarkerMatcher]).
RegExp _compileMarkerRegExp(String source, String flags) => RegExp(
  source,
  caseSensitive: !flags.contains('i'),
  multiLine: flags.contains('m'),
  dotAll: flags.contains('s'),
  unicode: flags.contains('u') || flags.contains('v'),
);
