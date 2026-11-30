// 1:1 replay of editor/test/common/view_layout/viewLineRenderer.test.ts (subset).
// Truth: tool/ts2dart/_batch467_truth.cjs -> batch467_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;
import '../lib/src/monaco/editor/common/view_layout/line_decorations.dart'
    show LineDecoration;
import '../lib/src/monaco/editor/common/tokens/line_tokens.dart'
    show IViewLineTokens;
import '../lib/src/monaco/editor/common/view_layout/view_line_renderer.dart'
    show RenderLineInput, renderViewLine2;
import '../lib/src/monaco/editor/test/common/core/test_line_token.dart'
    show TestLineToken, TestLineTokens;

IViewLineTokens _tokens(String line, [List<int>? ends]) =>
    TestLineTokens((ends ?? <int>[line.length])
        .map((int e) => TestLineToken(e, 0))
        .toList());

Map<String, Object?> _run({
  String lineContent = '',
  bool isBasicASCII = true,
  List<int>? tokenEnds,
  int tabSize = 4,
  int stopRenderingLineAfter = -1,
  String renderWhitespace = 'none',
  bool renderControlCharacters = false,
  bool useTwoCellFullwidthCharacters = false,
  bool renderNewLineWhenEmpty = false,
  List<OffsetRange>? selectionsOnLine,
  int spaceWidth = 10,
  int middotWidth = 10,
  int wsmiddotWidth = 10,
}) {
  final RenderLineInput input = RenderLineInput(
    false, // useMonospaceOptimizations
    true, // canUseHalfwidthRightwardsArrow
    lineContent,
    false, // continuesWithWrappedLine
    isBasicASCII,
    false, // containsRTL
    0, // fauxIndentLength
    _tokens(lineContent, tokenEnds),
    const <LineDecoration>[], // lineDecorations
    tabSize,
    0, // startVisibleColumn
    spaceWidth,
    middotWidth,
    wsmiddotWidth,
    stopRenderingLineAfter,
    renderWhitespace,
    renderControlCharacters,
    false, // fontLigatures
    selectionsOnLine,
    null, // textDirection
    14, // verticalScrollbarSize
    renderNewLineWhenEmpty,
    useTwoCellFullwidthCharacters,
  );
  final Object out = renderViewLine2(input);
  return <String, Object?>{
    'html': (out as dynamic).html as String,
    'mapping': ((out as dynamic).characterMapping.inflate() as List)
        .map((dynamic e) => (e as List).cast<int>())
        .toList(),
    'foreign': (out as dynamic).containsForeignElements as int,
  };
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch467_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{
    'spaces': _run(lineContent: 'a  b'),
    'escaping': _run(lineContent: 'a<b>&'),
    'tabs': _run(lineContent: 'a\tb', tabSize: 4),
    'empty': _run(),
    'emptyNewLine': _run(renderNewLineWhenEmpty: true),
    'twoParts': _run(lineContent: 'abcd', tokenEnds: <int>[2, 4]),
    'overflow': _run(lineContent: 'abcdefgh', stopRenderingLineAfter: 4),
    'wsAll': _run(lineContent: ' a  b ', renderWhitespace: 'all', spaceWidth: 0, middotWidth: 0, wsmiddotWidth: 0),
    'wsBoundary': _run(lineContent: ' a  b ', renderWhitespace: 'boundary', spaceWidth: 0, middotWidth: 0, wsmiddotWidth: 0),
    'wsSelection': _run(
        lineContent: ' a  b ',
        renderWhitespace: 'selection',
        selectionsOnLine: <OffsetRange>[OffsetRange(1, 4)],
        spaceWidth: 0, middotWidth: 0, wsmiddotWidth: 0),
    'wsTrailing': _run(lineContent: ' a  b ', renderWhitespace: 'trailing', spaceWidth: 0, middotWidth: 0, wsmiddotWidth: 0),
    'controlChars': _run(
        lineContent: 'a\u0000b',
        renderControlCharacters: true,
        isBasicASCII: false),
    'fullwidth': _run(
        lineContent: '漢abc',
        useTwoCellFullwidthCharacters: true,
        isBasicASCII: false),
  };

  test('renderViewLine2 matches the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
