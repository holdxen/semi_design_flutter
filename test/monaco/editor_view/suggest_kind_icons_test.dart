// Upstream-derived tests for the suggest widget's completion-kind codicons.
//
// Expectations from VS Code at `bfbf12b35b9`:
//  * `src/vs/editor/common/languages.ts:388-434` — `CompletionItemKinds.byKind`
//    maps every `CompletionItemKind` to a `Codicon`; `toIcon(kind)` returns it
//    (falling back to `symbolProperty` for unknown values);
//  * `src/vs/editor/contrib/suggest/browser/suggestWidgetRenderer.ts:118,202`
//    — the row builds `.icon-label.codicon` and adds `suggest-icon` +
//    `ThemeIcon.asClassNameArray(CompletionItemKinds.toIcon(completion.kind))`,
//    so the kind renders as the codicon font glyph, not a text letter;
//  * `src/vs/base/browser/ui/codicons/codicon/codicon.css:12-14` — a codicon is
//    `font: ... 16px/1 codicon` (the port used to draw an 11px letter);
//  * `src/vs/editor/contrib/suggest/browser/media/suggest.css:128-130,345-351`
//    — `.suggest-icon` has a 4px right margin; `.focused .codicon` takes
//    `--vscode-editorSuggestWidget-selectedIconForeground`, the other rows
//    inherit the row's foreground;
//  * `src/vs/editor/contrib/suggest/browser/suggestWidget.ts:45-47` — colour
//    registrations: `editorSuggestWidget.foreground` defaults to
//    `editorForeground`, `editorSuggestWidget.selectedIconForeground` defaults
//    to `quickInputListFocusIconForeground` → `listActiveSelectionIconForeground`
//    (which has no fixed default, so the focused row's selected foreground
//    shows through); `editor.suggest.showIcons` hides the icon (`no-icons`).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 240, child: child),
    ),
  ),
);

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

Finder _suggestItem(int index) =>
    find.byKey(ValueKey<String>('monaco-suggest-item-$index'));

Finder _rowIcon(int index) => find.descendant(
  of: _suggestItem(index),
  matching: find.byType(CodiconIcon),
);

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

