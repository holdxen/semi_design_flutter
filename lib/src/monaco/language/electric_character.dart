// Electric-character support: the `BracketElectricCharacterSupport` the
// typing interceptor runs, the `RichEditBrackets` it reads, and the upward
// bracket search that locates the open bracket to re-indent against.
//
// 1:1 references (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/common/languages/supports/richEditBrackets.ts` —
//     `RichEditBracket` (`:23-77`), `RichEditBrackets` (`:113-168`),
//     `groupFuzzyBrackets` (`:79-111`), the regex builders
//     (`:188-267`), `prepareBracketForRegExp` (`:269-274`),
//     `createBracketOrRegExp` (`:276-279`) and `BracketsUtils`
//     (`:349-393`).
//   * `src/vs/editor/common/languages/supports/electricCharacter.ts` — the
//     whole file: `getElectricCharacters` (`:19-32`) and
//     `onElectricCharacter` (`:34-65`).
//   * `src/vs/editor/common/languages/supports.ts:10-101` —
//     `createScopedLineTokens` / `ScopedLineTokens.getLineContent` /
//     `getActualLineContentBefore` / `ignoreBracketsInToken`.
//   * `src/vs/editor/common/cursor/cursorCommon.ts:171-196` —
//     `CursorConfiguration.electricChars` / `onElectricCharacter`.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:487-545` —
//     `InterceptorElectricCharOperation` (the typing interceptor; wired in
//     `monaco_editor_controller.dart`).
//   * `src/vs/editor/common/model/bracketPairsTextModelPart/
//     bracketPairsImpl.ts:135-175` (`findMatchingBracketUp`) and `:336-420`
//     (`_findMatchingBracketUp`, the non-AST fallback this port uses —
//     see [findMatchingBracketUp]).
//
// Structural deviations (each is repeated next to the construct it affects):
//   * the port has no bracket-pairs AST tree (`canBuildAST`,
//     `bracketPairsImpl.ts:27-30`), so [findMatchingBracketUp] always runs
//     upstream's fallback scan, and it runs synchronously with no 500 ms
//     budget (`createTimeBasedContinueBracketSearchPredicate`, `:172`);
//   * the port's token stream records tokenizer postfixes in
//     `TokenizedToken.language`, so the language-id comparisons pass
//     through the caller's `languageIdOfToken` mapping;
//   * an empty configured bracket text would make upstream's reversed-regex
//     search match empty and never advance; the port treats such a match as
//     "no bracket" instead of not terminating.

import '../controller/auto_closing_token_type.dart'
    show standardTokenTypeAtOffset, standardTokenTypeOfToken;
import '../editor_view/text_model_tokens.dart' show findLineTokenIndexAtOffset;
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_configuration.dart' show CharacterPair;
import 'tokenization/tokenization_types.dart' show TokenizedToken;

// ---------------------------------------------------------------------------
// Regex helpers (richEditBrackets.ts)
// ---------------------------------------------------------------------------

/// 1:1: `escapeRegExpCharacters` (`base/common/strings.ts:89-91`) — escapes
/// exactly the characters that class escapes (not `-`, not `/`).
String _escapeRegExpCharacters(String value) => value.replaceAllMapped(
      RegExp(r'[\\{}*+?|^$.\[\]()]'),
      (Match match) => '\\${match[0]}',
    );

/// 1:1: `prepareBracketForRegExp` (`richEditBrackets.ts:269-274`): a piece
/// made only of word characters and spaces gets `\b` on both sides so
/// `end` does not match inside `weekend`.
String _prepareBracketForRegExp(String str) {
  final bool wordBoundaries = RegExp(r'^[\w ]+$').hasMatch(str);
  final String escaped = _escapeRegExpCharacters(str);
  return wordBoundaries ? '\\b$escaped\\b' : escaped;
}

