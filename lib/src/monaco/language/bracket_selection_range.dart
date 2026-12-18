// Bracket-based selection ranges for smart select.
//
// 1:1 reference: VS Code `bfbf12b35b9`
// `src/vs/editor/contrib/smartSelect/browser/bracketSelections.ts` —
// `BracketSelectionRangeProvider` (`provideSelectionRanges`,
// `_bracketsRightYield`, `_bracketsLeftYield`, `_addBracketLeading`).
//
// Adaptations (each documented where it appears):
//  * `model.bracketPairs.findNextBracket/findPrevBracket` are token/AST aware
//    upstream. This port has no bracket-pair model, so the structural scan
//    used elsewhere in the port (`editor_view/bracket_matcher.dart`) is
//    reused: single-character brackets from the language configuration, no
//    token awareness, and multi-character pairs (for example TypeScript's
//    `${`) are not scanned.
//  * `Position` is lifted from offsets exactly like upstream's
//    `BracketsUtils` results: a found bracket covers one character, its range
//    being `(line, column)`..`(line, column + 1)`.
//  * Upstream's `_maxDuration` (30 ms) / `_maxRounds` (2) time slicing exists
//    because every bracket lookup is a log-time AST query; the port's scan is
//    one linear pass over the model text, so the round bookkeeping is dropped
//    and the scan runs inline. The selected ranges are identical.
//  * `LinkedList<Range>` becomes `List<Range>`: `push` is `add`, `shift` is
//    `removeAt(0)`, `size` is `length`.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_configuration.dart' show CharacterPair;
import 'language_features.dart' show CancellationToken;
import 'selection_range.dart' show SelectionRange, SelectionRangeProvider;

/// Upstream `LanguageBracketsConfiguration` for a language without a
/// configuration: the plaintext pairs (`()`, `[]`, `{}`).
const List<CharacterPair> defaultSelectionBrackets = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair('[', ']'),
  CharacterPair('{', '}'),
];

/// One `findNextBracket` / `findPrevBracket` hit: upstream's
/// `{ bracketInfo, range }`.
class FoundSelectionBracket {
  const FoundSelectionBracket({
    required this.isOpeningBracket,
    required this.bracketText,
    required this.openingBracketText,
    required this.range,
  });

  /// Upstream `bracketInfo.isOpeningBracket`.
  final bool isOpeningBracket;

  /// Upstream `bracketInfo.bracketText`.
  final String bracketText;

  /// Upstream `bracketInfo.getOpeningBrackets()[0].bracketText` — the
  /// opening bracket(s) that close this bracket. For an opening bracket this
  /// is [bracketText]; a closing bracket maps to its configured pair.
  final String openingBracketText;

  /// The single-character range the bracket occupies.
  final Range range;
}

/// 1:1: `export class BracketSelectionRangeProvider implements
/// SelectionRangeProvider`.
class BracketSelectionRangeProvider implements SelectionRangeProvider {
  BracketSelectionRangeProvider({List<CharacterPair>? brackets})
    : _brackets = _singleCharacterPairs(brackets ?? defaultSelectionBrackets);

  /// The language configuration's `brackets`; multi-character pairs are
  /// dropped because the structural scan works one character at a time.
  final List<CharacterPair> _brackets;

  /// 1:1: `provideSelectionRanges(model, positions)`.
  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    final List<List<SelectionRange>> result = <List<SelectionRange>>[];

    for (final Position position in positions) {
      final List<SelectionRange> bucket = <SelectionRange>[];
      result.add(bucket);

      final Map<String, List<Range>> ranges = <String, List<Range>>{};
      _bracketsRightYield(model, position, ranges);
      _bracketsLeftYield(model, position, ranges, bucket);
    }

