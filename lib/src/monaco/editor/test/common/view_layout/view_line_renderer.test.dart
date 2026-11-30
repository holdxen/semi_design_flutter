// Generated 1:1 from viewLineRenderer.test.ts with replay recorders.
import 'dart:convert' show jsonEncode;
import '../../../../base/common/char_code.dart' show CharCode;
import '../../../../base/common/strings.dart' as strings;
import '../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../common/encoded_token_attributes.dart' show MetadataConsts;
import '../../../common/model.dart' show TextDirection;
import '../../../common/tokens/line_tokens.dart' show IViewLineTokens;
import '../../../common/view_layout/line_decorations.dart'
    show LineDecoration;
import '../../../common/view_layout/view_line_renderer.dart' as vr;

import '../../../common/view_model/inline_decorations.dart'
    show InlineDecorationType;
import '../core/test_line_token.dart' show TestLineToken, TestLineTokens;

typedef CharacterMapping = vr.CharacterMapping;
typedef DomPosition = vr.DomPosition;
typedef RenderLineOutput2 = vr.RenderLineOutput2;

class RenderLineInput extends vr.RenderLineInput {
  RenderLineInput(
    bool useMonospaceOptimizations,
    bool canUseHalfwidthRightwardsArrow,
    String lineContent,
    bool continuesWithWrappedLine,
    bool isBasicASCII,
    bool containsRTL,
    int fauxIndentLength,
    Object lineTokens,
    List<Object?> lineDecorations,
    int tabSize,
    int startVisibleColumn,
    int spaceWidth,
    int middotWidth,
    int wsmiddotWidth,
    int stopRenderingLineAfter,
    String renderWhitespace,
    bool renderControlCharacters,
    bool fontLigatures,
    List<Object?>? selectionsOnLine,
    Object? textDirection,
    int verticalScrollbarSize, [
    bool renderNewLineWhenEmpty = false,
    bool useTwoCellFullwidthCharacters = false,
  ]) : super(
          useMonospaceOptimizations,
          canUseHalfwidthRightwardsArrow,
          lineContent,
          continuesWithWrappedLine,
          isBasicASCII,
          containsRTL,
          fauxIndentLength,
          lineTokens as IViewLineTokens,
          lineDecorations.cast<LineDecoration>(),
          tabSize,
          startVisibleColumn,
          spaceWidth,
          middotWidth,
          wsmiddotWidth,
          stopRenderingLineAfter,
          renderWhitespace,
          renderControlCharacters,
          fontLigatures,
          selectionsOnLine?.cast<OffsetRange>(),
          textDirection as int?,
          verticalScrollbarSize,
          renderNewLineWhenEmpty,
          useTwoCellFullwidthCharacters,
        );
}

RenderLineOutput2 renderViewLine2(RenderLineInput input) =>
    vr.renderViewLine2(input);

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
void _add(List<Object?> entry) =>
    (records[currentCase] ??= <Object?>[]).add(entry);
void _check(Object? a, Object? b) =>
    _add(<Object?>['eq', a.toString(), b.toString()]);
Object? _norm(Object? v) {
  if (v is List) return <Object?>['@list', ...v.map(_norm)];
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    return <Object?>[
      '@obj',
      ...keys.map((String k) => <Object?>[k, _norm(v[k])]),
    ];
  }
  if (v is DomPosition) {
    return _norm(<String, Object?>{
      'partIndex': v.partIndex,
      'charIndex': v.charIndex,
    });
  }
  return v;
}
void _checkJson(Object? a, Object? b) =>
    _add(<Object?>['json', jsonEncode(_norm(a)), jsonEncode(_norm(b))]);
void _assertSnapshot(Object? value, [String ext = '']) =>
    _add(<Object?>['snapshot', jsonEncode(_norm(value)), ext]);

IViewLineTokens createViewLineTokens(List<Object?> tokens) =>
    TestLineTokens(tokens.cast<TestLineToken>());

RenderLineInput createRenderLineInput(Map<String, Object?> opts) =>
    _createRenderLineInput(opts);

RenderLineOutput2 renderViewLine(RenderLineInput input) =>
    renderViewLine2(input);

TestLineToken createPart(int endIndex, int foreground) => TestLineToken(
    endIndex,
    ((foreground << MetadataConsts.foregroundOffset) & 0xFFFFFFFF));

class _Inflated {
  _Inflated(this.html, this.mapping);
  final List<String> html;
  final List<List<int>> mapping;
}

_Inflated inflateRenderLineOutput(RenderLineOutput2 out) {
  String html = out.html;
  if (html.startsWith('<span>')) html = html.replaceFirst('<span>', '');
  if (html.endsWith('</span>')) {
    html = html.substring(0, html.length - '</span>'.length);
  }
  final List<String> spans = <String>[];
  int lastIndex = 0;
  while (true) {
    final int newIndex = html.indexOf('<span', lastIndex + 1);
    if (newIndex == -1) break;
    spans.add(html.substring(lastIndex, newIndex));
    lastIndex = newIndex;
  }
  spans.add(html.substring(lastIndex));
  return _Inflated(spans, out.characterMapping.inflate());
}

int _asInt(Object? value) => value is num ? value.round() : value as int;

RenderLineInput _createRenderLineInput(Map<String, Object?> opts) {
  Object? get(String key, [Object? fallback]) => opts.containsKey(key) ? opts[key] : fallback;
  final List<LineDecoration> decorations =
      (get('lineDecorations', <Object?>[]) as List<Object?>)
          .cast<LineDecoration>();
  final Object? selectionsRaw = get('selectionsOnLine');
  final List<OffsetRange>? selections = selectionsRaw == null
      ? null
      : (selectionsRaw as List<Object?>).cast<OffsetRange>();
  return RenderLineInput(
    get('useMonospaceOptimizations', false) as bool,
    get('canUseHalfwidthRightwardsArrow', true) as bool,
    get('lineContent', '') as String,
    get('continuesWithWrappedLine', false) as bool,
    get('isBasicASCII', true) as bool,
    get('containsRTL', false) as bool,
    _asInt(get('fauxIndentLength', 0)),
    get('lineTokens', createViewLineTokens(<TestLineToken>[])) as IViewLineTokens,
    decorations,
    _asInt(get('tabSize', 4)),
    _asInt(get('startVisibleColumn', 0)),
    _asInt(get('spaceWidth', 10)),
    _asInt(get('middotWidth', 10)),
    _asInt(get('wsmiddotWidth', 10)),
    _asInt(get('stopRenderingLineAfter', -1)),
    get('renderWhitespace', 'none') as String,
    get('renderControlCharacters', false) as bool,
    get('fontLigatures', false) as bool,
    selections,
    get('textDirection', TextDirection.LTR) as int,
    _asInt(get('verticalScrollbarSize', 14)),
    get('renderNewLineWhenEmpty', false) as bool,
    get('useTwoCellFullwidthCharacters', false) as bool,
  );
}

