// Selection-range providers and the smart-select feature service.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languages.ts` — `SelectionRange` (a single `range`)
//    and `SelectionRangeProvider.provideSelectionRanges(model, positions,
//    token)`, which returns one range chain per requested position.
//  * `src/vs/editor/contrib/smartSelect/browser/smartSelect.ts` —
//    `provideSelectionRanges(registry, model, positions, options, token)`:
//    every matching language provider is asked for all positions at once; the
//    built-in word provider is **always** appended and the built-in bracket
//    provider is prepended **only when no language provider exists**
//    (`providers.length === 1`). Merged ranges are sorted innermost-first,
//    reduced to a containment chain, and — with
//    `selectLeadingAndTrailingWhitespace` — expanded to the line bounds
//    (without leading/trailing whitespace first, then including it).
//  * `SelectionRangesOptions` and its two flags come from the
//    `smartSelect` editor option.
//
// The built-in providers are ported next to this file, mirroring upstream's
// file split:
//  * `word_selection_range.dart` (`wordSelections.ts`);
//  * `bracket_selection_range.dart` (`bracketSelections.ts`).
//
// The smart-select state machine (`SmartSelectController.run`: the
// `SelectionRanges` expand/shrink stack, multi-cursor, and forgetting the
// state when the cursor moves) belongs to the controller, because it mutates
// editor state; see `MonacoEditorController.smartSelect`.

import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'bracket_selection_range.dart';
import 'language_features.dart';
import 'word_selection_range.dart';

export 'bracket_selection_range.dart' show BracketSelectionRangeProvider;
export 'word_selection_range.dart' show WordSelectionRangeProvider;

/// 1:1: `SelectionRange` (`languages.ts`) — one entry of a provider's chain.
///
/// Upstream types `range` as `IRange`; the port's providers and the LSP/JSON/CSS
/// converters all build a concrete [Range], so the field keeps that type (it
/// still satisfies every `IRange` parameter).
class SelectionRange {
  const SelectionRange({required this.range});

  final Range range;
}

/// 1:1: `SelectionRangeProvider` (`languages.ts`).
abstract interface class SelectionRangeProvider {
  /// Returns one list of ranges per position in [positions] (same order and
  /// length), from the innermost range to the outermost.
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  );
}

/// 1:1: `SelectionRangesOptions` (`smartSelect.ts`) — the `smartSelect`
/// editor option.
class SelectionRangesOptions {
  const SelectionRangesOptions({
    this.selectLeadingAndTrailingWhitespace = true,
    this.selectSubwords = true,
  });

  /// Reads the `smartSelect` option value exposed by
  /// `MonacoEditorOptions.optionValue('smartSelect')`:
  /// `{ selectLeadingAndTrailingWhitespace, selectSubwords }`.
  factory SelectionRangesOptions.fromOptionValue(Object? value) {
    if (value is Map) {
      final Object? leading = value['selectLeadingAndTrailingWhitespace'];
      final Object? subwords = value['selectSubwords'];
      return SelectionRangesOptions(
        selectLeadingAndTrailingWhitespace: leading is bool
            ? leading
            : const SelectionRangesOptions().selectLeadingAndTrailingWhitespace,
        selectSubwords: subwords is bool
            ? subwords
            : const SelectionRangesOptions().selectSubwords,
      );
    }
    return const SelectionRangesOptions();
  }

  /// Upstream default `true`: line ranges are offered with and without
  /// leading/trailing whitespace whenever a range wraps onto a new line.
  final bool selectLeadingAndTrailingWhitespace;

  /// Upstream default `true`: the word provider also offers camelCase /
  /// snake_case / kebab-case subwords.
  final bool selectSubwords;
}

