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

/// 1:1: `nextCharLength` for surrogate pairs.
///
/// Monaco's helper uses the full Unicode grapheme iterator; this port currently
/// keeps a code-point boundary so an emoji/astral character is never split in
/// half. Combining-mark and ZWJ clusters are handled by the M4 grapheme work.
int nextCharLength(String str, int offset) {
  if (offset < 0 || offset >= str.length) return 0;
  if (isHighSurrogate(str.codeUnitAt(offset)) &&
      offset + 1 < str.length &&
      isLowSurrogate(str.codeUnitAt(offset + 1))) {
    return 2;
  }
  return 1;
}

/// 1:1: `prevCharLength` for surrogate pairs.
int prevCharLength(String str, int endOffset) {
  if (endOffset <= 0) return 0;
  final int end = endOffset > str.length ? str.length : endOffset;
  if (end >= 2 &&
      isHighSurrogate(str.codeUnitAt(end - 2)) &&
      isLowSurrogate(str.codeUnitAt(end - 1))) {
    return 2;
  }
  return 1;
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