String cell(num width) => ' style="width:${width}px"';

List<String> render(String lineContent, [Map<String, Object?>? opts]) {
  final Map<String, Object?> merged = <String, Object?>{
    'lineContent': lineContent,
    'isBasicASCII': strings.isBasicASCII(lineContent),
    'containsRTL': strings.containsRTL(lineContent),
    'lineTokens': createViewLineTokens(<Object?>[createPart(lineContent.length, 1)]),
    'useTwoCellFullwidthCharacters': true,
  };
  if (opts != null) merged.addAll(opts);
  return inflateRenderLineOutput(renderViewLine(_createRenderLineInput(merged))).html;
}

void assertSplitsTokens(String message, String lineContent,
    List<Object?> expectedOutput, [bool fontLigatures = false]) {
  final IViewLineTokens tokens =
      createViewLineTokens(<Object?>[createPart(lineContent.length, 1)]);
  final RenderLineOutput2 actual = renderViewLine(_createRenderLineInput(
    <String, Object?>{'lineContent': lineContent, 'lineTokens': tokens,
      if (fontLigatures) 'fontLigatures': true},
  ));
  _check(actual.html, '<span>${expectedOutput.join('')}</span>');
}

_Inflated testCreateLineParts(bool fontIsMonospace, String lineContent,
    List<Object?> tokens, int fauxIndentLength, String renderWhitespace,
    List<Object?>? selections) {
  final RenderLineOutput2 actual = renderViewLine(_createRenderLineInput(
    <String, Object?>{
      'useMonospaceOptimizations': fontIsMonospace,
      'lineContent': lineContent,
      'fauxIndentLength': fauxIndentLength,
      'lineTokens': createViewLineTokens(tokens),
      'renderWhitespace': renderWhitespace,
      'selectionsOnLine': selections,
    },
  ));
  return inflateRenderLineOutput(actual);
}

void assertCharacterReplacement(String lineContent, int tabSize,
    String expected, List<Object?> expectedCharOffsetInPart) {
  final RenderLineOutput2 actual = renderViewLine2(_createRenderLineInput(
    <String, Object?>{
      'lineContent': lineContent,
      'isBasicASCII': strings.isBasicASCII(lineContent),
      'lineTokens': createViewLineTokens(<TestLineToken>[
        TestLineToken(lineContent.length, 0),
      ]),
      'tabSize': tabSize,
      'spaceWidth': 0,
      'middotWidth': 0,
      'wsmiddotWidth': 0,
    },
  ));
  _check(actual.html, '<span><span class="mtk0">$expected</span></span>');
  final List<Object?> info = expectedCharOffsetInPart
      .map((Object? absoluteOffset) =>
          <Object?>[absoluteOffset, <Object?>[0, absoluteOffset]])
      .toList();
  assertCharacterMapping3(actual.characterMapping, info);
}

void assertParts(String lineContent, int tabSize, List<Object?> parts,
    String expected, List<Object?> info) {
  final RenderLineOutput2 actual = renderViewLine2(_createRenderLineInput(
    <String, Object?>{
      'lineContent': lineContent,
      'lineTokens': createViewLineTokens(parts),
      'tabSize': tabSize,
      'spaceWidth': 0,
      'middotWidth': 0,
      'wsmiddotWidth': 0,
    },
  ));
  _check(actual.html, '<span>$expected</span>');
  assertCharacterMapping3(actual.characterMapping, info);
}

void Function(int, int, int, int) createTestGetColumnOfLinePartOffset(
    String lineContent, int tabSize, List<Object?> parts,
    List<Object?> expectedPartLengths) {
  final RenderLineOutput2 out = renderViewLine2(_createRenderLineInput(
    <String, Object?>{
      'lineContent': lineContent,
      'tabSize': tabSize,
      'lineTokens': createViewLineTokens(parts),
    },
  ));
  return (int partIndex, int partLength, int offset, int expected) {
    final int actualColumn =
        out.characterMapping.getColumn(DomPosition(partIndex, offset), partLength);
    _check(actualColumn, expected);
  };
}

void assertCharacterMapping3(
    CharacterMapping actual, List<Object?> expectedInfo) {
  for (int i = 0; i < expectedInfo.length; i++) {
    final List<Object?> info = expectedInfo[i] as List<Object?>;
    final int horizontalOffset = info[0] as int;
    final List<Object?> partChar = info[1] as List<Object?>;
    final int partIndex = partChar[0] as int;
    final int charIndex = partChar[1] as int;
    final DomPosition actualDomPosition = actual.getDomPosition(i + 1);
    _checkJson(actualDomPosition, DomPosition(partIndex, charIndex));
    int partLength = charIndex + 1;
    for (int j = i + 1; j < expectedInfo.length; j++) {
      final List<Object?> nextInfo = expectedInfo[j] as List<Object?>;
      final List<Object?> nextPartChar = nextInfo[1] as List<Object?>;
      final int nextPartIndex = nextPartChar[0] as int;
      final int nextCharIndex = nextPartChar[1] as int;
      if (nextPartIndex == partIndex) {
        partLength = nextCharIndex + 1;
      } else {
        break;
      }
    }
    final int actualColumn =
        actual.getColumn(DomPosition(partIndex, charIndex), partLength);
    _check(actualColumn, i + 1);
    final int actualHorizontalOffset = actual.getHorizontalOffset(i + 1);
    _check(actualHorizontalOffset, horizontalOffset);
  }
  _check(actual.length, expectedInfo.length);
}

void test_000() {
  currentCase = 'renderViewLine :: replaces spaces';
  assertCharacterReplacement(" ", 4, " ", <Object?>[0, 1]);
  assertCharacterReplacement("  ", 4, "  ", <Object?>[0, 1, 2]);
  assertCharacterReplacement("a  b", 4, "a  b", <Object?>[0, 1, 2, 3, 4]);
}

void test_001() {
  currentCase = 'renderViewLine :: escapes HTML markup';
  assertCharacterReplacement("a<b", 4, "a&lt;b", <Object?>[0, 1, 2, 3]);
  assertCharacterReplacement("a>b", 4, "a&gt;b", <Object?>[0, 1, 2, 3]);
  assertCharacterReplacement("a&b", 4, "a&amp;b", <Object?>[0, 1, 2, 3]);
}

void test_002() {
  currentCase = 'renderViewLine :: replaces some bad characters';
  assertCharacterReplacement("a b", 4, "a&#00;b", <Object?>[0, 1, 2, 3]);
  assertCharacterReplacement("a" + String.fromCharCode(CharCode.UTF8_BOM) + "b", 4, "a�b", <Object?>[0, 1, 2, 3]);
  assertCharacterReplacement("a b", 4, "a�b", <Object?>[0, 1, 2, 3]);
}