/// 1:1: `createBracketOrRegExp(pieces, options?)`
/// (`richEditBrackets.ts:276-279` → `createRegExp(regexStr, true, options)`):
/// the `(...)|(...)` alternation, case-insensitive because `matchCase` is
/// unset (`strings.ts:229-231`), without `g`/`m`/`u` — so a `firstMatch`
/// search is the upstream `String.match` first-hit semantics.
RegExp _createBracketOrRegExp(List<String> pieces) => RegExp(
      '(${pieces.map(_prepareBracketForRegExp).join(')|(')})',
      caseSensitive: false,
    );

String? _lastReversedInput;
String? _lastReversedOutput;

/// 1:1: `toReversedString` (`richEditBrackets.ts:326-346`): reverses the
/// UTF-16 code units and memoizes the last input, like upstream's closure
/// cache (JS has no backward regex search, so both search directions reverse
/// the text first).
String _toReversedString(String str) {
  if (_lastReversedInput == str) return _lastReversedOutput!;
  final List<int> units = str.codeUnits;
  final StringBuffer buffer = StringBuffer();
  for (int i = units.length - 1; i >= 0; i--) {
    buffer.writeCharCode(units[i]);
  }
  final String result = buffer.toString();
  _lastReversedInput = str;
  _lastReversedOutput = result;
  return result;
}

/// 1:1: `BracketsUtils.findPrevBracketInRange` +
/// `_findPrevBracketInText` (`richEditBrackets.ts:349-370`): the rightmost
/// match of [reversedRegex] inside `lineText[startOffset, endOffset)`,
/// returned as a 1-based column range.
///
/// Returns null when there is no match, and for a zero-length match (see the
/// file header: upstream would not terminate its search on such a piece).
({int startColumn, int endColumn})? findPrevBracketInRange(
  RegExp reversedRegex,
  String lineText,
  int startOffset,
  int endOffset,
) {
  if (startOffset >= endOffset || startOffset < 0) return null;
  final String reversedLineText = _toReversedString(lineText);
  final String reversedSubstr = reversedLineText.substring(
    lineText.length - endOffset,
    lineText.length - startOffset,
  );
  final Match? match = reversedSubstr.isEmpty
      ? null
      : reversedRegex.firstMatch(reversedSubstr);
  if (match == null) return null;
  final int matchLength = match.end - match.start;
  if (matchLength == 0) return null;
  final int matchOffset = reversedSubstr.length - match.start;
  final int absoluteMatchOffset = startOffset + matchOffset;
  return (
    startColumn: absoluteMatchOffset - matchLength + 1,
    endColumn: absoluteMatchOffset + 1,
  );
}

// ---------------------------------------------------------------------------
// RichEditBrackets (richEditBrackets.ts)
// ---------------------------------------------------------------------------

/// 1:1: `groupFuzzyBrackets` (`richEditBrackets.ts:79-111`): pairs whose
/// open/close texts collide (case-insensitively) are merged into one group,
/// because one closing text may balance several openings (`if`/`end`,
/// `for`/`end`).
///
/// Like upstream, every text is lower-cased first, so the groups — and the
/// `textIsBracket` / `textIsOpenBracket` keys built from them — carry
/// lower-cased bracket texts.
List<({List<String> open, List<String> close})> _groupFuzzyBrackets(
  List<CharacterPair> brackets,
) {
  final int count = brackets.length;
  final List<String> opens = <String>[
    for (final CharacterPair pair in brackets) pair.open.toLowerCase(),
  ];
  final List<String> closes = <String>[
    for (final CharacterPair pair in brackets) pair.close.toLowerCase(),
  ];
  final List<int> group = List<int>.generate(count, (int i) => i);

  bool overlapping(int a, int b) =>
      opens[a] == opens[b] ||
      opens[a] == closes[b] ||
      closes[a] == opens[b] ||
      closes[a] == closes[b];

  // Upstream `mergeGroups(g1, g2)`: the higher group id folds into the
  // lower one for every entry that carried it.
  void mergeGroups(int g1, int g2) {
    final int newG = g1 < g2 ? g1 : g2;
    final int oldG = g1 < g2 ? g2 : g1;
    for (int i = 0; i < count; i++) {
      if (group[i] == oldG) group[i] = newG;
    }
  }

  for (int i = 0; i < count; i++) {
    for (int j = i + 1; j < count; j++) {
      if (group[i] != group[j] && overlapping(i, j)) {
        mergeGroups(group[i], group[j]);
      }
    }
  }

  final List<({List<String> open, List<String> close})> result =
      <({List<String> open, List<String> close})>[];
  for (int g = 0; g < count; g++) {
    final List<String> groupOpen = <String>[];
    final List<String> groupClose = <String>[];
    for (int i = 0; i < count; i++) {
      if (group[i] == g) {
        groupOpen.add(opens[i]);
        groupClose.add(closes[i]);
      }
    }
    if (groupOpen.isNotEmpty) {
      result.add((open: groupOpen, close: groupClose));
    }
  }
  return result;
}

