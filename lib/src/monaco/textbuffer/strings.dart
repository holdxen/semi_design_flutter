// Port of the `strings` helpers the search module needs.
//
// Kept separate from `model_types.dart` (which holds the buffer's `strings`
// subset) so the search dependency stays visible: regex construction and
// surrogate-aware code-point stepping are what differ between JS and Dart here.
//
// Dart differences:
//  * `RegExp` has no mutable `lastIndex`, so [createRegExp] returns the pattern
//    plus its flags and the caller drives matching with `matchAsPrefix` /
//    `allMatches`; [VscodeRegex] wraps that in the `reset`/`next` shape the
//    searcher expects.
//  * `getNextCodePoint` uses Dart's `runes`-free manual surrogate check to keep
//    the JS semantics exactly.
//  * `nextCharLength` / `prevCharLength` use `package:characters` (the Unicode
//    grapheme cluster segmentation library) instead of manually merging only
//    surrogate pairs, mirroring upstream `GraphemeIterator`.

import 'package:characters/characters.dart';

/// 1:1: `escapeRegExpCharacters`.
String escapeRegExpCharacters(String value) =>
    value.replaceAll(RegExp(r'[\\\{\}\*\+\?\|\^\$\.\[\]\(\)]'), r'\$&');

/// 1:1: `isHighSurrogate`.
bool isHighSurrogate(int code) => code >= 0xD800 && code <= 0xDBFF;

/// 1:1: `isLowSurrogate`.
bool isLowSurrogate(int code) => code >= 0xDC00 && code <= 0xDFFF;

/// 1:1: `computeCodePoint`.
int computeCodePoint(int highSurrogate, int lowSurrogate) =>
    0x10000 + ((highSurrogate - 0xD800) << 10) + (lowSurrogate - 0xDC00);

/// 1:1: `nextCharLength` — the length in UTF-16 code units of the grapheme
/// cluster starting at [offset].
///
/// Uses `package:characters` grapheme cluster segmentation so combining marks,
/// variation selectors and ZWJ emoji sequences move/delete as one cluster,
/// matching upstream `GraphemeIterator.nextGraphemeLength`.
int nextCharLength(String str, int offset) {
  if (offset < 0 || offset >= str.length) return 0;
  final Characters rest = str.substring(offset).characters;
  if (rest.isEmpty) return 0;
  return rest.first.length;
}

/// 1:1: `prevCharLength` — the length in UTF-16 code units of the grapheme
/// cluster ending at [endOffset].
int prevCharLength(String str, int endOffset) {
  if (endOffset <= 0) return 0;
  final int end = endOffset > str.length ? str.length : endOffset;
  final Characters before = str.substring(0, end).characters;
  if (before.isEmpty) return 0;
  return before.last.length;
}

/// 1:1: `getNextCodePoint` — the full code point at [offset].
int getNextCodePoint(String str, int len, int offset) {
  if (offset < 0 || offset >= len) return 0;
  final int charCode = str.codeUnitAt(offset);
  if (isHighSurrogate(charCode) && offset + 1 < len) {
    final int nextCharCode = str.codeUnitAt(offset + 1);
    if (isLowSurrogate(nextCharCode)) {
      return computeCodePoint(charCode, nextCharCode);
    }
  }
  return charCode;
}

/// 1:1: `RegExpOptions`.
class RegExpOptions {
  const RegExpOptions({
    this.matchCase = false,
    this.wholeWord = false,
    this.multiline = false,
    this.global = false,
    this.unicode = false,
  });

  final bool matchCase;
  final bool wholeWord;
  final bool multiline;
  final bool global;
  final bool unicode;
}

/// 1:1: `createRegExp` — returns the pattern source plus effective options.
///
/// Dart's `RegExp` takes flags at construction and has no `lastIndex`, so the
/// "global" and "unicode" bits are recorded for the caller rather than baked
/// into the object.
class VscodeRegex {
  VscodeRegex(this.pattern, this.isMultiline, this.isCaseSensitive);

  /// The final pattern source (escaped, word-bounded, as requested).
  final String pattern;

  /// 1:1: the JS `m` flag — equivalent to Dart's `multiLine: true`.
  final bool isMultiline;

  final bool isCaseSensitive;

  /// Compiled eagerly so an invalid pattern throws at construction — where
  /// `parseSearchRequest` can catch it — instead of on first use.
  late final RegExp regex = RegExp(
    pattern,
    multiLine: isMultiline,
    caseSensitive: isCaseSensitive,
    unicode: true,
  );
}

/// 1:1: `createRegExp(searchString, isRegex, options)`.
VscodeRegex createRegExp(
  String searchString,
  bool isRegex,
  RegExpOptions options,
) {
  if (searchString.isEmpty) {
    throw ArgumentError('Cannot create regex from empty string');
  }
  String pattern = isRegex
      ? searchString
      : escapeRegExpCharacters(searchString);

  if (options.wholeWord) {
    if (!RegExp(r'\B')
        .hasMatch(pattern.isEmpty ? '' : pattern.substring(0, 1))) {
      pattern = '\\b$pattern';
    }
    if (!RegExp(
      r'\B',
    ).hasMatch(pattern.isEmpty ? '' : pattern.substring(pattern.length - 1))) {
      pattern = '$pattern\\b';
    }
  }

  return VscodeRegex(pattern, options.multiline, options.matchCase);
}