void test_003() {
  currentCase = 'renderViewLine :: handles tabs';
  assertCharacterReplacement("	", 4, "    ", <Object?>[0, 4]);
  assertCharacterReplacement("x	", 4, "x   ", <Object?>[0, 1, 4]);
  assertCharacterReplacement("xx	", 4, "xx  ", <Object?>[0, 1, 2, 4]);
  assertCharacterReplacement("xxx	", 4, "xxx ", <Object?>[0, 1, 2, 3, 4]);
  assertCharacterReplacement("xxxx	", 4, "xxxx    ", <Object?>[0, 1, 2, 3, 4, 8]);
}

void test_004() {
  currentCase = 'renderViewLine :: empty line';
  assertParts("", 4, <Object?>[], "<span></span>", <Object?>[]);
}

void test_005() {
  currentCase = 'renderViewLine :: uses part type';
  assertParts("x", 4, <Object?>[createPart(1, 10)], "<span class=\"mtk10\">x</span>", <Object?>[<Object?>[0, <Object?>[0, 0]], <Object?>[1, <Object?>[0, 1]]]);
  assertParts("x", 4, <Object?>[createPart(1, 20)], "<span class=\"mtk20\">x</span>", <Object?>[<Object?>[0, <Object?>[0, 0]], <Object?>[1, <Object?>[0, 1]]]);
  assertParts("x", 4, <Object?>[createPart(1, 30)], "<span class=\"mtk30\">x</span>", <Object?>[<Object?>[0, <Object?>[0, 0]], <Object?>[1, <Object?>[0, 1]]]);
}

void test_006() {
  currentCase = 'renderViewLine :: two parts';
  assertParts("xy", 4, <Object?>[createPart(1, 1), createPart(2, 2)], "<span class=\"mtk1\">x</span><span class=\"mtk2\">y</span>", <Object?>[<Object?>[0, <Object?>[0, 0]], <Object?>[1, <Object?>[1, 0]], <Object?>[2, <Object?>[1, 1]]]);
  assertParts("xyz", 4, <Object?>[createPart(1, 1), createPart(3, 2)], "<span class=\"mtk1\">x</span><span class=\"mtk2\">yz</span>", <Object?>[<Object?>[0, <Object?>[0, 0]], <Object?>[1, <Object?>[1, 0]], <Object?>[2, <Object?>[1, 1]], <Object?>[3, <Object?>[1, 2]]]);
  assertParts("xyz", 4, <Object?>[createPart(2, 1), createPart(3, 2)], "<span class=\"mtk1\">xy</span><span class=\"mtk2\">z</span>", <Object?>[<Object?>[0, <Object?>[0, 0]], <Object?>[1, <Object?>[0, 1]], <Object?>[2, <Object?>[1, 0]], <Object?>[3, <Object?>[1, 1]]]);
}

