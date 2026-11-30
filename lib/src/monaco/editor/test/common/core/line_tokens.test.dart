// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/core/lineTokens.test.ts
// @bfbf12b (252 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint32List;

import '../../../common/encoded_token_attributes.dart' show MetadataConsts;
import '../../../common/services/languages_registry.dart' show LanguageIdCodec;
import '../../../common/tokens/line_tokens.dart'
    show ILanguageIdCodec, IViewLineTokens, LineTokens;

class _Codec implements ILanguageIdCodec {
  final LanguageIdCodec _inner = LanguageIdCodec();

  @override
  int encodeLanguageId(String languageId) => _inner.encodeLanguageId(languageId);

  @override
  String decodeLanguageId(int languageId) => _inner.decodeLanguageId(languageId);
}

class ILineToken {
  ILineToken(this.startIndex, this.foreground);

  final int startIndex;
  final int foreground;
}

LineTokens createLineTokens(String text, List<ILineToken> tokens) {
  final Uint32List binTokens = Uint32List(tokens.length << 1);
  for (int i = 0; i < tokens.length; i++) {
    binTokens[i << 1] = (i + 1 < tokens.length ? tokens[i + 1].startIndex : text.length);
    binTokens[(i << 1) + 1] =
        ((tokens[i].foreground << MetadataConsts.foregroundOffset) & 0xFFFFFFFF) >>>
        0;
  }
  return LineTokens(binTokens, text, _Codec());
}

LineTokens createTestLineTokens() => createLineTokens(
      'Hello world, this is a lovely day',
      <ILineToken>[
        ILineToken(0, 1), // Hello_
        ILineToken(6, 2), // world,_
        ILineToken(13, 3), // this_
        ILineToken(18, 4), // is_
        ILineToken(21, 5), // a_
        ILineToken(23, 6), // lovely_
        ILineToken(30, 7), // day
      ],
    );

String renderLineTokens(LineTokens tokens) {
  final StringBuffer result = StringBuffer();
  final String str = tokens.getLineContent();
  int lastOffset = 0;
  for (int i = 0; i < tokens.getCount(); i++) {
    result.write(str.substring(lastOffset, tokens.getEndOffset(i)));
    result.write('(${tokens.getMetadata(i)})');
    lastOffset = tokens.getEndOffset(i);
  }
  return result.toString();
}

class ITestViewLineToken {
  ITestViewLineToken(this.endIndex, this.foreground);

  final int endIndex;
  final int foreground;

  @override
  bool operator ==(Object other) =>
      other is ITestViewLineToken &&
      other.endIndex == endIndex &&
      other.foreground == foreground;

  @override
  int get hashCode => Object.hash(endIndex, foreground);

  @override
  String toString() => '($endIndex, $foreground)';
}

void assertViewLineTokens(IViewLineTokens actual, List<ITestViewLineToken> expected) {
  final List<ITestViewLineToken> result = <ITestViewLineToken>[];
  for (int i = 0; i < actual.getCount(); i++) {
    result.add(
        ITestViewLineToken(actual.getEndOffset(i), actual.getForeground(i)));
  }
  if (result.length != expected.length) {
    throw StateError('mismatch: $result != $expected');
  }
  for (int i = 0; i < result.length; i++) {
    if (result[i] != expected[i]) {
      throw StateError('mismatch: $result != $expected');
    }
  }
}

void assertEq(Object? actual, Object? expected) {
  if (actual != expected) {
    throw StateError('mismatch: $actual != $expected');
  }
}

