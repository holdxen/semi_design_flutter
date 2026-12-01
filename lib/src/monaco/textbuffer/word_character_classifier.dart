// Port of vscode `src/vs/editor/common/core/wordCharacterClassifier.ts` (the
// non-Intl subset) plus the `strings` helpers search needs.
//
// `WordCharacterClassifier` answers one question: "is this character a word
// separator, whitespace, or a regular character?" The TS version also carries
// Intl.Segmenter data for CJK word breaking; that is deliberately skipped —
// v2's first pass only needs the classifier for whole-word search, and the
// segmenter is an optimisation for a feature that does not exist yet.


/// 1:1: `export const enum WordCharacterClass`.
abstract final class WordCharacterClass {
  static const int regular = 0;
  static const int whitespace = 1;
  static const int wordSeparator = 2;
}

/// 1:1: `export class WordCharacterClassifier`.
class WordCharacterClassifier {
  WordCharacterClassifier(String wordSeparators) {
    for (int i = 0; i < wordSeparators.length; i++) {
      _classifier[wordSeparators.codeUnitAt(i)] = WordCharacterClass.wordSeparator;
    }
    _classifier[0x20] = WordCharacterClass.whitespace; // space
    _classifier[0x09] = WordCharacterClass.whitespace; // tab
  }

  /// Sparse char → class overrides; anything absent is [regular].
  final Map<int, int> _classifier = <int, int>{};

  /// 1:1: `get(charCode)` — inherited from `CharacterClassifier`.
  int get(int charCode) => _classifier[charCode] ?? WordCharacterClass.regular;

  /// 1:1: `set(charCode, value)`.
  void set(int charCode, int value) => _classifier[charCode] = value;
}

/// 1:1: `getMapForWordSeparators(wordSeparators, intlSegmenterLocales)`.
///
/// The TS version memoises by `separators/locales`; the port keeps the cache
/// keyed by separators alone (no locales yet).
final Map<String, WordCharacterClassifier> _classifierCache =
    <String, WordCharacterClassifier>{};

WordCharacterClassifier getMapForWordSeparators(String wordSeparators,
    [List<String> intlSegmenterLocales = const <String>[]]) {
  final String key = '$wordSeparators/${intlSegmenterLocales.join(',')}';
  return _classifierCache.putIfAbsent(
      key, () => WordCharacterClassifier(wordSeparators));
}

/// 1:1: `USUAL_WORD_SEPARATORS` from `wordHelper.ts`.
const String usualWordSeparators = '`~!@#\$%^&*()-=+[{]}\\|;:\'",.<>/?';
