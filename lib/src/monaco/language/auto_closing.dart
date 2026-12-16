// Auto-closing pair conditions shared by the text input bridge and the
// controller. Mirrors `CursorTypeOperations.shouldAutoClosePair`
// (`src/vs/editor/common/cursor/cursorTypeEditOperations.ts:215-315`) without
// the tokenization checks (those need the syntax highlighter's token stream).
//
// The token-based part that is deliberately left out: a quote inside a string
// or comment should not auto-close (the `pair.shouldAutoClose(scopedLineTokens)`
// and neutral-character checks). That remains a separate backlog item.

import '../controller/editor_options.dart' show MonacoAutoClosingBehavior;
import '../textbuffer/word_character_classifier.dart'
    show WordCharacterClass, getMapForWordSeparators;
import 'language_configuration.dart';

/// `CharacterPairSupport.DEFAULT_AUTOCLOSE_BEFORE_LANGUAGE_DEFINED_QUOTES`.
const String kAutoCloseBeforeLanguageDefinedQuotes = ';:.,=}])> \n\t';

/// `CharacterPairSupport.DEFAULT_AUTOCLOSE_BEFORE_LANGUAGE_DEFINED_BRACKETS`.
const String kAutoCloseBeforeLanguageDefinedBrackets = '\'"`;:.,=}])> \n\t';

/// `CharacterPairSupport.DEFAULT_AUTOCLOSE_BEFORE_WHITESPACE`.
const String kAutoCloseBeforeWhitespace = ' \n\t';

/// 1:1: `CursorTypeEditOperations._isBeforeClosingBrace`.
bool isBeforeClosingBrace(String lineAfter, List<CharacterPair> pairs) {
  if (lineAfter.isEmpty) return false;
  final bool isBeforeStartingBrace =
      pairs.any((CharacterPair p) => lineAfter.startsWith(p.open));
  if (isBeforeStartingBrace) return false;
  return pairs.any((CharacterPair p) => lineAfter.startsWith(p.close));
}

/// 1:1: `BracketPairsTree.hasUnmatchedClosingBracketAfter`, simplified to a
/// plain balance scan over the text after the caret.
///
/// A `close` that appears while the depth is zero is an unmatched closing
/// bracket after the caret; the new opener cannot pair with it, so upstream
/// declines to auto-close. Brackets inside strings/comments are not excluded
/// yet (the same simplification the bracket colorizer makes).
bool hasUnmatchedClosingBracketAfter({
  required String textAfterCaret,
  required String open,
  required String close,
}) {
  if (open.isEmpty || close.isEmpty) return false;
  int depth = 0;
  int i = 0;
  while (i < textAfterCaret.length) {
    if (open == close) {
      // Same-character pairs (quotes) do not participate in bracket balance.
      return false;
    }
    if (textAfterCaret.startsWith(open, i)) {
      depth++;
      i += open.length;
      continue;
    }
    if (textAfterCaret.startsWith(close, i)) {
      if (depth == 0) return true;
      depth--;
      i += close.length;
      continue;
    }
    i++;
  }
  return false;
}

/// Returns whether typing [pair.open] at the caret should insert the pair.
///
/// [lineContent] is the content of the line that contains the caret and
/// [caretOffsetInLine] the 0-based offset of the caret inside it.
/// [textAfterCaret] is the rest of the document starting at the caret (used for
/// the bracket-balance check).
bool shouldAutoClosePair({
  required CharacterPair pair,
  required String lineContent,
  required int caretOffsetInLine,
  required List<CharacterPair> pairs,
  required MonacoAutoClosingBehavior mode,
  required String wordSeparators,
  required String textAfterCaret,
}) {
  if (mode == MonacoAutoClosingBehavior.never) return false;
  final bool isQuote = pair.open == pair.close;
  final bool always = mode == MonacoAutoClosingBehavior.always;

  final String lineAfter =
      caretOffsetInLine < lineContent.length
          ? lineContent.substring(caretOffsetInLine)
          : '';

  // "Only consider auto closing the pair if an allowed character follows or
  // another autoclosed pair closing brace follows."
  if (!always && lineAfter.isNotEmpty) {
    final String characterAfter = lineAfter[0];
    final bool beforeClosingBrace = isBeforeClosingBrace(lineAfter, pairs);
    final String allowedBefore = switch (mode) {
      MonacoAutoClosingBehavior.beforeWhitespace => kAutoCloseBeforeWhitespace,
      MonacoAutoClosingBehavior.languageDefined =>
        isQuote
            ? kAutoCloseBeforeLanguageDefinedQuotes
            : kAutoCloseBeforeLanguageDefinedBrackets,
      MonacoAutoClosingBehavior.always => '',
      MonacoAutoClosingBehavior.never => '',
    };
    if (!beforeClosingBrace && !allowedBefore.contains(characterAfter)) {
      return false;
    }
  }

  // Brackets: when the language-defined strategy is used, do not insert a pair
  // when there is an unmatched closing bracket after the caret.
  if (!isQuote &&
      mode == MonacoAutoClosingBehavior.languageDefined &&
      hasUnmatchedClosingBracketAfter(
        textAfterCaret: textAfterCaret,
        open: pair.open,
        close: pair.close,
      )) {
    return false;
  }

  // "Do not auto-close ' or " after a word character."
  if (isQuote &&
      pair.open.length == 1 &&
      mode != MonacoAutoClosingBehavior.always &&
      caretOffsetInLine > 0) {
    final int characterBefore = lineContent.codeUnitAt(caretOffsetInLine - 1);
    final classifier = getMapForWordSeparators(wordSeparators);
    if (classifier.get(characterBefore) == WordCharacterClass.regular) {
      return false;
    }
  }

  return true;
}
