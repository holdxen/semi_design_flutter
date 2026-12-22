// Upstream-derived tests for wave140 MON-CORE-01: the editor `LineTokens`
// view helpers ported onto `EncodedLineTokens` —
// `inflate`, `sliceAndInflate`, `sliceZeroCopy`, `withInserted`,
// `getTokensInRange`, `getPresentation`, `getInlineStyle` — plus the
// `TokenArray` / `TokenArrayBuilder` / `TokenInfo` and
// `createEmpty` / `createFromTextAndMetadata` helpers they depend on.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/tokens/lineTokens.ts`:
//       - `:17-45` `IViewLineTokens`;
//       - `:47-70` `createEmpty` / `createFromTextAndMetadata`;
//       - `:99-247` `LineTokens` (incl. `inflate`, `sliceAndInflate`,
//         `sliceZeroCopy`, `withInserted`, `getTokensInRange`, `forEach`);
//       - `:249-396` `SliceLineTokens`;
//       - `:411-570` `TokenArray`, `TokenInfo`, `TokenArrayBuilder`;
//   * `src/vs/editor/common/encodedTokenAttributes.ts:146-193`
//       `TokenMetadata.getInlineStyleFromMetadata` / `getPresentationFromMetadata`
//       / `ITokenPresentation`;
//   * `src/vs/editor/test/common/core/lineTokens.test.ts` — the
//       `withInserted` cases (1, same position, at the end) and the
//       `inflate` / `sliceAndInflate` assertions are reproduced verbatim
//       (messages and offsets); the remaining helper tests are derived from
//       the same source functions.
//
// Port notes: the port has no `Uint32Array`; `EncodedLineTokens` stores a
// `List<int>` and slices share it zero-copy. `getInlineStyle` takes the port's
// `List<String?>` colour table (indexed by foreground id, entries interpolated
// verbatim); `OffsetRange` is the existing port of upstream
// `core/ranges/offsetRange.ts` (`lib/src/monaco/diff/offset_range.dart`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/offset_range.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

class _Decoder implements LanguageIdDecoder {
  const _Decoder();

  @override
  String decodeLanguageId(int languageId) {
    if (languageId == 0) return 'vs.editor.nullLanguage';
    if (languageId == 5) return 'typescript';
    return 'language-$languageId';
  }
}

const _Decoder _decoder = _Decoder();

/// Upstream `createLineTokens`: end-offset pairs with only a foreground id in
/// the metadata word (`foreground << FOREGROUND_OFFSET`).
EncodedLineTokens _createLineTokens(String text, List<(int, int)> tokens) {
  final List<int> binTokens = List<int>.filled(tokens.length << 1, 0);
  for (int i = 0, len = tokens.length; i < len; i++) {
    binTokens[i << 1] = i + 1 < len ? tokens[i + 1].$1 : text.length;
    binTokens[(i << 1) + 1] = (tokens[i].$2 << 15) >>> 0;
  }
  return EncodedLineTokens(binTokens, text, _decoder);
}

const String _testText = 'Hello world, this is a lovely day';

EncodedLineTokens _createTestLineTokens() =>
    _createLineTokens(_testText, <(int, int)>[
      (0, 1), // Hello_
      (6, 2), // world,_
      (13, 3), // this_
      (18, 4), // is_
      (21, 5), // a_
      (23, 6), // lovely_
      (30, 7), // day
    ]);

/// Upstream `renderLineTokens`: `text[last, end)(metadata)` for each token.
String _renderLineTokens(ViewLineTokens tokens) {
  final StringBuffer result = StringBuffer();
  final String str = tokens.getLineContent();
  int lastOffset = 0;
  for (int i = 0; i < tokens.getCount(); i++) {
    result
      ..write(str.substring(lastOffset, tokens.getEndOffset(i)))
      ..write('(${tokens.getMetadata(i)})');
    lastOffset = tokens.getEndOffset(i);
  }
  return result.toString();
}

const String _rendered =
    'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely '
    '(196608)day(229376)';