/// The feature service driving `provideSelectionRanges` (`smartSelect.ts`).
class SelectionRangeService {
  SelectionRangeService([
    LanguageFeatureRegistry<SelectionRangeProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<SelectionRangeProvider>();

  final LanguageFeatureRegistry<SelectionRangeProvider> registry;

  /// Returns one chain per entry in [positions], ordered innermost first.
  ///
  /// 1:1: `provideSelectionRanges` (`smartSelect.ts`). The outer list always
  /// has the same length as [positions]; a position without any range yields
  /// an empty chain.
  ///
  /// [options] carries the `smartSelect` option flags; the language's
  /// `wordPattern` and `brackets` are taken from the controller's language
  /// configuration so that the built-in providers delimit words and brackets
  /// exactly like upstream `model.getWordAtPosition` / `bracketPairs` do.
  Future<List<List<Range>>> provideSelectionRanges({
    required MonacoEditorController controller,
    required List<Position> positions,
    SelectionRangesOptions options = const SelectionRangesOptions(),
    CancellationToken? token,
  }) async {
    final List<List<Range>> allRawRanges = <List<Range>>[
      for (final Position _ in positions) <Range>[],
    ];
    if (positions.isEmpty || (token?.isCancelled ?? false)) {
      return allRawRanges;
    }

    final Document model = controller.model;
    // Upstream `registry.all(model)` (`smartSelect.ts:212`) — NOT the
    // language-id-only arm. `all(model)` runs `_updateScores(model, false)`
    // (`languageFeatureRegistry.ts:109`) and returns the `_score > 0` entries
    // (`:104-120`), so a registration whose `scheme` / `pattern` /
    // `globPattern` / notebook / synchronization constraint scores 0 for this
    // model is dropped (and one the language id cannot see scores > 0 and is
    // reached), exactly like the candidate walk below. `_updateScores` sorts
    // `_entries` with `_compareByScoreAndTime` in place (`:206-207`), and
    // `all` hardcodes `recursive = false` (`:109`) just like `ordered`'s
    // default (`:134`), so on this path `all(model)` and `ordered(model)`
    // agree; the port mirrors both with `providersForCandidate`
    // (`language_features.dart:1120-1141`), which scores the candidate and
    // sorts with the `_compareByScoreAndTime` counterpart (`:210-232`).
    final List<SelectionRangeProvider> providers = <SelectionRangeProvider>[
      ...registry.providersForCandidate(controller.languageFeatureCandidate),
      WordSelectionRangeProvider(
        selectSubwords: options.selectSubwords,
        wordPattern: controller.languageConfiguration?.wordPattern,
        wordPatternFlags:
            controller.languageConfiguration?.wordPatternFlags ?? '',
      ),
    ];
    if (providers.length == 1) {
      // ALWAYS have a word based selection range; the bracket range provider
      // is only added when no language provider exists.
      providers.insert(
        0,
        BracketSelectionRangeProvider(
          brackets: controller.languageConfiguration?.brackets,
          // Token-aware scanning (`bracketPairsImpl.findNextBracket`): skip
          // brackets inside comments/strings/regexes like upstream's line
          // tokenization. Without a tokenizer for the language the provider
          // falls back to a structural line scan (see its file header).
          tokenizationRegistry: controller.tokenizationRegistry,
          languageId: controller.languageId,
        ),
      );
    }

    // Upstream starts every provider and awaits them together. The port keeps
    // the repo convention that a cancelled request skips providers that have
    // not started yet and drops results that arrive after the token fired.
    final List<Future<void>> work = <Future<void>>[];
    for (final SelectionRangeProvider provider in providers) {
      if (token?.isCancelled ?? false) break;
      work.add(
        Future<void>.sync(() async {
          final List<List<SelectionRange>>? providerRanges = await provider
              .provideSelectionRanges(
                model,
                positions,
                token ?? _neverCancelled,
              );
          if (providerRanges == null || (token?.isCancelled ?? false)) {
            return;
          }
          // Upstream ignores results that are empty or do not match the
          // number of requested positions.
          if (providerRanges.isEmpty ||
              providerRanges.length != positions.length) {
            return;
          }
          for (int i = 0; i < positions.length; i++) {
            for (final SelectionRange selectionRange in providerRanges[i]) {
              // Upstream only keeps ranges that contain the queried position.
              if (Range.containsPosition(selectionRange.range, positions[i])) {
                allRawRanges[i].add(selectionRange.range);
              }
            }
          }
        }).catchError((Object _) {
          // `onUnexpectedExternalError`: a failing provider contributes nothing.
        }),
      );
    }
    await Future.wait(work);
    if (token?.isCancelled ?? false) {
      return <List<Range>>[for (final Position _ in positions) <Range>[]];
    }

    return <List<Range>>[
      for (int i = 0; i < positions.length; i++)
        _chainFor(model, allRawRanges[i], options),
    ];
  }

  static final CancellationToken _neverCancelled =
      (CancellationTokenSource()..token).token;

  /// Sorts the merged provider ranges innermost-first and reduces them to the
  /// containment chain, then (optionally) adds the line/block trivia ranges.
  static List<Range> _chainFor(
    Document model,
    List<Range> ranges,
    SelectionRangesOptions options,
  ) {
    if (ranges.isEmpty) return <Range>[];
    final List<Range> sorted = List<Range>.of(ranges)
      ..sort(_compareSelectionRanges);
    final List<Range> chain = <Range>[];
    Range? last;
    for (final Range range in sorted) {
      // Keep the range only when it strictly contains the previous one; equal
      // ranges (e.g. two providers returning the same range) are dropped.
      if (last == null ||
          (Range.containsRange(range, last) &&
              !Range.equalsRange(range, last))) {
        chain.add(range);
        last = range;
      }
    }
    if (!options.selectLeadingAndTrailingWhitespace) {
      return chain;
    }
    return _withLeadingAndTrailingWhitespace(model, chain);
  }

  /// 1:1: the `selectLeadingAndTrailingWhitespace` block of
  /// `provideSelectionRanges` — add the range without leading/trailing
  /// whitespace and then the full line range whenever a chain step wraps onto
  /// a new line.
  static List<Range> _withLeadingAndTrailingWhitespace(
    Document model,
    List<Range> oneRanges,
  ) {
    final List<Range> oneRangesWithTrivia = <Range>[oneRanges[0]];
    for (int i = 1; i < oneRanges.length; i++) {
      final Range prev = oneRanges[i - 1];
      final Range cur = oneRanges[i];
      if (cur.startLineNumber != prev.startLineNumber ||
          cur.endLineNumber != prev.endLineNumber) {
        // add line/block range without leading/failing whitespace
        final Range rangeNoWhitespace = Range(
          prev.startLineNumber,
          model.getLineFirstNonWhitespaceColumn(prev.startLineNumber),
          prev.endLineNumber,
          model.getLineLastNonWhitespaceColumn(prev.endLineNumber),
        );
        if (Range.containsRange(rangeNoWhitespace, prev) &&
            !Range.equalsRange(rangeNoWhitespace, prev) &&
            Range.containsRange(cur, rangeNoWhitespace) &&
            !Range.equalsRange(cur, rangeNoWhitespace)) {
          oneRangesWithTrivia.add(rangeNoWhitespace);
        }
        // add line/block range
        final Range rangeFull = Range(
          prev.startLineNumber,
          1,
          prev.endLineNumber,
          model.getLineMaxColumn(prev.endLineNumber),
        );
        if (Range.containsRange(rangeFull, prev) &&
            !Range.equalsRange(rangeFull, rangeNoWhitespace) &&
            Range.containsRange(cur, rangeFull) &&
            !Range.equalsRange(cur, rangeFull)) {
          oneRangesWithTrivia.add(rangeFull);
        }
      }
      oneRangesWithTrivia.add(cur);
    }
    return oneRangesWithTrivia;
  }
}

/// Upstream ordering: later start first; for equal starts, smaller end first.
int _compareSelectionRanges(Range a, Range b) {
  final int byStart = Position.compare(
    b.getStartPosition(),
    a.getStartPosition(),
  );
  if (byStart != 0) return byStart;
  return Position.compare(a.getEndPosition(), b.getEndPosition());
}
