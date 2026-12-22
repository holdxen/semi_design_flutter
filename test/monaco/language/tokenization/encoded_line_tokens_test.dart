// Upstream-derived tests for wave138 MON-CORE-01: the editor `LineTokens`
// representation over the encoded metadata stream
// (`common/tokens/lineTokens.ts:55-62,99-247`), `TokenMetadata`'s class name
// helper (`encodedTokenAttributes.ts:125-144`) and the
// `safeTokenize`-style conversion used by encoded consumers.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/tokens/lineTokens.ts:55-62`
//       `LineTokens.convertToEndOffset(tokens, lineTextLength)` — in-place:
//       `tokenCount = tokens.length >>> 1`, `lastTokenIndex = tokenCount - 1`,
//       each pair's offset becomes the next pair's start offset and the last
//       pair's offset becomes `lineTextLength`.
//   * `:61-84` `findIndexInTokensArray` — binary search over end offsets;
//       `endOffset === desiredIndex` returns `mid + 1`; `length <= 2` -> 0.
//   * `:86-93` `defaultTokenMetadata`.
//   * `:99-247` `LineTokens`: `_tokens` holds `[endOffset, metadata, ...]`,
//       `getStartOffset(i)` is 0 for token 0 / previous end otherwise,
//       `getEndOffset(i)` is the pair's offset, `getMetadata(i)` is the word,
//       `getLanguageId` decodes the 8-bit slot through `ILanguageIdCodec`,
//       `getStandardTokenType`/`getForeground` read the packed bits,
//       `getClassName` is `TokenMetadata.getClassNameFromMetadata`.
//   * `src/vs/editor/common/encodedTokenAttributes.ts:125-144`
//       `getClassNameFromMetadata`: `mtk<foreground>` + `mtki` (italic),
//       `mtkb` (bold), `mtku` (underline), `mtks` (strikethrough).
//   * `src/vs/editor/common/model/textModelTokens.ts:426-443` `safeTokenize`:
//       runs `convertToEndOffset(r.tokens, text.length)` on the success / null
//       fallback result. Its end-offset result is what
//       `safeTokenizeEncodedLine` (registry) now returns.
//
// Documented port deviations:
//   * the test decoder is a small [LanguageIdDecoder] (the port's codec lives
//     in the standalone facade and implements that interface);
//   * an empty token list is a no-op (upstream's typed-array store at index
//     -2 is a silent no-op; Dart must not throw on the negative index);
//   * `token length and text length do not match` is reported upstream via
//     `onUnexpectedError` but still constructs; the port constructor stores
//     the list as given, and the renderer/gap/`getTokenText` helpers clamp
//     malformed ranges.
//
// Wave139 ports the model-level encoded store next to this representation
// (`ModelLineEncodedTokens` / `TextModelTokenization` in
// `editor_view/text_model_tokens.dart`; tested in
// `text_model_encoded_tokens_test.dart` and
// `standalone/encoded_model_store_upstream_test.dart`).
// Wave140 ports the `LineTokens` helpers (`inflate`, `sliceAndInflate`,
// `sliceZeroCopy`, `withInserted`, `getTokensInRange`, `getPresentation`,
// `getInlineStyle`, tested in `encoded_line_tokens_helpers_test.dart`).
// Remaining gap: feeding encoded metadata into the typed editor renderer.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

/// Minimal decoder for the metadata's 8-bit language slot.
class _TestLanguageIdDecoder implements LanguageIdDecoder {
  const _TestLanguageIdDecoder();

  @override
  String decodeLanguageId(int languageId) {
    if (languageId == 5) return 'typescript';
    if (languageId == 6) return 'json';
    if (languageId == 0) return 'vs.editor.nullLanguage';
    return 'unknown-$languageId';
  }
}

const _TestLanguageIdDecoder _decoder = _TestLanguageIdDecoder();

