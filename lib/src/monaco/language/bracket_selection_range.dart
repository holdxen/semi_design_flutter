// Bracket-based selection ranges for smart select.
//
// 1:1 reference: VS Code `bfbf12b35b9`
// `src/vs/editor/contrib/smartSelect/browser/bracketSelections.ts` —
// `BracketSelectionRangeProvider` (`provideSelectionRanges`,
// `_bracketsRightYield`, `_bracketsLeftYield`, `_addBracketLeading`).
//
// The provider asks `model.bracketPairs.findNextBracket/findPrevBracket`
// upstream. `bracketPairsImpl.ts` implements those (non-AST path) as a
// line-by-line scan that:
//  * uses the language's configured `brackets` via `RichEditBrackets`
//    (`forwardRegex` / `reversedRegex`), so multi-character pairs such as
//    TypeScript's `${`/`}` are found as one bracket and matches are
//    case-insensitive (`richEditBrackets.ts` `createBracketOrRegExp(..., true)`);
//  * searches only the parts of a line covered by searchable tokens, using
//    `lineTokens.getStandardTokenType` and `ignoreBracketsInToken` (Comment,
//    String and RegEx tokens are skipped, `supports.ts`);
//  * maps the regex hit back to a `Range` covering the whole bracket text
//    (`BracketsUtils.findPrevBracketInRange` / `findNextBracketInRange`) and
//    reads the bracket info from `LanguageBracketsConfiguration`
//    (`getBracketInfo` prefers the opening bracket, `getOpeningBrackets()[0]`
//    supplies the key used for balancing).
//
// This port mirrors that scan using the controller's language configuration
// and its optional `LanguageTokenizationRegistry`; see the constructor. When
// no tokenizer is attached for the language there is nothing to skip, so the
// scan falls back to a structural scan of every line (documented deviation:
// upstream always has `nullTokenize`/`ITextModel.tokenization`, which reports
// every character as `Other` for languages without a tokenizer — the fallback
// is therefore equivalent to a token stream of one searchable token per line).
//
// Other adaptations (each documented where it appears):
//  * Upstream's `_maxDuration` (30 ms) / `_maxRounds` (2) time slicing exists
//    because every bracket lookup is a log-time AST query; the port's scan is
//    a linear pass over the model lines, so the round bookkeeping is dropped
//    and the scan runs inline. The selected ranges are identical.
//  * `LinkedList<Range>` becomes `List<Range>`: `push` is `add`, `shift` is
//    `removeAt(0)`, `size` is `length`.
//  * When two configured pairs share a closing bracket, upstream keys the
//    closing bracket by `getOpeningBrackets()[0]` — the opening in
//    configuration order. For the TypeScript/JavaScript configuration
//    (`["${","}"]` before `["{","}"]`) a `}` therefore balances `${`, not `{`,
//    and the port keeps that behaviour verbatim (the upstream provider is only
//    used when no language selection-range provider exists).
//  * Upstream switches to the embedded language's configuration when a token's
//    language id differs from the host (`lineTokens.getLanguageId`). The
//    provider here receives one language configuration, so embedded regions
//    are searched with the host's bracket set only.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_configuration.dart' show CharacterPair;
import 'language_features.dart' show CancellationToken;
import 'selection_range.dart' show SelectionRange, SelectionRangeProvider;
import 'tokenization/line_limit.dart';
import 'tokenization/tokenization_registry.dart';
import 'tokenization/tokenization_types.dart';
import 'unicode_highlighter.dart'
    show UnicodeHighlightTokenType, toStandardTokenType;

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

  /// Upstream `bracketInfo.bracketText` — the configured bracket text, so a
  /// multi-character bracket (`${`) is reported once, not per character.
  final String bracketText;

  /// Upstream `bracketInfo.getOpeningBrackets()[0].bracketText` — the
  /// opening bracket(s) that close this bracket. For an opening bracket this
  /// is [bracketText]; a closing bracket maps to the first configured pair
  /// whose closing bracket matches.
  final String openingBracketText;

  /// The range the bracket occupies: one character for the usual pairs,
  /// [bracketText]`.length` characters for a multi-character pair.
  final Range range;
}

