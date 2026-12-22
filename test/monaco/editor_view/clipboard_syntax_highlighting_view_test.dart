// View wiring for `editor.action.clipboardCopyWithSyntaxHighlightingAction`.
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/browser/controller/editContext/clipboardUtils.ts:46` —
//     `getDataToCopy` reads `ITextModel.tokenization` + the theme's colour map
//     (`viewModelImpl._getColorMap`) and writes the plain-text and `text/html`
//     flavours in one clipboard write;
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:1058` —
//     `getRichTextToCopy` returns null for plaintext models, has no multiple
//     selection support, and expands an empty selection to the whole line;
//   * `src/vs/editor/contrib/clipboard/browser/clipboard.ts:160` —
//     `ExecCommandCopyWithSyntaxHighlightingAction`.
//
// The Dart controller is theme-agnostic, so `SemiCodeEditor` translates its
// TextMate `SyntaxSpan`s + the tokenization registry's effective colour map
// (`override ?? theme table`) + measured font metrics into the
// `MonacoRichTextCopyStyle` the controller consumes. The wrapper's default
// foreground/background come from `colorMap[ColorId.DefaultForeground]` /
// `[DefaultBackground]` (the highlighter's theme table here: `#111111` /
// `#ffffff`), not from the `SemiCodeTheme.vs` chrome palette. The grammar
// fixture is the upstream `json.json` one, so the token colours below are
// asserted from the theme (`string` → `#22aa33`) rather than re-derived by the
// highlighter.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const String _fixtures =
    '/tmp/ref-vscode-textmate/src/test-cases/first-mate/fixtures';

/// A two-colour theme: default `#111111`, strings `#22aa33` (same fixture as
/// `syntax_highlighter_test.dart`).
RawTheme _testTheme() => <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#111111',
        'background': '#ffffff',
      },
    },
    <String, Object?>{
      'scope': 'string',
      'settings': <String, Object?>{'foreground': '#22aa33'},
    },
  ],
};

