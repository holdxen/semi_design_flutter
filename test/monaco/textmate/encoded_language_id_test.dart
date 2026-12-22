// Upstream-derived tests for the 8-bit language-id slot of encoded token
// metadata and the `LanguageIdCodec` → metadata bridge (wave133, MON-CORE-01).
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/encodedTokenAttributes.ts:9-12` — `LanguageId`
//     (`Null = 0`, `PlainText = 1`); `:39-59` — the binary layout, `L` is the
//     8-bit language-id slot at offset 0 and the comment records the
//     `languageId < 256` assumption; `:112-114` — `TokenMetadata.getLanguageId`
//     is `(metadata & LANGUAGEID_MASK) >>> LANGUAGEID_OFFSET`.
//   * vscode-textmate 9.4.0 `src/encodedTokenAttributes.ts` (the module
//     `textmate/encoded_token_attributes.dart` ports, v9.4.0 @faa1ee7b):
//     `EncodedTokenAttributes.getLanguageId` / `set` — `set` takes
//     `languageId: number | 0`, applies it only when non-zero, does NOT clamp
//     or mask, and ends with `>>> 0`.
//   * `src/vs/editor/common/services/languagesRegistry.ts:32-64` —
//     `LanguageIdCodec` seeds `0`/`1`, allocates `_nextLanguageId++` and
//     encodes an unknown/empty string to `0` (`map.get(id) || LanguageId.Null`);
//     decode always falls back to `'vs.editor.nullLanguage'`.
//   * `src/vs/workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:153-166`
//     — `_validateGrammarDefinition` converts `embeddedLanguages`
//     `{scope: language}` to `{scope: codec.encodeLanguageId(language)}`,
//     skipping unregistered targets; `:300-301` — the grammar's
//     `initialLanguage` is `codec.encodeLanguageId(languageId)`.
//
// Port notes pinned below:
//   * `set(languageId: 0)` is the leave-unchanged sentinel upstream; there is
//     no way to overwrite a non-zero slot with `LanguageId.Null` through
//     `set`. A fresh metadata int is already `0`/Null.
//   * Upstream does not clamp the language id. `set(0, languageId: 0x100)`
//     spills into the token-type field (bit 8) while `getLanguageId` masks the
//     result back to the low 8 bits; `LanguageIdCodec` must stay below 256.
//   * `Monaco` owns one codec per facade, seeded `plaintext=1, json=2, jsonc=3,
//     javascript=4, typescript=5, css=6, html=7` in `builtinLanguageMetadata`
//     order; the next dynamic registration gets `8`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show LanguageIdCodec, Monaco, MonacoLanguageMetadata, MonacoSubscription;
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

