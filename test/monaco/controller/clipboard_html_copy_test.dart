// Copy-with-syntax-highlighting: the `text/html` clipboard flavour.
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/common/languages/textToHtmlTokenizer.ts:33` —
//     `tokenizeLineToHTML` (the exact expected strings below are the ones
//     asserted by `src/vs/editor/test/common/modes/textToHtmlTokenizer.test.ts`,
//     including the space (`#35954`) and non-zero-start-offset tab
//     (`#263387`) cases);
//   * `src/vs/editor/common/encodedTokenAttributes.ts:146` —
//     `TokenMetadata.getInlineStyleFromMetadata`;
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:1058` /
//     `:1100` — `getRichTextToCopy` + `_getHTMLToCopy` (the `<div style="...">`
//     wrapper, `<br>` for an empty line, the `fontFamily` sanitising rules);
//   * `src/vs/editor/browser/controller/editContext/clipboardUtils.ts:46` —
//     `getDataToCopy`'s `CopyOptions.forceCopyWithSyntaxHighlighting ||
//     (copyWithSyntaxHighlighting && sourceText.length < 65536)` gate and the
//     "plaintext has no rich text" / "no multiple selection support" rules;
//   * `src/vs/editor/contrib/clipboard/browser/clipboard.ts:160` —
//     `ExecCommandCopyWithSyntaxHighlightingAction` (label, no precondition,
//     no keybinding, empty-selection early return).
//
// The colour map upstream receives as `colorMap[]` is expressed here as ARGB
// ints (`#ff0000` → `0xFFFF0000`, `#000000` → `0xFF000000`, …), because the Dart
// tokenization layer resolves colours through the view's TextMate spans instead
// of the encoded token metadata.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/languages/builtin_tokenizers.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

const int _black = 0xFF000000;
const int _white = 0xFFFFFFFF;
const int _red = 0xFFFF0000;
const int _green = 0xFF00FF00;
const int _blue = 0xFF0000FF;

const int _italicBold = 3; // FontStyle.Italic | FontStyle.Bold
const int _underline = 4; // FontStyle.Underline

/// `TestLineTokens` from the upstream test, expressed as the port's token runs.
List<MonacoClipboardToken> _tokens(
  List<({int end, int foreground, int fontStyle})> entries,
) => <MonacoClipboardToken>[
  for (final ({int end, int foreground, int fontStyle}) entry in entries)
    MonacoClipboardToken(
      endOffset: entry.end,
      foreground: entry.foreground,
      fontStyle: entry.fontStyle,
    ),
];

const String _cursive = 'Ciao hello world!';

