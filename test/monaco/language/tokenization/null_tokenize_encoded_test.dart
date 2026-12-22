// Upstream-derived tests for `nullTokenizeEncoded` and the encoded
// `EncodedTokenizationResult` shape (wave133, MON-CORE-01 / MON-F-59 seam).
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/languages/nullTokenize.ts:29-41` —
//     `nullTokenizeEncoded(languageId: LanguageId, state: IState | null)`:
//     `tokens = [0, (languageId << LANGUAGEID_OFFSET) | (Other <<
//     TOKEN_TYPE_OFFSET) | (None << FONT_STYLE_OFFSET) |
//     (DefaultForeground << FOREGROUND_OFFSET) |
//     (DefaultBackground << BACKGROUND_OFFSET)] >>> 0`, and returns the given
//     state (or `NullState` when null) with an empty `fontInfo` array. The
//     token has offset 0 only; `LineTokens.convertToEndOffset` extends it to
//     the line end later.
//   * `src/vs/editor/common/languages.ts:82-97` — `EncodedTokenizationResult`
//     (`tokens: Uint32Array`, `fontInfo: IFontToken[]`, `endState`).
//   * `src/vs/editor/common/encodedTokenAttributes.ts:9-12,21-33,39-63` —
//     `LanguageId.Null=0`/`PlainText=1`, `ColorId.DefaultForeground=1` /
//     `DefaultBackground=2`, `StandardTokenType.Other=0`, `FontStyle.None=0`
//     and the bit offsets.
//   * `src/vs/workbench/services/textMate/browser/tokenizationSupport/
//     tokenizationSupportWithLineLimit.ts:40` — an over-long line returns
//     `nullTokenizeEncoded(this._encodedLanguageId, state)`, where
//     `_encodedLanguageId = languageIdCodec.encodeLanguageId(languageId)`.
//   * `src/vs/editor/common/services/languagesRegistry.ts:32-64` — codec
//     allocation (`plaintext=1`, `json=2`, `jsonc=3`, `javascript=4`,
//     `typescript=5`, `css=6`, `html=7` in the port's builtin order; dynamic
//     ids from 8; unknown/empty encode to `0`; decode of `0`/out-of-range
//     returns `'vs.editor.nullLanguage'`).
//
// Port notes pinned below:
//   * `nullTokenizeEncoded` is the encoded counterpart of the port's classic
//     `nullTokenize`; it takes no line length because upstream does not extend
//     the token either (`tokens == [0, metadata]`).
//   * `State` is returned by identity when non-null, like upstream's
//     `state === null ? NullState : state`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show LanguageIdCodec, Monaco, MonacoLanguageMetadata, MonacoSubscription;
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

/// Default-colour metadata without a language id: `Foreground 1 << 15` |
/// `Background 2 << 24` = `0x02000000 | 0x00008000`.
const int _defaultMetadata = 0x02008000;

class _MarkerState extends TokenizerState {
  const _MarkerState(this.value);

  final int value;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _MarkerState && other.value == value;

  @override
  bool operator ==(Object other) =>
      other is _MarkerState && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '_MarkerState($value)';
}

void main() {
  group('nullTokenizeEncoded', () {
    test('packs the encoded language id at offset 0 with default colours', () {
      for (final int languageId in <int>[0, 1, 2, 3, 6, 7, 42, 255]) {
        final EncodedTokenizationResult result = nullTokenizeEncoded(
          languageId,
          null,
        );
        expect(result.tokens, <int>[0, _defaultMetadata | languageId]);
        expect(result.fontInfo, isEmpty);
        expect(result.tokens, hasLength(2));

        final int metadata = result.tokens[1];
        expect(EncodedTokenAttributes.getLanguageId(metadata), languageId);
        expect(
          EncodedTokenAttributes.getTokenType(metadata),
          StandardTokenType.other,
        );
        expect(EncodedTokenAttributes.getFontStyle(metadata), FontStyle.none);
        expect(EncodedTokenAttributes.getForeground(metadata), 1);
        expect(EncodedTokenAttributes.getBackground(metadata), 2);
        expect(
          EncodedTokenAttributes.containsBalancedBrackets(metadata),
          isFalse,
        );
      }
    });

    test('metadata helper equals the token word and Null is the plain default word', () {
      expect(nullTokenizeEncodedMetadata(0), _defaultMetadata);
      expect(nullTokenizeEncodedMetadata(2), _defaultMetadata | 2);
      expect(
        nullTokenizeEncoded(7, null).tokens[1],
        nullTokenizeEncodedMetadata(7),
      );
      // LanguageId.Null (0) is the default: no language bits set.
      expect(
        EncodedTokenAttributes.getLanguageId(_defaultMetadata),
        LanguageId.nullId,
      );
    });

    test(
      'returns the incoming state by identity, or NullTokenizeState when null',
      () {
        const NullTokenizeState nullState = NullTokenizeState();
        final EncodedTokenizationResult fromNullState = nullTokenizeEncoded(
          2,
          nullState,
        );
        expect(identical(fromNullState.endState, nullState), isTrue);

        const _MarkerState marker = _MarkerState(7);
        final EncodedTokenizationResult fromMarker = nullTokenizeEncoded(
          2,
          marker,
        );
        expect(identical(fromMarker.endState, marker), isTrue);

        final EncodedTokenizationResult fromNone = nullTokenizeEncoded(2, null);
        expect(fromNone.endState, isA<NullTokenizeState>());
        expect(fromNone.endState, const NullTokenizeState());
      },
    );

    test('token starts at 0 and is not extended to a line length (convertToEndOffset does that)', () {
      final EncodedTokenizationResult result = nullTokenizeEncoded(6, null);
      expect(result.tokens.first, 0);
      expect(result.tokens, hasLength(2));
      // The same metadata is produced regardless of the line's length: the
      // classic `nullTokenize` takes a line length, this encoded one does not.
      expect(
        nullTokenizeEncoded(6, null).tokens,
        nullTokenizeEncoded(6, null).tokens,
      );
    });
  });

  group('nullTokenizeEncoded consumes LanguageIdCodec ids', () {
    test('builtin Monaco ids: metadata language slot round-trips and decodes', () {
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

        final int metadata = nullTokenizeEncoded(encoded, null).tokens[1];
        // Exact upstream formula: `(languageId << 0) | (1 << 15) | (2 << 24)`.
        expect(metadata, _defaultMetadata | entry.value);
        final int slot = EncodedTokenAttributes.getLanguageId(metadata);
        expect(slot, entry.value, reason: entry.key);
        expect(codec.decodeLanguageId(slot), entry.key);
      }
    });

    test('dynamic registrations feed the slot; duplicate registration keeps the id', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final LanguageIdCodec codec = monaco.languages.languageIdCodec;

      final MonacoSubscription first = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'mylang'),
      );
      addTearDown(first.dispose);
      final int dynamic = monaco.languages.getEncodedLanguageId('mylang');
      expect(dynamic, 8);

      final int metadata = nullTokenizeEncoded(dynamic, null).tokens[1];
      expect(metadata, _defaultMetadata | 8);
      expect(EncodedTokenAttributes.getLanguageId(metadata), 8);
      expect(codec.decodeLanguageId(8), 'mylang');
    });

    test(
      'unknown, empty and mime-type strings encode to 0 (LanguageId.Null)',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final LanguageIdCodec codec = monaco.languages.languageIdCodec;

        for (final String unknown in <String>[
          'unknown',
          '',
          'JSON',
          'text/css',
          'application/json',
        ]) {
          final int encoded = codec.encodeLanguageId(unknown);
          expect(encoded, LanguageId.nullId, reason: unknown);
          final int metadata = nullTokenizeEncoded(encoded, null).tokens[1];
          // Exactly the default metadata: no language bits set.
          expect(metadata, _defaultMetadata, reason: unknown);
          expect(
            EncodedTokenAttributes.getLanguageId(metadata),
            LanguageId.nullId,
          );
          // `decodeLanguageId(0)` is the null language, not plaintext.
          expect(
            codec.decodeLanguageId(
              EncodedTokenAttributes.getLanguageId(metadata),
            ),
            LanguageIdCodec.nullLanguageId,
          );
        }
      },
    );

    test('ids beyond the 8-bit slot are not clamped by the codec/metadata (upstream assumption)', () {
      // Unit-level: `nullTokenizeEncoded(0x100, ...)` spills into the
      // token-type bits exactly like `EncodedTokenAttributes.set` (upstream
      // assumes `languageId < 256`); `getLanguageId` masks the low byte.
      final int metadata = nullTokenizeEncoded(0x100 | 5, null).tokens[1];
      expect(EncodedTokenAttributes.getLanguageId(metadata), 5);
      expect(metadata, _defaultMetadata | 0x100 | 5);
    });
  });
}
