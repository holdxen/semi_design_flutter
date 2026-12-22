// Upstream-derived tests for the standalone colorizer's
// `IColorizerOptions.tabSize` handling (MON-CORE-01).
//
// References (VS Code HEAD bfbf12b35b9, 1.148.0):
//   * src/vs/editor/standalone/browser/colorizer.ts:20-27
//     `IColorizerOptions { tabSize?: number }`.
//   * src/vs/editor/standalone/browser/colorizer.ts:52-63
//     `Colorizer.colorize`: `let tabSize = 4; if (options && typeof
//     options.tabSize === 'number') tabSize = options.tabSize;` — a numeric 0
//     is used literally (it is a `typeof` check, not `|| 4`).
//   * src/vs/editor/standalone/browser/colorizer.ts:104-109
//     `Colorizer.colorizeModelLine(model, lineNumber, tabSize = 4)` forwards
//     its `tabSize` argument to `colorizeLine`.
//   * src/vs/editor/standalone/browser/standaloneEditor.ts:353-366
//     `colorize(text, languageId, options)` and
//     `colorizeModelLine(model, lineNumber, tabSize = 4)`.
//   * src/vs/editor/common/viewLayout/viewLineRenderer.ts:1154-1161
//     `_renderLine`: a tab at visible column `c` emits
//     `tabSize - (c % tabSize)` spaces (the surrounding loop emits nothing
//     when that width is not positive); the line's visible column advances
//     after every emitted character.
//   * src/vs/base/common/strings.ts:717-767 `isFullWidthCharacter`: upstream
//     counts those code units as two visual columns.
//
// The port keeps its own simplified HTML shape (escaped text, plain spaces,
// `\n` between lines instead of upstream's nested spans / nbsp / `<br/>`)
// and uses upstream's metadata class names for every support: wave141
// switches classic supports to the encoded `Colorizer` path too
// (`mtk<foreground>` + font classes, same tab expansion, verified with the
// `monaco-editor` 0.57 Node oracle; unregistered languages take
// `_fakeColorize` -> `mtk1`), pinned here together with the tab-stop
// expansion.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

/// The token streams produced for `const <name> = <number>;` by the TypeScript
/// tokenizer (spans introduced by the port, not by this test).
String _tsConst(String name, String number) =>
    '<span class="mtk6">const</span>'
    '<span class="mtk1"> $name = </span>'
    '<span class="mtk7">$number</span>'
    '<span class="mtk1">;</span>';

