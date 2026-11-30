// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/languages/supports/richEditBrackets.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `toReversedString` source builds a reversed UTF-16 buffer + TextDecoder;
//     Dart String.codeUnits are UTF-16 code units and `String.fromCharCodes`
//     reconstructs directly — same reversal semantics, no decoder needed.
//   - `{ [text: string]: RichEditBracket }` -> `Map<String, RichEditBracket>`;
//     `{ [text: string]: boolean }` -> `Map<String, bool>`.
//   - `readonly CharacterPair[]` -> `List<CharacterPair>`; tuple destructuring
//     `[open, close] = pair` -> `pair[0]`/`pair[1]`.
//   - `Array.sort(lengthcmp)` + `.reverse()` kept verbatim (Dart sort with
//     comparator then reversed).
//   - `strings.createRegExp` / `RegExpOptions` / `escapeRegExpCharacters` are
//     the ported base/common/strings.dart implementations.
// ---------------------------------------------------------------------------

import '../../../../base/common/strings.dart' as strings;
import '../../core/range.dart' show Range;
import '../language_configuration.dart' show CharacterPair;

/// 1:1: `interface InternalBracket`
class InternalBracket {
  InternalBracket(this.open, this.close);
  List<String> open;
  List<String> close;
}

/// 1:1: `export class RichEditBracket`
class RichEditBracket {
  RichEditBracket(this.languageId, this.index, this.open, this.close,
      this.forwardRegex, this.reversedRegex)
      : _openSet = _toSet(open),
        _closeSet = _toSet(close);

  final String languageId;
  final int index;
  final List<String> open;
  final List<String> close;
  final RegExp forwardRegex;
  final RegExp reversedRegex;
  final Set<String> _openSet;
  final Set<String> _closeSet;

  bool isOpen(String text) => _openSet.contains(text);

  bool isClose(String text) => _closeSet.contains(text);

  static Set<String> _toSet(List<String> arr) => arr.toSet();
}

/// 1:1: `groupFuzzyBrackets(brackets)`
List<InternalBracket> _groupFuzzyBrackets(List<CharacterPair> input) {
  int n = input.length;
  final List<CharacterPair> brackets = input
      .map((CharacterPair b) =>
          <String>[b[0].toLowerCase(), b[1].toLowerCase()])
      .toList();

  final List<int> group = List<int>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    group[i] = i;
  }

  bool areOverlapping(CharacterPair a, CharacterPair b) {
    final String aOpen = a[0], aClose = a[1];
    final String bOpen = b[0], bClose = b[1];
    return (aOpen == bOpen ||
        aOpen == bClose ||
        aClose == bOpen ||
        aClose == bClose);
  }

  void mergeGroups(int g1, int g2) {
    final int newG = g1 < g2 ? g1 : g2;
    final int oldG = g1 > g2 ? g1 : g2;
    for (int i = 0; i < n; i++) {
      if (group[i] == oldG) {
        group[i] = newG;
      }
    }
  }

  // group together brackets that have the same open or the same close sequence
  for (int i = 0; i < n; i++) {
    final CharacterPair a = brackets[i];
    for (int j = i + 1; j < n; j++) {
      final CharacterPair b = brackets[j];
      if (areOverlapping(a, b)) {
        mergeGroups(group[i], group[j]);
      }
    }
  }

  final List<InternalBracket> result = <InternalBracket>[];
  for (int g = 0; g < n; g++) {
    final List<String> currentOpen = <String>[];
    final List<String> currentClose = <String>[];
    for (int i = 0; i < n; i++) {
      if (group[i] == g) {
        currentOpen.add(brackets[i][0]);
        currentClose.add(brackets[i][1]);
      }
    }
    if (currentOpen.isNotEmpty) {
      result.add(InternalBracket(currentOpen, currentClose));
    }
  }
  return result;
}

/// 1:1: `export class RichEditBrackets`
class RichEditBrackets {
  RichEditBrackets(String languageId, List<CharacterPair> input) {
    final List<InternalBracket> grouped = _groupFuzzyBrackets(input);

    brackets = grouped.asMap().entries.map((MapEntry<int, InternalBracket> e) {
      final int idx = e.key;
      final InternalBracket b = e.value;
      return RichEditBracket(
        languageId,
        idx,
        b.open,
        b.close,
        _getRegexForBracketPair(b.open, b.close, grouped, idx),
        _getReversedRegexForBracketPair(b.open, b.close, grouped, idx),
      );
    }).toList();

    forwardRegex = _getRegexForBrackets(brackets);
    reversedRegex = _getReversedRegexForBrackets(brackets);

    textIsBracket = <String, RichEditBracket>{};
    textIsOpenBracket = <String, bool>{};

    maxBracketLength = 0;
    for (final RichEditBracket bracket in brackets) {
      for (final String open in bracket.open) {
        textIsBracket[open] = bracket;
        textIsOpenBracket[open] = true;
        if (open.length > maxBracketLength) maxBracketLength = open.length;
      }
      for (final String close in bracket.close) {
        textIsBracket[close] = bracket;
        textIsOpenBracket[close] = false;
        if (close.length > maxBracketLength) maxBracketLength = close.length;
      }
    }
  }

  late final List<RichEditBracket> brackets;
  late final RegExp forwardRegex;
  late final RegExp reversedRegex;
  late int maxBracketLength;
  late final Map<String, RichEditBracket> textIsBracket;
  late final Map<String, bool> textIsOpenBracket;
}

/// 1:1: `collectSuperstrings`
void _collectSuperstrings(String str, List<InternalBracket> brackets,
    int currentIndex, List<String> dest) {
  for (int i = 0, len = brackets.length; i < len; i++) {
    if (i == currentIndex) continue;
    final InternalBracket bracket = brackets[i];
    for (final String open in bracket.open) {
      if (open.contains(str)) dest.add(open);
    }
    for (final String close in bracket.close) {
      if (close.contains(str)) dest.add(close);
    }
  }
}

