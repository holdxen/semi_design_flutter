// Auto-closing pair conditions shared by the text input bridge and the
// controller. Mirrors the non-tokenization part of
// `AutoClosingOpenCharTypeOperation.getAutoClosingPair`
// (`src/vs/editor/common/cursor/cursorTypeEditOperations.ts:215-315`),
// `_findAutoClosingPairOpen` (`:366-402`) and
// `StandardAutoClosingPairConditional.shouldAutoCloseBefore`
// (`src/vs/editor/common/languages/languageConfiguration.ts:288-333`).
//
// Since wave130 the callers pass the cached `CursorConfiguration` values
// (`shouldAutoCloseBefore`, `autoClosingPairs`, `wordSeparators`,
// `autoClosingBrackets`/`autoClosingQuotes`/`autoClosingComments`); this file
// no longer chooses the built-in default auto-close-before sets or reads the
// raw editor options.
//
// The token-based part is ported in `controller/auto_closing_token_type.dart`:
// `MonacoEditorController.canAutoClosePair` checks `isCheapToTokenize`, reads
// the standard token type at the caret from the line's tokens (`notIn`,
// `languageConfiguration.ts:348-357`) and runs upstream's
// `getTokenTypeIfInsertingCharacter` neutral-character probe
// (`cursorTypeEditOperations.ts:313-324`, `findNeutralCharacter` below).

import '../controller/editor_options.dart' show MonacoAutoClosingBehavior;
import '../textbuffer/word_character_classifier.dart'
    show WordCharacterClass, getMapForWordSeparators;
import 'language_configuration.dart';

/// `CharacterPairSupport.DEFAULT_AUTOCLOSE_BEFORE_LANGUAGE_DEFINED_QUOTES`.
const String kAutoCloseBeforeLanguageDefinedQuotes = ';:.,=}])> \n\t';

/// `CharacterPairSupport.DEFAULT_AUTOCLOSE_BEFORE_LANGUAGE_DEFINED_BRACKETS`.
const String kAutoCloseBeforeLanguageDefinedBrackets = '\'"`;:.,=}])> \n\t';

/// `CharacterPairSupport.DEFAULT_AUTOCLOSE_BEFORE_WHITESPACE`.
///
/// Kept as the upstream `CharacterPairSupport` constant
/// (`characterPair.ts:12`). It is not the `beforeWhitespace` strategy:
/// `CursorConfiguration._getShouldAutoClose` (`cursorCommon.ts:46`) uses only
/// `' '` / `'\t'`, built by `_shouldAutoClose` in
/// `controller/cursor_configuration.dart`.
const String kAutoCloseBeforeWhitespace = ' \n\t';

/// 1:1: `isQuote` (`cursorCommon.ts:433-435`): `'`, `"` or `` ` ``.
bool isQuote(String ch) => ch == "'" || ch == '"' || ch == '`';

final Map<(String, String), RegExp?> _beforeTextPatterns =
    <(String, String), RegExp?>{};

RegExp? _beforeTextPattern(String source, String flags) {
  return _beforeTextPatterns.putIfAbsent((source, flags), () {
    // The standalone config parser stores regex sources without compiling
    // them; [compileLanguageRegex] returns null for an invalid source or flag
    // string, which is treated as "does not match" like the controller's
    // `_matchesPattern` convention for language-configuration regexes.
    return compileLanguageRegex(source, flags);
  });
}

/// 1:1: `StandardAutoClosingPairConditional.shouldAutoCloseBefore`
/// (`languageConfiguration.ts:327-333`): tests [pair.beforeText] against the
/// full text the regex sees. `_findAutoClosingPairOpen`
/// (`cursorTypeEditOperations.ts:384-390`) passes the line before the caret
/// plus the typed character. A pair without `beforeText` always matches.
///
/// The pattern is compiled with [CharacterPair.beforeTextFlags]: `i`, `m`, `s`
/// and `u`/`v` map onto Dart's options, `g`/`d` are accepted and ignored for a
/// single test, and sticky `y` requires the match at index 0 (upstream resets
/// `lastIndex = 0` before `.test`, `languageConfiguration.ts:331-332`).
bool matchesBeforeText(CharacterPair pair, String text) {
  final String? beforeText = pair.beforeText;
  if (beforeText == null) return true;
  final RegExp? pattern = _beforeTextPattern(beforeText, pair.beforeTextFlags);
  if (pattern == null) return false;
  final RegExpMatch? match = pattern.firstMatch(text);
  if (match == null) return false;
  return !pair.beforeTextFlags.contains('y') || match.start == 0;
}

