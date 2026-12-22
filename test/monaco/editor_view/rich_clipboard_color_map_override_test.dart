// Rich-text clipboard defaults follow the tokenization registry's effective
// colour map (MON-F-59 residual: "rich clipboard default fg/bg still
// `_theme.colors.*`").
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/common/viewModel/viewModelImpl.ts:1080,1103-1104,1144`
//     (`getRichTextToCopy`):
//       `const colorMap = this._getColorMap();`
//       `color: ${colorMap[ColorId.DefaultForeground]};`
//       `background-color: ${colorMap[ColorId.DefaultBackground]};`
//     and `_getColorMap()` (:1110-1119) reads
//     `TokenizationRegistry.getColorMap()` — the *effective* table.
//   * `editor/standalone/browser/standaloneThemeService.ts:237,337-340,404,
//     415`: `_colorMapOverride` is standalone-global; `_updateThemeOrColorMap`
//     installs `override || theme.tokenTheme.getColorMap()` into
//     `TokenizationRegistry`; a theme switch keeps the override, clearing it
//     restores the current theme's table.
//   * `editor/standalone/browser/standaloneLanguages.ts:370-386`
//     (`monaco.languages.setColorMap`): `null` clears the override.
//
// The port's controller is theme-agnostic; `SemiCodeEditor` installs a
// `MonacoRichTextCopyStyle` whose `defaultForeground` / `defaultBackground`
// (and token fallback) used to come from `_theme.colors` (the chrome palette).
// They now come from `_monaco.tokenizers.getColorMap()[ColorId.DefaultForeground]
// / [DefaultBackground]` — the same effective table the tokens resolve through
// — and the style is reinstalled whenever the override or the token theme
// changes. A headless controller / editor without a highlighter still degrades
// to a plain-text copy (`richTextCopyStyle == null`), unchanged.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show Theme, parseRawGrammar;

const String _grammarJson = r'''
{
  "scopeName": "source.rich-clipboard-override-test",
  "patterns": [
    {"match": "\\bfoo\\b", "name": "keyword.other.rich-clipboard-override-test"}
  ]
}
''';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

TextMateCodeTheme _textMateTheme({bool followGlobalTheme = false}) =>
    TextMateCodeTheme.fromGrammar(
      rawGrammar: parseRawGrammar(
        _grammarJson,
        'rich-clipboard-override-test.json',
      ),
      rawTheme: <String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'settings': <String, Object?>{
              'foreground': '#111111',
              'background': '#ffffff',
            },
          },
          <String, Object?>{
            'scope': 'keyword',
            'settings': <String, Object?>{'foreground': '#ff0000'},
          },
        ],
      },
      followGlobalTheme: followGlobalTheme,
    );

/// The theme table with default fg/bg and the keyword slot replaced at their
/// existing ids (an override, not a retheme), so the same ids index the new
/// colours (`standaloneThemeService.ts:404`).
List<String?> _overrideTable(
  List<String?> ownMap, {
  String foreground = '#0A0B0C',
  String background = '#101010',
  String keyword = '#00FF00',
}) {
  final List<String?> table = List<String?>.of(ownMap);
  table[1] = foreground;
  table[2] = background;
  bool replaced = false;
  for (int i = 3; i < table.length; i++) {
    if (table[i]?.toUpperCase() == '#FF0000') {
      table[i] = keyword;
      replaced = true;
    }
  }
  expect(replaced, isTrue, reason: 'keyword #FF0000 in $ownMap');
  return table;
}