/// 1:1: `unique` (`richEditBrackets.ts:180-190`): deduplicates while
/// keeping the first occurrence.
List<String> _unique(List<String> values) {
  if (values.length <= 1) return List<String>.of(values);
  final Set<String> seen = <String>{};
  final List<String> result = <String>[];
  for (final String value in values) {
    if (!seen.add(value)) continue;
    result.add(value);
  }
  return result;
}

/// Stable ascending-length sort (JS `Array.sort` is stable) followed by the
/// upstream `.reverse()`, so equal-length pieces end up in reverse
/// configuration order exactly like `getRegexForBracketPair`
/// (`richEditBrackets.ts:214-217`).
List<String> _longestFirst(List<String> pieces) {
  final List<int> order = List<int>.generate(pieces.length, (int i) => i);
  order.sort((int a, int b) {
    final int byLength = pieces[a].length.compareTo(pieces[b].length);
    return byLength != 0 ? byLength : a.compareTo(b);
  });
  return <String>[for (int i = order.length - 1; i >= 0; i--) pieces[order[i]]];
}

/// 1:1: `collectSuperstrings` (`richEditBrackets.ts:158-171`): texts of the
/// *other* groups that contain [str], so the group regex also matches a
/// longer bracket it must not mistake for this one (`end` vs `end if`).
void _collectSuperstrings(
  String str,
  List<({List<String> open, List<String> close})> groups,
  int currentIndex,
  List<String> dest,
) {
  for (int i = 0; i < groups.length; i++) {
    if (i == currentIndex) continue;
    for (final String text in <String>[...groups[i].open, ...groups[i].close]) {
      if (text.contains(str)) dest.add(text);
    }
  }
}

/// 1:1: `getRegexForBracketPair` / `getReversedRegexForBracketPair`
/// (`richEditBrackets.ts:200-224`): this group's texts plus every
/// superstring of them (transitively — upstream's loop re-reads the growing
/// array), deduplicated, longest-first, then reversed when [reversed].
RegExp _regexForBracketPair(
  List<String> open,
  List<String> close,
  List<({List<String> open, List<String> close})> groups,
  int currentIndex, {
  required bool reversed,
}) {
  final List<String> pieces = <String>[...open, ...close];
  for (int i = 0; i < pieces.length; i++) {
    _collectSuperstrings(pieces[i], groups, currentIndex, pieces);
  }
  final List<String> unique = _longestFirst(_unique(pieces));
  return _createBracketOrRegExp(
    <String>[
      for (final String piece in unique)
        reversed ? _toReversedString(piece) : piece,
    ],
  );
}

/// 1:1: `getRegexForBrackets` / `getReversedRegexForBrackets`
/// (`richEditBrackets.ts:240-267`): every group's texts in configuration
/// order, deduplicated, *without* the longest-first sort.
RegExp _regexForAllBrackets(
  List<RichEditBracket> brackets, {
  required bool reversed,
}) {
  final List<String> pieces = <String>[];
  for (final RichEditBracket bracket in brackets) {
    pieces.addAll(bracket.open);
    pieces.addAll(bracket.close);
  }
  return _createBracketOrRegExp(
    <String>[
      for (final String piece in _unique(pieces))
        reversed ? _toReversedString(piece) : piece,
    ],
  );
}