int _lengthcmp(String a, String b) => a.length - b.length;

List<String> _unique(List<String> arr) {
  if (arr.length <= 1) return arr;
  final List<String> result = <String>[];
  final Set<String> seen = <String>{};
  for (final String element in arr) {
    if (seen.contains(element)) continue;
    result.add(element);
    seen.add(element);
  }
  return result;
}

/// 1:1: `getRegexForBracketPair`
RegExp _getRegexForBracketPair(List<String> open, List<String> close,
    List<InternalBracket> brackets, int currentIndex) {
  List<String> pieces = <String>[];
  pieces.addAll(open);
  pieces.addAll(close);
  for (int i = 0, len = pieces.length; i < len; i++) {
    _collectSuperstrings(pieces[i], brackets, currentIndex, pieces);
  }
  pieces = _unique(pieces);
  pieces.sort(_lengthcmp);
  pieces = pieces.reversed.toList();
  return createBracketOrRegExp(pieces);
}

/// 1:1: `getReversedRegexForBracketPair`
RegExp _getReversedRegexForBracketPair(List<String> open, List<String> close,
    List<InternalBracket> brackets, int currentIndex) {
  List<String> pieces = <String>[];
  pieces.addAll(open);
  pieces.addAll(close);
  for (int i = 0, len = pieces.length; i < len; i++) {
    _collectSuperstrings(pieces[i], brackets, currentIndex, pieces);
  }
  pieces = _unique(pieces);
  pieces.sort(_lengthcmp);
  pieces = pieces.reversed.toList();
  return createBracketOrRegExp(pieces.map(_toReversedString).toList());
}

/// 1:1: `getRegexForBrackets`
RegExp _getRegexForBrackets(List<RichEditBracket> brackets) {
  List<String> pieces = <String>[];
  for (final RichEditBracket bracket in brackets) {
    pieces.addAll(bracket.open);
    pieces.addAll(bracket.close);
  }
  pieces = _unique(pieces);
  return createBracketOrRegExp(pieces);
}

/// 1:1: `getReversedRegexForBrackets`
RegExp _getReversedRegexForBrackets(List<RichEditBracket> brackets) {
  List<String> pieces = <String>[];
  for (final RichEditBracket bracket in brackets) {
    pieces.addAll(bracket.open);
    pieces.addAll(bracket.close);
  }
  pieces = _unique(pieces);
  return createBracketOrRegExp(pieces.map(_toReversedString).toList());
}

/// 1:1: `prepareBracketForRegExp`
String _prepareBracketForRegExp(String str) {
  // This bracket pair uses letters like e.g. "begin" - "end"
  final bool insertWordBoundaries = RegExp(r'^[\w ]+$').hasMatch(str);
  final String escaped = strings.escapeRegExpCharacters(str);
  return insertWordBoundaries ? '\\b$escaped\\b' : escaped;
}

/// 1:1: `export function createBracketOrRegExp`
RegExp createBracketOrRegExp(List<String> pieces,
    [strings.RegExpOptions? options]) {
  final String regexStr =
      '(${pieces.map(_prepareBracketForRegExp).join(')|(')})';
  return strings.createRegExp(regexStr, true, options);
}

/// 1:1: `toReversedString` IIFE (memoized reversal)
String _toReversedString(String str) => String.fromCharCodes(str.codeUnits.reversed);

/// 1:1: `export class BracketsUtils`
class BracketsUtils {
  /// 1:1: `_findPrevBracketInText`
  static Range? _findPrevBracketInText(RegExp reversedBracketRegex,
      int lineNumber, String reversedText, int offset) {
    final RegExpMatch? m = reversedBracketRegex.firstMatch(reversedText);
    if (m == null) return null;

    final int matchOffset = reversedText.length - (m.start);
    final int matchLength = m.group(0)!.length;
    final int absoluteMatchOffset = offset + matchOffset;

    return Range(lineNumber, absoluteMatchOffset - matchLength + 1, lineNumber,
        absoluteMatchOffset + 1);
  }

  /// 1:1: `findPrevBracketInRange`
  static Range? findPrevBracketInRange(RegExp reversedBracketRegex,
      int lineNumber, String lineText, int startOffset, int endOffset) {
    // Because JS does not support backwards regex search, we search forwards
    // in a reversed string with a reversed regex ;)
    final String reversedLineText = _toReversedString(lineText);
    final String reversedSubstr = reversedLineText.substring(
        lineText.length - endOffset, lineText.length - startOffset);
    return _findPrevBracketInText(
        reversedBracketRegex, lineNumber, reversedSubstr, startOffset);
  }

  /// 1:1: `findNextBracketInText`
  static Range? findNextBracketInText(
      RegExp bracketRegex, int lineNumber, String text, int offset) {
    final RegExpMatch? m = bracketRegex.firstMatch(text);
    if (m == null) return null;

    final int matchOffset = m.start;
    final int matchLength = m.group(0)!.length;
    if (matchLength == 0) return null;
    final int absoluteMatchOffset = offset + matchOffset;

    return Range(lineNumber, absoluteMatchOffset + 1, lineNumber,
        absoluteMatchOffset + 1 + matchLength);
  }

  /// 1:1: `findNextBracketInRange`
  static Range? findNextBracketInRange(RegExp bracketRegex, int lineNumber,
      String lineText, int startOffset, int endOffset) {
    final String substr = lineText.substring(startOffset, endOffset);
    return findNextBracketInText(bracketRegex, lineNumber, substr, startOffset);
  }
}