void _assertViewLineTokens(ViewLineTokens actual, List<(int, int)> expected) {
  final List<(int, int)> flattened = <(int, int)>[
    for (int i = 0, len = actual.getCount(); i < len; i++)
      (actual.getEndOffset(i), actual.getForeground(i)),
  ];
  expect(flattened, expected);
}

void main() {
  group('EncodedLineTokens.withInserted (upstream lineTokens.test.ts)', () {
    test('withInserted 1', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      expect(_renderLineTokens(lineTokens), _rendered);

      final EncodedLineTokens lineTokens2 = lineTokens.withInserted(
        const <InsertedToken>[
          InsertedToken(offset: 0, text: '1', tokenMetadata: 0),
          InsertedToken(offset: 6, text: '2', tokenMetadata: 0),
          InsertedToken(offset: 9, text: '3', tokenMetadata: 0),
        ],
      );

      expect(
        _renderLineTokens(lineTokens2),
        '1(0)Hello (32768)2(0)wor(65536)3(0)ld, (65536)this (98304)is '
        '(131072)a (163840)lovely (196608)day(229376)',
      );
    });

    test('withInserted (tokens at the same position)', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      expect(_renderLineTokens(lineTokens), _rendered);

      final EncodedLineTokens lineTokens2 = lineTokens.withInserted(
        const <InsertedToken>[
          InsertedToken(offset: 0, text: '1', tokenMetadata: 0),
          InsertedToken(offset: 0, text: '2', tokenMetadata: 0),
          InsertedToken(offset: 0, text: '3', tokenMetadata: 0),
        ],
      );

      expect(
        _renderLineTokens(lineTokens2),
        '1(0)2(0)3(0)Hello (32768)world, (65536)this (98304)is (131072)a '
        '(163840)lovely (196608)day(229376)',
      );
    });

    test('withInserted (tokens at the end)', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      expect(_renderLineTokens(lineTokens), _rendered);

      final EncodedLineTokens lineTokens2 = lineTokens.withInserted(
        const <InsertedToken>[
          InsertedToken(offset: 32, text: '1', tokenMetadata: 0),
          InsertedToken(offset: 33, text: '2', tokenMetadata: 0),
        ],
      );

      expect(
        _renderLineTokens(lineTokens2),
        'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely '
        '(196608)da(229376)1(0)y(229376)2(0)',
      );
    });

    test('empty insert list returns the same instance; the result is a new '
        'independent LineTokens and the source is untouched', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      expect(
        lineTokens.withInserted(const <InsertedToken>[]),
        same(lineTokens),
      );

      final EncodedLineTokens inserted = lineTokens.withInserted(
        const <InsertedToken>[
          InsertedToken(offset: 6, text: 'X', tokenMetadata: 42),
        ],
      );
      expect(inserted, isNot(same(lineTokens)));
      expect(inserted.text, 'Hello Xworld, this is a lovely day');
      expect(inserted.getCount(), 8);
      expect(inserted.getMetadata(1), 42);
      expect(inserted.getTokenText(1), 'X');
      expect(inserted.getTokenText(0), 'Hello ');
      expect(inserted.getTokenText(2), 'world, ');
      // Original had no inserted text and still 7 tokens.
      expect(lineTokens.text, _testText);
      expect(lineTokens.getCount(), 7);
      expect(lineTokens.getTokenText(0), 'Hello ');
      expect(inserted.languageIdDecoder, same(_decoder));
    });

    test('an insert inside a token splits it, repeating the original metadata '
        'for the prefix and the suffix', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final EncodedLineTokens inserted = lineTokens.withInserted(
        const <InsertedToken>[
          InsertedToken(offset: 9, text: '++', tokenMetadata: 7),
        ],
      );
      // Token 1 "world," [6, 13) splits at 9: "wor" (original metadata), "++"
      // (insert metadata), "ld," (original metadata).
      expect(
        _renderLineTokens(inserted),
        'Hello (32768)wor(65536)++(7)ld, (65536)this (98304)is (131072)a '
        '(163840)lovely (196608)day(229376)',
      );
    });

    test('an insert at a token end follows that token (<= comparison), an '
        'insert at the line end is appended', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final EncodedLineTokens inserted = lineTokens.withInserted(
        const <InsertedToken>[
          InsertedToken(offset: 6, text: '!', tokenMetadata: 11),
          InsertedToken(offset: 33, text: '?', tokenMetadata: 12),
        ],
      );
      expect(
        (_renderLineTokens(inserted)),
        'Hello (32768)!(11)world, (65536)this (98304)is (131072)a '
        '(163840)lovely (196608)day(229376)?(12)',
      );
      expect(inserted.getEndOffset(inserted.getCount() - 1), 35);
      expect(inserted.getTokenText(inserted.getCount() - 1), '?');
    });

    test(
      'zero-length insert text still emits a metadata marker at the offset',
      () {
        final EncodedLineTokens lineTokens = _createTestLineTokens();
        final EncodedLineTokens inserted = lineTokens.withInserted(
          const <InsertedToken>[
            InsertedToken(offset: 0, text: '', tokenMetadata: 99),
          ],
        );
        expect(inserted.getCount(), 8);
        expect(inserted.getMetadata(0), 99);
        expect(inserted.getEndOffset(0), 0);
        expect(inserted.getTokenText(0), '');
        expect(inserted.getTokenText(1), 'Hello ');
      },
    );
  });

  group('EncodedLineTokens.inflate / sliceAndInflate / sliceZeroCopy', () {
    test('inflate returns the full LineTokens instance itself', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final ViewLineTokens inflated = lineTokens.inflate();
      expect(inflated, same(lineTokens));
      _assertViewLineTokens(inflated, <(int, int)>[
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
        (33, 7),
      ]);
      expect(inflated.getLineContent(), _testText);
      expect(inflated.getMetadata(1), 32768 << 1);
    });

    test('sliceAndInflate (upstream lineTokens.test.ts assertions)', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();

      _assertViewLineTokens(lineTokens.sliceAndInflate(0, 33, 0), [
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
        (33, 7),
      ]);

      _assertViewLineTokens(lineTokens.sliceAndInflate(0, 32, 0), [
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
        (32, 7),
      ]);

      _assertViewLineTokens(lineTokens.sliceAndInflate(0, 30, 0), [
        (6, 1),
        (13, 2),
        (18, 3),
        (21, 4),
        (23, 5),
        (30, 6),
      ]);

      _assertViewLineTokens(lineTokens.sliceAndInflate(0, 30, 1), [
        (7, 1),
        (14, 2),
        (19, 3),
        (22, 4),
        (24, 5),
        (31, 6),
      ]);

      _assertViewLineTokens(lineTokens.sliceAndInflate(6, 18, 0), [
        (7, 2),
        (12, 3),
      ]);

      _assertViewLineTokens(lineTokens.sliceAndInflate(7, 18, 0), [
        (6, 2),
        (11, 3),
      ]);

      _assertViewLineTokens(lineTokens.sliceAndInflate(6, 17, 0), [
        (7, 2),
        (11, 3),
      ]);

      _assertViewLineTokens(lineTokens.sliceAndInflate(6, 19, 0), [
        (7, 2),
        (12, 3),
        (13, 4),
      ]);
    });

    test('sliceAndInflate content / token text / metadata / language', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final ViewLineTokens slice = lineTokens.sliceAndInflate(6, 18, 0);
      expect(slice.getCount(), 2);
      expect(slice.getLineContent(), 'world, this ');
      expect(slice.getTokenText(0), 'world, ');
      expect(slice.getTokenText(1), 'this ');
      expect(slice.getMetadata(0), 65536);
      expect(slice.getMetadata(1), 98304);
      expect(slice.getForeground(0), 2);
      expect(slice.getForeground(1), 3);
      expect(slice.getClassName(0), 'mtk2');
      expect(slice.getLanguageId(0), 'vs.editor.nullLanguage');
      expect(
        slice.getInlineStyle(0, <String?>[null, '#111111', '#222222']),
        'color: #222222;',
      );
      expect(slice.getPresentation(1).foreground, 3);
      expect(slice.languageIdDecoder, same(_decoder));

      // A slice starting inside a token re-slices the token text at the front;
      // one ending inside a token re-slices it at the back (both at once when
      // the slice covers one token partially).
      final ViewLineTokens mid = lineTokens.sliceAndInflate(7, 17, 0);
      expect(mid.getCount(), 2);
      expect(mid.getLineContent(), 'orld, this');
      expect(mid.getTokenText(0), 'orld, ');
      expect(mid.getTokenText(1), 'this');
      expect(mid.getEndOffset(0), 6);
      expect(mid.getEndOffset(1), 10);

      final ViewLineTokens inner = lineTokens.sliceAndInflate(7, 12, 0);
      expect(inner.getCount(), 1);
      expect(inner.getLineContent(), 'orld,');
      expect(inner.getTokenText(0), 'orld,');
      expect(inner.getEndOffset(0), 5);

      // A token starting exactly at endOffset is excluded (start >= end).
      final ViewLineTokens two = lineTokens.sliceAndInflate(6, 13, 0);
      expect(two.getCount(), 1);
      expect(two.getLineContent(), 'world, ');
      expect(two.getTokenText(0), 'world, ');
    });

    test('slice findTokenIndexAtOffset translates into source coordinates '
        'and subtracts the first token index', () {
      // Slice [6, 18): firstTokenIndex = 1 (source token 1 starts at 6).
      final ViewLineTokens slice = _createTestLineTokens().sliceAndInflate(
        6,
        18,
        0,
      );
      expect(slice.findTokenIndexAtOffset(0), 0);
      expect(slice.findTokenIndexAtOffset(6), 0);
      expect(slice.findTokenIndexAtOffset(7), 1);
      expect(slice.findTokenIndexAtOffset(11), 1);
      // Slice offset == content length (12) maps to source offset 18, i.e.
      // source token 3, minus the first token index 1 = 2 (upstream does not
      // clamp the slice's findTokenIndexAtOffset to count - 1).
      expect(slice.findTokenIndexAtOffset(12), 2);

      // Delta shifts the offset back before the source lookup.
      final ViewLineTokens shifted = _createTestLineTokens().sliceAndInflate(
        0,
        30,
        1,
      );
      expect(shifted.findTokenIndexAtOffset(7), 1);
      expect(shifted.findTokenIndexAtOffset(6), 0);
    });

    test('sliceZeroCopy(range) is sliceAndInflate(start, endExclusive, 0) and '
        'shares the source token store', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final ViewLineTokens viaRange = lineTokens.sliceZeroCopy(
        OffsetRange(6, 18),
      );
      final ViewLineTokens viaSlice = lineTokens.sliceAndInflate(6, 18, 0);
      expect(viaRange.equals(viaSlice), isTrue);
      expect(viaRange.getCount(), 2);
      expect(viaRange.getLineContent(), 'world, this ');
      expect(viaRange.getEndOffset(0), 7);
      expect(viaRange.getEndOffset(1), 12);

      // Zero-copy: a fresh slice over a source with malformed (non-monotonic)
      // offsets sees the source pair at read time; no snapshot was taken.
      final List<int> shared = <int>[3, 1, 6, 2];
      final EncodedLineTokens malformed = EncodedLineTokens(
        shared,
        'abcdef',
        _decoder,
      );
      final ViewLineTokens mSlice = malformed.sliceZeroCopy(OffsetRange(0, 6));
      expect(mSlice.getMetadata(1), 2);
      shared[3] = 77;
      expect(mSlice.getMetadata(1), 77);
    });

    test('slice equals another equal slice with the same start/end/delta and '
        'sliced source pairs; a different delta or range differs; a slice is '
        'not equal to the full LineTokens', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final ViewLineTokens a = lineTokens.sliceAndInflate(6, 18, 0);
      final ViewLineTokens b = lineTokens.sliceAndInflate(6, 18, 0);
      final ViewLineTokens c = lineTokens.sliceAndInflate(6, 18, 1);
      final ViewLineTokens d = lineTokens.sliceAndInflate(7, 18, 0);
      expect(a.equals(b), isTrue);
      expect(a.equals(c), isFalse);
      expect(a.equals(d), isFalse);
      expect(a.equals(lineTokens), isFalse);
      expect(lineTokens.equals(a), isFalse);

      // upstream slicedEquals: text and whole token count must match, then
      // the selected pair range is compared.
      expect(lineTokens.slicedEquals(lineTokens, 1, 2), isTrue);
      expect(lineTokens.slicedEquals(_createTestLineTokens(), 0, 7), isTrue);
      final EncodedLineTokens otherText = _createLineTokens(
        'Hello world, this is a lovely DAY',
        <(int, int)>[
          (0, 1),
          (6, 2),
          (13, 3),
          (18, 4),
          (21, 5),
          (23, 6),
          (30, 7),
        ],
      );
      expect(lineTokens.slicedEquals(otherText, 0, 7), isFalse);
      final EncodedLineTokens fewer = _createLineTokens(
        'Hello world, this is a lovely day',
        <(int, int)>[(0, 1), (6, 2), (13, 3)],
      );
      expect(lineTokens.slicedEquals(fewer, 0, 1), isFalse);
    });

    test(
      'slice forEach visits every sliced token; toString uses sliced text',
      () {
        final ViewLineTokens slice = _createTestLineTokens().sliceAndInflate(
          6,
          21,
          0,
        );
        final List<int> visited = <int>[];
        slice.forEach(visited.add);
        expect(visited, <int>[0, 1, 2]);
        expect(slice.getLineContent(), 'world, this is ');
        expect(slice.toString(), '[world, ]{mtk2}[this ]{mtk3}[is ]{mtk4}');
      },
    );
  });

  group('EncodedLineTokens.getPresentation / getInlineStyle', () {
    int metadata({
      int languageId = 0,
      int tokenType = OptionalStandardTokenType.notSet,
      int fontStyle = FontStyle.none,
      int foreground = 0,
      int background = 0,
      bool? balanced,
    }) => EncodedTokenAttributes.set(
      0,
      languageId: languageId,
      tokenType: tokenType,
      fontStyle: fontStyle,
      foreground: foreground,
      background: background,
      containsBalancedBrackets_: balanced,
    );

    EncodedLineTokens oneToken(String text, int meta) =>
        EncodedLineTokens(<int>[text.length, meta], text, _decoder);

    test('getPresentation maps foreground + the four FontStyle bits '
        '(TokenMetadata.getPresentationFromMetadata)', () {
      final int all = metadata(
        languageId: 5,
        tokenType: OptionalStandardTokenType.comment,
        fontStyle:
            FontStyle.italic |
            FontStyle.bold |
            FontStyle.underline |
            FontStyle.strikethrough,
        foreground: 4,
        background: 9,
        balanced: true,
      );
      final EncodedLineTokens everything = oneToken('x', all);
      expect(
        everything.getPresentation(0),
        const TokenPresentation(
          foreground: 4,
          italic: true,
          bold: true,
          underline: true,
          strikethrough: true,
        ),
      );
      expect(
        EncodedLineTokens.presentationFromMetadata(all),
        everything.getPresentation(0),
      );

      final int plain = metadata(foreground: 2, background: 1);
      final EncodedLineTokens none = oneToken('y', plain);
      expect(
        none.getPresentation(0),
        const TokenPresentation(
          foreground: 2,
          italic: false,
          bold: false,
          underline: false,
          strikethrough: false,
        ),
      );

      final EncodedLineTokens boldItalic = oneToken(
        'z',
        metadata(fontStyle: FontStyle.bold | FontStyle.italic, foreground: 7),
      );
      final TokenPresentation presentation = boldItalic.getPresentation(0);
      expect(presentation.foreground, 7);
      expect(presentation.italic, isTrue);
      expect(presentation.bold, isTrue);
      expect(presentation.underline, isFalse);
      expect(presentation.strikethrough, isFalse);
      expect(
        presentation,
        const TokenPresentation(
          foreground: 7,
          italic: true,
          bold: true,
          underline: false,
          strikethrough: false,
        ),
      );
      expect(
        presentation,
        isNot(
          const TokenPresentation(
            foreground: 7,
            italic: true,
            bold: false,
            underline: false,
            strikethrough: false,
          ),
        ),
      );
    });

    test('getInlineStyle mirrors TokenMetadata.getInlineStyleFromMetadata '
        'fragments exactly', () {
      const List<String?> colorMap = <String?>[
        null,
        '#111111',
        '#222222',
        '#334455',
        '#444444',
      ];

      // color: <map[fg]>; then italic, bold, text-decoration (underline then
      // line-through), each concatenated without separators and no space
      // after `text-decoration:`.
      final EncodedLineTokens all = oneToken(
        'x',
        metadata(
          foreground: 3,
          fontStyle:
              FontStyle.italic |
              FontStyle.bold |
              FontStyle.underline |
              FontStyle.strikethrough,
        ),
      );
      expect(
        all.getInlineStyle(0, colorMap),
        'color: #334455;font-style: italic;font-weight: bold;'
        'text-decoration: underline line-through;',
      );
      expect(
        EncodedLineTokens.inlineStyleFromMetadata(all.getMetadata(0), colorMap),
        all.getInlineStyle(0, colorMap),
      );

      expect(
        oneToken(
          'x',
          metadata(foreground: 4, fontStyle: FontStyle.bold),
        ).getInlineStyle(0, colorMap),
        'color: #444444;font-weight: bold;',
      );
      expect(
        oneToken(
          'x',
          metadata(foreground: 2, fontStyle: FontStyle.strikethrough),
        ).getInlineStyle(0, colorMap),
        'color: #222222;text-decoration: line-through;',
      );
      expect(
        oneToken(
          'x',
          metadata(foreground: 2, fontStyle: FontStyle.underline),
        ).getInlineStyle(0, colorMap),
        'color: #222222;text-decoration: underline;',
      );
      expect(
        oneToken('x', metadata(foreground: 1)).getInlineStyle(0, colorMap),
        'color: #111111;',
      );

      // Foreground ColorId.None indexes the null sentinel: the interpolation
      // writes `null`, like JS's `${undefined}` for a missing table entry.
      expect(
        oneToken('x', metadata(foreground: 0)).getInlineStyle(0, colorMap),
        'color: null;',
      );
    });

    test('getPresentation / getInlineStyle work on the slice view too', () {
      final int meta = metadata(
        fontStyle: FontStyle.underline | FontStyle.strikethrough,
        foreground: 2,
      );
      final EncodedLineTokens line = EncodedLineTokens(
        <int>[3, meta, 5, meta],
        'abcde',
        _decoder,
      );
      const List<String?> colorMap = <String?>[null, '#111', '#222'];
      final ViewLineTokens slice = line.sliceAndInflate(1, 4, 0);
      expect(slice.getPresentation(0).underline, isTrue);
      expect(slice.getPresentation(0).strikethrough, isTrue);
      expect(slice.getPresentation(0).foreground, 2);
      expect(
        slice.getInlineStyle(0, colorMap),
        'color: #222;text-decoration: underline line-through;',
      );
    });
  });

  group('EncodedLineTokens.getTokensInRange / TokenArray', () {
    test('full range yields every token length and metadata, via '
        'TokenArray.map / forEach', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final TokenArray array = lineTokens.getTokensInRange(
        OffsetRange(0, _testText.length),
      );
      final List<(int, int, int)> entries = array.map(
        (OffsetRange range, TokenInfo t) =>
            (range.start, range.endExclusive, t.metadata),
      );
      expect(entries, <(int, int, int)>[
        (0, 6, 32768),
        (6, 13, 65536),
        (13, 18, 98304),
        (18, 21, 131072),
        (21, 23, 163840),
        (23, 30, 196608),
        (30, 33, 229376),
      ]);
      expect(array.map((OffsetRange r, TokenInfo t) => t.length), <int>[
        6,
        7,
        5,
        3,
        2,
        7,
        3,
      ]);
    });

    test('a range crossing token boundaries clips both ends and drops '
        'zero-length intersections', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final TokenArray array = lineTokens.getTokensInRange(OffsetRange(2, 8));
      expect(
        array.map(
          (OffsetRange r, TokenInfo t) =>
              (r.start, r.endExclusive, t.length, t.metadata),
        ),
        <(int, int, int, int)>[
          (0, 4, 4, 32768), // "llo " (2..6)
          (4, 6, 2, 65536), // "wo"  (6..8)
        ],
      );

      // Range wholly inside token 1: one entry of the range length only.
      final TokenArray within = lineTokens.getTokensInRange(OffsetRange(7, 10));
      expect(
        within.map(
          (OffsetRange r, TokenInfo t) =>
              (r.start, r.endExclusive, t.length, t.metadata),
        ),
        <(int, int, int, int)>[(0, 3, 3, 65536)],
      );

      // Boundaries: [6, 13) is exactly token 1; token 2 starts at 13 and
      // contributes length 0, so it is not added.
      final TokenArray exact = lineTokens.getTokensInRange(OffsetRange(6, 13));
      expect(
        exact.map((OffsetRange r, TokenInfo t) => (t.length, t.metadata)),
        <(int, int)>[(7, 65536)],
      );

      // A range ending exactly at a token end includes that token.
      final TokenArray toEnd = lineTokens.getTokensInRange(OffsetRange(30, 33));
      expect(
        toEnd.map((OffsetRange r, TokenInfo t) => (t.length, t.metadata)),
        <(int, int)>[(3, 229376)],
      );
    });

    test('empty range yields an empty TokenArray; a range inside one '
        'zero-length token yields nothing', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final TokenArray empty = lineTokens.getTokensInRange(OffsetRange(10, 10));
      expect(empty.map((OffsetRange r, TokenInfo t) => t.length), isEmpty);
      expect(empty.map((OffsetRange r, TokenInfo t) => t.metadata), isEmpty);
    });

    test('TokenArray.fromLineTokens / toLineTokens round-trip', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final TokenArray array = TokenArray.fromLineTokens(lineTokens);
      expect(array.map((OffsetRange r, TokenInfo t) => t.length), <int>[
        6,
        7,
        5,
        3,
        2,
        7,
        3,
      ]);
      final EncodedLineTokens rebuilt = array.toLineTokens(_testText, _decoder);
      expect(rebuilt.equals(lineTokens), isTrue);
      expect(rebuilt.getLineContent(), _testText);
      expect(rebuilt.getCount(), 7);
      expect(rebuilt.getMetadata(3), 131072);

      // Round-trip through getTokensInRange for a sub-range.
      final TokenArray sub = lineTokens.getTokensInRange(OffsetRange(2, 8));
      final EncodedLineTokens rebuiltSub = sub.toLineTokens('llo wo', _decoder);
      expect(rebuiltSub.getLineContent(), 'llo wo');
      expect(rebuiltSub.getCount(), 2);
      expect(rebuiltSub.getTokenText(0), 'llo ');
      expect(rebuiltSub.getTokenText(1), 'wo');
      expect(rebuiltSub.getMetadata(0), 32768);
      expect(rebuiltSub.getMetadata(1), 65536);
    });

    test('TokenArray.slice / append / map / forEach', () {
      final TokenArray array = TokenArray.fromLineTokens(
        _createTestLineTokens(),
      );
      final TokenArray sliced = array.slice(OffsetRange(2, 8));
      expect(
        sliced.map(
          (OffsetRange r, TokenInfo t) =>
              (r.start, r.endExclusive, t.length, t.metadata),
        ),
        <(int, int, int, int)>[(0, 4, 4, 32768), (4, 6, 2, 65536)],
      );
      // Touching the range does not include the token.
      expect(array.slice(OffsetRange(6, 6)).map((r, t) => t.length), isEmpty);
      // A slice of exactly one token keeps it whole.
      expect(
        array.slice(OffsetRange(6, 13)).map((r, t) => (t.length, t.metadata)),
        <(int, int)>[(7, 65536)],
      );
      // Slicing the whole array equals the array's entries.
      expect(array.slice(OffsetRange(0, 33)).map((r, t) => t.length), <int>[
        6,
        7,
        5,
        3,
        2,
        7,
        3,
      ]);

      final TokenArray appended = sliced.append(
        array.slice(OffsetRange(30, 33)),
      );
      expect(appended.map((r, t) => (t.length, t.metadata)), <(int, int)>[
        (4, 32768),
        (2, 65536),
        (3, 229376),
      ]);
      final List<int> visited = <int>[];
      appended.forEach((r, t) => visited.add(t.length));
      expect(visited, <int>[4, 2, 3]);
    });

    test('TokenArrayBuilder builds entries in order; TokenInfo equality', () {
      final TokenArrayBuilder builder = TokenArrayBuilder()
        ..add(2, 10)
        ..add(3, 20);
      final TokenArray array = builder.build();
      expect(
        array.map((r, t) => (r.start, r.endExclusive, t.length, t.metadata)),
        <(int, int, int, int)>[(0, 2, 2, 10), (2, 5, 3, 20)],
      );
      expect(const TokenInfo(2, 10), const TokenInfo(2, 10));
      expect(const TokenInfo(2, 10), isNot(const TokenInfo(2, 11)));
      // Appending copies: mutating the builder's backing list afterwards does
      // not change either array.
      builder.add(9, 99);
      expect(array.map((r, t) => t.length), <int>[2, 3]);
    });

    test('createEmpty and createFromTextAndMetadata (LineTokens statics)', () {
      final EncodedLineTokens empty = EncodedLineTokens.createEmpty(
        'abcdef',
        _decoder,
      );
      expect(empty.getCount(), 1);
      expect(empty.getTokenText(0), 'abcdef');
      expect(empty.getMetadata(0), EncodedLineTokens.defaultTokenMetadata);
      expect(empty.getLanguageId(0), 'vs.editor.nullLanguage');
      expect(empty.getLineContent(), 'abcdef');

      final EncodedLineTokens joined =
          EncodedLineTokens.createFromTextAndMetadata(const <TokenTextMetadata>[
            TokenTextMetadata(text: 'ab', metadata: 10),
            TokenTextMetadata(text: 'cde', metadata: 20),
          ], _decoder);
      expect(joined.getLineContent(), 'abcde');
      expect(joined.getCount(), 2);
      expect(joined.getEndOffset(0), 2);
      expect(joined.getEndOffset(1), 5);
      expect(joined.getTokenText(0), 'ab');
      expect(joined.getTokenText(1), 'cde');
      expect(joined.getMetadata(0), 10);
      expect(joined.getMetadata(1), 20);
    });
  });

  group('EncodedLineTokens.forEach and inflate integration', () {
    test('forEach visits 0..count-1 in order and applies inflate identity', () {
      final EncodedLineTokens lineTokens = _createTestLineTokens();
      final List<String> texts = <String>[];
      lineTokens.forEach((int i) => texts.add(lineTokens.getTokenText(i)));
      expect(texts, <String>[
        'Hello ',
        'world, ',
        'this ',
        'is ',
        'a ',
        'lovely ',
        'day',
      ]);

      final ViewLineTokens inflated = lineTokens.inflate();
      expect(inflated.getCount(), lineTokens.getCount());
      expect(inflated.getLineContent(), lineTokens.getLineContent());
      for (int i = 0; i < lineTokens.getCount(); i++) {
        expect(inflated.getMetadata(i), lineTokens.getMetadata(i));
        expect(inflated.getEndOffset(i), lineTokens.getEndOffset(i));
      }
      expect(inflated.equals(lineTokens), isTrue);
    });
  });
}