/// Packs metadata the way a provider / theme would:
/// `languageId: 5`, `fontStyle: bold | italic`, fg 3, bg 4, string token type.
int _boldItalicString({int languageId = 5}) => EncodedTokenAttributes.set(
  0,
  languageId: languageId,
  tokenType: OptionalStandardTokenType.string,
  fontStyle: FontStyle.bold | FontStyle.italic,
  foreground: 3,
  background: 4,
);

/// `languageId: 6`, `fontStyle: underline | strikethrough`, fg 7, bg 8,
/// comment token type.
int _underlinedComment({int languageId = 6}) => EncodedTokenAttributes.set(
  0,
  languageId: languageId,
  tokenType: OptionalStandardTokenType.comment,
  fontStyle: FontStyle.underline | FontStyle.strikethrough,
  foreground: 7,
  background: 8,
  containsBalancedBrackets_: true,
);

void main() {
  group('EncodedLineTokens.convertToEndOffset', () {
    test('single token: the last offset becomes the line length', () {
      final List<int> tokens = <int>[0, 0x12345678];
      EncodedLineTokens.convertToEndOffset(tokens, 5);
      expect(tokens, <int>[5, 0x12345678]);
    });

    test('two tokens: each end is the next start; the last end is the line '
        'length (extends/extends-and-shrinks as upstream)', () {
      final List<int> tokens = <int>[
        0,
        _boldItalicString(),
        4,
        _underlinedComment(),
      ];
      EncodedLineTokens.convertToEndOffset(tokens, 7);
      expect(tokens, <int>[4, _boldItalicString(), 7, _underlinedComment()]);

      // Last start 2 on a 5-char line: the first end stays 2, the last is
      // extended to 5.
      final List<int> extended = <int>[0, 1, 2, 2];
      EncodedLineTokens.convertToEndOffset(extended, 5);
      expect(extended, <int>[2, 1, 5, 2]);
    });

    test('the first start index is dropped; token 0 always starts at 0', () {
      // Provider says first token starts at 2; convertToEndOffset ignores it
      // (upstream lineTokens.ts:58-60 only copies the NEXT start into the
      // current pair and sets the last offset).
      final List<int> tokens = <int>[2, 11, 5, 22];
      EncodedLineTokens.convertToEndOffset(tokens, 6);
      expect(tokens, <int>[5, 11, 6, 22]);

      final EncodedLineTokens line = EncodedLineTokens(
        tokens,
        'abcdef',
        _decoder,
      );
      expect(line.getStartOffset(0), 0);
      expect(line.getStartOffset(1), 5);
      expect(line.getEndOffset(0), 5);
      expect(line.getEndOffset(1), 6);
      expect(line.getTokenText(0), 'abcde');
      expect(line.getTokenText(1), 'f');
    });

    test(
      'intermediate starts are not clamped or made monotonic (faithful to '
      'upstream convertToEndOffset; only the last offset is lineTextLength)',
      () {
        // A start past the line end becomes the previous token's end unchanged.
        final List<int> pastEnd = <int>[0, 1, 10, 2];
        EncodedLineTokens.convertToEndOffset(pastEnd, 5);
        expect(pastEnd, <int>[10, 1, 5, 2]);

        // Decreasing starts stay decreasing: first end 2, last 8.
        final List<int> decreasing = <int>[5, 1, 2, 2];
        EncodedLineTokens.convertToEndOffset(decreasing, 8);
        expect(decreasing, <int>[2, 1, 8, 2]);
      },
    );

    test('the last start may equal the line end (zero-length last token)', () {
      final List<int> tokens = <int>[0, 11, 5, 22];
      EncodedLineTokens.convertToEndOffset(tokens, 5);
      expect(tokens, <int>[5, 11, 5, 22]);
      final EncodedLineTokens line = EncodedLineTokens(
        tokens,
        'abcde',
        _decoder,
      );
      expect(line.getEndOffset(0), 5);
      expect(line.getStartOffset(1), 5);
      expect(line.getEndOffset(1), 5);
      expect(line.getTokenText(1), '');
    });

    test('mutates in place; empty list is a no-op; odd trailing element is '
        'ignored by the pair count and left untouched', () {
      final List<int> empty = <int>[];
      EncodedLineTokens.convertToEndOffset(empty, 9);
      expect(empty, isEmpty);

      // tokenCount = 3 >>> 1 = 1, lastTokenIndex = 0: only tokens[0] is set.
      final List<int> odd = <int>[0, 1, 4];
      EncodedLineTokens.convertToEndOffset(odd, 9);
      expect(odd, <int>[9, 1, 4]);

      // A three-pair list: two shifted ends + line length.
      final List<int> three = <int>[0, 1, 3, 2, 6, 3];
      EncodedLineTokens.convertToEndOffset(three, 8);
      expect(three, <int>[3, 1, 6, 2, 8, 3]);
    });

    test('endOffsetTokens copies (does not mutate the provider list)', () {
      final List<int> start = <int>[0, 11, 4, 22];
      final List<int> end = EncodedLineTokens.endOffsetTokens(start, 5);
      expect(start, <int>[0, 11, 4, 22]);
      expect(end, <int>[4, 11, 5, 22]);
      expect(identical(start, end), isFalse);
    });
  });

  group('EncodedLineTokens representation metadata getters', () {
    late List<int> tokens;
    late EncodedLineTokens line;

    setUp(() {
      final int first = _boldItalicString();
      final int second = _underlinedComment();
      // Provider pairs: 'let ' at 0, 'x' at 4 -> ends 4 and 5.
      tokens = EncodedLineTokens.endOffsetTokens(<int>[0, first, 4, second], 5);
      line = EncodedLineTokens(tokens, 'let x', _decoder);
    });

    test('defaultTokenMetadata is the upstream null-tokenization word', () {
      expect(EncodedLineTokens.defaultTokenMetadata, 0x02008000);
      expect(
        EncodedLineTokens.defaultTokenMetadata,
        nullTokenizeEncodedMetadata(LanguageId.nullId),
      );
    });

    test('count / text / offsets', () {
      expect(line.getCount(), 2);
      expect(line.getTextLength(), 5);
      expect(line.getLineContent(), 'let x');
      expect(line.text, 'let x');
      expect(line.getStartOffset(0), 0);
      expect(line.getEndOffset(0), 4);
      expect(line.getStartOffset(1), 4);
      expect(line.getEndOffset(1), 5);
      expect(line.getTokenText(0), 'let ');
      expect(line.getTokenText(1), 'x');
    });

    test('getMetadata / getLanguageId decodes the 8-bit language slot', () {
      expect(line.getMetadata(0), _boldItalicString());
      expect(line.getMetadata(1), _underlinedComment());
      expect(line.getLanguageId(0), 'typescript');
      expect(line.getLanguageId(1), 'json');
      // Unknown ids decode through the decoder (the facade codec maps them
      // to `vs.editor.nullLanguage`; this test decoder spells that out).
      expect(
        EncodedLineTokens(
          <int>[2, EncodedTokenAttributes.set(0, languageId: 99)],
          'ab',
          _decoder,
        ).getLanguageId(0),
        'unknown-99',
      );
    });

    test(
      'standard token type / font style / colours mirror the packed word',
      () {
        expect(line.getStandardTokenType(0), StandardTokenType.string);
        expect(line.getTokenType(0), StandardTokenType.string);
        expect(line.getFontStyle(0), FontStyle.bold | FontStyle.italic);
        expect(line.getForeground(0), 3);
        expect(line.getBackground(0), 4);
        expect(
          EncodedTokenAttributes.containsBalancedBrackets(line.getMetadata(0)),
          isFalse,
        );

        expect(line.getStandardTokenType(1), StandardTokenType.comment);
        expect(
          line.getFontStyle(1),
          FontStyle.underline | FontStyle.strikethrough,
        );
        expect(line.getForeground(1), 7);
        expect(line.getBackground(1), 8);
        expect(
          EncodedTokenAttributes.containsBalancedBrackets(line.getMetadata(1)),
          isTrue,
        );
      },
    );

    test('getClassName mirrors TokenMetadata.getClassNameFromMetadata', () {
      expect(line.getClassName(0), 'mtk3 mtki mtkb');
      expect(line.getClassName(1), 'mtk7 mtku mtks');

      // Every single font-style bit and combinations, in upstream order
      // (italic, bold, underline, strikethrough after `mtk<foreground>`).
      expect(
        EncodedLineTokens.classNameFromMetadata(
          EncodedTokenAttributes.set(
            0,
            foreground: 1,
            background: 2,
            fontStyle: FontStyle.none,
          ),
        ),
        'mtk1',
      );
      expect(
        EncodedLineTokens.classNameFromMetadata(
          EncodedTokenAttributes.set(
            0,
            foreground: 9,
            fontStyle: FontStyle.italic,
          ),
        ),
        'mtk9 mtki',
      );
      expect(
        EncodedLineTokens.classNameFromMetadata(
          EncodedTokenAttributes.set(
            0,
            foreground: 9,
            fontStyle: FontStyle.bold,
          ),
        ),
        'mtk9 mtkb',
      );
      expect(
        EncodedLineTokens.classNameFromMetadata(
          EncodedTokenAttributes.set(
            0,
            foreground: 9,
            fontStyle: FontStyle.underline,
          ),
        ),
        'mtk9 mtku',
      );
      expect(
        EncodedLineTokens.classNameFromMetadata(
          EncodedTokenAttributes.set(
            0,
            foreground: 9,
            fontStyle: FontStyle.strikethrough,
          ),
        ),
        'mtk9 mtks',
      );
      expect(
        EncodedLineTokens.classNameFromMetadata(
          EncodedTokenAttributes.set(
            0,
            foreground: 9,
            fontStyle:
                FontStyle.italic |
                FontStyle.bold |
                FontStyle.underline |
                FontStyle.strikethrough,
          ),
        ),
        'mtk9 mtki mtkb mtku mtks',
      );
    });
  });

  group(
    'EncodedLineTokens findTokenIndexAtOffset (end-offset binary search)',
    () {
      // ends [4, 7]; token 0 covers [0,4), token 1 covers [4,7).
      final EncodedLineTokens line = EncodedLineTokens(
        EncodedLineTokens.endOffsetTokens(<int>[0, 1, 4, 2], 7),
        'let xyz',
        _decoder,
      );

      test('an offset inside a token selects that token', () {
        expect(line.findTokenIndexAtOffset(0), 0);
        expect(line.findTokenIndexAtOffset(3), 0);
        expect(line.findTokenIndexAtOffset(5), 1);
      });

      test('an offset equal to a token end is the next token start', () {
        expect(line.findTokenIndexAtOffset(4), 1);
      });

      test('clamps: before the line stays on 0, at/past the end stays on the '
          'last token', () {
        expect(line.findTokenIndexAtOffset(-3), 0);
        expect(line.findTokenIndexAtOffset(7), 1);
        expect(line.findTokenIndexAtOffset(100), 1);
      });

      test('empty and single-token lists return 0', () {
        final EncodedLineTokens empty = EncodedLineTokens(
          const <int>[],
          '',
          _decoder,
        );
        expect(empty.getCount(), 0);
        expect(empty.findTokenIndexAtOffset(0), 0);
        final EncodedLineTokens single = EncodedLineTokens(
          EncodedLineTokens.endOffsetTokens(<int>[0, 1], 4),
          'abcd',
          _decoder,
        );
        expect(single.getCount(), 1);
        expect(single.findTokenIndexAtOffset(0), 0);
        expect(single.findTokenIndexAtOffset(4), 0);
      });

      test('findIndexInEncodedTokens is the raw static helper', () {
        final List<int> tokens = EncodedLineTokens.endOffsetTokens(<int>[
          0,
          1,
          2,
          2,
          5,
          3,
        ], 9);
        expect(tokens, <int>[2, 1, 5, 2, 9, 3]);
        expect(findIndexInEncodedTokens(tokens, 0), 0);
        expect(findIndexInEncodedTokens(tokens, 2), 1);
        expect(findIndexInEncodedTokens(tokens, 4), 1);
        expect(findIndexInEncodedTokens(tokens, 5), 2);
        expect(findIndexInEncodedTokens(tokens, 9), 2);
        expect(findIndexInEncodedTokens(const <int>[], 3), 0);
        expect(findIndexInEncodedTokens(<int>[4, 1], 3), 0);
      });
    },
  );

  group('EncodedLineTokens construction helpers / equality / string form', () {
    test('fromStartOffsets converts; fromEncodedResult wraps an '
        'EncodedTokenizationResult', () {
      final int first = _boldItalicString();
      final int second = _underlinedComment();
      final EncodedTokenizationResult result = EncodedTokenizationResult(
        tokens: <int>[0, first, 4, second],
        endState: const NullTokenizeState(),
      );
      final EncodedLineTokens fromResult = EncodedLineTokens.fromEncodedResult(
        result,
        'let x',
        _decoder,
      );
      expect(fromResult.getCount(), 2);
      expect(fromResult.getEndOffset(0), 4);
      expect(fromResult.getEndOffset(1), 5);
      // The provider/result list is not mutated by the conversion.
      expect(result.tokens, <int>[0, first, 4, second]);

      final EncodedLineTokens fromStart = EncodedLineTokens.fromStartOffsets(
        <int>[0, first, 4, second],
        'let x',
        _decoder,
      );
      expect(fromStart.equals(fromResult), isTrue);
    });

    test('equals compares text and every (endOffset, metadata) pair', () {
      final List<int> tokens = EncodedLineTokens.endOffsetTokens(<int>[
        0,
        1,
        4,
        2,
      ], 5);
      final EncodedLineTokens a = EncodedLineTokens(tokens, 'let x', _decoder);
      final EncodedLineTokens b = EncodedLineTokens(
        List<int>.of(tokens),
        'let x',
        _decoder,
      );
      expect(a.equals(b), isTrue);

      // Different metadata.
      expect(
        a.equals(EncodedLineTokens(<int>[4, 3, 5, 2], 'let x', _decoder)),
        isFalse,
      );
      // Different text.
      expect(
        a.equals(EncodedLineTokens(List<int>.of(tokens), 'let y', _decoder)),
        isFalse,
      );
      // Different token count.
      expect(
        a.equals(
          EncodedLineTokens(
            EncodedLineTokens.endOffsetTokens(<int>[0, 1], 5),
            'let x',
            _decoder,
          ),
        ),
        isFalse,
      );
    });

    test('toString is the upstream [text]{className} concatenation', () {
      final EncodedLineTokens line = EncodedLineTokens.fromStartOffsets(
        <int>[0, _boldItalicString(), 4, _underlinedComment()],
        'let x',
        _decoder,
      );
      expect(line.toString(), '[let ]{mtk3 mtki mtkb}[x]{mtk7 mtku mtks}');
    });

    test('constructor does not validate; getTokenText clamps malformed '
        'ranges instead of throwing (port robustness)', () {
      // Upstream logs `Token length and text length do not match!` via
      // onUnexpectedError but still constructs the LineTokens.
      final EncodedLineTokens line = EncodedLineTokens(
        <int>[99, 7],
        'ab',
        _decoder,
      );
      expect(line.getCount(), 1);
      expect(line.getEndOffset(0), 99);
      expect(line.getTokenText(0), 'ab');
      // Empty token text, out-of-range start.
      final EncodedLineTokens empty = EncodedLineTokens(
        <int>[2, 1],
        '',
        _decoder,
      );
      expect(empty.getTokenText(0), '');
    });
  });
}