void main() {
  group('tokenizeLineToHTML (upstream textToHtmlTokenizer.test.ts)', () {
    final List<MonacoClipboardToken> tokens = _tokens(
      <({int end, int foreground, int fontStyle})>[
        (end: 4, foreground: _red, fontStyle: _italicBold),
        (end: 5, foreground: _black, fontStyle: 0),
        (end: 10, foreground: _green, fontStyle: 0),
        (end: 11, foreground: _black, fontStyle: 0),
        (end: 17, foreground: _blue, fontStyle: _underline),
      ],
    );

    String tokenize(int startOffset, int endOffset, {bool useNbsp = true}) =>
        monacoClipboardTokenizeLineToHtml(
          text: _cursive,
          tokens: tokens,
          startOffset: startOffset,
          endOffset: endOffset,
          tabSize: 4,
          useNbsp: useNbsp,
        );

    test('renders one styled span per token', () {
      expect(
        tokenize(0, 17),
        <String>[
          '<div>',
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">'
              'Ciao</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #0000ff;text-decoration: underline;">world!</span>',
          '</div>',
        ].join(),
      );
    });

    test('clips the last token at endOffset', () {
      expect(
        tokenize(0, 12),
        <String>[
          '<div>',
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">'
              'Ciao</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #0000ff;text-decoration: underline;">w</span>',
          '</div>',
        ].join(),
      );
    });

    test('drops the token that ends at endOffset', () {
      expect(
        tokenize(0, 11),
        <String>[
          '<div>',
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">'
              'Ciao</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '</div>',
        ].join(),
      );
    });

    test('clips the first token at startOffset', () {
      expect(
        tokenize(1, 11),
        <String>[
          '<div>',
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">'
              'iao</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '</div>',
        ].join(),
      );
    });

    test('turns the first visible space into &#160; when useNbsp is on', () {
      expect(
        tokenize(4, 11),
        <String>[
          '<div>',
          '<span style="color: #000000;">&#160;</span>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '</div>',
        ].join(),
      );
    });

    test('skips tokens entirely left of startOffset', () {
      expect(
        tokenize(5, 11),
        <String>[
          '<div>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '</div>',
        ].join(),
      );
    });

    test('inside a single token', () {
      expect(
        tokenize(5, 10),
        '<div><span style="color: #00ff00;">hello</span></div>',
      );
      expect(
        tokenize(6, 9),
        '<div><span style="color: #00ff00;">ell</span></div>',
      );
    });
  });

  group('tokenizeLineToHTML handle spaces #35954', () {
    const String text = '  Ciao   hello world!';
    final List<MonacoClipboardToken> tokens = _tokens(
      <({int end, int foreground, int fontStyle})>[
        (end: 2, foreground: _black, fontStyle: 0),
        (end: 6, foreground: _red, fontStyle: _italicBold),
        (end: 9, foreground: _black, fontStyle: 0),
        (end: 14, foreground: _green, fontStyle: 0),
        (end: 15, foreground: _black, fontStyle: 0),
        (end: 21, foreground: _blue, fontStyle: _underline),
      ],
    );

    String tokenize(int startOffset, int endOffset) =>
        monacoClipboardTokenizeLineToHtml(
          text: text,
          tokens: tokens,
          startOffset: startOffset,
          endOffset: endOffset,
          tabSize: 4,
          useNbsp: true,
        );

    test('alternates between spaces and &#160;', () {
      expect(
        tokenize(0, 21),
        <String>[
          '<div>',
          '<span style="color: #000000;">&#160; </span>',
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">'
              'Ciao</span>',
          '<span style="color: #000000;"> &#160; </span>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #0000ff;text-decoration: underline;">world!</span>',
          '</div>',
        ].join(),
      );
    });

    test('clips inside the underline token', () {
      expect(
        tokenize(0, 17),
        <String>[
          '<div>',
          '<span style="color: #000000;">&#160; </span>',
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">'
              'Ciao</span>',
          '<span style="color: #000000;"> &#160; </span>',
          '<span style="color: #00ff00;">hello</span>',
          '<span style="color: #000000;"> </span>',
          '<span style="color: #0000ff;text-decoration: underline;">wo</span>',
          '</div>',
        ].join(),
      );
    });

    test('clips inside the first token', () {
      expect(
        tokenize(0, 3),
        <String>[
          '<div>',
          '<span style="color: #000000;">&#160; </span>',
          '<span style="color: #ff0000;font-style: italic;font-weight: bold;">'
              'C</span>',
          '</div>',
        ].join(),
      );
    });
  });

  group('tokenizeLineToHTML with tabs and non-zero startOffset #263387', () {
    const String text = '\ta\tb';
    final List<MonacoClipboardToken> tokens = _tokens(
      <({int end, int foreground, int fontStyle})>[
        (end: 1, foreground: _black, fontStyle: 0),
        (end: 2, foreground: _red, fontStyle: 0),
        (end: 3, foreground: _black, fontStyle: 0),
        (end: 4, foreground: _green, fontStyle: 0),
      ],
    );

    String tokenize(int startOffset, int endOffset) =>
        monacoClipboardTokenizeLineToHtml(
          text: text,
          tokens: tokens,
          startOffset: startOffset,
          endOffset: endOffset,
          tabSize: 4,
          useNbsp: true,
        );

    test('tabs expand to the next tab stop', () {
      expect(
        tokenize(0, 4),
        <String>[
          '<div>',
          '<span style="color: #000000;">&#160; &#160; </span>',
          '<span style="color: #ff0000;">a</span>',
          '<span style="color: #000000;"> &#160; </span>',
          '<span style="color: #00ff00;">b</span>',
          '</div>',
        ].join(),
      );
    });

    test('skipped tabs still advance the column before expansion', () {
      expect(
        tokenize(2, 4),
        <String>[
          '<div>',
          '<span style="color: #000000;">&#160; &#160;</span>',
          '<span style="color: #00ff00;">b</span>',
          '</div>',
        ].join(),
      );
    });
  });

  group('token inline style (encodedTokenAttributes.ts)', () {
    test('foreground only', () {
      expect(
        monacoClipboardTokenInlineStyle(foreground: _black),
        'color: #000000;',
      );
    });

    test('italic and bold', () {
      expect(
        monacoClipboardTokenInlineStyle(
          foreground: _red,
          fontStyle: _italicBold,
        ),
        'color: #ff0000;font-style: italic;font-weight: bold;',
      );
    });

    test('underline keeps upstream spacing', () {
      expect(
        monacoClipboardTokenInlineStyle(foreground: _blue, fontStyle: 4),
        'color: #0000ff;text-decoration: underline;',
      );
    });

    test('underline and strikethrough share one declaration', () {
      expect(
        monacoClipboardTokenInlineStyle(foreground: _blue, fontStyle: 12),
        'color: #0000ff;text-decoration: underline line-through;',
      );
    });

    test('formatHex drops the alpha channel and lowercases', () {
      expect(monacoClipboardColorHex(0xFFFF0000), '#ff0000');
      expect(monacoClipboardColorHex(0x80ABCDEF), '#abcdef');
    });
  });

  group('rich-text wrapper (getRichTextToCopy / _getHTMLToCopy)', () {
    String htmlFor(
      String text, {
      int startLine = 1,
      int startColumn = 1,
      int? endLine,
      int? endColumn,
      String? fontFamily,
      int foreground = 0xFFCCCCCC,
      int background = 0xFF1E1E1E,
    }) {
      final List<String> lines = text.split('\n');
      final int lastLine = endLine ?? lines.length;
      final int lastColumn = endColumn ?? lines[lastLine - 1].length + 1;
      List<MonacoClipboardToken> tokensFor(
        int lineNumber,
        String lineText,
      ) => <MonacoClipboardToken>[
        MonacoClipboardToken(endOffset: lineText.length, foreground: _green),
      ];
      return monacoClipboardRichTextToHtml(
        startLineNumber: startLine,
        startColumn: startColumn,
        endLineNumber: lastLine,
        endColumn: lastColumn,
        lineContent: (int lineNumber) => lines[lineNumber - 1],
        tokensForLine: tokensFor,
        defaultForeground: foreground,
        defaultBackground: background,
        fontFamily: fontFamily,
        fontSize: 12,
        lineHeight: 18,
        tabSize: 4,
        useNbsp: false,
      );
    }

    test('wraps the body in the upstream div style', () {
      expect(
        htmlFor('abc'),
        '<div style="color: #cccccc;background-color: #1e1e1e;'
        'font-family: Menlo, Monaco, \'Courier New\', monospace;'
        'font-weight: normal;font-size: 12px;line-height: 18px;'
        'white-space: pre;">'
        '<div><span style="color: #00ff00;">abc</span></div>'
        '</div>',
      );
    });

    test('renders one <div> per copied line', () {
      expect(
        htmlFor('ab\ncd'),
        contains(
          '<div><span style="color: #00ff00;">ab</span></div>'
          '<div><span style="color: #00ff00;">cd</span></div>',
        ),
      );
    });

    test('an empty line becomes <br>', () {
      expect(
        htmlFor('ab\n\ncd'),
        contains(
          '<div><span style="color: #00ff00;">ab</span></div><br>'
          '<div><span style="color: #00ff00;">cd</span></div>',
        ),
      );
    });

    test('clips the copied range to the requested columns', () {
      expect(
        htmlFor('abcdef', startColumn: 2, endColumn: 5),
        contains('<div><span style="color: #00ff00;">bcd</span></div>'),
      );
    });

    test('only the selected lines are copied', () {
      expect(
        htmlFor(
          'ab\ncd\nef',
          startLine: 2,
          startColumn: 1,
          endLine: 2,
          endColumn: 3,
        ),
        contains('<div><span style="color: #00ff00;">cd</span></div>'),
      );
      expect(
        htmlFor(
          'ab\ncd\nef',
          startLine: 2,
          startColumn: 1,
          endLine: 2,
          endColumn: 3,
        ),
        isNot(contains('ab')),
      );
    });

    test('CSS-hostile font families fall back to the default stack', () {
      expect(
        htmlFor('abc', fontFamily: 'bad;family'),
        contains("font-family: Menlo, Monaco, 'Courier New', monospace;"),
      );
      expect(
        htmlFor('abc', fontFamily: 'Fira Code'),
        contains(
          "font-family: 'Fira Code', Menlo, Monaco, 'Courier New', monospace;",
        ),
      );
      expect(
        htmlFor('abc', fontFamily: 'Menlo'),
        contains(
          "font-family: Menlo, Menlo, Monaco, 'Courier New', monospace;",
        ),
      );
    });
  });

  group('copy-with-syntax-highlighting command', () {
    MonacoEditorController build({
      MonacoClipboard? clipboard,
      MonacoEditorOptions? options,
      String languageId = 'typescript',
      String text = 'const x = 1;',
      bool withStyle = true,
    }) {
      final MonacoEditorController controller = MonacoEditorController(
        text: text,
        languageId: languageId,
        options: options,
        clipboard: clipboard,
      );
      if (withStyle) {
        controller.richTextCopyStyle = MonacoRichTextCopyStyle(
          defaultForeground: 0xFFCCCCCC,
          defaultBackground: 0xFF1E1E1E,
          fontSize: 12,
          lineHeight: 18,
          tokensForLine: (int lineNumber, String lineText) =>
              <MonacoClipboardToken>[
                MonacoClipboardToken(
                  endOffset: lineText.length,
                  foreground: _green,
                ),
              ],
        );
      }
      return controller;
    }

    test('is not registered without a clipboard adapter', () {
      final MonacoEditorController controller = build();
      addTearDown(controller.dispose);
      expect(
        controller.isCommandRegistered(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isFalse,
      );
    });

    test('is registered when a clipboard adapter is injected', () {
      final MonacoEditorController controller = build(
        clipboard: MemoryMonacoClipboard(),
      );
      addTearDown(controller.dispose);
      expect(
        controller.isCommandRegistered(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isTrue,
      );
      expect(
        controller.isCommandRegistered(MonacoClipboardCommands.copy),
        isTrue,
      );
    });

    test('writes the plain text and the text/html flavour', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = build(clipboard: clipboard);
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
      expect(
        controller.executeCommand(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isTrue,
      );
      await settle();
      expect(await clipboard.readText(), 'const');
      expect(
        clipboard.html,
        '<div style="color: #cccccc;background-color: #1e1e1e;'
        'font-family: Menlo, Monaco, \'Courier New\', monospace;'
        'font-weight: normal;font-size: 12px;line-height: 18px;'
        'white-space: pre;">'
        '<div><span style="color: #00ff00;">const</span></div>'
        '</div>',
      );
      expect(controller.lastCopiedHtml, clipboard.html);
    });

    test('empty selection with emptySelectionClipboard off copies nothing', () {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = build(
        clipboard: clipboard,
        options: MonacoEditorOptions(emptySelectionClipboard: false),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(Position(1, 3)),
      ]);
      expect(
        controller.executeCommand(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isTrue,
      );
      expect(clipboard.text, isNull);
      expect(clipboard.html, isNull);
    });

    test(
      'empty selection with emptySelectionClipboard on copies the line',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorController controller = build(clipboard: clipboard);
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(Position(1, 3)),
        ]);
        controller.executeCommand(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        );
        await settle();
        expect(await clipboard.readText(), 'const x = 1;');
        expect(
          clipboard.html,
          contains('<span style="color: #00ff00;">const x = 1;</span>'),
        );
      },
    );

    test(
      'a plaintext model carries no rich text (upstream returns null)',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorController controller = build(
          clipboard: clipboard,
          languageId: 'plaintext',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
        controller.executeCommand(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        );
        await settle();
        expect(await clipboard.readText(), 'const');
        expect(clipboard.html, isNull);
        expect(controller.lastCopiedHtml, isNull);
      },
    );

    test(
      'multiple selections carry no rich text (upstream unsupported)',
      () async {
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorController controller = build(clipboard: clipboard);
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection(1, 1, 1, 6),
          Selection(1, 8, 1, 10),
        ]);
        controller.executeCommand(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        );
        await settle();
        expect(await clipboard.readText(), 'const\n =');
        expect(clipboard.html, isNull);
      },
    );

    test('without a rich-text style the copy degrades to plain text', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = build(
        clipboard: clipboard,
        withStyle: false,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
      controller.executeCommand(
        MonacoClipboardCommands.copyWithSyntaxHighlighting,
      );
      await settle();
      expect(await clipboard.readText(), 'const');
      expect(clipboard.html, isNull);
    });

    test('the regular copy also carries HTML while '
        'editor.copyWithSyntaxHighlighting is on (default)', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = build(clipboard: clipboard);
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
      controller.executeCommand(MonacoClipboardCommands.copy);
      await settle();
      expect(clipboard.html, isNotNull);
      expect(clipboard.html, contains('color: #00ff00;'));
    });

    test('editor.copyWithSyntaxHighlighting: false disables the HTML '
        'flavour of the regular copy only', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = build(
        clipboard: clipboard,
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{'copyWithSyntaxHighlighting': false},
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
      controller.executeCommand(MonacoClipboardCommands.copy);
      await settle();
      expect(await clipboard.readText(), 'const');
      expect(clipboard.html, isNull);

      // The dedicated action forces the HTML flavour (upstream
      // `CopyOptions.forceCopyWithSyntaxHighlighting`).
      controller.executeCommand(
        MonacoClipboardCommands.copyWithSyntaxHighlighting,
      );
      await settle();
      expect(clipboard.html, isNotNull);
    });

    test('a read-only model can still copy with syntax highlighting', () async {
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = build(
        clipboard: clipboard,
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
      expect(
        controller.executeCommand(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isTrue,
      );
      await settle();
      expect(await clipboard.readText(), 'const');
      expect(clipboard.html, isNotNull);
    });

    test(
      'the tokenization registry supplies runs when the style has none',
      () async {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        registerBuiltinTokenizers(registry);
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
        final MonacoEditorController controller = build(clipboard: clipboard);
        addTearDown(controller.dispose);
        controller.tokenizationRegistry = registry;
        controller.richTextCopyStyle = MonacoRichTextCopyStyle(
          defaultForeground: 0xFF112233,
          defaultBackground: 0xFF445566,
          fontSize: 13,
          lineHeight: 20,
        );
        controller.languageId = 'json';
        controller.value = '{"a":1}';
        controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
        controller.executeCommand(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        );
        await settle();
        expect(await clipboard.readText(), '{"a');
        expect(clipboard.html, contains('color: #112233;'));
        expect(clipboard.html, contains('background-color: #445566;'));
      },
    );
  });
}