/// 1:1: `RichEditBracket` (`richEditBrackets.ts:23-77`): one group of
/// colliding bracket pairs with its (lower-cased) open/close sets and the
/// per-group reversed regex used by the upward bracket search.
class RichEditBracket {
  RichEditBracket({
    required this.languageId,
    required this.index,
    required this.open,
    required this.close,
    required this.reversedRegex,
  })  : _openSet = Set<String>.unmodifiable(open),
        _closeSet = Set<String>.unmodifiable(close);

  /// The language the group belongs to (upstream compares it against each
  /// token's language id while scanning).
  final String languageId;

  /// 0-based position of the group in the language's bracket list.
  final int index;

  /// Opening texts of the group (lower-cased, configuration order).
  final List<String> open;

  /// Closing texts of the group (lower-cased, configuration order).
  final List<String> close;

  /// 1:1: `RichEditBracket.reversedRegex` — searches this group's texts plus
  /// the superstrings of them, backwards.
  final RegExp reversedRegex;

  final Set<String> _openSet;
  final Set<String> _closeSet;

  /// 1:1: `RichEditBracket.isOpen` (lower-cased set lookup).
  bool isOpen(String text) => _openSet.contains(text);

  /// 1:1: `RichEditBracket.isClose` (lower-cased set lookup).
  bool isClose(String text) => _closeSet.contains(text);
}

/// 1:1: `RichEditBrackets` (`richEditBrackets.ts:113-168`): the grouped
/// brackets of one language plus the maps and regexes the electric-character
/// support and the bracket search read.
///
/// `forwardRegex` is not built: no consumer in this gap reads it (upstream's
/// other consumers are the bracket-pair colorizer and `findNextBracket`,
/// which the port implements separately in `bracket_selection_range.dart`).
class RichEditBrackets {
  RichEditBrackets(String languageId, List<CharacterPair> brackets)
      : _groups = _groupFuzzyBrackets(brackets) {
    this.brackets = <RichEditBracket>[
      for (int i = 0; i < _groups.length; i++)
        RichEditBracket(
          languageId: languageId,
          index: i,
          open: _groups[i].open,
          close: _groups[i].close,
          reversedRegex: _regexForBracketPair(
            _groups[i].open,
            _groups[i].close,
            _groups,
            i,
            reversed: true,
          ),
        ),
    ];
    reversedRegex = _regexForAllBrackets(this.brackets, reversed: true);
    textIsBracket = <String, RichEditBracket>{};
    textIsOpenBracket = <String, bool>{};
    int longest = 0;
    for (final RichEditBracket bracket in this.brackets) {
      for (final String open in bracket.open) {
        textIsBracket[open] = bracket;
        textIsOpenBracket[open] = true;
        if (open.length > longest) longest = open.length;
      }
      for (final String close in bracket.close) {
        textIsBracket[close] = bracket;
        textIsOpenBracket[close] = false;
        if (close.length > longest) longest = close.length;
      }
    }
    maxBracketLength = longest;
  }

  final List<({List<String> open, List<String> close})> _groups;

  /// All groups of brackets defined for this language.
  late final List<RichEditBracket> brackets;

  /// 1:1: `RichEditBrackets.reversedRegex` — every bracket text of the
  /// language, searched backwards (used by `onElectricCharacter`).
  late final RegExp reversedRegex;

  /// 1:1: `RichEditBrackets.textIsBracket`: lower-cased bracket text → its
  /// group (used to start the upward search from a closing bracket).
  late final Map<String, RichEditBracket> textIsBracket;

