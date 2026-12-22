// Upstream-derived tests for the wave130 MON-CORE-01 gap:
// `monaco.languages.getEncodedLanguageId` and the `LanguageIdCodec` numeric
// language-id table.
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/services/languagesRegistry.ts:19,32-64`
//     `NULL_LANGUAGE_ID = 'vs.editor.nullLanguage'` and `LanguageIdCodec`:
//     the constructor `_register`s the null language as `LanguageId.Null` and
//     `PLAINTEXT_LANGUAGE_ID` as `LanguageId.PlainText` and sets
//     `_nextLanguageId = 2`; `register(language)` returns early when the id is
//     already mapped and otherwise allocates `_nextLanguageId++`;
//     `encodeLanguageId` is `map.get(languageId) || LanguageId.Null`;
//     `decodeLanguageId` is `list[languageId] || NULL_LANGUAGE_ID`.
//   * `src/vs/editor/common/encodedTokenAttributes.ts:9-12`
//     `LanguageId.Null = 0`, `LanguageId.PlainText = 1` (8-bit encoded token
//     language slot; `standaloneLanguages.ts:302`, `monaco.d.ts:6728,7254`).
//   * `src/vs/editor/common/services/languagesRegistry.ts:86,111-120,154-161`
//     `LanguagesRegistry` creates one `LanguageIdCodec` in its constructor and
//     `_registerLanguage` calls `languageIdCodec.register(langId)` only when
//     the id is newly resolved. `_initializeFromRegistry` clears `_languages`
//     (and rebuilds it from the contribution list) but never clears the
//     codec, so numbers are append-only: stable across rebuilds, not recycled
//     after a dynamic registration is disposed, and reused when the same id
//     is registered again.
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:49-52`
//     `getEncodedLanguageId(languageId)` =
//     `StandaloneServices.get(ILanguageService).languageIdCodec
//     .encodeLanguageId(languageId)`; public in `monaco.d.ts:6665` and wired
//     into the `monaco.languages` namespace at `standaloneLanguages.ts:770`.
//   * `src/vs/editor/common/services/languageService.ts:35-42`
//     `ILanguageService.languageIdCodec` is the registry's codec.
//   * `src/vs/editor/common/services/languagesRegistry.ts:154-210`
//     `_registerLanguage`/`_mergeLanguage`: duplicate-id contributions merge
//     into the existing
//     resolved language, so they allocate no new codec number.
//
// Port notes pinned below:
//   * Built-in allocation follows the port's `builtinLanguageMetadata`
//     first-appearance order (`plaintext`=1 is the seeded entry, `json`=2,
//     `jsonc`=3, `javascript`=4, `typescript`=5, `css`=6, `html`=7). The
//     appended `jsonc`/`json` TS-package extras are duplicate contributions
//     and allocate nothing; `0` is the null-language seed.
//   * Each `Monaco` facade owns its codec (`StandaloneServices` is global in
//     upstream), so two facades number their dynamic languages independently.
//   * `decodeLanguageId(-1)` / out-of-range indexes return
//     `vs.editor.nullLanguage`: upstream's JS array lookup yields `undefined`
//     and falls back to `NULL_LANGUAGE_ID`; the port adds the explicit bounds
//     check so Dart's list indexing cannot throw or index from the end.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

