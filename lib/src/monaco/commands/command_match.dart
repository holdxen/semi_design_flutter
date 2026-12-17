// Match ranges used to highlight quick-access labels.
//
// Upstream (`src/vs/platform/quickinput/browser/commandsQuickAccess.ts`) filters
// every command pick with
// `or(matchesBaseContiguousSubString, matchesWords)` from
// `src/vs/base/common/filters.ts` and forwards the resulting `IMatch[]` as
// `highlights.label` to the quick picker, which renders the matched characters
// highlighted. `src/vs/editor/standalone/browser/quickAccess/
// standaloneCommandsQuickAccess.ts` constructs its provider with
// `showAlias: false`, so only the label is highlighted (aliases are search
// terms, not rendered detail).
//
// The Dart port keeps that shape for label highlighting. The surrounding
// filter itself remains the deliberate, documented adaptation of this port
// (every whitespace separated term must occur in the label, aliases, category
// or id, case-insensitively) instead of upstream's single contiguous/word
// filter; see `MonacoCommandCatalog.quickAccessEntries`. Case folding is
// applied before these matchers run, which is why they accept pre-folded
// strings.
//
// Pure Dart: no Flutter dependency.

import 'dart:math' as math;

/// Attempts to normalize a string to Unicode base form (accent stripped +
/// lower case), mirroring upstream `tryNormalizeToBase`
/// (`src/vs/base/common/normalization.ts`).
///
/// Dar't has no Unicode normalization API, so the Latin-1 supplement and Latin
/// Extended-A accent decompositions are mapped explicitly (the characters
/// upstream's NFD strip covers); every mapping is one code unit, so match
/// indices stay valid for highlight ranges.
String normalizeToBase(String value) {
  final StringBuffer buffer = StringBuffer();
  for (final int code in value.runes) {
    final String mapped = _baseCharacter(code);
    buffer.write(mapped);
  }
  return buffer.toString().toLowerCase();
}

String _baseCharacter(int code) {
  const Map<int, String> accents = <int, String>{
    0xC0: 'A', 0xC1: 'A', 0xC2: 'A', 0xC3: 'A', 0xC4: 'A', 0xC5: 'A',
    0xC7: 'C', 0xC8: 'E', 0xC9: 'E', 0xCA: 'E', 0xCB: 'E', 0xCC: 'I',
    0xCD: 'I', 0xCE: 'I', 0xCF: 'I', 0xD1: 'N', 0xD2: 'O', 0xD3: 'O',
    0xD4: 'O', 0xD5: 'O', 0xD6: 'O', 0xD8: 'O', 0xD9: 'U', 0xDA: 'U',
    0xDB: 'U', 0xDC: 'U', 0xDD: 'Y', 0xE0: 'a', 0xE1: 'a', 0xE2: 'a',
    0xE3: 'a', 0xE4: 'a', 0xE5: 'a', 0xE7: 'c', 0xE8: 'e', 0xE9: 'e',
    0xEA: 'e', 0xEB: 'e', 0xEC: 'i', 0xED: 'i', 0xEE: 'i', 0xEF: 'i',
    0xF1: 'n', 0xF2: 'o', 0xF3: 'o', 0xF4: 'o', 0xF5: 'o', 0xF6: 'o',
    0xF8: 'o', 0xF9: 'u', 0xFA: 'u', 0xFB: 'u', 0xFC: 'u', 0xFD: 'y',
    0xFF: 'y', 0x130: 'I',
    // Latin Extended-A (U+0100..U+017F).
    0x100: 'A', 0x101: 'a', 0x102: 'A', 0x103: 'a', 0x104: 'A', 0x105: 'a',
    0x106: 'C', 0x107: 'c', 0x108: 'C', 0x109: 'c', 0x10A: 'C', 0x10B: 'c',
    0x10C: 'C', 0x10D: 'c', 0x10E: 'D', 0x10F: 'd', 0x110: 'D', 0x111: 'd',
    0x112: 'E', 0x113: 'e', 0x114: 'E', 0x115: 'e', 0x116: 'E', 0x117: 'e',
    0x118: 'E', 0x119: 'e', 0x11A: 'E', 0x11B: 'e', 0x11C: 'G', 0x11D: 'g',
    0x11E: 'G', 0x11F: 'g', 0x120: 'G', 0x121: 'g', 0x122: 'G', 0x123: 'g',
    0x124: 'H', 0x125: 'h', 0x126: 'H', 0x127: 'h', 0x128: 'I', 0x129: 'i',
    0x12A: 'I', 0x12B: 'i', 0x12C: 'I', 0x12D: 'i', 0x12E: 'I', 0x12F: 'i',
    0x134: 'J', 0x135: 'j', 0x136: 'K', 0x137: 'k', 0x139: 'L', 0x13A: 'l',
    0x13B: 'L', 0x13C: 'l', 0x13D: 'L', 0x13E: 'l', 0x143: 'N', 0x144: 'n',
    0x145: 'N', 0x146: 'n', 0x147: 'N', 0x148: 'n', 0x14C: 'O', 0x14D: 'o',
    0x14E: 'O', 0x14F: 'o', 0x150: 'O', 0x151: 'o', 0x154: 'R', 0x155: 'r',
    0x156: 'R', 0x157: 'r', 0x158: 'R', 0x159: 'r', 0x15A: 'S', 0x15B: 's',
    0x15C: 'S', 0x15D: 's', 0x15E: 'S', 0x15F: 's', 0x160: 'S', 0x161: 's',
    0x162: 'T', 0x163: 't', 0x164: 'T', 0x165: 't', 0x166: 'T', 0x167: 't',
    0x168: 'U', 0x169: 'u', 0x16A: 'U', 0x16B: 'u', 0x16C: 'U', 0x16D: 'u',
    0x16E: 'U', 0x16F: 'u', 0x170: 'U', 0x171: 'u', 0x172: 'U', 0x173: 'u',
    0x174: 'W', 0x175: 'w', 0x176: 'Y', 0x177: 'y', 0x178: 'Y', 0x179: 'Z',
    0x17A: 'z', 0x17B: 'Z', 0x17C: 'z', 0x17D: 'Z', 0x17E: 'z',
  };
  return accents[code] ?? String.fromCharCode(code);
}