  /// 1:1: `RichEditBrackets.textIsOpenBracket`: lower-cased bracket text →
  /// whether it opens a pair. Upstream's `{ [text: string]: boolean }`
  /// lookup yields `undefined` (falsy) for an unknown key; the port's map
  /// does the same with `?? false`.
  late final Map<String, bool> textIsOpenBracket;

  /// 1:1: `RichEditBrackets.maxBracketLength`.
  late final int maxBracketLength;
}

// ---------------------------------------------------------------------------
// BracketElectricCharacterSupport (electricCharacter.ts)
// ---------------------------------------------------------------------------

/// 1:1: `IElectricAction` (`electricCharacter.ts:11-16`): the line will be
/// indented at the level of the line containing [matchOpenBracket].
class ElectricCharacterAction {
  const ElectricCharacterAction({required this.matchOpenBracket});

  /// The lower-cased text of the open bracket whose line supplies the new
  /// indentation.
  final String matchOpenBracket;

  @override
  bool operator ==(Object other) =>
      other is ElectricCharacterAction &&
      other.matchOpenBracket == matchOpenBracket;

  @override
  int get hashCode => matchOpenBracket.hashCode;

  @override
  String toString() =>
      'ElectricCharacterAction(matchOpenBracket: $matchOpenBracket)';
}

/// 1:1: `BracketElectricCharacterSupport` (`electricCharacter.ts:18-65`),
/// built from a language's `RichEditBrackets` (upstream
/// `ResolvedLanguageConfiguration.electricCharacter`,
/// `languageConfigurationRegistry.ts:414-419`).
class BracketElectricCharacterSupport {
  const BracketElectricCharacterSupport(this.richEditBrackets);

  /// The brackets this support reads; upstream passes `null` when the
  /// configuration declares no `brackets` (`:405-412`), which makes every
  /// method a no-op.
  final RichEditBrackets? richEditBrackets;

  /// 1:1: `getElectricCharacters` (`electricCharacter.ts:19-32`): the
  /// distinct last characters of every closing bracket of every group.
  ///
  /// The groups lower-cased every text (`groupFuzzyBrackets`), so the result
  /// is lower-cased too — upstream's `electricChars` map is keyed by these
  /// values and the typed character is looked up case-sensitively. An empty
  /// close text contributes nothing (upstream pushes `''`, which no typed
  /// character can equal).
  List<String> getElectricCharacters() {
    final Set<String> result = <String>{};
    final RichEditBrackets? rich = richEditBrackets;
    if (rich != null) {
      for (final RichEditBracket bracket in rich.brackets) {
        for (final String close in bracket.close) {
          if (close.isEmpty) continue;
          result.add(close[close.length - 1]);
        }
      }
    }
    return List<String>.unmodifiable(result);
  }