/// One bracket text from the language configuration, with its lower-cased
/// form for the case-insensitive match upstream's bracket regexes use.
typedef _BracketPiece = ({String text, String lower});

/// A searchable slice of one line (contiguous tokens that are not
/// comments/strings/regexes).
class _BracketSearchInterval {
  const _BracketSearchInterval(this.start, this.end);

  /// Line-relative start offset (inclusive).
  final int start;

  /// Line-relative end offset (exclusive).
  final int end;
}

/// One bracket match inside a line.
class _BracketMatch {
  const _BracketMatch({required this.start, required this.text});

  /// Line-relative offset of the bracket's first character.
  final int start;

  /// Configured bracket text that matched.
  final String text;
}

/// `model.tokenization.getLineTokens(...)` equivalent: lazily tokenizes the
/// document lines from the start, carrying the tokenizer state across lines
/// exactly like `LanguageTokenizationRegistry.tokenize` but reading lines
/// through `Document.getLineContent` (so a CRLF document cannot leak `\r`
/// into a token) and applying `editor.maxTokenizationLineLength`.
///
/// Upstream's bracket scan reads `model.tokenization.getLineTokens`, whose
/// registered tokenizer enforces the threshold (`MonarchTokenizer.tokenize` /
/// `tokenizeEncoded`, `monarchLexer.ts:480/489`; workbench TextMate supports
/// are wrapped by `TokenizationSupportWithLineLimit`,
/// `tokenizationSupportWithLineLimit.ts:40`). A line at or above the limit
/// therefore yields the null tokenization (`bracketPairsImpl.ts` sees one
/// `Other` token for the whole line, so brackets on the skipped line are
/// searchable) and leaves the incoming state untouched for the next line.
/// The port's registry holds raw supports and checks the threshold at its own
/// seams, so [_BracketLineTokens] applies it on the raw support it read via
/// `supportFor`.
class _BracketLineTokens {
  _BracketLineTokens(
    this.document,
    this.support,
    this.maxTokenizationLineLength,
  );

  final Document document;

  /// Null when the language has no registered tokenizer: the scan then treats
  /// the whole line as searchable (see the file header).
  final TokenizationSupport? support;

  /// `editor.maxTokenizationLineLength` of the registry the support came from,
  /// resolved for the provider's language (upstream's
  /// `overrideIdentifier: languageId` configuration read).
  final int maxTokenizationLineLength;

  final Map<int, List<TokenizedToken>> _lines = <int, List<TokenizedToken>>{};
  TokenizerState? _state;
  int _nextLine = 1;

  /// Tokens of [lineNumber] with line-relative offsets, or null when the
  /// language has no tokenizer.
  List<TokenizedToken>? tokensForLine(int lineNumber) {
    final TokenizationSupport? tokenization = support;
    if (tokenization == null) return null;
    if (lineNumber < 1 || lineNumber > document.getLineCount()) return null;
    while (_nextLine <= lineNumber) {
      final String text = document.getLineContent(_nextLine);
      final TokenizerState state = _nextLine == 1
          ? tokenization.initialState
          : _state!;
      final TokenizationLineResult result = tokenizeLineWithLineLimit(
        support: tokenization,
        line: text,
        state: state,
        maxTokenizationLineLength: maxTokenizationLineLength,
      );
      _lines[_nextLine] = result.tokens;
      _state = result.endState;
      _nextLine++;
    }
    return _lines[lineNumber];
  }
}