Future<MonacoEditorController> _mount(
  WidgetTester tester, {
  required CompletionService service,
  SemiCodeTheme? theme,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'a',
    options:
        options ??
        MonacoEditorOptions(
          wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        ),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        theme: theme,
        completionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  await tester.pump();
  await _triggerSuggest(tester);
  return controller;
}

/// `TriggerSuggestAction` (Ctrl + Space): explicit invocation, so
/// `selectionMode` never suppresses the focused row.
Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

void main() {
  // The full mapping is asserted in `suggest_options_upstream_test.dart`;
  // here the provider rows are checked end to end: each mapped codicon is
  // rendered in the codicon font at the upstream 16px size with the 4px
  // `.suggest-icon` margin.
  testWidgets('provider kinds render as 16px codicons inside the row', (
    WidgetTester tester,
  ) async {
    final List<({CompletionItemKind kind, IconData icon})> kinds =
        <({CompletionItemKind kind, IconData icon})>[
          (kind: CompletionItemKind.method, icon: Codicon.symbolMethod),
          (kind: CompletionItemKind.function, icon: Codicon.symbolFunction),
          (kind: CompletionItemKind.class_, icon: Codicon.symbolClass),
          (kind: CompletionItemKind.property, icon: Codicon.symbolProperty),
          (kind: CompletionItemKind.unit, icon: Codicon.symbolUnit),
          (kind: CompletionItemKind.snippet, icon: Codicon.symbolSnippet),
          (kind: CompletionItemKind.user, icon: Codicon.account),
          (kind: CompletionItemKind.issue, icon: Codicon.issues),
        ];
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        for (int i = 0; i < kinds.length; i++)
          CompletionItem(
            label: 'alpha$i',
            insertText: 'alpha$i',
            kind: kinds[i].kind,
          ),
      ]),
    );
    await _mount(tester, service: service);
    expect(_suggestWidget, findsOneWidget);
    for (int i = 0; i < kinds.length; i++) {
      final CodiconIcon icon = tester.widget<CodiconIcon>(_rowIcon(i));
      expect(icon.icon, isNotNull, reason: 'row $i (${kinds[i].kind})');
      expect(
        icon.icon!.codePoint,
        kinds[i].icon.codePoint,
        reason: 'row $i (${kinds[i].kind})',
      );
      expect(icon.icon!.fontFamily, 'codicon');
      expect(icon.size, 16);
    }
    // `.suggest-icon { margin-right: 4px; }` (suggest.css:345-349).
    final Padding padding = tester.widget<Padding>(
      find.ancestor(of: _rowIcon(0), matching: find.byType(Padding)).first,
    );
    expect(padding.padding, const EdgeInsets.only(right: 4));
  });

  // Upstream's 29th kind `Tool` (`common/languages.ts:381`) maps to
  // `Codicon.tools` (`CompletionItemKinds.byKind`, `:419`); it shares the
  // `.codicon` 16px size and `.suggest-icon` 4px margin.
  testWidgets('tool kind renders the tools codicon', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.tool,
        ),
      ]),
    );
    await _mount(tester, service: service);
    expect(_suggestWidget, findsOneWidget);
    final CodiconIcon icon = tester.widget<CodiconIcon>(_rowIcon(0));
    expect(icon.icon, isNotNull);
    expect(icon.icon!.codePoint, Codicon.tools.codePoint);
    expect(icon.icon!.fontFamily, 'codicon');
    expect(icon.size, 16);
    final Padding padding = tester.widget<Padding>(
      find.ancestor(of: _rowIcon(0), matching: find.byType(Padding)).first,
    );
    expect(padding.padding, const EdgeInsets.only(right: 4));
  });

  // `SuggestWidget` row colours: the focused row's `.codicon` uses
  // `editorSuggestWidget.selectedIconForeground` (falling back to the focused
  // row's selected foreground, because `list.activeSelectionIconForeground`
  // has no fixed default), the other rows inherit
  // `editorSuggestWidget.foreground`.
  testWidgets('focused row icon takes selectedIconForeground, others the '
      'suggest foreground', (WidgetTester tester) async {
    final List<MonacoTheme> themes = <MonacoTheme>[
      MonacoThemes.vs,
      MonacoThemes.vsDark,
      MonacoThemes.hcBlack,
      MonacoThemes.hcLight,
    ];
    for (final MonacoTheme theme in themes) {
      final SemiCodeTheme semi = theme.semiTheme;
      final Color foreground = semi.colorOrNull(
        'editorSuggestWidget.foreground',
      )!;
      final Color selected =
          semi.colorOrNull('editorSuggestWidget.selectedIconForeground') ??
          semi.colorOrNull('editorSuggestWidget.selectedForeground') ??
          foreground;
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(const <CompletionItem>[
          CompletionItem(
            label: 'alpha',
            insertText: 'alpha',
            kind: CompletionItemKind.method,
          ),
          CompletionItem(
            label: 'alphab',
            insertText: 'alphab',
            kind: CompletionItemKind.unit,
          ),
        ]),
      );
      await _mount(tester, service: service, theme: semi);
      // Row 0 is focused on open (`selectionMode: always` default).
      expect(
        tester.widget<CodiconIcon>(_rowIcon(0)).color,
        selected,
        reason: '$theme focused',
      );
      expect(
        tester.widget<CodiconIcon>(_rowIcon(1)).color,
        foreground,
        reason: '$theme non-focused',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(
        tester.widget<CodiconIcon>(_rowIcon(0)).color,
        foreground,
        reason: '$theme row 0 after focus moved',
      );
      expect(
        tester.widget<CodiconIcon>(_rowIcon(1)).color,
        selected,
        reason: '$theme row 1 focused',
      );
    }
  });

  // An explicit `editorSuggestWidget.selectedIconForeground` in the theme
  // wins over the selected-foreground fallback.
  testWidgets('editorSuggestWidget.selectedIconForeground overrides the '
      'focused icon colour', (WidgetTester tester) async {
    final SemiCodeTheme base = MonacoThemes.vsDark.semiTheme;
    final Map<String, int> withIconKey = Map<String, int>.of(base.themeColors)
      ..['editorSuggestWidget.selectedIconForeground'] = 0xFF123456;
    final SemiCodeTheme theme = SemiCodeTheme(
      colors: base.colors,
      themeColors: withIconKey,
    );
    final Color foreground = base.colorOrNull(
      'editorSuggestWidget.foreground',
    )!;
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.method,
        ),
        CompletionItem(
          label: 'alphab',
          insertText: 'alphab',
          kind: CompletionItemKind.unit,
        ),
      ]),
    );
    await _mount(tester, service: service, theme: theme);
    expect(
      tester.widget<CodiconIcon>(_rowIcon(0)).color,
      const Color(0xFF123456),
    );
    expect(tester.widget<CodiconIcon>(_rowIcon(1)).color, foreground);
  });

  // `editor.suggest.showIcons: false` hides the kind icon
  // (`SuggestWidget` adds `no-icons`; `suggest.css:351-352` hides
  // `.suggest-icon::before`) while the label row stays.
  testWidgets('showIcons false hides the kind codicon', (
    WidgetTester tester,
  ) async {
    expect(const MonacoSuggestOptions().showIcons, isTrue);
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.method,
        ),
      ]),
    );
    await _mount(
      tester,
      service: service,
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(showIcons: false),
      ),
    );
    expect(_suggestWidget, findsOneWidget);
    expect(_rowIcon(0), findsNothing);
    expect(
      find.descendant(of: _suggestItem(0), matching: find.text('alpha')),
      findsOneWidget,
    );
  });
}