  /// 1:1: `onElectricCharacter(character, context, column)`
  /// (`electricCharacter.ts:34-65`).
  ///
  /// [lineContent] and [column] are the line's own content and the 1-based
  /// caret column in it; [tokens] are that line's tokens (`null`/empty means
  /// no tokenizer, whose `Other` tokens pass the gate). The port composes the
  /// upstream call site — `CursorConfiguration.onElectricCharacter` builds
  /// `createScopedLineTokens(context, column - 1)` and passes
  /// `column - firstCharOffset` (`cursorCommon.ts:190-196`) — inside this
  /// method, so the scoping is computed from the token run around the caret
  /// that shares one language.
  ///
  /// Returns the electric action, or null when the character is not a
  /// bracket close, the caret token is a comment/string/regex, the found
  /// bracket opens a pair, or there is other text on the line before it.
  ElectricCharacterAction? onElectricCharacter({
    required String character,
    required String lineContent,
    required List<TokenizedToken> tokens,
    required int column,
  }) {
    final RichEditBrackets? rich = richEditBrackets;
    if (rich == null || rich.brackets.isEmpty) return null;

    final int offset = column - 1;

    // `ignoreBracketsInToken(getStandardTokenType(findTokenIndexAtOffset(
    // column - 1)))` (`supports.ts:98-100`): comment, string and regex
    // tokens never carry a bracket decision. An empty token list (no
    // tokenizer, or a port tokenizer that emitted nothing for an empty
    // line) is `Other`, like `standardTokenTypeAtOffset`.
    if (standardTokenTypeAtOffset(tokens, offset) != 'other') return null;

    // `createScopedLineTokens(context, column - 1)` (`supports.ts:10-33`):
    // the contiguous run of tokens around the caret that shares one language
    // id; the port compares the tokenizer postfixes its tokens carry. The
    // run covers the whole line for a single-language line, so
    // `firstCharOffset` is 0 and nothing is scoped away.
    int firstCharOffset = 0;
    int lastCharOffset = lineContent.length;
    if (tokens.isNotEmpty) {
      final int tokenIndex = findLineTokenIndexAtOffset(tokens, offset)
          .clamp(0, tokens.length - 1);
      final String desiredLanguage = tokens[tokenIndex].language;
      int first = tokenIndex;
      int last = tokenIndex;
      while (last + 1 < tokens.length &&
          tokens[last + 1].language == desiredLanguage) {
        last++;
      }
      while (first > 0 && tokens[first - 1].language == desiredLanguage) {
        first--;
      }
      firstCharOffset = tokens[first].startIndex;
      lastCharOffset = tokens[last].endIndex;
    }
    final int scopedStart = firstCharOffset.clamp(0, lineContent.length);
    final int scopedEnd = lastCharOffset.clamp(scopedStart, lineContent.length);
    final String scopedContent = lineContent.substring(scopedStart, scopedEnd);
    final int relativeOffset = (offset - scopedStart).clamp(
      0,
      scopedContent.length,
    );

    // `getLineContent().substring(0, column - 1) + character`.
    final String text =
        scopedContent.substring(0, relativeOffset) + character;

    final ({int startColumn, int endColumn})? r = findPrevBracketInRange(
      rich.reversedRegex,
      text,
      0,
      text.length,
    );
    if (r == null) return null;

    final String bracketText = text
        .substring(r.startColumn - 1, r.endColumn - 1)
        .toLowerCase();
    if (rich.textIsOpenBracket[bracketText] ?? false) return null;

    // `getActualLineContentBefore(r.startColumn - 1)` — the *actual* line
    // content before the bracket, even when the search ran on a scoped run.
    final int beforeEnd = (scopedStart + r.startColumn - 1).clamp(
      0,
      lineContent.length,
    );
    final String textBeforeBracket = lineContent.substring(0, beforeEnd);
    if (!RegExp(r'^\s*$').hasMatch(textBeforeBracket)) {
      // There is other text on the line before the bracket.
      return null;
    }

    return ElectricCharacterAction(matchOpenBracket: bracketText);
  }
}

// ---------------------------------------------------------------------------
// findMatchingBracketUp (bracketPairsImpl.ts:135-175, 336-420)
// ---------------------------------------------------------------------------

/// `model.tokenization.getLineTokens(lineNumber)` for the upward bracket
/// search: null means "no tokenizer", which upstream never sees (its model
/// always reports at least the `nullTokenize` `Other` token) and which the
/// port treats as "the whole line is searchable", matching that fallback.
typedef BracketLineTokens = List<TokenizedToken>? Function(int lineNumber);