/// 1:1: `export class BracketSelectionRangeProvider implements
/// SelectionRangeProvider`.
class BracketSelectionRangeProvider implements SelectionRangeProvider {
  /// [brackets] is the language configuration's `brackets` (multi-character
  /// pairs are supported). [tokenizationRegistry] + [languageId] supply the
  /// token stream used to skip comments/strings/regexes; without them the
  /// provider falls back to a structural scan (see the file header).
  // Public parameter names are part of the API; the lint's "private
  // initializing formal" alternative would leak underscore names.
  // ignore: prefer_initializing_formals
  BracketSelectionRangeProvider({
    List<CharacterPair>? brackets,
    LanguageTokenizationRegistry? tokenizationRegistry,
    String? languageId,
  }) : _brackets = List<CharacterPair>.unmodifiable(
         brackets ?? defaultSelectionBrackets,
       ),
       // ignore: prefer_initializing_formals
       _tokenizationRegistry = tokenizationRegistry,
       // ignore: prefer_initializing_formals
       _languageId = languageId;

  /// The language configuration's `brackets`, in configuration order.
  final List<CharacterPair> _brackets;

  final LanguageTokenizationRegistry? _tokenizationRegistry;
  final String? _languageId;

  /// Upstream `RichEditBrackets.forwardRegex` / `reversedRegex` pieces: every
  /// configured opening and closing bracket, deduplicated, in configuration
  /// order (accepted as a match before later pairs, as the regex alternation
  /// does).
  late final List<_BracketPiece> _pieces = _bracketPieces(_brackets);

  late final Set<String> _openingBracketTexts = <String>{
    for (final CharacterPair pair in _brackets)
      if (pair.open.isNotEmpty) pair.open.toLowerCase(),
  };

  /// 1:1: `provideSelectionRanges(model, positions)`.
  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    final List<List<SelectionRange>> result = <List<SelectionRange>>[];
    final LanguageTokenizationRegistry? registry = _tokenizationRegistry;
    final TokenizationSupport? support = registry?.supportFor(
      _languageId ?? '',
    );
    // One tokenization per call, shared by all positions and both scan
    // directions; upstream's `model.tokenization` caches the same way.
    final _BracketLineTokens lineTokens = _BracketLineTokens(
      model,
      support,
      registry?.maxTokenizationLineLengthFor(_languageId ?? '') ??
          kDefaultMaxTokenizationLineLength,
    );

    for (final Position position in positions) {
      final List<SelectionRange> bucket = <SelectionRange>[];
      result.add(bucket);

      final Map<String, List<Range>> ranges = <String, List<Range>>{};
      _bracketsRightYield(model, position, ranges, lineTokens);
      _bracketsLeftYield(model, position, ranges, bucket, lineTokens);
    }