void test_007() {
  currentCase = 'renderViewLine :: overflow';
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': "Hello world!", 'lineTokens': createViewLineTokens(<Object?>[createPart(1, 0), createPart(2, 1), createPart(3, 2), createPart(4, 3), createPart(5, 4), createPart(6, 5), createPart(7, 6), createPart(8, 7), createPart(9, 8), createPart(10, 9), createPart(11, 10), createPart(12, 11)]), 'stopRenderingLineAfter': 6, 'renderWhitespace': "boundary"}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_008() {
  currentCase = 'renderViewLine :: typical';
  var lineContent = "	    export class Game { // http://test.com     ";
  var lineTokens = createViewLineTokens(<Object?>[createPart(5, 1), createPart(11, 2), createPart(12, 3), createPart(17, 4), createPart(18, 5), createPart(22, 6), createPart(23, 7), createPart(24, 8), createPart(25, 9), createPart(28, 10), createPart(43, 11), createPart(48, 12)]);
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'lineTokens': lineTokens, 'renderWhitespace': "boundary"}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_009() {
  currentCase = 'renderViewLine :: issue-2255-1';
  var lineContent = "			cursorStyle:						(prevOpts.cursorStyle !== newOpts.cursorStyle),";
  var lineTokens = createViewLineTokens(<Object?>[createPart(3, 1), createPart(15, 2), createPart(21, 3), createPart(22, 4), createPart(43, 5), createPart(45, 6), createPart(46, 7), createPart(66, 8), createPart(67, 9), createPart(68, 10)]);
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_010() {
  currentCase = 'renderViewLine :: issue-2255-2';
  var lineContent = " 			cursorStyle:						(prevOpts.cursorStyle !== newOpts.cursorStyle),";
  var lineTokens = createViewLineTokens(<Object?>[createPart(4, 1), createPart(16, 2), createPart(22, 3), createPart(23, 4), createPart(44, 5), createPart(46, 6), createPart(47, 7), createPart(67, 8), createPart(68, 9), createPart(69, 10)]);
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_011() {
  currentCase = 'renderViewLine :: issue-91178';
  var lineContent = "//just a comment";
  var lineTokens = createViewLineTokens(<Object?>[createPart(16, 1)]);
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'canUseHalfwidthRightwardsArrow': false, 'lineContent': lineContent, 'lineTokens': lineTokens, 'lineDecorations': <Object?>[LineDecoration(13, 13, "dec1", InlineDecorationType.After), LineDecoration(13, 13, "dec2", InlineDecorationType.Before)]}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_012() {
  currentCase = 'renderViewLine :: monaco-280';
  var lineContent = "var קודמות = \"מיותר קודמות צ'ט של, אם לשון העברית שינויים ויש, אם\";";
  var lineTokens = createViewLineTokens(<Object?>[createPart(3, 6), createPart(13, 1), createPart(66, 20), createPart(67, 1)]);
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'isBasicASCII': false, 'containsRTL': true, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_013() {
  currentCase = 'renderViewLine :: issue-137036';
  var lineContent = "<option value=\"العربية\">العربية</option>";
  var lineTokens = createViewLineTokens(<Object?>[createPart(1, 2), createPart(7, 3), createPart(8, 4), createPart(13, 5), createPart(14, 4), createPart(23, 6), createPart(24, 2), createPart(31, 4), createPart(33, 2), createPart(39, 3), createPart(40, 2)]);
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'isBasicASCII': false, 'containsRTL': true, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_014() {
  currentCase = 'renderViewLine :: issue-99589';
  var lineContent = "    [\"🖨️ چاپ فاکتور\",\"🎨 تنظیمات\"]";
  var lineTokens = createViewLineTokens(<Object?>[createPart(5, 2), createPart(21, 3), createPart(22, 2), createPart(34, 3), createPart(35, 2)]);
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': lineContent, 'isBasicASCII': false, 'containsRTL': true, 'lineTokens': lineTokens, 'renderWhitespace': "all"}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_015() {
  currentCase = 'renderViewLine :: issue-260239';
  var lineContent = "<p class=\"myclass\" title=\"العربي\">نشاط التدويل!</p>";
  var lineTokens = createViewLineTokens(<Object?>[createPart(1, 1), createPart(2, 2), createPart(3, 3), createPart(8, 4), createPart(9, 5), createPart(10, 6), createPart(17, 7), createPart(18, 6), createPart(19, 3), createPart(24, 4), createPart(25, 5), createPart(26, 6), createPart(32, 8), createPart(33, 6), createPart(34, 1), createPart(47, 9), createPart(48, 1), createPart(49, 2), createPart(50, 2), createPart(51, 1)]);
  var _actual = renderViewLine(RenderLineInput(false, true, lineContent, false, false, true, 0, lineTokens, <Object?>[], 4, 0, 10, 10, 10, -1, "none", false, false, null, null, 14));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_016() {
  currentCase = 'renderViewLine :: issue-274604';
  var lineContent = "test.com##a:-abp-contains(إ)";
  var lineTokens = createViewLineTokens(<Object?>[createPart(lineContent.length, 1)]);
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'isBasicASCII': false, 'containsRTL': true, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_017() {
  currentCase = 'renderViewLine :: issue-277693';
  var lineContent = "نام کاربر: \${user.firstName}";
  var lineTokens = createViewLineTokens(<Object?>[createPart(9, 1), createPart(11, 1), createPart(13, 2), createPart(17, 3), createPart(18, 4), createPart(27, 3), createPart(28, 2)]);
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'isBasicASCII': false, 'containsRTL': true, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_018() {
  currentCase = 'renderViewLine :: issue-6885';
  var _lineText = "This is just a long line that contains very interesting text. This is just a long line that contains very interesting text.";
  assertSplitsTokens("49 chars", _lineText.substring(0, 0 + 49), <Object?>["<span class=\"mtk1\">This is just a long line that contains very inter</span>"]);
  assertSplitsTokens("50 chars", _lineText.substring(0, 0 + 50), <Object?>["<span class=\"mtk1\">This is just a long line that contains very intere</span>"]);
  assertSplitsTokens("51 chars", _lineText.substring(0, 0 + 51), <Object?>["<span class=\"mtk1\">This is just a long line that contains very intere</span>", "<span class=\"mtk1\">s</span>"]);
  assertSplitsTokens("99 chars", _lineText.substring(0, 0 + 99), <Object?>["<span class=\"mtk1\">This is just a long line that contains very intere</span>", "<span class=\"mtk1\">sting text. This is just a long line that contain</span>"]);
  assertSplitsTokens("100 chars", _lineText.substring(0, 0 + 100), <Object?>["<span class=\"mtk1\">This is just a long line that contains very intere</span>", "<span class=\"mtk1\">sting text. This is just a long line that contains</span>"]);
  assertSplitsTokens("101 chars", _lineText.substring(0, 0 + 101), <Object?>["<span class=\"mtk1\">This is just a long line that contains very intere</span>", "<span class=\"mtk1\">sting text. This is just a long line that contains</span>", "<span class=\"mtk1\"> </span>"]);
}

void test_019() {
  currentCase = 'renderViewLine :: issue-21476';
  var _lineText = "This is just a long line that contains very interesting text. This is just a long line that contains very interesting text.";
  assertSplitsTokens("101 chars", _lineText.substring(0, 0 + 101), <Object?>["<span class=\"mtk1\">This is just a long line that contains very </span>", "<span class=\"mtk1\">interesting text. This is just a long line that </span>", "<span class=\"mtk1\">contains </span>"], true);
}

void test_020() {
  currentCase = 'renderViewLine :: issue-20624';
  var lineContent = "a𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷";
  var lineTokens = createViewLineTokens(<Object?>[createPart(lineContent.length, 1)]);
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'isBasicASCII': false, 'lineTokens': lineTokens}));
  _assertSnapshot(inflateRenderLineOutput(actual).html.join(''), 'html');
}

void test_021() {
  currentCase = 'renderViewLine :: issue-6885-rtl';
  var lineContent = "את גרמנית בהתייחסות שמו, שנתי המשפט אל חפש, אם כתב אחרים ולחבר. של התוכן אודות בויקיפדיה כלל, של עזרה כימיה היא. על עמוד יוצרים מיתולוגיה סדר, אם שכל שתפו לעברית שינויים, אם שאלות אנגלית עזה. שמות בקלות מה סדר.";
  var lineTokens = createViewLineTokens(<Object?>[createPart(lineContent.length, 1)]);
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'isBasicASCII': false, 'containsRTL': true, 'lineTokens': lineTokens}));
  _assertSnapshot(actual.html, 'html');
}

void test_022() {
  currentCase = 'renderViewLine :: issue-95685';
  var lineContent = "var ftext = [ \"Und\", \"dann\", \"eines\"];";
  var lineTokens = createViewLineTokens(<Object?>[createPart(lineContent.length, 1)]);
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'isBasicASCII': false, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_023() {
  currentCase = 'renderViewLine :: issue-19673';
  var lineContent = "    MongoCallback<string>): void {";
  var lineTokens = createViewLineTokens(<Object?>[createPart(17, 1), createPart(18, 2), createPart(24, 3), createPart(26, 4), createPart(27, 5), createPart(28, 6), createPart(32, 7), createPart(34, 8)]);
  var _actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': lineContent, 'fauxIndentLength': 4, 'lineTokens': lineTokens}));
  var inflated = inflateRenderLineOutput(_actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_024() {
  currentCase = 'renderViewLine2 :: issue-18616';
  var lineContent = "https://microsoft.com";
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'lineTokens': createViewLineTokens(<Object?>[createPart(21, 3)]), 'lineDecorations': <Object?>[LineDecoration(1, 22, "link", InlineDecorationType.Regular)]}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_025() {
  currentCase = 'renderViewLine2 :: issue-19207';
  var lineContent = "'let url = `http://***/_api/web/lists/GetByTitle(\\'Teambuildingaanvragen\\')/items`;'";
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': lineContent, 'lineTokens': createViewLineTokens(<Object?>[createPart(49, 6), createPart(51, 4), createPart(72, 6), createPart(74, 4), createPart(84, 6)]), 'lineDecorations': <Object?>[LineDecoration(13, 51, "detected-link", InlineDecorationType.Regular)]}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_026() {
  currentCase = 'renderViewLine2 :: simple';
  var actual = testCreateLineParts(false, "Hello world!", <Object?>[createPart(12, 1)], 0, "none", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_027() {
  currentCase = 'renderViewLine2 :: two-tokens';
  var actual = testCreateLineParts(false, "Hello world!", <Object?>[createPart(6, 1), createPart(12, 2)], 0, "none", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_028() {
  currentCase = 'renderViewLine2 :: ws-4-leading';
  var actual = testCreateLineParts(false, "    Hello world!    ", <Object?>[createPart(4, 1), createPart(6, 2), createPart(20, 3)], 0, "boundary", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_029() {
  currentCase = 'renderViewLine2 :: ws-8-leading';
  var actual = testCreateLineParts(false, "        Hello world!        ", <Object?>[createPart(8, 1), createPart(10, 2), createPart(28, 3)], 0, "boundary", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_030() {
  currentCase = 'renderViewLine2 :: ws-2-tabs';
  var actual = testCreateLineParts(false, "		Hello world!	", <Object?>[createPart(2, 1), createPart(4, 2), createPart(15, 3)], 0, "boundary", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_031() {
  currentCase = 'renderViewLine2 :: ws-mixed';
  var actual = testCreateLineParts(false, "  		  Hello world! 	  	   	    ", <Object?>[createPart(6, 1), createPart(8, 2), createPart(31, 3)], 0, "boundary", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_032() {
  currentCase = 'renderViewLine2 :: ws-faux-indent';
  var actual = testCreateLineParts(false, "		  Hello world! 	  	   	    ", <Object?>[createPart(4, 1), createPart(6, 2), createPart(29, 3)], 2, "boundary", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_033() {
  currentCase = 'renderViewLine2 :: ws-monospace';
  var actual = testCreateLineParts(true, "		  Hello world! 	  	   	    ", <Object?>[createPart(4, 1), createPart(6, 2), createPart(29, 3)], 2, "boundary", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_034() {
  currentCase = 'renderViewLine2 :: ws-middle';
  var actual = testCreateLineParts(false, "it  it it  it", <Object?>[createPart(6, 1), createPart(7, 2), createPart(13, 3)], 0, "boundary", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_035() {
  currentCase = 'renderViewLine2 :: ws-all-middle';
  var actual = testCreateLineParts(false, " Hello world!	", <Object?>[createPart(4, 0), createPart(6, 1), createPart(14, 2)], 0, "all", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_036() {
  currentCase = 'renderViewLine2 :: ws-sel-none';
  var actual = testCreateLineParts(false, " Hello world!	", <Object?>[createPart(4, 0), createPart(6, 1), createPart(14, 2)], 0, "selection", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_037() {
  currentCase = 'renderViewLine2 :: ws-sel-whole';
  var actual = testCreateLineParts(false, " Hello world!	", <Object?>[createPart(4, 0), createPart(6, 1), createPart(14, 2)], 0, "selection", <Object?>[OffsetRange(0, 14)]);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_038() {
  currentCase = 'renderViewLine2 :: ws-sel-partial';
  var actual = testCreateLineParts(false, " Hello world!	", <Object?>[createPart(4, 0), createPart(6, 1), createPart(14, 2)], 0, "selection", <Object?>[OffsetRange(0, 5)]);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_039() {
  currentCase = 'renderViewLine2 :: ws-sel-multiple';
  var actual = testCreateLineParts(false, " Hello world!	", <Object?>[createPart(4, 0), createPart(6, 1), createPart(14, 2)], 0, "selection", <Object?>[OffsetRange(0, 5), OffsetRange(9, 14)]);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_040() {
  currentCase = 'renderViewLine2 :: ws-sel-unsorted';
  var actual = testCreateLineParts(false, " Hello world!	", <Object?>[createPart(4, 0), createPart(6, 1), createPart(14, 2)], 0, "selection", <Object?>[OffsetRange(9, 14), OffsetRange(0, 5)]);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_041() {
  currentCase = 'renderViewLine2 :: ws-sel-adjacent';
  var actual = testCreateLineParts(false, " * S", <Object?>[createPart(4, 0)], 0, "selection", <Object?>[OffsetRange(0, 1), OffsetRange(1, 2), OffsetRange(2, 3)]);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_042() {
  currentCase = 'renderViewLine2 :: ws-trail-no-trail';
  var actual = testCreateLineParts(false, " Hello world!", <Object?>[createPart(4, 0), createPart(6, 1), createPart(14, 2)], 0, "trailing", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_043() {
  currentCase = 'renderViewLine2 :: ws-trail-with-trail';
  var actual = testCreateLineParts(false, " Hello world! 	", <Object?>[createPart(4, 0), createPart(6, 1), createPart(15, 2)], 0, "trailing", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_044() {
  currentCase = 'renderViewLine2 :: ws-trail-8-8';
  var actual = testCreateLineParts(false, "        Hello world!        ", <Object?>[createPart(8, 1), createPart(10, 2), createPart(28, 3)], 0, "trailing", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_045() {
  currentCase = 'renderViewLine2 :: ws-trail-only';
  var actual = testCreateLineParts(false, " 	 ", <Object?>[createPart(2, 0), createPart(3, 1)], 0, "trailing", null);
  _assertSnapshot(actual.html.join(""), 'html');
  _assertSnapshot(actual.mapping);
}

void test_046() {
  currentCase = 'renderViewLine2 :: unsorted-deco';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': "Hello world", 'lineTokens': createViewLineTokens(<Object?>[createPart(11, 0)]), 'lineDecorations': <Object?>[LineDecoration(5, 7, "a", InlineDecorationType.Regular), LineDecoration(1, 3, "b", InlineDecorationType.Regular), LineDecoration(2, 8, "c", InlineDecorationType.Regular)]}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_047() {
  currentCase = 'renderViewLine2 :: issue-11485';
  var lineContent = "	bla";
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'lineTokens': createViewLineTokens(<Object?>[createPart(4, 3)]), 'lineDecorations': <Object?>[LineDecoration(1, 2, "before", InlineDecorationType.Before)], 'renderWhitespace': "all", 'fontLigatures': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_048() {
  currentCase = 'renderViewLine2 :: issue-32436';
  var lineContent = "	bla";
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'lineTokens': createViewLineTokens(<Object?>[createPart(4, 3)]), 'lineDecorations': <Object?>[LineDecoration(2, 3, "before", InlineDecorationType.Before)], 'renderWhitespace': "all", 'fontLigatures': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_049() {
  currentCase = 'renderViewLine2 :: issue-30133';
  var lineContent = "";
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': lineContent, 'lineTokens': createViewLineTokens(<Object?>[createPart(0, 3)]), 'lineDecorations': <Object?>[LineDecoration(1, 2, "before", InlineDecorationType.Before)], 'renderWhitespace': "all", 'fontLigatures': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_050() {
  currentCase = 'renderViewLine2 :: issue-37208';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "  1. 🙏", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(7, 3)]), 'lineDecorations': <Object?>[LineDecoration(7, 8, "inline-folded", InlineDecorationType.After)], 'tabSize': 2, 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_051() {
  currentCase = 'renderViewLine2 :: issue-37401';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "", 'lineTokens': createViewLineTokens(<Object?>[createPart(0, 3)]), 'lineDecorations': <Object?>[LineDecoration(1, 1, "before", InlineDecorationType.Before), LineDecoration(1, 1, "after", InlineDecorationType.After)], 'tabSize': 2, 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_052() {
  currentCase = 'renderViewLine2 :: issue-118759';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "", 'lineTokens': createViewLineTokens(<Object?>[createPart(0, 3)]), 'lineDecorations': <Object?>[LineDecoration(1, 1, "after1", InlineDecorationType.After), LineDecoration(1, 1, "after2", InlineDecorationType.After), LineDecoration(1, 1, "before1", InlineDecorationType.Before), LineDecoration(1, 1, "before2", InlineDecorationType.Before)], 'tabSize': 2, 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_053() {
  currentCase = 'renderViewLine2 :: issue-38935';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "	}", 'lineTokens': createViewLineTokens(<Object?>[createPart(2, 3)]), 'lineDecorations': <Object?>[LineDecoration(3, 3, "ced-TextEditorDecorationType2-5e9b9b3f-3 ced-TextEditorDecorationType2-3", InlineDecorationType.Before), LineDecoration(3, 3, "ced-TextEditorDecorationType2-5e9b9b3f-4 ced-TextEditorDecorationType2-4", InlineDecorationType.After)], 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_054() {
  currentCase = 'renderViewLine2 :: issue-136622';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "some text £", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(11, 3)]), 'lineDecorations': <Object?>[LineDecoration(5, 5, "inlineDec1", InlineDecorationType.After), LineDecoration(6, 6, "inlineDec2", InlineDecorationType.Before)], 'stopRenderingLineAfter': 10000, 'renderControlCharacters': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_055() {
  currentCase = 'renderViewLine2 :: issue-22832-1';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "asd = \"擦\"		#asd", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(15, 3)]), 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_056() {
  currentCase = 'renderViewLine2 :: issue-22832-2';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "asd = \"擦\"		#asd", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(15, 3)]), 'stopRenderingLineAfter': 10000, 'renderWhitespace': "all"}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_057() {
  currentCase = 'renderViewLine2 :: issue-22352-1';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "12345689012345678901234568901234567890123456890abába", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(53, 3)]), 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_058() {
  currentCase = 'renderViewLine2 :: issue-22352-2';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': " JoyShareல் பின்தொடர்ந்து, விடீயோ, ஜோக்குகள், அனிமேசன், நகைச்சுவை படங்கள் மற்றும் செய்திகளை பெறுவீர்", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(100, 3)]), 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_059() {
  currentCase = 'renderViewLine2 :: issue-42700';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': " वो ऐसा क्या है जो हमारे अंदर भी है और बाहर भी है। जिसकी वजह से हम सब हैं। जिसने इस सृष्टि की रचना की है।", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(105, 3)]), 'stopRenderingLineAfter': 10000}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_060() {
  currentCase = 'renderViewLine2 :: issue-38123';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'lineContent': "This is a long line which never uses more than two spaces. ", 'continuesWithWrappedLine': true, 'lineTokens': createViewLineTokens(<Object?>[createPart(59, 3)]), 'stopRenderingLineAfter': 10000, 'renderWhitespace': "boundary"}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_061() {
  currentCase = 'renderViewLine2 :: issue-33525-1';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'canUseHalfwidthRightwardsArrow': false, 'lineContent': "append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to", 'lineTokens': createViewLineTokens(<Object?>[createPart(194, 3)]), 'stopRenderingLineAfter': 10000, 'fontLigatures': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_062() {
  currentCase = 'renderViewLine2 :: issue-33525-2';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'canUseHalfwidthRightwardsArrow': false, 'lineContent': "appenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatato", 'lineTokens': createViewLineTokens(<Object?>[createPart(194, 3)]), 'stopRenderingLineAfter': 10000, 'fontLigatures': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_063() {
  currentCase = 'renderViewLine2 :: issue-91936';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': "                    else if (\$s = 08) then '\\b'", 'lineTokens': createViewLineTokens(<Object?>[createPart(20, 1), createPart(24, 15), createPart(25, 1), createPart(27, 15), createPart(28, 1), createPart(29, 1), createPart(29, 1), createPart(31, 16), createPart(32, 1), createPart(33, 1), createPart(34, 1), createPart(36, 6), createPart(36, 1), createPart(37, 1), createPart(38, 1), createPart(42, 15), createPart(43, 1), createPart(47, 11)]), 'stopRenderingLineAfter': 10000, 'renderWhitespace': "selection", 'selectionsOnLine': <Object?>[OffsetRange(0, 47)], 'middotWidth': 11, 'wsmiddotWidth': 11}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_064() {
  currentCase = 'renderViewLine2 :: issue-119416';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'canUseHalfwidthRightwardsArrow': false, 'lineContent': "[" + String.fromCharCode(127) + "] [" + String.fromCharCode(0) + "]", 'lineTokens': createViewLineTokens(<Object?>[createPart(7, 3)]), 'stopRenderingLineAfter': 10000, 'renderControlCharacters': true, 'fontLigatures': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_065() {
  currentCase = 'renderViewLine2 :: issue-116939';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'canUseHalfwidthRightwardsArrow': false, 'lineContent': "transferBalance(5678,${String.fromCharCode(0x202E)}6776,4321${String.fromCharCode(0x202C)},\"USD\");", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(42, 3)]), 'stopRenderingLineAfter': 10000, 'renderControlCharacters': true}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_066() {
  currentCase = 'renderViewLine2 :: issue-124038';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'useMonospaceOptimizations': true, 'canUseHalfwidthRightwardsArrow': false, 'lineContent': "    if", 'lineTokens': createViewLineTokens(<Object?>[createPart(4, 1), createPart(6, 2)]), 'lineDecorations': <Object?>[LineDecoration(7, 7, "ced-1-TextEditorDecorationType2-17c14d98-3 ced-1-TextEditorDecorationType2-3", InlineDecorationType.Before), LineDecoration(7, 7, "ced-1-TextEditorDecorationType2-17c14d98-4 ced-1-TextEditorDecorationType2-4", InlineDecorationType.After), LineDecoration(7, 7, "ced-ghost-text-1-4", InlineDecorationType.After)], 'stopRenderingLineAfter': 10000, 'renderWhitespace': "all"}));
  var inflated = inflateRenderLineOutput(actual);
  _assertSnapshot(inflated.html.join(""), 'html');
  _assertSnapshot(inflated.mapping);
}

void test_067() {
  currentCase = 'renderViewLine2 :: getColumnOfLinePartOffset 1 - simple text';
  var testGetColumnOfLinePartOffset = createTestGetColumnOfLinePartOffset("hello world", 4, <Object?>[createPart(11, 1)], <Object?>[11]);
  testGetColumnOfLinePartOffset(0, 11, 0, 1);
  testGetColumnOfLinePartOffset(0, 11, 1, 2);
  testGetColumnOfLinePartOffset(0, 11, 2, 3);
  testGetColumnOfLinePartOffset(0, 11, 3, 4);
  testGetColumnOfLinePartOffset(0, 11, 4, 5);
  testGetColumnOfLinePartOffset(0, 11, 5, 6);
  testGetColumnOfLinePartOffset(0, 11, 6, 7);
  testGetColumnOfLinePartOffset(0, 11, 7, 8);
  testGetColumnOfLinePartOffset(0, 11, 8, 9);
  testGetColumnOfLinePartOffset(0, 11, 9, 10);
  testGetColumnOfLinePartOffset(0, 11, 10, 11);
  testGetColumnOfLinePartOffset(0, 11, 11, 12);
}

void test_068() {
  currentCase = 'renderViewLine2 :: getColumnOfLinePartOffset 2 - regular JS';
  var testGetColumnOfLinePartOffset = createTestGetColumnOfLinePartOffset("var x = 3;", 4, <Object?>[createPart(3, 1), createPart(4, 2), createPart(5, 3), createPart(8, 4), createPart(9, 5), createPart(10, 6)], <Object?>[3, 1, 1, 3, 1, 1]);
  testGetColumnOfLinePartOffset(0, 3, 0, 1);
  testGetColumnOfLinePartOffset(0, 3, 1, 2);
  testGetColumnOfLinePartOffset(0, 3, 2, 3);
  testGetColumnOfLinePartOffset(0, 3, 3, 4);
  testGetColumnOfLinePartOffset(1, 1, 0, 4);
  testGetColumnOfLinePartOffset(1, 1, 1, 5);
  testGetColumnOfLinePartOffset(2, 1, 0, 5);
  testGetColumnOfLinePartOffset(2, 1, 1, 6);
  testGetColumnOfLinePartOffset(3, 3, 0, 6);
  testGetColumnOfLinePartOffset(3, 3, 1, 7);
  testGetColumnOfLinePartOffset(3, 3, 2, 8);
  testGetColumnOfLinePartOffset(3, 3, 3, 9);
  testGetColumnOfLinePartOffset(4, 1, 0, 9);
  testGetColumnOfLinePartOffset(4, 1, 1, 10);
  testGetColumnOfLinePartOffset(5, 1, 0, 10);
  testGetColumnOfLinePartOffset(5, 1, 1, 11);
}

void test_069() {
  currentCase = 'renderViewLine2 :: getColumnOfLinePartOffset 3 - tab with tab size 6';
  var testGetColumnOfLinePartOffset = createTestGetColumnOfLinePartOffset("	", 6, <Object?>[createPart(1, 1)], <Object?>[6]);
  testGetColumnOfLinePartOffset(0, 6, 0, 1);
  testGetColumnOfLinePartOffset(0, 6, 1, 1);
  testGetColumnOfLinePartOffset(0, 6, 2, 1);
  testGetColumnOfLinePartOffset(0, 6, 3, 1);
  testGetColumnOfLinePartOffset(0, 6, 4, 2);
  testGetColumnOfLinePartOffset(0, 6, 5, 2);
  testGetColumnOfLinePartOffset(0, 6, 6, 2);
}

void test_070() {
  currentCase = 'renderViewLine2 :: getColumnOfLinePartOffset 4 - once indented line, tab size 4';
  var testGetColumnOfLinePartOffset = createTestGetColumnOfLinePartOffset("	function", 4, <Object?>[createPart(1, 1), createPart(9, 2)], <Object?>[4, 8]);
  testGetColumnOfLinePartOffset(0, 4, 0, 1);
  testGetColumnOfLinePartOffset(0, 4, 1, 1);
  testGetColumnOfLinePartOffset(0, 4, 2, 1);
  testGetColumnOfLinePartOffset(0, 4, 3, 2);
  testGetColumnOfLinePartOffset(0, 4, 4, 2);
  testGetColumnOfLinePartOffset(1, 8, 0, 2);
  testGetColumnOfLinePartOffset(1, 8, 1, 3);
  testGetColumnOfLinePartOffset(1, 8, 2, 4);
  testGetColumnOfLinePartOffset(1, 8, 3, 5);
  testGetColumnOfLinePartOffset(1, 8, 4, 6);
  testGetColumnOfLinePartOffset(1, 8, 5, 7);
  testGetColumnOfLinePartOffset(1, 8, 6, 8);
  testGetColumnOfLinePartOffset(1, 8, 7, 9);
  testGetColumnOfLinePartOffset(1, 8, 8, 10);
}

void test_071() {
  currentCase = 'renderViewLine2 :: getColumnOfLinePartOffset 5 - twice indented line, tab size 4';
  var testGetColumnOfLinePartOffset = createTestGetColumnOfLinePartOffset("		function", 4, <Object?>[createPart(2, 1), createPart(10, 2)], <Object?>[8, 8]);
  testGetColumnOfLinePartOffset(0, 8, 0, 1);
  testGetColumnOfLinePartOffset(0, 8, 1, 1);
  testGetColumnOfLinePartOffset(0, 8, 2, 1);
  testGetColumnOfLinePartOffset(0, 8, 3, 2);
  testGetColumnOfLinePartOffset(0, 8, 4, 2);
  testGetColumnOfLinePartOffset(0, 8, 5, 2);
  testGetColumnOfLinePartOffset(0, 8, 6, 2);
  testGetColumnOfLinePartOffset(0, 8, 7, 3);
  testGetColumnOfLinePartOffset(0, 8, 8, 3);
  testGetColumnOfLinePartOffset(1, 8, 0, 3);
  testGetColumnOfLinePartOffset(1, 8, 1, 4);
  testGetColumnOfLinePartOffset(1, 8, 2, 5);
  testGetColumnOfLinePartOffset(1, 8, 3, 6);
  testGetColumnOfLinePartOffset(1, 8, 4, 7);
  testGetColumnOfLinePartOffset(1, 8, 5, 8);
  testGetColumnOfLinePartOffset(1, 8, 6, 9);
  testGetColumnOfLinePartOffset(1, 8, 7, 10);
  testGetColumnOfLinePartOffset(1, 8, 8, 11);
}

void test_072() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: a lone full-width character is centered in two cells';
  _checkJson(render("漢"), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>"]);
}

void test_073() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: every full-width character of a run gets its own cell';
  _checkJson(render("漢字"), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">字</span>"]);
}

void test_074() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: narrow characters around a full-width character stay in shared parts';
  _checkJson(render("ab漢cd"), <Object?>["<span class=\"mtk1\">ab</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>", "<span class=\"mtk1\">cd</span>"]);
}

void test_075() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: a full-width character at either end of the line is centered';
  _checkJson(render("漢a漢"), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>", "<span class=\"mtk1\">a</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>"]);
}

void test_076() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: full-width forms of ASCII characters are centered';
  _checkJson(render("Ａ１！"), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">Ａ</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">１</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">！</span>"]);
}

void test_077() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: CJK punctuation is centered';
  _checkJson(render("あ、い。"), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">あ</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">、</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">い</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">。</span>"]);
}

void test_078() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: Hangul Jamo outside the shared full-width classification is left alone';
  var hangulJamo = "ᄀ";
  _checkJson(render(hangulJamo), <Object?>["<span class=\"mtk1\">${hangulJamo}</span>"]);
}

void test_079() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: half-width katakana is left alone';
  _checkJson(render("ｱｲｳ"), <Object?>["<span class=\"mtk1\">ｱｲｳ</span>"]);
}

void test_080() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: non-ASCII narrow characters are left alone';
  _checkJson(render("Ünïcödé"), <Object?>["<span class=\"mtk1\">Ünïcödé</span>"]);
}

void test_081() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: characters included by the shared full-width classification are centered';
  var vaiSyllable = "ꔀ";
  _checkJson(render(vaiSyllable), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">${vaiSyllable}</span>"]);
}

void test_082() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: the cell width follows the space width';
  _checkJson(render("漢", <String, Object?>{'spaceWidth': 7.5}), <Object?>["<span${cell(15)} class=\"mtk1 mtkfullwidth\">漢</span>"]);
}

void test_083() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: nothing changes when the setting is off';
  _checkJson(render("ab漢cd", <String, Object?>{'useTwoCellFullwidthCharacters': false}), <Object?>["<span class=\"mtk1\">ab漢cd</span>"]);
}

void test_084() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: basic ASCII lines are untouched';
  _checkJson(render("abcd"), <Object?>["<span class=\"mtk1\">abcd</span>"]);
}

void test_085() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: RTL parts preserve bidi isolation without centering';
  _checkJson(render("漢عربى"), <Object?>["<span style=\"unicode-bidi:isolate\" class=\"mtk1\">漢</span>", "<span style=\"unicode-bidi:isolate\" class=\"mtk1\">عربى</span>"]);
}

void test_086() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: a full-width character carrying a combining mark is centered by code point';
  _checkJson(render("あ́い"), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">あ</span>", "<span class=\"mtk1\">́</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">い</span>"]);
}

void test_087() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: a full-width character followed by a variation selector is centered by code point';
  _checkJson(render("神︀社"), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">神</span>", "<span class=\"mtk1\">︀</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">社</span>"]);
}

void test_088() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: characters outside the shared full-width classification are not centered';
  var ideograph = "𠀋";
  _checkJson(render("${ideograph}漢"), <Object?>["<span class=\"mtk1\">${ideograph}</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>"]);
}

void test_089() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: supplementary characters with variation selectors are left intact';
  var ideographWithVariationSelector = "𠀋︀";
  _checkJson(render(ideographWithVariationSelector), <Object?>["<span class=\"mtk1\">${ideographWithVariationSelector}</span>"]);
}

void test_090() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: emoji modifier and ZWJ sequences are left intact';
  var emojiWithModifier = "👩🏽";
  var emojiWithZwj = "👩‍💻";
  _checkJson(<String, Object?>{'modifier': render(emojiWithModifier), 'zwj': render(emojiWithZwj)}, <String, Object?>{'modifier': <Object?>["<span class=\"mtk1\">${emojiWithModifier}</span>"], 'zwj': <Object?>["<span class=\"mtk1\">${emojiWithZwj}</span>"]});
}

void test_091() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: token boundaries are preserved';
  _checkJson(render("ab漢cd", <String, Object?>{'lineTokens': createViewLineTokens(<Object?>[createPart(3, 1), createPart(5, 2)])}), <Object?>["<span class=\"mtk1\">ab</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>", "<span class=\"mtk2\">cd</span>"]);
}

void test_092() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: a token boundary in the middle of a run of full-width characters is preserved';
  _checkJson(render("漢字", <String, Object?>{'lineTokens': createViewLineTokens(<Object?>[createPart(1, 1), createPart(2, 2)])}), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>", "<span${cell(20)} class=\"mtk2 mtkfullwidth\">字</span>"]);
}

void test_093() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: inline decorations are preserved';
  _checkJson(render("a漢b", <String, Object?>{'lineDecorations': <Object?>[LineDecoration(1, 4, "link", InlineDecorationType.Regular)]}), <Object?>["<span class=\"mtk1 link\">a</span>", "<span${cell(20)} class=\"mtk1 link mtkfullwidth\">漢</span>", "<span class=\"mtk1 link\">b</span>"]);
}

void test_094() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: rendered whitespace next to a full-width character is preserved';
  _checkJson(render("  漢", <String, Object?>{'useMonospaceOptimizations': true, 'renderWhitespace': "all"}), <Object?>["<span class=\"mtkw\">·‌·‌</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>"]);
}

void test_095() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: stopRenderingLineAfter truncates before centering';
  _checkJson(render("漢字漢字", <String, Object?>{'stopRenderingLineAfter': 2}), <Object?>["<span${cell(20)} class=\"mtk1 mtkfullwidth\">漢</span>", "<span${cell(20)} class=\"mtk1 mtkfullwidth\">字</span>", "<span class=\"mtkoverflow\">Show more (2 chars)</span>"]);
}

void test_096() {
  currentCase = 'renderViewLine - useTwoCellFullwidthCharacters :: the character mapping is unaffected by the extra parts';
  var actual = renderViewLine(createRenderLineInput(<String, Object?>{'lineContent': "a漢b", 'isBasicASCII': false, 'lineTokens': createViewLineTokens(<Object?>[createPart(3, 1)]), 'useTwoCellFullwidthCharacters': true}));
  assertCharacterMapping3(actual.characterMapping, <Object?>[<Object?>[0, <Object?>[0, 0]], <Object?>[1, <Object?>[1, 0]], <Object?>[3, <Object?>[2, 0]], <Object?>[4, <Object?>[2, 1]]]);
}

void runAll() {
  test_000();
  test_001();
  test_002();
  test_003();
  test_004();
  test_005();
  test_006();
  test_007();
  test_008();
  test_009();
  test_010();
  test_011();
  test_012();
  test_013();
  test_014();
  test_015();
  test_016();
  test_017();
  test_018();
  test_019();
  test_020();
  test_021();
  test_022();
  test_023();
  test_024();
  test_025();
  test_026();
  test_027();
  test_028();
  test_029();
  test_030();
  test_031();
  test_032();
  test_033();
  test_034();
  test_035();
  test_036();
  test_037();
  test_038();
  test_039();
  test_040();
  test_041();
  test_042();
  test_043();
  test_044();
  test_045();
  test_046();
  test_047();
  test_048();
  test_049();
  test_050();
  test_051();
  test_052();
  test_053();
  test_054();
  test_055();
  test_056();
  test_057();
  test_058();
  test_059();
  test_060();
  test_061();
  test_062();
  test_063();
  test_064();
  test_065();
  test_066();
  test_067();
  test_068();
  test_069();
  test_070();
  test_071();
  test_072();
  test_073();
  test_074();
  test_075();
  test_076();
  test_077();
  test_078();
  test_079();
  test_080();
  test_081();
  test_082();
  test_083();
  test_084();
  test_085();
  test_086();
  test_087();
  test_088();
  test_089();
  test_090();
  test_091();
  test_092();
  test_093();
  test_094();
  test_095();
  test_096();
}