/// Builds a highlighter over the upstream JSON grammar, or null when the
/// upstream checkout is absent (the suite stays green without the fixtures).
SyntaxHighlighter? _jsonHighlighter() {
  final File f = File('$_fixtures/json.json');
  if (!f.existsSync()) return null;
  final RawGrammar grammar = parseRawGrammar(f.readAsStringSync(), f.path);
  final Theme theme = Theme.createFromRawTheme(_testTheme());
  final SyncRegistry registry = SyncRegistry(
    theme,
    const OnigurumaDartOnigLib(),
  );
  registry.addGrammar(grammar);
  final Grammar compiled = registry.grammarForScopeName('source.json', 1)!;
  return SyntaxHighlighter(
    grammar: compiled,
    colorMap: registry.getColorMap(),
    defaultForeground: 0xFF111111,
  );
}

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('the view installs the theme/font clipboard context', (
    WidgetTester tester,
  ) async {
    final SyntaxHighlighter? highlighter = _jsonHighlighter();
    if (highlighter == null) return; // upstream fixtures unavailable
    final MonacoEditorController controller = MonacoEditorController(
      text: '{"a": 1}',
      languageId: 'json',
      clipboard: MemoryMonacoClipboard(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          theme: SemiCodeTheme.vs,
          highlighter: highlighter,
        ),
      ),
    );
    await tester.pump();

    final MonacoRichTextCopyStyle? style = controller.richTextCopyStyle;
    expect(style, isNotNull);
    // Upstream `getRichTextToCopy` reads
    // `TokenizationRegistry.getColorMap()[ColorId.DefaultForeground]` and
    // `[ColorId.DefaultBackground]` (`viewModelImpl.ts:1103-1104,1144`), not
    // the chrome palette. `_syncHighlighterTokenColorMap` mirrors the
    // highlighter's effective table (here `_testTheme`: `#111111` / `#ffffff`)
    // into the registry, so the wrapper defaults come from that table, not
    // from `SemiCodeTheme.vs.colors` (`#000000` / `#fffffe`).
    expect(style!.defaultForeground, 0xFF111111);
    expect(style.defaultBackground, 0xFFFFFFFF);
    // `MonacoEditorOptions.fontFamily` defaults to the platform stack
    // (`EDITOR_FONT_DEFAULTS.fontFamily`); the wrapper normalises it to it.
    expect(style.fontFamily, MonacoEditorOptions().fontFamily);
    expect(style.tabSize, controller.tabSize);
  });

  testWidgets('copies the line text and its syntax-highlighted HTML', (
    WidgetTester tester,
  ) async {
    final SyntaxHighlighter? highlighter = _jsonHighlighter();
    if (highlighter == null) return;
    final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
    final MonacoEditorController controller = MonacoEditorController(
      text: '{"a": 1}',
      languageId: 'json',
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          theme: SemiCodeTheme.vs,
          highlighter: highlighter,
        ),
      ),
    );
    await tester.pump();

    controller.setSelections(<Selection>[Selection.collapsed(Position(1, 2))]);
    controller.executeCommand(
      MonacoClipboardCommands.copyWithSyntaxHighlighting,
    );
    await tester.pump(); // flush the clipboard write microtasks

    expect(await clipboard.readText(), '{"a": 1}');
    final String html = clipboard.html!;
    // Wrapper: the registry table's DefaultForeground/DefaultBackground (the
    // highlighter's theme table, `#111111` / `#ffffff`) + computed font info.
    expect(html, startsWith('<div style="color: #111111;'));
    expect(html, contains('background-color: #ffffff;'));
    expect(html, contains('font-weight: normal;'));
    expect(html, contains('white-space: pre;">'));
    // One `<div>` per line (`_getHTMLToCopy`).
    expect(html, endsWith('</div></div>'));
    // Token colours come from the theme rules (`string` → `#22aa33`).
    expect(html, contains('color: #22aa33;'));
    expect(html, contains('color: #111111;'));
    expect(html, contains('"a"'));
    expect(controller.lastCopiedHtml, html);
  });

  testWidgets('without a highlighter the copy stays plain text', (
    WidgetTester tester,
  ) async {
    final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
    final MonacoEditorController controller = MonacoEditorController(
      text: '{"a": 1}',
      languageId: 'json',
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, theme: SemiCodeTheme.vs)),
    );
    await tester.pump();

    // Upstream always resolves a colour map from the tokenization registry; the
    // port resolves it through the caller-owned highlighter, so its absence
    // degrades the command to a plain-text copy (documented deviation).
    expect(controller.richTextCopyStyle, isNull);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 7)]);
    controller.executeCommand(
      MonacoClipboardCommands.copyWithSyntaxHighlighting,
    );
    await tester.pump(); // flush the clipboard write microtasks
    expect(await clipboard.readText(), '{"a": ');
    expect(clipboard.html, isNull);
    expect(controller.lastCopiedHtml, isNull);
  });

  testWidgets('an empty toolbar copy of an empty selection expands to the '
      'whole line', (WidgetTester tester) async {
    final SyntaxHighlighter? highlighter = _jsonHighlighter();
    if (highlighter == null) return;
    final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
    final MonacoEditorController controller = MonacoEditorController(
      text: '{"a": 1}',
      languageId: 'json',
      clipboard: clipboard,
      options: MonacoEditorOptions(emptySelectionClipboard: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          theme: SemiCodeTheme.vs,
          highlighter: highlighter,
        ),
      ),
    );
    await tester.pump();

    controller.setSelections(<Selection>[Selection.collapsed(Position(1, 1))]);
    controller.executeCommand(
      MonacoClipboardCommands.copyWithSyntaxHighlighting,
    );
    await tester.pump(); // flush the clipboard write microtasks
    expect(await clipboard.readText(), '{"a": 1}');
    expect(clipboard.html, contains('"a"'));
  });
}