void main() {
  group('EncodedTokenAttributes language slot', () {
    test('LanguageId constants and slot mask match upstream', () {
      expect(LanguageId.nullId, 0);
      expect(LanguageId.plainText, 1);

      expect(EncodedTokenAttributes.languageIdMask, 0xFF);
      expect(EncodedTokenAttributes.languageIdOffset, 0);

      // The codec's seeds are the same two ids the slot encodes.
      expect(LanguageIdCodec.nullEncodedLanguageId, LanguageId.nullId);
      expect(LanguageIdCodec.plaintextEncodedLanguageId, LanguageId.plainText);

      // The value is the low byte of the packed word.
      expect(
        EncodedTokenAttributes.toBinaryStr(0xFF),
        '00000000000000000000000011111111',
      );
    });

    test('every 1..255 id round-trips without touching the other fields', () {
      for (int id = 1; id <= 255; id++) {
        final int metadata = EncodedTokenAttributes.set(0, languageId: id);
        expect(EncodedTokenAttributes.getLanguageId(metadata), id);
        expect(metadata, id, reason: 'the language slot is bits 0..7');
        expect(
          EncodedTokenAttributes.getTokenType(metadata),
          StandardTokenType.other,
        );
        expect(
          EncodedTokenAttributes.containsBalancedBrackets(metadata),
          isFalse,
        );
        expect(EncodedTokenAttributes.getFontStyle(metadata), FontStyle.none);
        expect(EncodedTokenAttributes.getForeground(metadata), 0);
        expect(EncodedTokenAttributes.getBackground(metadata), 0);
      }
    });

    test('packs alongside token type, bracket bit, font style and colours', () {
      final int styled = EncodedTokenAttributes.set(
        0,
        languageId: 0xA5,
        tokenType: toOptionalTokenType(StandardTokenType.comment),
        containsBalancedBrackets_: true,
        fontStyle: FontStyle.bold | FontStyle.italic,
        foreground: 0x1FF,
        background: 0xFF,
      );

      expect(EncodedTokenAttributes.getLanguageId(styled), 0xA5);
      expect(
        EncodedTokenAttributes.getTokenType(styled),
        StandardTokenType.comment,
      );
      expect(EncodedTokenAttributes.containsBalancedBrackets(styled), isTrue);
      expect(
        EncodedTokenAttributes.getFontStyle(styled),
        FontStyle.bold | FontStyle.italic,
      );
      expect(EncodedTokenAttributes.getForeground(styled), 0x1FF);
      expect(EncodedTokenAttributes.getBackground(styled), 0xFF);
      expect(EncodedTokenAttributes.toBinaryStr(styled).length, 32);

      // Changing only the language keeps every other bit.
      final int relanguaged = EncodedTokenAttributes.set(
        styled,
        languageId: 0x3C,
      );
      expect(EncodedTokenAttributes.getLanguageId(relanguaged), 0x3C);
      expect(
        relanguaged & ~EncodedTokenAttributes.languageIdMask,
        styled & ~EncodedTokenAttributes.languageIdMask,
      );
      expect(
        EncodedTokenAttributes.getTokenType(relanguaged),
        StandardTokenType.comment,
      );
    });

    test(
      'languageId 0 is the leave-unchanged sentinel, not a value to write',
      () {
        final int withLanguage = EncodedTokenAttributes.set(0, languageId: 7);
        expect(
          EncodedTokenAttributes.set(withLanguage, languageId: 0),
          withLanguage,
        );
        expect(
          EncodedTokenAttributes.set(
            withLanguage,
            languageId: LanguageId.nullId,
          ),
          withLanguage,
        );
        // Null is the initial state: a fresh metadata word is already 0.
        expect(EncodedTokenAttributes.getLanguageId(0), LanguageId.nullId);
        expect(EncodedTokenAttributes.set(0, languageId: LanguageId.nullId), 0);
      },
    );

    test(
      'upstream assumes languageId < 256: set does not clamp, getter masks',
      () {
        // `set` ORs the language id without masking (vscode-textmate 9.4.0
        // `EncodedTokenAttributes.set`): 0x100 lands in the token-type field.
        final int overflowed = EncodedTokenAttributes.set(0, languageId: 0x100);
        expect(overflowed, 0x100);
        expect(
          EncodedTokenAttributes.getLanguageId(overflowed),
          LanguageId.nullId,
        );
        expect(
          EncodedTokenAttributes.getTokenType(overflowed),
          StandardTokenType.comment,
        );

        // The getter only reads bits 0..7 of whatever int it is given
        // (`& languageIdMask`).
        expect(EncodedTokenAttributes.getLanguageId(0x100 | 42), 42);
        expect(EncodedTokenAttributes.getLanguageId(0xFFFFFF00 | 0xFE), 0xFE);
      },
    );
  });

  group('LanguageIdCodec feeds the metadata slot', () {
    test(
      'manual codec: known ids round-trip, unknown/empty encode to Null',
      () {
        final LanguageIdCodec codec = LanguageIdCodec();
        codec.register('host');
        codec.register('css');

        for (final String languageId in <String>['plaintext', 'host', 'css']) {
          final int encoded = codec.encodeLanguageId(languageId);
          final int metadata = EncodedTokenAttributes.set(
            0,
            languageId: encoded,
          );
          expect(EncodedTokenAttributes.getLanguageId(metadata), encoded);
          expect(
            codec.decodeLanguageId(
              EncodedTokenAttributes.getLanguageId(metadata),
            ),
            languageId,
          );
        }
        expect(codec.encodeLanguageId('host'), 2);
        expect(codec.encodeLanguageId('css'), 3);

        // `map.get(languageId) || LanguageId.Null`: unknown, empty, differently
        // cased and mime-type strings all encode to 0.
        for (final String unknown in <String>[
          'unknown',
          '',
          'Host',
          'CSS',
          'text/css',
        ]) {
          final int encoded = codec.encodeLanguageId(unknown);
          expect(encoded, LanguageId.nullId, reason: unknown);
          final int metadata = EncodedTokenAttributes.set(
            0,
            languageId: encoded,
          );
          expect(
            EncodedTokenAttributes.getLanguageId(metadata),
            LanguageId.nullId,
          );
          expect(
            codec.decodeLanguageId(
              EncodedTokenAttributes.getLanguageId(metadata),
            ),
            LanguageIdCodec.nullLanguageId,
          );
        }
      },
    );

    test('builtin and dynamic Monaco ids round-trip through the slot', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final LanguageIdCodec codec = monaco.languages.languageIdCodec;

      final Map<String, int> builtins = <String, int>{
        'plaintext': 1,
        'json': 2,
        'jsonc': 3,
        'javascript': 4,
        'typescript': 5,
        'css': 6,
        'html': 7,
      };
      for (final MapEntry<String, int> entry in builtins.entries) {
        final int encoded = monaco.languages.getEncodedLanguageId(entry.key);
        expect(encoded, entry.value, reason: entry.key);
        final int metadata = EncodedTokenAttributes.set(0, languageId: encoded);
        expect(EncodedTokenAttributes.getLanguageId(metadata), entry.value);
        expect(
          codec.decodeLanguageId(
            EncodedTokenAttributes.getLanguageId(metadata),
          ),
          entry.key,
        );
      }

      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'mylang'),
      );
      addTearDown(subscription.dispose);
      final int dynamic = monaco.languages.getEncodedLanguageId('mylang');
      expect(dynamic, 8);
      final int metadata = EncodedTokenAttributes.set(0, languageId: dynamic);
      expect(EncodedTokenAttributes.getLanguageId(metadata), 8);
      expect(
        codec.decodeLanguageId(EncodedTokenAttributes.getLanguageId(metadata)),
        'mylang',
      );

      // Unknown strings get no metadata language at all.
      final int unknown = monaco.languages.getEncodedLanguageId('nope');
      expect(unknown, LanguageId.nullId);
      expect(
        EncodedTokenAttributes.getLanguageId(
          EncodedTokenAttributes.set(0, languageId: unknown),
        ),
        LanguageId.nullId,
      );
    });
  });

  group('encodeTextMateEmbeddedLanguages', () {
    test('encodes registered targets and drops unregistered ones', () {
      final LanguageIdCodec codec = LanguageIdCodec();
      codec.register('host');
      codec.register('css');
      codec.register('javascript');

      final Map<String, int> encoded = encodeTextMateEmbeddedLanguages(
        <String, String>{
          'meta.embedded.css': 'css',
          'meta.embedded.js': 'javascript',
          'meta.embedded.unknown': 'does-not-exist',
          'meta.embedded.empty': '',
        },
        encodeLanguageId: codec.encodeLanguageId,
        isRegisteredLanguageId: (String id) => codec.encodeLanguageId(id) != 0,
      );
      expect(encoded, <String, int>{
        'meta.embedded.css': 3,
        'meta.embedded.js': 4,
      });
    });

    test(
      'without a registration filter every target is encoded (unknown -> 0)',
      () {
        final LanguageIdCodec codec = LanguageIdCodec();
        codec.register('host');
        codec.register('css');

        expect(
          encodeTextMateEmbeddedLanguages(<String, String>{
            'meta.embedded.css': 'css',
            'meta.embedded.unknown': 'does-not-exist',
            'meta.embedded.empty': '',
          }, encodeLanguageId: codec.encodeLanguageId),
          <String, int>{
            'meta.embedded.css': 3,
            'meta.embedded.unknown': 0,
            'meta.embedded.empty': 0,
          },
        );
        expect(
          encodeTextMateEmbeddedLanguages(
            const <String, String>{},
            encodeLanguageId: codec.encodeLanguageId,
          ),
          isEmpty,
        );
      },
    );
  });
}