Future<String> _copyHtml(
  WidgetTester tester,
  MonacoEditorController controller,
  MemoryMonacoClipboard clipboard,
) async {
  controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
  controller.executeCommand(MonacoClipboardCommands.copyWithSyntaxHighlighting);
  await tester.pump();
  final String? html = clipboard.html;
  expect(html, isNotNull);
  return html!;
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });
  tearDown(() {
    MonacoThemeService.resetForTesting();
    MonacoThemes.resetForTesting();
    clearFontMeasurementCache();
  });

  testWidgets(
    'rich-text copy defaults and tokens come from the effective registry '
    'colour map: override changes them, clearing restores the theme table',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme();
      addTearDown(tm.dispose);
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo x',
        languageId: 'json',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            theme: tm.semiTheme,
            highlighter: tm.highlighter,
          ),
        ),
      );
      await tester.pump();

      // No override: the wrapper reads the registry's DefaultForeground /
      // DefaultBackground slots — the highlighter's theme table (`#111111` /
      // `#ffffff`), not `SemiCodeTheme.colors` (`vs` chrome).
      final MonacoRichTextCopyStyle? initial = controller.richTextCopyStyle;
      expect(initial, isNotNull);
      expect(initial!.defaultForeground, 0xFF111111);
      expect(initial.defaultBackground, 0xFFFFFFFF);
      final String themeHtml = await _copyHtml(tester, controller, clipboard);
      expect(themeHtml, startsWith('<div style="color: #111111;'));
      expect(themeHtml, contains('background-color: #ffffff;'));
      expect(themeHtml, contains('color: #ff0000;')); // keyword `foo`
      expect(themeHtml, contains('color: #111111;')); // default ` x`

      final List<String?> override = _overrideTable(tm.colorMap);
      monaco.languages.setColorMap(override);
      await tester.pump();

      // The context was refreshed on the override change: default fg/bg are
      // now `colorMap[1]` / `colorMap[2]` of the override table.
      final MonacoRichTextCopyStyle? underOverride =
          controller.richTextCopyStyle;
      expect(underOverride, isNotNull);
      expect(underOverride!.defaultForeground, 0xFF0A0B0C);
      expect(underOverride.defaultBackground, 0xFF101010);
      final String overrideHtml = await _copyHtml(
        tester,
        controller,
        clipboard,
      );
      expect(overrideHtml, startsWith('<div style="color: #0a0b0c;'));
      expect(overrideHtml, contains('background-color: #101010;'));
      // Token colour ids stay the theme's; the override replaces the table
      // slots at the same ids (`viewModelImpl.ts:1103-1104,1144`).
      expect(overrideHtml, contains('color: #00ff00;')); // keyword `foo`
      expect(overrideHtml, contains('color: #0a0b0c;')); // default ` x`

      // Clearing restores the highlighter's theme table and the wrapper with
      // it, without a remount.
      monaco.languages.setColorMap(null);
      await tester.pump();
      final MonacoRichTextCopyStyle? restored = controller.richTextCopyStyle;
      expect(restored!.defaultForeground, 0xFF111111);
      expect(restored.defaultBackground, 0xFFFFFFFF);
      final String restoredHtml = await _copyHtml(
        tester,
        controller,
        clipboard,
      );
      expect(restoredHtml, startsWith('<div style="color: #111111;'));
      expect(restoredHtml, contains('background-color: #ffffff;'));
      expect(restoredHtml, contains('color: #ff0000;'));
      expect(restoredHtml, contains('color: #111111;'));

      // The gates stay unchanged: plain/force copy variants still write the
      // same HTML path; `plaintext` and multi-selection still fall back to
      // plain text.
      controller.executeCommand(MonacoClipboardCommands.copy);
      await tester.pump();
      expect(await clipboard.readText(), 'foo x');
      expect(clipboard.html, isNotNull);
      expect(clipboard.html, startsWith('<div style="color: #111111;'));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a theme switch under an active override keeps the override defaults and '
    'tokens; clearing restores the *new* theme table',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(followGlobalTheme: true);
      addTearDown(tm.dispose);
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo x',
        languageId: 'json',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);

      // No explicit `theme:`: the editor follows `MonacoThemes.current`, and
      // the highlighter follows the same global theme via `themeListenable`.
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            monaco: monaco,
            highlighter: tm.highlighter,
          ),
        ),
      );
      await tester.pump();
      expect(controller.richTextCopyStyle!.defaultForeground, 0xFF111111);
      expect(controller.richTextCopyStyle!.defaultBackground, 0xFFFFFFFF);

      final List<String?> darkMap = Theme.createFromRawTheme(
        MonacoThemes.vsDark.tokenTheme,
      ).getColorMap();
      // `vs-dark` interns more colours than the fixture theme, so the keyword
      // rule lands at a later id after the retheme. Build the override table
      // wide enough for both maps and fill every non-default slot with the
      // override keyword colour (the fixture has only keyword/default scopes):
      // token ids stay the active theme's and index the override at the same
      // id, exactly like upstream's `colorMap[tokens.getForeground(...)]`.
      final int tableLength = tm.colorMap.length > darkMap.length
          ? tm.colorMap.length
          : darkMap.length;
      final List<String?> override = <String?>[
        null,
        '#0A0B0C',
        '#101010',
        for (int i = 3; i < tableLength; i++) '#00FF00',
      ];
      monaco.languages.setColorMap(override);
      await tester.pump();
      expect(controller.richTextCopyStyle!.defaultForeground, 0xFF0A0B0C);
      expect(controller.richTextCopyStyle!.defaultBackground, 0xFF101010);
      final String overrideHtml = await _copyHtml(
        tester,
        controller,
        clipboard,
      );
      expect(overrideHtml, startsWith('<div style="color: #0a0b0c;'));
      expect(overrideHtml, contains('background-color: #101010;'));
      expect(overrideHtml, contains('color: #00ff00;'));
      expect(overrideHtml, contains('color: #0a0b0c;'));

      // `MonacoThemes.setTheme('vs-dark')` -> the highlighter rethemes in
      // place; upstream's `_updateThemeOrColorMap` keeps `_colorMapOverride`
      // over the new theme table (`standaloneThemeService.ts:404`).
      MonacoThemes.setTheme('vs-dark');
      await tester.pump();
      expect(tm.highlighter.themeColorMap, darkMap);
      expect(tm.highlighter.colorMapOverride, override);

      final MonacoRichTextCopyStyle? switched = controller.richTextCopyStyle;
      expect(switched, isNotNull);
      expect(switched!.defaultForeground, 0xFF0A0B0C);
      expect(switched.defaultBackground, 0xFF101010);
      final String switchedHtml = await _copyHtml(
        tester,
        controller,
        clipboard,
      );
      expect(switchedHtml, startsWith('<div style="color: #0a0b0c;'));
      expect(switchedHtml, contains('background-color: #101010;'));
      expect(switchedHtml, contains('color: #00ff00;'));
      expect(switchedHtml, contains('color: #0a0b0c;'));

      // Clearing after the switch restores the new theme's table, not the
      // highlighter's original raw theme.
      monaco.languages.setColorMap(null);
      await tester.pump();
      final String darkFg = darkMap[1]!.toLowerCase();
      final String darkBg = darkMap[2]!.toLowerCase();
      final MonacoRichTextCopyStyle? cleared = controller.richTextCopyStyle;
      expect(
        cleared!.defaultForeground,
        0xFF000000 | int.parse(darkFg.substring(1), radix: 16),
      );
      expect(
        cleared.defaultBackground,
        0xFF000000 | int.parse(darkBg.substring(1), radix: 16),
      );
      final String clearedHtml = await _copyHtml(tester, controller, clipboard);
      expect(clearedHtml, startsWith('<div style="color: $darkFg;'));
      expect(clearedHtml, contains('background-color: $darkBg;'));
      // vs-dark: keyword `#569CD6`, default foreground `#D4D4D4`.
      expect(clearedHtml, contains('color: #569cd6;'));
      expect(clearedHtml, contains('color: $darkFg;'));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a theme-following highlighter rethemes under an explicit chrome palette: '
      'the rich clipboard context refreshes from the new highlighter table '
      '(even though the facade registry still holds the previous table during '
      'the retheme callback)', (WidgetTester tester) async {
    final TextMateCodeTheme tm = _textMateTheme(followGlobalTheme: true);
    addTearDown(tm.dispose);
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo x',
      languageId: 'json',
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);

    // The view's chrome palette is explicit (`theme: tm.semiTheme`), so
    // `_onGlobalThemeChanged` returns early; the repaint/refresh comes from
    // the highlighter's `themeListenable` -> `_onHighlighterThemeChanged`.
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          monaco: monaco,
          theme: tm.semiTheme,
          highlighter: tm.highlighter,
        ),
      ),
    );
    await tester.pump();
    expect(controller.richTextCopyStyle!.defaultForeground, 0xFF111111);
    expect(controller.richTextCopyStyle!.defaultBackground, 0xFFFFFFFF);
    final String before = await _copyHtml(tester, controller, clipboard);
    expect(before, startsWith('<div style="color: #111111;'));
    expect(before, contains('color: #ff0000;'));

    final List<String?> darkMap = Theme.createFromRawTheme(
      MonacoThemes.vsDark.tokenTheme,
    ).getColorMap();
    // `vs-dark` interns more colours than the custom theme; the theme-following
    // highlighter is rethemed in place (`retheme` swaps the grammar/table),
    // keeping the no-override state.
    MonacoThemes.setTheme('vs-dark');
    await tester.pump();
    expect(tm.highlighter.themeColorMap, darkMap);
    expect(tm.highlighter.colorMapOverride, isNull);
    expect(monaco.tokenizers.getColorMap(), darkMap);

    final String darkFg = darkMap[1]!.toLowerCase();
    final String darkBg = darkMap[2]!.toLowerCase();
    final MonacoRichTextCopyStyle? style = controller.richTextCopyStyle;
    expect(style, isNotNull);
    expect(
      style!.defaultForeground,
      0xFF000000 | int.parse(darkFg.substring(1), radix: 16),
    );
    expect(
      style.defaultBackground,
      0xFF000000 | int.parse(darkBg.substring(1), radix: 16),
    );
    final String after = await _copyHtml(tester, controller, clipboard);
    expect(after, startsWith('<div style="color: $darkFg;'));
    expect(after, contains('background-color: $darkBg;'));
    // The rethemed highlighter paints vs-dark token colours (`keyword`
    // `#569CD6`), not the fixture theme's `#ff0000`.
    expect(after, contains('color: #569cd6;'));
    expect(after, contains('color: $darkFg;'));
    expect(after, isNot(contains('color: #ff0000;')));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