/// 1:1: `StandardAutoClosingPairConditional.findNeutralCharacter`
/// (`languageConfiguration.ts:359-389`): the first character in `[0-9]`, then
/// `[a-z]`, then `[A-Z]` that does not appear in the pair's open or close
/// token, or null when every alphanumeric character is part of the pair.
///
/// Upstream caches the result on the pair (`_neutralCharacterSearched`); the
/// port's [CharacterPair] is an immutable value object, so the 62-character
/// scan is recomputed per probe (bounded constant work, no allocation beyond
/// one-character strings).
String? findNeutralCharacter(CharacterPair pair) {
  String? findInRange(int fromCharCode, int toCharCode) {
    for (int charCode = fromCharCode; charCode <= toCharCode; charCode++) {
      final String character = String.fromCharCode(charCode);
      if (!pair.open.contains(character) && !pair.close.contains(character)) {
        return character;
      }
    }
    return null;
  }

  return findInRange(0x30, 0x39) ??
      findInRange(0x61, 0x7A) ??
      findInRange(0x41, 0x5A);
}

/// 1:1: `StandardAutoClosingPairConditional.isOK`
/// (`languageConfiguration.ts:335-346`): `notIn` lists the standard token
/// types (`'string'`, `'comment'`, `'regex'`) in which the pair must not
/// auto-close. Every other type (`'other'`) and unknown names are allowed,
/// like upstream's switch.
bool isAutoCloseAllowedInTokenType(
  CharacterPair pair,
  String standardTokenType,
) {
  final List<String>? notIn = pair.notIn;
  if (notIn == null || notIn.isEmpty) return true;
  switch (standardTokenType) {
    case 'string':
      return !notIn.contains('string');
    case 'comment':
      return !notIn.contains('comment');
    case 'regex':
      return !notIn.contains('regex');
    default:
      return true;
  }
}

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
///
/// [mode] is the resolved strategy for this pair (quote / bracket / comment)
/// and [shouldAutoCloseBefore] is the matching
/// `CursorConfiguration.shouldAutoCloseBefore` predicate (`quote`, `bracket` or
/// `comment`); the built-in default sets and the option-to-predicate mapping
/// live in `CursorConfiguration` now. [checkBracketBalance] is upstream's
/// `shouldCheckBracketBalance`: true for brackets, false for quotes and
/// block-comment pairs (`cursorTypeEditOperations.ts:243-258`).
bool shouldAutoClosePair({
  required CharacterPair pair,
  required String lineContent,
  required int caretOffsetInLine,
  required List<CharacterPair> pairs,
  required MonacoAutoClosingBehavior mode,
  required bool Function(String ch) shouldAutoCloseBefore,
  required String wordSeparators,
  required String textAfterCaret,
  bool checkBracketBalance = true,
}) {
  if (mode == MonacoAutoClosingBehavior.never) return false;
  final bool always = mode == MonacoAutoClosingBehavior.always;
  final int caretOffset = caretOffsetInLine.clamp(0, lineContent.length);

  // `_findAutoClosingPairOpen` (`cursorTypeEditOperations.ts:384-390`):
  // `beforeText` is tested against the line before the caret plus the typed
  // character (the last character of the opening token).
  final String typedChar = pair.open.isEmpty
      ? ''
      : pair.open.substring(pair.open.length - 1);
  if (!matchesBeforeText(
    pair,
    lineContent.substring(0, caretOffset) + typedChar,
  )) {
    return false;
  }

  final String lineAfter = caretOffset < lineContent.length
      ? lineContent.substring(caretOffset)
      : '';

  // "Only consider auto closing the pair if an allowed character follows or
  // another autoclosed pair closing brace follows."
  if (lineAfter.isNotEmpty) {
    final String characterAfter = lineAfter[0];
    final bool beforeClosingBrace = isBeforeClosingBrace(lineAfter, pairs);
    if (!beforeClosingBrace && !shouldAutoCloseBefore(characterAfter)) {
      return false;
    }
  }

  // Brackets: do not insert a pair when there is an unmatched closing bracket
  // after the caret. Upstream skips this for quotes/comments
  // (`shouldCheckBracketBalance`), for `always`, and for a close character
  // already typed (`chIsAlreadyTyped`, not modeled by the port's
  // `canAutoClosePair` entry points).
  if (checkBracketBalance &&
      !always &&
      hasUnmatchedClosingBracketAfter(
        textAfterCaret: textAfterCaret,
        open: pair.open,
        close: pair.close,
      )) {
    return false;
  }

  // "Do not auto-close ' or " after a word character."
  // Upstream only guards `'` and `"` (not backticks) and only in `always`
  // bypasses the guard (`cursorTypeEditOperations.ts:289-297`).
  if (pair.open.length == 1 &&
      (pair.open == "'" || pair.open == '"') &&
      !always &&
      caretOffset > 0) {
    final int characterBefore = lineContent.codeUnitAt(caretOffset - 1);
    final classifier = getMapForWordSeparators(wordSeparators);
    if (classifier.get(characterBefore) == WordCharacterClass.regular) {
      return false;
    }
  }

  return true;
}