    return result;
  }

  /// 1:1: `_bracketsRightYield` — collects the closing brackets at or after
  /// the position that are not balanced by an opening bracket seen on the way.
  void _bracketsRightYield(
    Document model,
    Position pos,
    Map<String, List<Range>> ranges,
    _BracketLineTokens lineTokens,
  ) {
    final Map<String, int> counts = <String, int>{};
    Position? cursor = pos;
    while (true) {
      if (cursor == null) return;
      final FoundSelectionBracket? bracket = _findNextBracket(
        model,
        cursor,
        lineTokens,
      );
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
    _BracketLineTokens lineTokens,
  ) {
    final Map<String, int> counts = <String, int>{};
    Position? cursor = pos;
    while (true) {
      if (cursor == null) return;
      final FoundSelectionBracket? bracket = _findPrevBracket(
        model,
        cursor,
        lineTokens,
      );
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

  /// Upstream `bracketPairs.findNextBracket(pos)` in the non-AST path
  /// (`bracketPairsImpl.ts`): scan the searchable token ranges of each line
  /// forward, using [BracketsUtils]-equivalent matching, and return the first
  /// bracket at or after [position].
  FoundSelectionBracket? _findNextBracket(
    Document model,
    Position position,
    _BracketLineTokens lineTokens,
  ) {
    final int lineCount = model.getLineCount();
    for (
      int lineNumber = position.lineNumber;
      lineNumber <= lineCount;
      lineNumber++
    ) {
      final String lineText = model.getLineContent(lineNumber);
      final int startOffset = lineNumber == position.lineNumber
          ? (position.column - 1).clamp(0, lineText.length)
          : 0;
      final List<_BracketSearchInterval> intervals = _searchIntervals(
        lineNumber,
        lineText,
        startOffset,
        lineText.length,
        lineTokens,
      );
      for (final _BracketSearchInterval interval in intervals) {
        final _BracketMatch? match = _findNextMatchInRange(
          lineText,
          interval.start,
          interval.end,
        );
        if (match != null) {
          return _foundBracket(lineNumber, match.start, match.text);
        }
      }
    }
    return null;
  }

  /// Upstream `bracketPairs.findPrevBracket(pos)`: mirror image of
  /// [_findNextBracket], scanning the searchable token ranges backwards
  /// (`BracketsUtils.findPrevBracketInRange` reverses the line because JS
  /// regexes only search forward; this port walks the offsets directly).
  FoundSelectionBracket? _findPrevBracket(
    Document model,
    Position position,
    _BracketLineTokens lineTokens,
  ) {
    for (int lineNumber = position.lineNumber; lineNumber >= 1; lineNumber--) {
      final String lineText = model.getLineContent(lineNumber);
      final int endOffset = lineNumber == position.lineNumber
          ? (position.column - 1).clamp(0, lineText.length)
          : lineText.length;
      final List<_BracketSearchInterval> intervals = _searchIntervals(
        lineNumber,
        lineText,
        0,
        endOffset,
        lineTokens,
      );
      for (int i = intervals.length - 1; i >= 0; i--) {
        final _BracketSearchInterval interval = intervals[i];
        final _BracketMatch? match = _findPrevMatchInRange(
          lineText,
          interval.start,
          interval.end,
        );
        if (match != null) {
          return _foundBracket(lineNumber, match.start, match.text);
        }
      }
    }
    return null;
  }

  /// The line's searchable token runs, clipped to `[startOffset, endOffset)`.
  ///
  /// Adjacent searchable tokens are merged (upstream extends `start/endOffset`
  /// while `prevSearchInToken` holds), and an ignored token breaks the run.
  List<_BracketSearchInterval> _searchIntervals(
    int lineNumber,
    String lineText,
    int startOffset,
    int endOffset,
    _BracketLineTokens lineTokens,
  ) {
    if (startOffset >= endOffset) return const <_BracketSearchInterval>[];
    final List<TokenizedToken>? tokens = lineTokens.tokensForLine(lineNumber);
    if (tokens == null || tokens.isEmpty) {
      // No tokenizer (or nothing tokenized): every character is searchable,
      // which is upstream `nullTokenize`'s `Other` token type.
      return <_BracketSearchInterval>[
        _BracketSearchInterval(startOffset, endOffset),
      ];
    }

    final List<_BracketSearchInterval> runs = <_BracketSearchInterval>[];
    int? runStart;
    int runEnd = 0;
    for (final TokenizedToken token in tokens) {
      if (_ignoresBracketsInToken(token.type)) {
        if (runStart != null) {
          runs.add(_BracketSearchInterval(runStart, runEnd));
          runStart = null;
        }
        continue;
      }
      if (runStart == null) {
        runStart = token.startIndex;
        runEnd = token.endIndex;
      } else {
        runEnd = token.endIndex;
      }
    }
    if (runStart != null) runs.add(_BracketSearchInterval(runStart, runEnd));

    return <_BracketSearchInterval>[
      for (final _BracketSearchInterval run in runs)
        if (run.start < endOffset && run.end > startOffset)
          _BracketSearchInterval(
            run.start < startOffset ? startOffset : run.start,
            run.end > endOffset ? endOffset : run.end,
          ),
    ];
  }

  /// Upstream `ignoreBracketsInToken(standardTokenType)` (`supports.ts`):
  /// Comment, String and RegEx tokens are not searched for brackets. The
  /// standard token type is derived from the token's scope with the 1:1
  /// `toStandardTokenType` (`tokenization.ts`, `\b(comment|string|regex|regexp)\b`).
  bool _ignoresBracketsInToken(String tokenType) {
    switch (toStandardTokenType(tokenType)) {
      case UnicodeHighlightTokenType.comment:
      case UnicodeHighlightTokenType.string:
      case UnicodeHighlightTokenType.regex:
        return true;
      case UnicodeHighlightTokenType.other:
        return false;
    }
  }

  /// Leftmost bracket match in `[startOffset, endOffset)`, trying the
  /// configured bracket texts in configuration order at every offset (the
  /// `(${)|(})|({)|...` alternation from `richEditBrackets.ts`).
  _BracketMatch? _findNextMatchInRange(
    String lineText,
    int startOffset,
    int endOffset,
  ) {
    for (int offset = startOffset; offset < endOffset; offset++) {
      for (final _BracketPiece piece in _pieces) {
        final int pieceEnd = offset + piece.text.length;
        if (pieceEnd > endOffset) continue;
        if (lineText.substring(offset, pieceEnd).toLowerCase() == piece.lower) {
          return _BracketMatch(start: offset, text: piece.text);
        }
      }
    }
    return null;
  }

  /// Rightmost bracket match in `[startOffset, endOffset)`; the match must end
  /// inside the range. At every end offset the configured texts are tried in
  /// configuration order, mirroring the reversed regex alternation.
  _BracketMatch? _findPrevMatchInRange(
    String lineText,
    int startOffset,
    int endOffset,
  ) {
    for (int offset = endOffset; offset > startOffset; offset--) {
      for (final _BracketPiece piece in _pieces) {
        final int pieceStart = offset - piece.text.length;
        if (pieceStart < startOffset) continue;
        if (lineText.substring(pieceStart, offset).toLowerCase() ==
            piece.lower) {
          return _BracketMatch(start: pieceStart, text: piece.text);
        }
      }
    }
    return null;
  }

  /// Upstream `bracketPairsImpl._toFoundBracket`: map the matched range to the
  /// configured bracket info (`getBracketInfo` prefers the opening bracket).
  FoundSelectionBracket _foundBracket(
    int lineNumber,
    int startOffset,
    String bracketText,
  ) {
    final String lower = bracketText.toLowerCase();
    final bool opening = _openingBracketTexts.contains(lower);
    return FoundSelectionBracket(
      isOpeningBracket: opening,
      bracketText: bracketText,
      openingBracketText: opening
          ? bracketText
          : _openingBracketFor(bracketText),
      range: Range(
        lineNumber,
        startOffset + 1,
        lineNumber,
        startOffset + bracketText.length + 1,
      ),
    );
  }

  /// Upstream `bracketInfo.getOpeningBrackets()[0].bracketText`: the first
  /// configured pair whose closing bracket is [closing].
  String _openingBracketFor(String closing) {
    final String lower = closing.toLowerCase();
    for (final CharacterPair pair in _brackets) {
      if (pair.close.toLowerCase() == lower) return pair.open;
    }
    return closing;
  }
}

/// Every configured bracket text, in configuration order, deduplicated (upstream
/// `getRegexForBrackets` collects the openings and closings in that order).
List<_BracketPiece> _bracketPieces(List<CharacterPair> brackets) {
  final Set<String> seen = <String>{};
  final List<_BracketPiece> pieces = <_BracketPiece>[];
  for (final CharacterPair pair in brackets) {
    for (final String text in <String>[pair.open, pair.close]) {
      if (text.isEmpty || !seen.add(text)) continue;
      pieces.add((text: text, lower: text.toLowerCase()));
    }
  }
  return List<_BracketPiece>.unmodifiable(pieces);
}
