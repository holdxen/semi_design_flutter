// `editor.suggest.matchOnWordStartOnly` (`editorOptions.ts:827`, default `true`):
// upstream passes `firstMatchCanBeWeak: !matchOnWordStartOnly` to `fuzzyScore`
// (`suggestModel.ts:621`; `filters.ts:686-691`): with the option on the first
// typed character must match at a word start (`c` matches `Console` but not
// `description`); with it off the first match may be weak, so more candidates
// match. This pins the port's scorer toggle and option plumbing.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/language/fuzzy_match.dart';

void main() {
  group('fuzzyMatchScore', () {
    test('default rejects a first match inside a word', () {
      // `a` only matches the final letter of `beta` — inside the word.
      expect(fuzzyMatchScore('a', 'beta'), isNull);
      // `c` matches the word start of `Console`.
      expect(fuzzyMatchScore('c', 'Console'), isNotNull);
      // Later characters may still match inside a word: `fb` matches `fooBar`.
      expect(fuzzyMatchScore('fb', 'fooBar'), isNotNull);
    });

    test('matchOnWordStartOnly: false allows a weak first match', () {
      // Upstream `firstMatchCanBeWeak: true` — `a` now matches `beta`.
      expect(
        fuzzyMatchScore('a', 'beta', matchOnWordStartOnly: false),
        isNotNull,
      );
      expect(
        fuzzyMatchScore('a', 'beta', matchOnWordStartOnly: false),
        isNotNull,
      );
      // The option does not weaken word-start matches.
      expect(
        fuzzyMatchScore('c', 'Console', matchOnWordStartOnly: false),
        isNotNull,
      );
    });

    test('an empty pattern still matches with either option', () {
      expect(fuzzyMatchScore('', 'anything'), 0);
      expect(
        fuzzyMatchScore('', 'anything', matchOnWordStartOnly: false),
        0,
      );
    });
  });

  group('option plumbing', () {
    test('defaults to true and round-trips through optionValue', () {
      expect(MonacoSuggestOptions().matchOnWordStartOnly, isTrue);
      expect(
        (MonacoEditorOptions().optionValue('suggest') as Map<String, Object?>)['matchOnWordStartOnly'],
        true,
      );
    });

    test('copyWith and == honour the flag', () {
      const MonacoSuggestOptions base = MonacoSuggestOptions();
      final MonacoSuggestOptions off = base.copyWith(matchOnWordStartOnly: false);
      expect(off.matchOnWordStartOnly, isFalse);
      expect(off, isNot(base));
      expect(base, isNot(off));
      expect(base.hashCode, isNot(off.hashCode));
    });
  });
}
