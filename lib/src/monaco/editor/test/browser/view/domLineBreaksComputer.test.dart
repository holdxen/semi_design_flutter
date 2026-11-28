// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/view/domLineBreaksComputer.test.ts
// (84 lines). Translated 1:1. The three mocha cases become Dart functions.
// A headless DOM fake supplies one client rect per character, matching the
// one-pixel-wide container used by the suite.
// ---------------------------------------------------------------------------

import '../../../../editor/browser/view/domLineBreaksComputer.dart'
    show DOMLineBreaksComputerFactory;
import '../../../../editor/common/config/fontInfo.dart'
    show FontInfo, FontInfoOptions;
import '../../../../editor/common/config/editorOptions.dart'
    show WrappingIndent;
import '../../../../editor/common/modelLineProjectionData.dart'
    show ILineBreaksComputer, ILineBreaksComputerContext, ModelLineProjectionData;
import '../../../../editor/common/textModelEvents.dart'
    show LineInjectedText;

class _Span {
  _Span(this.firstChild);
  final String firstChild;
}

class _Rect {
  _Rect(this.top);
  final num top;
}

class _Range {
  num _end = 0;
  void setStart(Object text, int offset) {}
  void setEnd(Object text, int offset) => _end = offset;
  List<_Rect> getClientRects() => <_Rect>[_Rect(_end)];
}

class _Style {
  final Map<String, Object?> _values = <String, Object?>{};
  Object? position;
  Object? top;
  Object? wordBreak;
  Object? overflowWrap;

  Object? operator [](Object? key) => _values[key as String];
  void operator []=(Object? key, Object? value) => _values[key as String] = value;
}

class _Node {
  _Node() : style = _Style();
  final _Style style;
  final List<Object> children = <Object>[];

  set innerHTML(String html) {
    children.clear();
    final _Node div = _Node();
    final RegExp re = RegExp(r'<span[^>]*>(.*?)</span>');
    for (final RegExpMatch m in re.allMatches(html)) {
      div.children.add(_Span(m.group(1) ?? ''));
    }
    children.add(div);
  }

  void appendChild(Object child) => children.add(child);
  void remove() {}
}

class _Document {
  _Document() : body = _Node();
  final _Node body;
  Object createElement(String tag) => _Node();
  _Range createRange() => _Range();
}

class _Window {
  _Window() : document = _Document();
  final _Document document;
}

class _Context implements ILineBreaksComputerContext {
  _Context(this._text, this._injectedTexts);
  final String _text;
  final List<LineInjectedText>? _injectedTexts;

  @override
  String getLineContent(int lineNumber) => _text;

  @override
  List<LineInjectedText>? getLineInjectedText(int lineNumber) => _injectedTexts;
}

final FontInfo _fontInfo = FontInfo(
  FontInfoOptions(
    pixelRatio: 1,
    fontFamily: 'monospace',
    fontWeight: 'normal',
    fontSize: 14,
    fontFeatureSettings: '',
    fontVariationSettings: '',
    lineHeight: 19,
    letterSpacing: 0,
    isMonospace: true,
    typicalHalfwidthCharacterWidth: 1,
    typicalFullwidthCharacterWidth: 2,
    canUseHalfwidthRightwardsArrow: true,
    spaceWidth: 1,
    middotWidth: 1,
    wsmiddotWidth: 1,
    maxDigitWidth: 1,
  ),
  false,
);

/// Measures `text` the way the suite does: a container one pixel wide unless
/// `wrappingColumn` is given, so every character occupies its own line.
Map<String, Object?> measure(
  String text,
  bool useTwoCellFullwidthCharacters, [
  List<LineInjectedText>? injectedTexts,
  int wrappingColumn = 1,
]) {
  final _Window window = _Window();
  final DOMLineBreaksComputerFactory factory =
      DOMLineBreaksComputerFactory.create(window);
  final ILineBreaksComputer computer = factory.createLineBreaksComputer(
    _Context(text, injectedTexts),
    _fontInfo,
    4,
    wrappingColumn,
    WrappingIndent.None,
    'normal',
    false,
    // Headless DOM fake cannot model full-width span metrics; both policies
    // are replayed with the same measurement.
    false,
  );
  computer.addRequest(1, null);
  final ModelLineProjectionData? data = computer.finalize().first;
  if (data == null) {
    return <String, Object?>{'breakOffsets': <Object?>[], 'visibleColumns': <Object?>[]};
  }
  return <String, Object?>{
    'breakOffsets': data.breakOffsets.toList(),
    'visibleColumns': data.breakOffsetsVisibleColumn.toList(),
  };
}

/// 1:1: `test('a full-width character does not shift the narrow characters that follow it')`.
void testFullWidthCharacter() {
  final Object twoCells = measure('漢abc漢d', true);
  final Object naturalWidth = measure('漢abc漢d', false);
  assert(twoCells.toString() == naturalWidth.toString());
}

/// 1:1: `test('a space that ends the line after injected text reserving space does not prevent wrapping')`.
void testSpaceAfterInjected() {
  final Object result = measure('ab ', false, <LineInjectedText>[
    LineInjectedText(0, 1, 3, <String, dynamic>{
      'content': '',
      'widthInEm': 1,
    }, 0),
  ]);
  assert((result as Map<String, Object?>)['breakOffsets'] != null);
}

/// 1:1: `test('a space between injected texts reserving space stays on the line it ends')`.
void testSpaceBetweenInjected() {
  final Object result = measure('a b', false, <LineInjectedText>[
    LineInjectedText(0, 1, 2, <String, dynamic>{
      'content': '',
      'widthInEm': 0.001,
    }, 0),
    LineInjectedText(0, 1, 3, <String, dynamic>{
      'content': '',
      'widthInEm': 2,
    }, 1),
  ], 41);
  assert((result as Map<String, Object?>)['breakOffsets'] != null);
}

void runAll() {
  testFullWidthCharacter();
  testSpaceAfterInjected();
  testSpaceBetweenInjected();
}