void main() {
  late Monaco monaco;

  setUp(() => monaco = Monaco());
  tearDown(() => monaco.dispose());

  group('Monaco.colorize tabSize (IColorizerOptions.tabSize)', () {
    test('omitted tabSize defaults to 4', () {
      expect(monaco.colorize('\tx'), '<span class="mtk1">    x</span>');
      expect(monaco.colorize('a\tb'), '<span class="mtk1">a   b</span>');
      // The default is the same as an explicit tabSize of 4.
      expect(monaco.colorize('\tx'), monaco.colorize('\tx', tabSize: 4));
    });

    test('explicit tabSize sets the tab stop width', () {
      expect(
        monaco.colorize('\tx', tabSize: 2),
        '<span class="mtk1">  x</span>',
      );
      expect(
        monaco.colorize('\tx', tabSize: 3),
        '<span class="mtk1">   x</span>',
      );
      expect(
        monaco.colorize('\tx', tabSize: 8),
        '<span class="mtk1">        x</span>',
      );
      expect(
        monaco.colorize('a\tb', tabSize: 2),
        '<span class="mtk1">a b</span>',
      );
      expect(
        monaco.colorize('a\tb', tabSize: 8),
        '<span class="mtk1">a       b</span>',
      );
    });

    test('tabs mid-line advance to the next tab stop', () {
      // Visible column -> spaces: 1->3, 2->2, 3->1, 4->4 (tabSize 4).
      expect(
        monaco.colorize('a\tb', tabSize: 4),
        '<span class="mtk1">a   b</span>',
      );
      expect(
        monaco.colorize('ab\tc', tabSize: 4),
        '<span class="mtk1">ab  c</span>',
      );
      expect(
        monaco.colorize('abc\td', tabSize: 4),
        '<span class="mtk1">abc d</span>',
      );
      expect(
        monaco.colorize('abcd\te', tabSize: 4),
        '<span class="mtk1">abcd    e</span>',
      );
      // tabSize 3: column 1 -> 2 spaces; column 3 -> 3 spaces.
      expect(
        monaco.colorize('a\tb', tabSize: 3),
        '<span class="mtk1">a  b</span>',
      );
      expect(
        monaco.colorize('abc\td', tabSize: 3),
        '<span class="mtk1">abc   d</span>',
      );
    });

    test('consecutive tabs and spaces advance to the next stop', () {
      expect(
        monaco.colorize('\t\tx', tabSize: 4),
        '<span class="mtk1">        x</span>',
      );
      // A space already fills column 1, so the tab only needs 3 more.
      expect(
        monaco.colorize(' \tx', tabSize: 4),
        '<span class="mtk1">    x</span>',
      );
      // 'a' at column 1 -> tab fills to 4 -> next tab fills 4..8.
      expect(
        monaco.colorize('a\t\tb', tabSize: 4),
        '<span class="mtk1">a       b</span>',
      );
    });

    test('line breaks restart the visible column', () {
      expect(
        monaco.colorize('a\tb\nc\td', tabSize: 4),
        '<span class="mtk1">a   b</span>\n'
        '<span class="mtk1">c   d</span>',
      );
      expect(
        monaco.colorize('a\tb\nc\td', tabSize: 2),
        '<span class="mtk1">a b</span>\n'
        '<span class="mtk1">c d</span>',
      );
      expect(
        monaco.colorize('abcd\n\tx', tabSize: 4),
        '<span class="mtk1">abcd</span>\n'
        '<span class="mtk1">    x</span>',
      );
      // Upstream `strings.splitLines` splits `\r\n`; the `\r` remains part of
      // the first line's token and the next line starts at column 0.
      expect(
        monaco.colorize('a\r\n\tb', tabSize: 4),
        '<span class="mtk1">a\r</span>\n'
        '<span class="mtk1">    b</span>',
      );
    });

    test('full-width characters advance the column by two', () {
      // Upstream `strings.isFullWidthCharacter` ranges: a CJK ideograph or a
      // fullwidth ASCII letter occupies two columns.
      expect(
        monaco.colorize('中\tx', tabSize: 4),
        '<span class="mtk1">中  x</span>',
      );
      expect(
        monaco.colorize('中文\tx', tabSize: 4),
        '<span class="mtk1">中文    x</span>',
      );
      expect(
        monaco.colorize('中a\tx', tabSize: 4),
        '<span class="mtk1">中a x</span>',
      );
      expect(
        monaco.colorize('\uFF21\tx', tabSize: 4),
        '<span class="mtk1">\uFF21  x</span>',
      );
      // Halfwidth Katakana (U+FF65) is outside the upstream full-width ranges,
      // so it advances the column by one: tab at column 1 -> 3 spaces.
      expect(
        monaco.colorize('\uFF65\tx', tabSize: 4),
        '<span class="mtk1">\uFF65   x</span>',
      );
    });

    test('real tokenizer spans are kept and tabs expand inside them', () {
      expect(
        monaco.colorize('\tconst x = 1;', languageId: 'typescript'),
        '<span class="mtk1">    </span>${_tsConst('x', '1')}',
      );
      expect(
        monaco.colorize('\tconst x = 1;', languageId: 'typescript', tabSize: 2),
        '<span class="mtk1">  </span>${_tsConst('x', '1')}',
      );
      // A tab after the JSON `{` (column 1) expands to 3 spaces.
      expect(
        monaco.colorize('{\t"a": 1}', languageId: 'json'),
        '<span class="mtk1">{   </span>'
        '<span class="mtk20">&quot;a&quot;</span>'
        '<span class="mtk1">: </span>'
        '<span class="mtk7">1</span>'
        '<span class="mtk1">}</span>',
      );
      // Multi-line TypeScript: the tab on line 2 is in the second line's
      // leading `text` token and still starts at column 0 of that line.
      expect(
        monaco.colorize(
          'function f() {\n\treturn 1;\n}',
          languageId: 'typescript',
        ),
        '<span class="mtk6">function</span>'
        '<span class="mtk1"> f() {</span>'
        '\n'
        '<span class="mtk1">    </span>'
        '<span class="mtk6">return</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk7">1</span>'
        '<span class="mtk1">;</span>'
        '\n'
        '<span class="mtk1">}</span>',
      );
      // Line 2 starts with two spaces then a tab: 2 + 2 = 4 spaces of indent.
      expect(
        monaco.colorize(
          '\tconst a = 1;\n  \tconst b = 2;',
          languageId: 'typescript',
        ),
        '<span class="mtk1">    </span>${_tsConst('a', '1')}'
        '\n'
        '<span class="mtk1">    </span>${_tsConst('b', '2')}',
      );
    });

    test('null-tokenization fallback still expands tabs', () {
      const String unregistered = 'tabsize-unregistered';
      expect(monaco.hasTokenizer(unregistered), isFalse);
      expect(
        monaco.colorize('\tvar x = 1;', languageId: unregistered),
        '<span class="mtk1">    var x = 1;</span>',
      );
      expect(
        monaco.colorize('a\tb', languageId: unregistered, tabSize: 2),
        '<span class="mtk1">a b</span>',
      );
      expect(
        monaco.colorize('\tvar x = 1;', languageId: unregistered, tabSize: 8),
        '<span class="mtk1">        var x = 1;</span>',
      );
      // `allowFallback: false` still throws before rendering.
      expect(
        () => monaco.colorize(
          '\tx',
          languageId: unregistered,
          allowFallback: false,
          tabSize: 2,
        ),
        throwsStateError,
      );
    });

    test('expanded tabs stay inside the escaped span', () {
      expect(
        monaco.colorize('\t<a>&', tabSize: 4),
        '<span class="mtk1">    &lt;a&gt;&amp;</span>',
      );
    });

    test('text without tabs is unchanged by tabSize', () {
      expect(
        monaco.colorize('a < b & c', tabSize: 2),
        monaco.colorize('a < b & c'),
      );
      expect(
        monaco.colorize('{"a": true}', languageId: 'json', tabSize: 8),
        monaco.colorize('{"a": true}', languageId: 'json'),
      );
    });

    test('a numeric tabSize is taken literally (upstream typeof check)', () {
      // Upstream accepts `tabSize: 0` as a number; in `_renderLine` the tab
      // width `tabSize - (visibleColumn % tabSize)` becomes NaN, so the loop
      // emits no spaces and the tab disappears from the HTML.
      expect(
        monaco.colorize('\tx', tabSize: 0),
        '<span class="mtk1">x</span>',
      );
      expect(
        monaco.colorize('a\tb', tabSize: 0),
        '<span class="mtk1">ab</span>',
      );
      expect(
        monaco.colorize('\tx', tabSize: -4),
        '<span class="mtk1">x</span>',
      );
    });
  });

  group('Monaco.colorizeModelLine tabSize pass-through', () {
    test('forwards tabSize to colorize for the requested line', () {
      final MonacoModel model = monaco.createModel(
        id: 'tabsize.ts',
        text: '\tconst x = 1;\n\tconst y = 2;',
        languageId: 'typescript',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">    </span>${_tsConst('y', '2')}',
      );
      expect(
        monaco.colorizeModelLine(model, 2, tabSize: 4),
        monaco.colorizeModelLine(model, 2),
      );
      expect(
        monaco.colorizeModelLine(model, 2, tabSize: 2),
        '<span class="mtk1">  </span>${_tsConst('y', '2')}',
      );
      expect(
        monaco.colorizeModelLine(model, 2, tabSize: 2),
        monaco.colorize(
          model.document.getLineContent(2),
          languageId: model.languageId,
          tabSize: 2,
        ),
      );
    });

    test('expands a mid-line tab in a plaintext model line', () {
      final MonacoModel model = monaco.createModel(
        id: 'tabsize.txt',
        text: 'a\tb',
        languageId: 'plaintext',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk1">a   b</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 1, tabSize: 8),
        '<span class="mtk1">a       b</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 1, tabSize: 2),
        '<span class="mtk1">a b</span>',
      );
    });

    test('expands tabs for a model language without a tokenizer', () {
      final MonacoModel model = monaco.createModel(
        id: 'tabsize.unknown',
        text: '\tvar x = 1;',
        languageId: 'tabsize-unregistered',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk1">    var x = 1;</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 1, tabSize: 8),
        '<span class="mtk1">        var x = 1;</span>',
      );
    });
  });
}