void runAll() {
  {
    final LineTokens lineTokens = createTestLineTokens();
    assertEq(
        renderLineTokens(lineTokens),
        'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely '
        '(196608)day(229376)');

    final LineTokens lineTokens2 = lineTokens.withInserted(<({int offset, String text, int tokenMetadata})>[
      (offset: 0, text: '1', tokenMetadata: 0),
      (offset: 6, text: '2', tokenMetadata: 0),
      (offset: 9, text: '3', tokenMetadata: 0),
    ]) as LineTokens;
    assertEq(
        renderLineTokens(lineTokens2),
        '1(0)Hello (32768)2(0)wor(65536)3(0)ld, (65536)this (98304)is '
        '(131072)a (163840)lovely (196608)day(229376)');
  }
  {
    final LineTokens lineTokens = createTestLineTokens();
    final LineTokens lineTokens2 = lineTokens.withInserted(<({int offset, String text, int tokenMetadata})>[
      (offset: 0, text: '1', tokenMetadata: 0),
      (offset: 0, text: '2', tokenMetadata: 0),
      (offset: 0, text: '3', tokenMetadata: 0),
    ]) as LineTokens;
    assertEq(
        renderLineTokens(lineTokens2),
        '1(0)2(0)3(0)Hello (32768)world, (65536)this (98304)is (131072)a '
        '(163840)lovely (196608)day(229376)');
  }
  {
    final LineTokens lineTokens = createTestLineTokens();
    final LineTokens lineTokens2 = lineTokens.withInserted(<({int offset, String text, int tokenMetadata})>[
      (
        offset: 'Hello world, this is a lovely day'.length - 1,
        text: '1',
        tokenMetadata: 0,
      ),
      (
        offset: 'Hello world, this is a lovely day'.length,
        text: '2',
        tokenMetadata: 0,
      ),
    ]) as LineTokens;
    assertEq(
        renderLineTokens(lineTokens2),
        'Hello (32768)world, (65536)this (98304)is (131072)a (163840)lovely '
        '(196608)da(229376)1(0)y(229376)2(0)');
  }
  {
    final LineTokens lineTokens = createTestLineTokens();
    assertEq(lineTokens.getLineContent(), 'Hello world, this is a lovely day');
    assertEq(lineTokens.getLineContent().length, 33);
    assertEq(lineTokens.getCount(), 7);
    final List<List<int>> offsets = <List<int>>[
      <int>[0, 6],
      <int>[6, 13],
      <int>[13, 18],
      <int>[18, 21],
      <int>[21, 23],
      <int>[23, 30],
      <int>[30, 33],
    ];
    for (int i = 0; i < offsets.length; i++) {
      assertEq(lineTokens.getStartOffset(i), offsets[i][0]);
      assertEq(lineTokens.getEndOffset(i), offsets[i][1]);
    }
  }
  {
    final LineTokens lineTokens = createTestLineTokens();
    final List<int> expected = <int>[
      0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 4, 4,
      5, 5, 5, 5, 5, 5, 5, 6, 6, 6, 6, 6,
    ];
    for (int i = 0; i < expected.length; i++) {
      assertEq(lineTokens.findTokenIndexAtOffset(i), expected[i]);
    }
  }
  final List<ITestViewLineToken> baseExpected = <ITestViewLineToken>[
    ITestViewLineToken(6, 1),
    ITestViewLineToken(13, 2),
    ITestViewLineToken(18, 3),
    ITestViewLineToken(21, 4),
    ITestViewLineToken(23, 5),
    ITestViewLineToken(30, 6),
    ITestViewLineToken(33, 7),
  ];
  {
    final LineTokens lineTokens = createTestLineTokens();
    assertViewLineTokens(lineTokens.inflate(), baseExpected);
  }
  {
    final LineTokens lineTokens = createTestLineTokens();
    assertViewLineTokens(lineTokens.sliceAndInflate(0, 33, 0), baseExpected);
    assertViewLineTokens(lineTokens.sliceAndInflate(0, 32, 0), <ITestViewLineToken>[
      ITestViewLineToken(6, 1),
      ITestViewLineToken(13, 2),
      ITestViewLineToken(18, 3),
      ITestViewLineToken(21, 4),
      ITestViewLineToken(23, 5),
      ITestViewLineToken(30, 6),
      ITestViewLineToken(32, 7),
    ]);
    assertViewLineTokens(lineTokens.sliceAndInflate(0, 30, 0), <ITestViewLineToken>[
      ITestViewLineToken(6, 1),
      ITestViewLineToken(13, 2),
      ITestViewLineToken(18, 3),
      ITestViewLineToken(21, 4),
      ITestViewLineToken(23, 5),
      ITestViewLineToken(30, 6),
    ]);
    assertViewLineTokens(lineTokens.sliceAndInflate(0, 30, 1), <ITestViewLineToken>[
      ITestViewLineToken(7, 1),
      ITestViewLineToken(14, 2),
      ITestViewLineToken(19, 3),
      ITestViewLineToken(22, 4),
      ITestViewLineToken(24, 5),
      ITestViewLineToken(31, 6),
    ]);
    assertViewLineTokens(lineTokens.sliceAndInflate(6, 18, 0), <ITestViewLineToken>[
      ITestViewLineToken(7, 2),
      ITestViewLineToken(12, 3),
    ]);
    assertViewLineTokens(lineTokens.sliceAndInflate(7, 18, 0), <ITestViewLineToken>[
      ITestViewLineToken(6, 2),
      ITestViewLineToken(11, 3),
    ]);
    assertViewLineTokens(lineTokens.sliceAndInflate(6, 17, 0), <ITestViewLineToken>[
      ITestViewLineToken(7, 2),
      ITestViewLineToken(11, 3),
    ]);
    assertViewLineTokens(lineTokens.sliceAndInflate(6, 19, 0), <ITestViewLineToken>[
      ITestViewLineToken(7, 2),
      ITestViewLineToken(12, 3),
      ITestViewLineToken(13, 4),
    ]);
  }
}