/// One `[start, end)` range in a string, mirroring upstream `IMatch`.
class MonacoCommandMatch {
  const MonacoCommandMatch(this.start, this.end);

  final int start;
  final int end;

  @override
  bool operator ==(Object other) =>
      other is MonacoCommandMatch && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'MonacoCommandMatch($start, $end)';
}

/// Matches [filter] when it occurs contiguously in [text].
///
/// Port of upstream `matchesBaseContiguousSubString`: the whole filter must be
/// one substring. Upstream's empty result for an empty filter is an empty list.
List<MonacoCommandMatch>? matchesBaseContiguousSubString(
  String filter,
  String text,
) {
  if (filter.isEmpty) return const <MonacoCommandMatch>[];
  if (filter.length > text.length) return null;
  final String normalizedFilter = normalizeToBase(filter);
  final String normalizedText = normalizeToBase(text);
  final int index = normalizedText.indexOf(normalizedFilter);
  if (index < 0) return null;
  return <MonacoCommandMatch>[MonacoCommandMatch(index, index + filter.length)];
}

const Set<int> _wordSeparators = <int>{
  0x28, // (
  0x29, // )
  0x5B, // [
  0x5D, // ]
  0x7B, // {
  0x7D, // }
  0x3C, // <
  0x3E, // >
  0x60, // `
  0x27, // '
  0x22, // "
  0x2D, // -
  0x2F, // /
  0x3B, // ;
  0x3A, // :
  0x2C, // ,
  0x2E, // .
  0x3F, // ?
  0x21, // !
};

bool _isWhitespace(int code) =>
    code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D;

bool _isWordSeparator(int code) =>
    _isWhitespace(code) || _wordSeparators.contains(code);

bool _charactersMatch(int a, int b) =>
    a == b || (_isWordSeparator(a) && _isWordSeparator(b));

int _nextWord(String text, int start) {
  for (int i = start; i < text.length; i++) {
    if (_isWordSeparator(text.codeUnitAt(i)) ||
        (i > 0 && _isWordSeparator(text.codeUnitAt(i - 1)))) {
      return i;
    }
  }
  return text.length;
}

List<MonacoCommandMatch> _join(
  MonacoCommandMatch head,
  List<MonacoCommandMatch> tail,
) {
  if (tail.isEmpty) return <MonacoCommandMatch>[head];
  if (head.end == tail.first.start) {
    tail[0] = MonacoCommandMatch(head.start, tail.first.end);
  } else {
    tail.insert(0, head);
  }
  return tail;
}