    return result;
  }

  /// 1:1: `_bracketsRightYield` — collects the closing brackets at or after
  /// the position that are not balanced by an opening bracket seen on the way.
  void _bracketsRightYield(
    Document model,
    Position pos,
    Map<String, List<Range>> ranges,
  ) {
    final Map<String, int> counts = <String, int>{};
    Position? cursor = pos;
    while (true) {
      if (cursor == null) return;
      final FoundSelectionBracket? bracket = _findNextBracket(model, cursor);
      if (bracket == null) return;
      if (bracket.isOpeningBracket) {
        final String key = bracket.bracketText;
        // wait for closing
        final int val = counts.containsKey(key) ? counts[key]! : 0;
        counts[key] = val + 1;
      } else {
        final String key = bracket.openingBracketText;
        // process closing
        int val = counts.containsKey(key) ? counts[key]! : 0;
        val -= 1;
        counts[key] = val < 0 ? 0 : val;
        if (val < 0) {
          List<Range>? list = ranges[key];
          if (list == null) {
            list = <Range>[];
            ranges[key] = list;
          }
          list.add(bracket.range);
        }
      }
      cursor = bracket.range.getEndPosition();
    }
  }

  /// 1:1: `_bracketsLeftYield` — walks left from the position and, for every
  /// opening bracket that balances a right-yield closing bracket, emits the
  /// two containing ranges (and the leading-trivia variants).
  void _bracketsLeftYield(
    Document model,
    Position pos,
    Map<String, List<Range>> ranges,
    List<SelectionRange> bucket,
  ) {
    final Map<String, int> counts = <String, int>{};
    Position? cursor = pos;
    while (true) {
      if (cursor == null) return;
      final FoundSelectionBracket? bracket = _findPrevBracket(model, cursor);
      if (bracket == null) return;
      if (!bracket.isOpeningBracket) {
        final String key = bracket.openingBracketText;
        // wait for opening
        final int val = counts.containsKey(key) ? counts[key]! : 0;
        counts[key] = val + 1;
      } else {
        final String key = bracket.bracketText;
        // opening
        int val = counts.containsKey(key) ? counts[key]! : 0;
        val -= 1;
        counts[key] = val < 0 ? 0 : val;
        if (val < 0) {
          final List<Range>? list = ranges[key];
          if (list != null) {
            final Range closing = list.removeAt(0);
            if (list.isEmpty) {
              ranges.remove(key);
            }
            final Range innerBracket = Range.fromPositions(
              bracket.range.getEndPosition(),
              closing.getStartPosition(),
            );
            final Range outerBracket = Range.fromPositions(
              bracket.range.getStartPosition(),
              closing.getEndPosition(),
            );
            bucket.add(SelectionRange(range: innerBracket));
            bucket.add(SelectionRange(range: outerBracket));
            _addBracketLeading(model, outerBracket, bucket);
          }
        }
      }
      cursor = bracket.range.getStartPosition();
    }
  }

  /// 1:1: `_addBracketLeading` — when a bracket pair spans lines, also offer
  /// the range without the leading indentation and with it (block style).
  void _addBracketLeading(
    Document model,
    Range bracket,
    List<SelectionRange> bucket,
  ) {
    if (bracket.startLineNumber == bracket.endLineNumber) {
      return;
    }
    // xxxxxxxx {
    //
    // }
    final int startLine = bracket.startLineNumber;
    final int column = model.getLineFirstNonWhitespaceColumn(startLine);
    if (column != 0 && column != bracket.startColumn) {
      bucket.add(
        SelectionRange(
          range: Range.fromPositions(
            Position(startLine, column),
            bracket.getEndPosition(),
          ),
        ),
      );
      bucket.add(
        SelectionRange(
          range: Range.fromPositions(
            Position(startLine, 1),
            bracket.getEndPosition(),
          ),
        ),
      );
    }

    // xxxxxxxx
    // {
    //
    // }
    final int aboveLine = startLine - 1;
    if (aboveLine > 0) {
      final int column = model.getLineFirstNonWhitespaceColumn(aboveLine);
      if (column == bracket.startColumn &&
          column != model.getLineLastNonWhitespaceColumn(aboveLine)) {
        bucket.add(
          SelectionRange(
            range: Range.fromPositions(
              Position(aboveLine, column),
              bracket.getEndPosition(),
            ),
          ),
        );
        bucket.add(
          SelectionRange(
            range: Range.fromPositions(
              Position(aboveLine, 1),
              bracket.getEndPosition(),
            ),
          ),
        );
      }
    }
  }

  /// Upstream `bracketPairs.findNextBracket(pos)`: the first bracket that
  /// starts at or after `pos`.
  FoundSelectionBracket? _findNextBracket(Document model, Position position) {
    final String text = model.getValue();
    final int length = text.length;
    final int offset = model
        .getOffsetAt(position.lineNumber, position.column)
        .clamp(0, length);
    for (int i = offset; i < length; i++) {
      final String ch = text[i];
      final bool opening = _isOpeningBracket(ch);
      if (opening || _isClosingBracket(ch)) {
        return _bracketAt(model, i, opening);
      }
    }
    return null;
  }

  /// Upstream `bracketPairs.findPrevBracket(pos)`: the last bracket whose
  /// start is strictly before `pos`.
  FoundSelectionBracket? _findPrevBracket(Document model, Position position) {
    final String text = model.getValue();
    final int length = text.length;
    final int offset = model
        .getOffsetAt(position.lineNumber, position.column)
        .clamp(0, length);
    for (int i = offset - 1; i >= 0; i--) {
      final String ch = text[i];
      final bool opening = _isOpeningBracket(ch);
      if (opening || _isClosingBracket(ch)) {
        return _bracketAt(model, i, opening);
      }
    }
    return null;
  }

  FoundSelectionBracket _bracketAt(Document model, int offset, bool opening) {
    final Position start = model.getPositionAt(offset);
    final String bracketText = model.getLineContent(
      start.lineNumber,
    )[start.column - 1];
    return FoundSelectionBracket(
      isOpeningBracket: opening,
      bracketText: bracketText,
      openingBracketText: opening
          ? bracketText
          : _openingBracketFor(bracketText),
      range: Range(
        start.lineNumber,
        start.column,
        start.lineNumber,
        start.column + 1,
      ),
    );
  }

  /// Upstream `bracketInfo.getOpeningBrackets()[0].bracketText`: the first
  /// configured pair whose closing bracket is [closing].
  String _openingBracketFor(String closing) {
    for (final CharacterPair pair in _brackets) {
      if (pair.close == closing) return pair.open;
    }
    return closing;
  }

  bool _isOpeningBracket(String ch) =>
      _brackets.any((CharacterPair pair) => pair.open == ch) &&
      !_isClosingBracket(ch);

  bool _isClosingBracket(String ch) =>
      _brackets.any((CharacterPair pair) => pair.close == ch);
}

List<CharacterPair> _singleCharacterPairs(List<CharacterPair> brackets) {
  return <CharacterPair>[
    for (final CharacterPair pair in brackets)
      if (pair.open.length == 1 && pair.close.length == 1) pair,
  ];
}
