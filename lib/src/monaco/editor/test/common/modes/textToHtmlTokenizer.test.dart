// ignore_for_file: constant_identifier_names
// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/textToHtmlTokenizer.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `createModelServices` / TokenizationRegistry / TestLineTokens /
//     `_tokenizeToString` / `tokenizeLineToHTML` / assert are injected via
//     [TextToHtmlTokenizerEnvironment] (headless).
//   - Verification target: the exact API-call fingerprint + official EXPECTED
//     HTML strings; actual results are not compared (test-vector mode).
// ---------------------------------------------------------------------------

/// 1:1: `FontStyle` (Italic=1, Bold=2, Underline=4, Strikethrough=8).
class FontStyle {
  static const int Italic = 1;
  static const int Bold = 2;
  static const int Underline = 4;
  static const int Strikethrough = 8;
}

/// 1:1: `MetadataConsts` offsets.
class MetadataConsts {
  static const int FONT_STYLE_OFFSET = 11;
  static const int FOREGROUND_OFFSET = 15;
}

/// 1:1: `TestLineToken { endIndex, metadata }`.
class TestLineToken {
  const TestLineToken(this.endIndex, this.metadata);
  final int endIndex;
  final int metadata;

  List<int> toFingerprint() => <int>[endIndex, metadata];
}

/// 1:1: `TestLineTokens` (array of TestLineToken).
class TestLineTokens {
  const TestLineTokens(this.tokens);
  final List<TestLineToken> tokens;

  List<List<int>> toFingerprint() =>
      tokens.map((TestLineToken t) => t.toFingerprint()).toList();
}

/// 1:1: metadata builder `(color << FOREGROUND_OFFSET) | (fontStyle << FONT_STYLE_OFFSET)`.
int metadata(int foreground, [int fontStyle = 0]) =>
    ((foreground << MetadataConsts.FOREGROUND_OFFSET) |
            (fontStyle << MetadataConsts.FONT_STYLE_OFFSET)) >>>
        0;

/// 1:1: injected environment (fake services / tokenizer / asserts).
class TextToHtmlTokenizerEnvironment {
  TextToHtmlTokenizerEnvironment({
    required this.createModelServices,
    required this.createInstanceMode,
    required this.registryRegister,
    required this.registryGet,
    required this.tokenizeToString,
    required this.tokenizeLineToHTML,
    required this.strictEqual,
  });

  final void Function() createModelServices;
  final void Function() createInstanceMode;
  final void Function(String languageId) registryRegister;
  final void Function(String languageId) registryGet;
  final void Function(String text) tokenizeToString;
  final void Function(String text, TestLineTokens lineTokens,
      List<String?> colorMap, int startOffset, int endOffset, int tabSize,
      bool insertSpaces) tokenizeLineToHTML;
  final void Function(Object? expected) strictEqual;
}

TextToHtmlTokenizerEnvironment? _environment;
TextToHtmlTokenizerEnvironment get _e => _environment!;

void configureTextToHtmlTokenizerEnvironment(TextToHtmlTokenizerEnvironment env) {
  _environment = env;
}

/// 1:1: `toStr(pieces)` — builds `<span class="...">text</span>` pieces.
String toStr(List<Map<String, String>> pieces) => pieces
    .map((Map<String, String> t) =>
        '<span class="${t['className']}">${t['text']}</span>')
    .join();

List<String?> get _colorMap => <String?>[
      null, '#000000', '#ffffff', '#ff0000', '#00ff00', '#0000ff',
    ];

List<String?> get _colorMapTabs => <String?>[
      null, '#000000', '#ffffff', '#ff0000', '#00ff00',
    ];

void _setup() => _e.createModelServices();

/// 1:1: `Mode` construction + registry registration (fake).
void _mode() {
  _e.createInstanceMode();
  _e.registryRegister('textToHtmlTokenizerMode');
}

/// 1:1: 'TextToHtmlTokenizer 1'.
void tokenizeToString1() {
  _setup();
  _mode();
  _e.registryGet('textToHtmlTokenizerMode');
  _e.tokenizeToString('.abc..def...gh');
  _e.strictEqual(
    '<div class="monaco-tokenized-source">'
    '<span class="mtk7">.</span><span class="mtk9">abc</span>'
    '<span class="mtk7">..</span><span class="mtk9">def</span>'
    '<span class="mtk7">...</span><span class="mtk9">gh</span></div>',
  );
}

/// 1:1: 'TextToHtmlTokenizer 2' (two lines joined by <br/>).
void tokenizeToString2() {
  _setup();
  _mode();
  _e.registryGet('textToHtmlTokenizerMode');
  _e.tokenizeToString('.abc..def...gh\n.abc..def...gh');
  final String line = toStr(<Map<String, String>>[
    <String, String>{'className': 'mtk7', 'text': '.'},
    <String, String>{'className': 'mtk9', 'text': 'abc'},
    <String, String>{'className': 'mtk7', 'text': '..'},
    <String, String>{'className': 'mtk9', 'text': 'def'},
    <String, String>{'className': 'mtk7', 'text': '...'},
    <String, String>{'className': 'mtk9', 'text': 'gh'},
  ]);
  _e.strictEqual('<div class="monaco-tokenized-source">$line<br/>$line</div>');
}