/// Matches [filter] as a word sequence in [text], mirroring upstream
/// `matchesWords`.
///
/// Characters of the filter must appear in order; word separators are treated
/// as an equivalence class (so `editor action` matches `EditorAction`) and
/// with `contiguous: false` word boundaries may be skipped.
List<MonacoCommandMatch>? matchesWords(
  String filter,
  String target, {
  bool contiguous = false,
}) {
  if (target.isEmpty) return null;
  filter = normalizeToBase(filter);
  target = normalizeToBase(target);
  int targetIndex = 0;
  List<MonacoCommandMatch>? result;
  while (targetIndex < target.length) {
    final Map<int, List<MonacoCommandMatch>?> memo =
        <int, List<MonacoCommandMatch>?>{};
    result = _matchesWords(filter, target, 0, targetIndex, contiguous, memo);
    if (result != null) break;
    targetIndex = _nextWord(target, targetIndex + 1);
  }
  return result;
}

List<MonacoCommandMatch>? _matchesWords(
  String word,
  String target,
  int wordIndex,
  int targetIndex,
  bool contiguous,
  Map<int, List<MonacoCommandMatch>?> memo,
) {
  if (wordIndex == word.length) return <MonacoCommandMatch>[];
  if (targetIndex >= target.length) return null;

  final int memoKey = wordIndex * (target.length + 1) + targetIndex;
  if (memo.containsKey(memoKey)) {
    final List<MonacoCommandMatch>? cached = memo[memoKey];
    return cached == null
        ? null
        : <MonacoCommandMatch>[
            for (final MonacoCommandMatch match in cached)
              MonacoCommandMatch(match.start, match.end),
          ];
  }

  final List<MonacoCommandMatch>? computed = _matchesWordsCompute(
    word,
    target,
    wordIndex,
    targetIndex,
    contiguous,
    memo,
  );
  memo[memoKey] = computed == null
      ? null
      : <MonacoCommandMatch>[
          for (final MonacoCommandMatch match in computed)
            MonacoCommandMatch(match.start, match.end),
        ];
  return computed;
}

List<MonacoCommandMatch>? _matchesWordsCompute(
  String word,
  String target,
  int wordIndex,
  int targetIndex,
  bool contiguous,
  Map<int, List<MonacoCommandMatch>?> memo,
) {
  if (!_charactersMatch(
    word.codeUnitAt(wordIndex),
    target.codeUnitAt(targetIndex),
  )) {
    return null;
  }

  List<MonacoCommandMatch>? result;
  int nextWordIndex = targetIndex + 1;
  result = _matchesWords(
    word,
    target,
    wordIndex + 1,
    nextWordIndex,
    contiguous,
    memo,
  );
  if (!contiguous) {
    while (result == null &&
        (nextWordIndex = _nextWord(target, nextWordIndex)) < target.length) {
      result = _matchesWords(
        word,
        target,
        wordIndex + 1,
        nextWordIndex,
        contiguous,
        memo,
      );
      nextWordIndex++;
    }
  }
  if (result == null) return null;

  // The characters only differ when both are word separators; that match is
  // not rendered as a highlight (upstream returns the tail unchanged).
  if (word.codeUnitAt(wordIndex) != target.codeUnitAt(targetIndex)) {
    return result;
  }
  return _join(MonacoCommandMatch(targetIndex, targetIndex + 1), result);
}

/// All highlight ranges for the whitespace separated [terms] in [text].
///
/// Ranges are merged so adjacent/overlapping matches render as one highlight.
/// Both [terms] and [text] are folded by the caller (lower case), matching how
/// upstream applies its filters to the picker value and the command label.
List<MonacoCommandMatch> commandHighlightRanges(
  Iterable<String> terms,
  String text,
) {
  final List<MonacoCommandMatch> matches = <MonacoCommandMatch>[];
  for (final String term in terms) {
    if (term.isEmpty) continue;
    // The port's search also matches aliases/category/id; those are not
    // rendered on the label, so a term may legitimately have no label match
    // and simply contributes no highlight.
    matches.addAll(
      matchesBaseContiguousSubString(term, text) ??
          matchesWords(term, text) ??
          const <MonacoCommandMatch>[],
    );
  }
  if (matches.isEmpty) return const <MonacoCommandMatch>[];
  matches.sort((MonacoCommandMatch a, MonacoCommandMatch b) {
    if (a.start != b.start) return a.start.compareTo(b.start);
    return a.end.compareTo(b.end);
  });
  final List<MonacoCommandMatch> merged = <MonacoCommandMatch>[];
  for (final MonacoCommandMatch match in matches) {
    if (merged.isNotEmpty && match.start <= merged.last.end) {
      merged[merged.length - 1] = MonacoCommandMatch(
        merged.last.start,
        math.max(merged.last.end, match.end),
      );
    } else {
      merged.add(match);
    }
  }
  return merged;
}