void main() {
  group('LanguageIdCodec (standalone port of languagesRegistry.ts)', () {
    test('seeds null=0 and plaintext=1; unknown ids encode to 0', () {
      final LanguageIdCodec codec = LanguageIdCodec();

      expect(LanguageIdCodec.nullLanguageId, 'vs.editor.nullLanguage');
      expect(LanguageIdCodec.plaintextLanguageId, 'plaintext');
      expect(LanguageIdCodec.nullEncodedLanguageId, 0);
      expect(LanguageIdCodec.plaintextEncodedLanguageId, 1);

      expect(codec.encodeLanguageId('vs.editor.nullLanguage'), 0);
      expect(codec.encodeLanguageId('plaintext'), 1);
      expect(codec.decodeLanguageId(0), 'vs.editor.nullLanguage');
      expect(codec.decodeLanguageId(1), 'plaintext');

      // `map.get(languageId) || LanguageId.Null`: no plaintext fallback for
      // unknown, empty, differently-cased or alias strings.
      expect(codec.encodeLanguageId('unknown'), 0);
      expect(codec.encodeLanguageId(''), 0);
      expect(codec.encodeLanguageId('Plaintext'), 0);
      expect(codec.encodeLanguageId('text'), 0);
    });

    test('decode falls back to the null language for unallocated numbers', () {
      final LanguageIdCodec codec = LanguageIdCodec();

      expect(codec.decodeLanguageId(2), 'vs.editor.nullLanguage');
      expect(codec.decodeLanguageId(255), 'vs.editor.nullLanguage');
      // JavaScript `list[-1]` is undefined; Dart needs the explicit guard.
      expect(codec.decodeLanguageId(-1), 'vs.editor.nullLanguage');
    });

    test('register allocates 2, 3, ... first-come and ignores duplicates', () {
      final LanguageIdCodec codec = LanguageIdCodec();

      codec.register('first');
      codec.register('second');
      expect(codec.encodeLanguageId('first'), 2);
      expect(codec.encodeLanguageId('second'), 3);
      expect(codec.decodeLanguageId(2), 'first');
      expect(codec.decodeLanguageId(3), 'second');

      // Registering an already mapped id returns early: no number consumed,
      // no mapping changed.
      codec.register('first');
      codec.register('second');
      codec.register('third');
      expect(codec.encodeLanguageId('first'), 2);
      expect(codec.encodeLanguageId('second'), 3);
      expect(codec.encodeLanguageId('third'), 4);
      expect(codec.decodeLanguageId(4), 'third');
    });

    test('registering the seeded ids consumes no number', () {
      final LanguageIdCodec codec = LanguageIdCodec();

      codec.register('plaintext');
      codec.register('vs.editor.nullLanguage');
      expect(codec.encodeLanguageId('plaintext'), 1);
      expect(codec.encodeLanguageId('vs.editor.nullLanguage'), 0);

      codec.register('next');
      expect(codec.encodeLanguageId('next'), 2);
    });

    test('every allocated id round-trips through encode/decode', () {
      final LanguageIdCodec codec = LanguageIdCodec();
      final List<String> ids = <String>['a', 'b', 'c', 'a', 'd'];
      for (final String id in ids) {
        codec.register(id);
      }

      final List<String> unique = <String>[
        'vs.editor.nullLanguage',
        'plaintext',
        'a',
        'b',
        'c',
        'd',
      ];
      final Map<String, int> expected = <String, int>{
        'vs.editor.nullLanguage': 0,
        'plaintext': 1,
        'a': 2,
        'b': 3,
        'c': 4,
        'd': 5,
      };
      for (final String id in unique) {
        final int encoded = codec.encodeLanguageId(id);
        expect(encoded, expected[id], reason: id);
        expect(codec.decodeLanguageId(encoded), id);
      }
      expect(codec.decodeLanguageId(6), 'vs.editor.nullLanguage');
    });
  });

  group('Monaco.languages.getEncodedLanguageId', () {
    late Monaco monaco;

    setUp(() {
      monaco = Monaco();
    });

    tearDown(() {
      monaco.dispose();
    });

    test('built-in language ids follow the contribution order', () {
      // First appearance in `builtinLanguageMetadata` (plaintext, json, jsonc,
      // javascript, typescript, css, html); the duplicate jsonc/json
      // contributions appended for the TS-package extras allocate nothing.
      final Map<String, int> expected = <String, int>{
        'plaintext': 1,
        'json': 2,
        'jsonc': 3,
        'javascript': 4,
        'typescript': 5,
        'css': 6,
        'html': 7,
      };
      for (final MapEntry<String, int> entry in expected.entries) {
        expect(
          monaco.languages.getEncodedLanguageId(entry.key),
          entry.value,
          reason: entry.key,
        );
        expect(
          monaco.languages.languageIdCodec.decodeLanguageId(entry.value),
          entry.key,
        );
      }

      // First-appearance count of the raw contribution list is 7 languages;
      // the codec holds the 0 seed plus those 7 ids.
      final List<String> firstAppearance = <String>[];
      for (final MonacoLanguageMetadata m in monaco.languages.getLanguages()) {
        if (!firstAppearance.contains(m.id)) firstAppearance.add(m.id);
      }
      expect(firstAppearance, expected.keys.toList());
      expect(
        monaco.languages.languageIdCodec.decodeLanguageId(8),
        LanguageIdCodec.nullLanguageId,
      );
    });

    test(
      'unknown ids, aliases, mime types and null language are not encoded',
      () {
        expect(monaco.languages.getEncodedLanguageId('unknown'), 0);
        expect(monaco.languages.getEncodedLanguageId(''), 0);
        // Exact language ids only: aliases (`JSON`, `js`, `Plain Text`) and
        // mime types (`text/typescript`, `application/json`) are not ids.
        expect(monaco.languages.getEncodedLanguageId('JSON'), 0);
        expect(monaco.languages.getEncodedLanguageId('js'), 0);
        expect(monaco.languages.getEncodedLanguageId('Plain Text'), 0);
        expect(monaco.languages.getEncodedLanguageId('text/typescript'), 0);
        expect(monaco.languages.getEncodedLanguageId('application/json'), 0);

        // The null language is only a codec seed: upstream
        // `LanguageIdCodec` registers it in the table, not in
        // `LanguagesRegistry._languages`.
        expect(
          monaco.languages.getEncodedLanguageId('vs.editor.nullLanguage'),
          0,
        );
        expect(
          monaco.languages.isRegisteredLanguageId('vs.editor.nullLanguage'),
          isFalse,
        );
        expect(
          monaco.languages.getRegisteredLanguageIds(),
          isNot(contains('vs.editor.nullLanguage')),
        );
      },
    );

    test(
      'dynamic registrations get the next ids; duplicate ids reuse them',
      () {
        final MonacoSubscription first = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'mylang'),
        );
        expect(monaco.languages.getEncodedLanguageId('mylang'), 8);

        final MonacoSubscription second = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'otherlang'),
        );
        expect(monaco.languages.getEncodedLanguageId('otherlang'), 9);
        expect(monaco.languages.languageIdCodec.decodeLanguageId(8), 'mylang');
        expect(
          monaco.languages.languageIdCodec.decodeLanguageId(9),
          'otherlang',
        );

        // Registering a second contribution for the same id merges into the
        // existing resolved language (`_mergeLanguage`): no new number.
        final MonacoSubscription duplicate = monaco.languages.register(
          const MonacoLanguageMetadata(
            id: 'mylang',
            extensions: <String>['.ml'],
          ),
        );
        expect(monaco.languages.getEncodedLanguageId('mylang'), 8);
        expect(monaco.languages.getEncodedLanguageId('otherlang'), 9);

        // Registering an id that already exists as a built-in (even with new
        // metadata) keeps the built-in number.
        final MonacoSubscription jsonAgain = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'json', extensions: <String>['.j2']),
        );
        expect(monaco.languages.getEncodedLanguageId('json'), 2);

        // The next brand-new id is still the next unused number.
        final MonacoSubscription third = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'thirdlang'),
        );
        expect(monaco.languages.getEncodedLanguageId('thirdlang'), 10);
        expect(
          monaco.languages.languageIdCodec.decodeLanguageId(10),
          'thirdlang',
        );

        first.dispose();
        second.dispose();
        duplicate.dispose();
        jsonAgain.dispose();
        third.dispose();
      },
    );

    test(
      'disposing a dynamic language keeps its id; re-registering reuses it',
      () {
        final MonacoSubscription gone = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'gone'),
        );
        expect(monaco.languages.getEncodedLanguageId('gone'), 8);
        gone.dispose();

        // The codec never unregisters (upstream `LanguageIdCodec` has no
        // removal): the disposed language still encodes/decodes to 8.
        expect(monaco.languages.getEncodedLanguageId('gone'), 8);
        expect(monaco.languages.languageIdCodec.decodeLanguageId(8), 'gone');
        expect(monaco.languages.isRegisteredLanguageId('gone'), isFalse);

        // A language registered after the disposal gets the next number, not 8.
        final MonacoSubscription after = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'after'),
        );
        expect(monaco.languages.getEncodedLanguageId('after'), 9);

        // Re-registering the disposed id reuses its original number.
        final MonacoSubscription goneAgain = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'gone'),
        );
        expect(monaco.languages.getEncodedLanguageId('gone'), 8);
        expect(monaco.languages.isRegisteredLanguageId('gone'), isTrue);

        // And a further new id gets 10: no number was recycled or shifted.
        final MonacoSubscription later = monaco.languages.register(
          const MonacoLanguageMetadata(id: 'later'),
        );
        expect(monaco.languages.getEncodedLanguageId('later'), 10);

        after.dispose();
        goneAgain.dispose();
        later.dispose();
      },
    );

    test('languageIdCodec is the table getEncodedLanguageId reads', () {
      final LanguageIdCodec codec = monaco.languages.languageIdCodec;
      expect(codec.encodeLanguageId('json'), 2);
      expect(codec.encodeLanguageId('html'), 7);
      expect(codec.decodeLanguageId(3), 'jsonc');
      expect(
        monaco.languages.getEncodedLanguageId('json'),
        codec.encodeLanguageId('json'),
      );

      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'viaCodec'),
      );
      expect(codec.encodeLanguageId('viaCodec'), 8);
      expect(monaco.languages.getEncodedLanguageId('viaCodec'), 8);
      subscription.dispose();
    });

    test('per-facade codec tables are independent', () {
      final Monaco other = Monaco();
      addTearDown(other.dispose);

      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'shared-name'),
      );
      expect(monaco.languages.getEncodedLanguageId('shared-name'), 8);
      expect(other.languages.getEncodedLanguageId('shared-name'), 0);

      // Both facades seed the same built-in ids, and the second facade
      // allocates its own dynamic ids from 8.
      expect(other.languages.getEncodedLanguageId('plaintext'), 1);
      expect(other.languages.getEncodedLanguageId('html'), 7);
      expect(
        other.languages.languageIdCodec.decodeLanguageId(8),
        LanguageIdCodec.nullLanguageId,
      );
      final MonacoSubscription otherRegistration = other.languages.register(
        const MonacoLanguageMetadata(id: 'shared-name'),
      );
      expect(other.languages.getEncodedLanguageId('shared-name'), 8);
      expect(
        other.languages.languageIdCodec.decodeLanguageId(8),
        'shared-name',
      );

      subscription.dispose();
      otherRegistration.dispose();
    });

    test('a registry constructed directly allocates from its definitions', () {
      final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
        <MonacoLanguageMetadata>[
          const MonacoLanguageMetadata(id: 'first'),
          const MonacoLanguageMetadata(id: 'second'),
          const MonacoLanguageMetadata(id: 'first'),
        ],
      );

      // Built-in seeds are always present even when no built-in definition
      // is contributed.
      expect(registry.getEncodedLanguageId('plaintext'), 1);
      expect(registry.getEncodedLanguageId('vs.editor.nullLanguage'), 0);
      expect(registry.getEncodedLanguageId('first'), 2);
      expect(registry.getEncodedLanguageId('second'), 3);
      expect(registry.languageIdCodec.decodeLanguageId(2), 'first');
      expect(registry.languageIdCodec.decodeLanguageId(3), 'second');
      expect(
        registry.languageIdCodec.decodeLanguageId(4),
        LanguageIdCodec.nullLanguageId,
      );

      final MonacoSubscription third = registry.register(
        const MonacoLanguageMetadata(id: 'third'),
      );
      expect(registry.getEncodedLanguageId('third'), 4);
      expect(registry.languageIdCodec.decodeLanguageId(4), 'third');
      third.dispose();
      expect(registry.getEncodedLanguageId('third'), 4);
    });
  });
}