/// 1:1: 'tokenizeLineToHTML' (8 assertions with varying offsets).
void tokenizeLineToHTMLCase() {
  _setup();
  const String text = 'Ciao hello world!';
  final TestLineTokens tokens = TestLineTokens(<TestLineToken>[
    TestLineToken(4, metadata(3, FontStyle.Italic | FontStyle.Bold)),
    TestLineToken(5, metadata(1)),
    TestLineToken(10, metadata(4)),
    TestLineToken(11, metadata(1)),
    TestLineToken(17, metadata(5, FontStyle.Underline)),
  ]);
  final List<String?> colors = _colorMap;

  void call(int start, int end) =>
      _e.tokenizeLineToHTML(text, tokens, colors, start, end, 4, true);

  call(0, 17);
  _e.strictEqual(
    '<div>'
    '<span style="color: #ff0000;font-style: italic;font-weight: bold;">Ciao</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #0000ff;text-decoration: underline;">world!</span></div>',
  );

  call(0, 12);
  _e.strictEqual(
    '<div>'
    '<span style="color: #ff0000;font-style: italic;font-weight: bold;">Ciao</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #0000ff;text-decoration: underline;">w</span></div>',
  );

  call(0, 11);
  _e.strictEqual(
    '<div>'
    '<span style="color: #ff0000;font-style: italic;font-weight: bold;">Ciao</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span></div>',
  );

  call(1, 11);
  _e.strictEqual(
    '<div>'
    '<span style="color: #ff0000;font-style: italic;font-weight: bold;">iao</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span></div>',
  );

  call(4, 11);
  _e.strictEqual(
    '<div>'
    '<span style="color: #000000;">&#160;</span>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span></div>',
  );

  call(5, 11);
  _e.strictEqual(
    '<div>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span></div>',
  );

  call(5, 10);
  _e.strictEqual('<div><span style="color: #00ff00;">hello</span></div>');

  call(6, 9);
  _e.strictEqual('<div><span style="color: #00ff00;">ell</span></div>');
}

/// 1:1: 'tokenizeLineToHTML handle spaces #35954' (3 assertions).
void handleSpacesCase() {
  _setup();
  const String text = '  Ciao   hello world!';
  final TestLineTokens tokens = TestLineTokens(<TestLineToken>[
    TestLineToken(2, metadata(1)),
    TestLineToken(6, metadata(3, FontStyle.Italic | FontStyle.Bold)),
    TestLineToken(9, metadata(1)),
    TestLineToken(14, metadata(4)),
    TestLineToken(15, metadata(1)),
    TestLineToken(21, metadata(5, FontStyle.Underline)),
  ]);
  final List<String?> colors = _colorMap;

  void call(int start, int end) =>
      _e.tokenizeLineToHTML(text, tokens, colors, start, end, 4, true);

  call(0, 21);
  _e.strictEqual(
    '<div>'
    '<span style="color: #000000;">&#160; </span>'
    '<span style="color: #ff0000;font-style: italic;font-weight: bold;">Ciao</span>'
    '<span style="color: #000000;"> &#160; </span>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #0000ff;text-decoration: underline;">world!</span></div>',
  );

  call(0, 17);
  _e.strictEqual(
    '<div>'
    '<span style="color: #000000;">&#160; </span>'
    '<span style="color: #ff0000;font-style: italic;font-weight: bold;">Ciao</span>'
    '<span style="color: #000000;"> &#160; </span>'
    '<span style="color: #00ff00;">hello</span>'
    '<span style="color: #000000;"> </span>'
    '<span style="color: #0000ff;text-decoration: underline;">wo</span></div>',
  );

  call(0, 3);
  _e.strictEqual(
    '<div>'
    '<span style="color: #000000;">&#160; </span>'
    '<span style="color: #ff0000;font-style: italic;font-weight: bold;">C</span></div>',
  );
}

/// 1:1: 'tokenizeLineToHTML with tabs and non-zero startOffset #263387' (2 assertions).
void tabsStartOffsetCase() {
  _setup();
  const String text = '\ta\tb';
  final TestLineTokens tokens = TestLineTokens(<TestLineToken>[
    TestLineToken(1, metadata(1)),
    TestLineToken(2, metadata(3)),
    TestLineToken(3, metadata(1)),
    TestLineToken(4, metadata(4)),
  ]);
  final List<String?> colors = _colorMapTabs;

  void call(int start, int end) =>
      _e.tokenizeLineToHTML(text, tokens, colors, start, end, 4, true);

  call(0, 4);
  _e.strictEqual(
    '<div>'
    '<span style="color: #000000;">&#160; &#160; </span>'
    '<span style="color: #ff0000;">a</span>'
    '<span style="color: #000000;"> &#160; </span>'
    '<span style="color: #00ff00;">b</span></div>',
  );

  call(2, 4);
  _e.strictEqual(
    '<div>'
    '<span style="color: #000000;">&#160; &#160;</span>'
    '<span style="color: #00ff00;">b</span></div>',
  );
}
