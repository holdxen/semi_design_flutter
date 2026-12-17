// Upstream: `src/vs/editor/test/common/core/characterClassifier.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Upstream tests the generic `CharacterClassifier<number>` (default value 0).
// This port has no standalone generic class; `WordCharacterClassifier` is the
// `CharacterClassifier` subclass (see its file-level comment: "1:1
// `get(charCode)` — inherited from `CharacterClassifier`") and uses the same
// sparse `get`/`set` contract with `0` (`WordCharacterClass.regular`) as the
// default. Constructing it with no word separators therefore yields exactly the
// generic classifier's observable behaviour, and all upstream assertions are
// ported 1:1.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/word_character_classifier.dart';

void main() {
  // Upstream `CharCode.a` / `.b` / `.z` are 97 / 98 / 122.
  const int charCodeA = 0x61;
  const int charCodeB = 0x62;
  const int charCodeZ = 0x7A;

  group('CharacterClassifier (upstream common/core/characterClassifier.test.ts)',
      () {
    test('works', () {
      final WordCharacterClassifier classifier =
          WordCharacterClassifier('');

      expect(classifier.get(-1), 0);
      expect(classifier.get(0), 0);
      expect(classifier.get(charCodeA), 0);
      expect(classifier.get(charCodeB), 0);
      expect(classifier.get(charCodeZ), 0);
      expect(classifier.get(255), 0);
      expect(classifier.get(1000), 0);
      expect(classifier.get(2000), 0);

      classifier.set(charCodeA, 1);
      classifier.set(charCodeZ, 2);
      classifier.set(1000, 3);

      expect(classifier.get(-1), 0);
      expect(classifier.get(0), 0);
      expect(classifier.get(charCodeA), 1);
      expect(classifier.get(charCodeB), 0);
      expect(classifier.get(charCodeZ), 2);
      expect(classifier.get(255), 0);
      expect(classifier.get(1000), 3);
      expect(classifier.get(2000), 0);
    });
  });
}