/// 1:1: `TextModelBracketPairs.findMatchingBracketUp` (`bracketPairsImpl.ts:
/// 135-175`) restricted to its non-AST fallback (`:196-206` →
/// `_findMatchingBracketUp`, `:336-420`).
///
/// Searches UP from [position] for the bracket that closes [bracket] (a
/// configured closing text, compared case-insensitively) and returns its
/// range, or null when there is no match.
///
/// Port deviations, both structural:
///   * upstream prefers the bracket-pairs AST (`canBuildAST`,
///     `bracketPairsImpl.ts:27-30`) for documents up to 5M characters and
///     only falls back to this scan otherwise; the port has no bracket-pairs
///     AST tree, so this scan is always used. It agrees with the AST path on
///     balanced documents but can differ where the tree would ignore an
///     unmatched bracket the counter still balances.
///   * upstream aborts the scan after `maxDuration` (500 ms at the typing
///     call site, `cursorTypeEditOperations.ts:529-531`) and returns "no
///     match" (`BracketSearchCanceled` → null); the port is synchronous and
///     has no time budget, so a pathological document can take longer than
///     upstream would allow (the scan itself is O(lines × line length)).
Range? findMatchingBracketUp({
  required Document document,
  required RichEditBrackets richEditBrackets,
  required String bracket,
  required Position position,
  required String languageId,
  required BracketLineTokens lineTokens,
  required String Function(TokenizedToken token) languageIdOfToken,
}) {
  final String lowerBracket = bracket.toLowerCase();
  final RichEditBracket? group =
      richEditBrackets.textIsBracket[lowerBracket];
  if (group == null) return null;

  // `this.textModel.validatePosition(_position)`.
  final int lineCount = document.getLineCount();
  final int lineNumber = position.lineNumber.clamp(1, lineCount);
  final int column = position.column.clamp(
    1,
    document.getLineMaxColumn(lineNumber),
  );

  final RegExp reversedRegex = group.reversedRegex;
  int count = -1;

  Range? searchPrevMatchingBracketInRange(
    int searchStart,
    int searchEnd,
    String lineText,
    int searchLine,
  ) {
    while (true) {
      final ({int startColumn, int endColumn})? r = findPrevBracketInRange(
        reversedRegex,
        lineText,
        searchStart,
        searchEnd,
      );
      if (r == null) return null;
      final String hitText = lineText
          .substring(r.startColumn - 1, r.endColumn - 1)
          .toLowerCase();
      if (group.isOpen(hitText)) {
        count++;
      } else if (group.isClose(hitText)) {
        count--;
      }
      if (count == 0) {
        return Range(searchLine, r.startColumn, searchLine, r.endColumn);
      }
      searchEnd = r.startColumn - 1;
    }
  }

  for (int line = lineNumber; line >= 1; line--) {
    final String lineText = document.getLineContent(line);
    final List<TokenizedToken>? tokens = lineTokens(line);
    int searchStart = line == lineNumber ? column - 1 : lineText.length;
    int searchEnd = line == lineNumber ? column - 1 : lineText.length;

    if (tokens == null || tokens.isEmpty) {
      // No tokenizer: one `Other` token covering the line (upstream
      // `nullTokenize`), so everything before the position is searchable.
      final Range? found = searchPrevMatchingBracketInRange(
        0,
        searchEnd,
        lineText,
        line,
      );
      if (found != null) return found;
      continue;
    }

    int tokenIndex = tokens.length - 1;
    if (line == lineNumber) {
      tokenIndex = findLineTokenIndexAtOffset(tokens, column - 1);
    }
    bool prevSearchInToken = true;
    for (; tokenIndex >= 0; tokenIndex--) {
      final TokenizedToken token = tokens[tokenIndex];
      final bool searchInToken =
          languageIdOfToken(token) == languageId &&
          standardTokenTypeOfToken(token) == 'other';
      if (searchInToken) {
        searchStart = token.startIndex;
        if (!prevSearchInToken) {
          searchEnd = token.endIndex;
        }
      } else {
        if (prevSearchInToken && searchStart != searchEnd) {
          final Range? found = searchPrevMatchingBracketInRange(
            searchStart,
            searchEnd,
            lineText,
            line,
          );
          if (found != null) return found;
        }
      }
      prevSearchInToken = searchInToken;
    }
    if (prevSearchInToken && searchStart != searchEnd) {
      final Range? found = searchPrevMatchingBracketInRange(
        searchStart,
        searchEnd,
        lineText,
        line,
      );
      if (found != null) return found;
    }
  }
  return null;
}
