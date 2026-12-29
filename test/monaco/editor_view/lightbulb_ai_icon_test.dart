// Upstream-derived widget tests for the code-action lightbulb icon/title/
// gutter variants (`contrib/codeAction/browser/lightBulbWidget.ts`).
//
// Reference (VS Code bfbf12b35b9):
//  * `computeLightBulbInfo` (`lightBulbWidget.ts:65-101`): the five codicons,
//    `Run: <title>` for a single all-AI action, and the icon-class colour map
//    in `lightBulbWidget.css:16-29` (`editorLightBulb.foreground`,
//    `editorLightBulbAutoFix.foreground`, `editorLightBulbAi.foreground`);
//  * `LightBulbWidget.update` (`lightBulbWidget.ts:293-418`) placement: the
//    gutter variant when the cursor line has no horizontal space and both
//    neighbouring lines block the content widget;
//  * `CodeActionController.showCodeActionsFromLightbulb`
//    (`codeActionController.ts:146-161`): a single all-AI action is applied
//    directly, not listed.
//
// These tests exercise the `semi_code_editor.dart` lightbulb hunks (see
// `/tmp/wave171-al-semi.diff`); they require that diff to be applied.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _lightbulbKey = ValueKey<String>('monaco-lightbulb');
const ValueKey<String> _gutterLightbulbKey = ValueKey<String>(
  'monaco-lightbulb-gutter',
);
const ValueKey<String> _pickerKey = ValueKey<String>(
  'monaco-code-action-picker',
);

class _Provider implements CodeActionProvider {
  _Provider(this.actions);

  final List<CodeAction> actions;

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => actions;
}

Future<({MonacoEditorController controller, FocusNode focus})> _pump(
  WidgetTester tester, {
  required List<CodeAction> actions,
  required String text,
  bool glyphMargin = false,
  SemiCodeTheme theme = SemiCodeTheme.vsDark,
}) async {
  final CodeActionService service = CodeActionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _Provider(actions),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'plaintext',
    options: MonacoEditorOptions(glyphMargin: glyphMargin),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        theme: theme,
        codeActionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  // `CodeActionOracle` debounces auto triggers by 250 ms.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return (controller: controller, focus: focus);
}

CodiconIcon _codiconIn(WidgetTester tester, Finder scope) =>
    tester.widget<CodiconIcon>(
      find.descendant(of: scope, matching: find.byType(CodiconIcon)),
    );

String? _semanticsLabel(WidgetTester tester, Finder scope) {
  final Iterable<Semantics> ancestors = tester.widgetList<Semantics>(
    find.ancestor(of: scope, matching: find.byType(Semantics)),
  );
  for (final Semantics semantics in ancestors) {
    if (semantics.properties.label != null) {
      return semantics.properties.label;
    }
  }
  return null;
}

void main() {
  group('lightbulb icon variants', () {
    testWidgets(
      'plain action -> Codicon.lightBulb in editorLightBulb.foreground',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'foo\nbar',
          actions: const <CodeAction>[
            CodeAction(title: 'Fix it', kind: 'quickfix'),
          ],
        );
        final Finder bulb = find.byKey(_lightbulbKey);
        expect(bulb, findsOneWidget);
        final CodiconIcon icon = _codiconIn(tester, bulb);
        expect(icon.icon?.codePoint, Codicon.lightBulb.codePoint);
        expect(icon.size, 16);
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('editorLightBulb.foreground'),
        );
      },
    );

    testWidgets(
      'AI fix -> Codicon.lightbulbSparkle in editorLightBulb.foreground',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'foo\nbar',
          actions: <CodeAction>[
            const CodeAction(title: 'AI fix', isAI: true),
            const CodeAction(title: 'Plain fix'),
          ],
        );
        final Finder bulb = find.byKey(_lightbulbKey);
        expect(bulb, findsOneWidget);
        final CodiconIcon icon = _codiconIn(tester, bulb);
        // `gutter-lightbulb-sparkle` aliases `Codicon.lightbulbSparkle`.
        expect(icon.icon?.codePoint, Codicon.lightbulbSparkle.codePoint);
        // `lightBulbWidget.css:16-19`: sparkle shares the plain colour.
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('editorLightBulb.foreground'),
        );
      },
    );

    testWidgets(
      'preferred quick fix -> Codicon.lightbulbAutofix in editorLightBulbAutoFix.foreground',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'foo\nbar',
          actions: const <CodeAction>[
            CodeAction(title: 'Fix it', kind: 'quickfix', isPreferred: true),
          ],
        );
        final Finder bulb = find.byKey(_lightbulbKey);
        expect(bulb, findsOneWidget);
        final CodiconIcon icon = _codiconIn(tester, bulb);
        expect(icon.icon?.codePoint, Codicon.lightbulbAutofix.codePoint);
        // `lightBulbWidget.css:21-24`.
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('editorLightBulbAutoFix.foreground'),
        );
      },
    );

    testWidgets(
      'preferred AI quick fix + plain -> Codicon.lightbulbSparkleAutofix',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'foo\nbar',
          actions: <CodeAction>[
            const CodeAction(
              title: 'AI quick fix',
              kind: 'quickfix',
              isPreferred: true,
              isAI: true,
            ),
            const CodeAction(title: 'Plain'),
          ],
        );
        final Finder bulb = find.byKey(_lightbulbKey);
        expect(bulb, findsOneWidget);
        final CodiconIcon icon = _codiconIn(tester, bulb);
        // `Codicon.lightbulbSparkleAutofix` is `lightbulb-sparkle-autofix`.
        expect(icon.icon?.codePoint, Codicon.lightbulbSparkleAutofix.codePoint);
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('editorLightBulbAutoFix.foreground'),
        );
      },
    );
  });

  group('all-AI single action', () {
    testWidgets(
      'single all-AI action -> Codicon.sparkleFilled in editorLightBulbAi.foreground with title Run: ...',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'foo\nbar',
          actions: <CodeAction>[
            CodeAction(
              title: 'Fix with AI',
              edit: <MonacoTextEdit>[
                MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'baz'),
              ],
              isAI: true,
            ),
          ],
        );
        expect(
          _semanticsLabel(tester, find.byKey(_lightbulbKey)),
          '代码操作：Run: Fix with AI',
        );
        final CodiconIcon icon = _codiconIn(tester, find.byKey(_lightbulbKey));
        // `GUTTER_SPARKLE_FILLED_ICON`/`Codicon.sparkleFilled`.
        expect(icon.icon?.codePoint, Codicon.sparkleFilled.codePoint);
        // `lightBulbWidget.css:26-28`: `editorLightBulbAi.foreground`.
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('editorLightBulbAi.foreground'),
        );
        // A tooltip carries the same `Run:` title when an Overlay exists.
        expect(find.byType(Tooltip), findsWidgets);
        expect(
          tester
              .widgetList<Tooltip>(find.byType(Tooltip))
              .any((Tooltip t) => t.message == 'Run: Fix with AI'),
          isTrue,
        );
      },
    );

    testWidgets('single all-AI action is applied directly on tap (no picker)', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(
            tester,
            text: 'foo\nbar',
            actions: <CodeAction>[
              CodeAction(
                title: 'Fix with AI',
                edit: <MonacoTextEdit>[
                  MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'baz'),
                ],
                isAI: true,
              ),
            ],
          );
      await tester.tap(find.byKey(_lightbulbKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      // `CodeActionController.showCodeActionsFromLightbulb`.
      expect(env.controller.value, 'baz\nbar');
      expect(find.byKey(_pickerKey), findsNothing);
    });

    testWidgets(
      'several all-AI actions -> sparkleFilled, no autoRun, tap opens the picker',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'foo\nbar',
          actions: const <CodeAction>[
            CodeAction(title: 'AI 1', isAI: true),
            CodeAction(title: 'AI 2', isAI: true),
          ],
        );
        final CodiconIcon icon = _codiconIn(tester, find.byKey(_lightbulbKey));
        expect(icon.icon?.codePoint, Codicon.sparkleFilled.codePoint);
        expect(
          _semanticsLabel(tester, find.byKey(_lightbulbKey)),
          startsWith('代码操作：Show Code Actions'),
        );
        await tester.tap(find.byKey(_lightbulbKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.byKey(_pickerKey), findsOneWidget);
        expect(find.text('AI 1'), findsOneWidget);
        expect(find.text('AI 2'), findsOneWidget);
      },
    );
  });

  group('titles from keybinding labels', () {
    testWidgets('plain action title appends the quickFix keybinding label', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        text: 'foo\nbar',
        actions: const <CodeAction>[
          CodeAction(title: 'Fix it', kind: 'quickfix'),
        ],
      );
      final String? quickFixLabel = monacoCommandKeybindingLabel(
        'editor.action.quickFix',
        os: currentMonacoOperatingSystem(),
      );
      expect(quickFixLabel, isNotNull);
      // `lightBulbWidget.ts:95-96`: `Show Code Actions (<quickFixKbLabel>)`
      // when no auto fix is available.
      expect(
        _semanticsLabel(tester, find.byKey(_lightbulbKey)),
        '代码操作：Show Code Actions ($quickFixLabel)',
      );
    });
  });

  group('gutter variant', () {
    testWidgets(
      'indented line blocked above and below renders the gutter bulb with the same codicon',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, FocusNode focus}) env =
            await _pump(
              tester,
              text: 'bar\n foo\nbaz',
              glyphMargin: true,
              actions: const <CodeAction>[
                CodeAction(title: 'Fix it', kind: 'quickfix'),
              ],
            );
        // Move the caret to line 2 col 3 (before `f` of `  foo`, so the
        // default `onCode` heuristic allows the auto trigger); line 1 and 3
        // are non-indented and block the content widget above and below.
        env.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
        ]);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        expect(find.byKey(_gutterLightbulbKey), findsOneWidget);
        expect(find.byKey(_lightbulbKey), findsNothing);
        final CodiconIcon icon = _codiconIn(
          tester,
          find.byKey(_gutterLightbulbKey),
        );
        expect(icon.icon?.codePoint, Codicon.lightBulb.codePoint);
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('editorLightBulb.foreground'),
        );
        // Tapping the gutter bulb opens the code action list.
        await tester.tap(find.byKey(_gutterLightbulbKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.byKey(_pickerKey), findsOneWidget);
      },
    );

    testWidgets(
      'gutter AI fix renders Codicon.lightbulbSparkle in the gutter',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, FocusNode focus}) env =
            await _pump(
              tester,
              text: 'bar\n foo\nbaz',
              glyphMargin: true,
              actions: <CodeAction>[
                const CodeAction(title: 'AI fix', isAI: true),
                const CodeAction(title: 'Plain fix'),
              ],
            );
        env.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
        ]);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(find.byKey(_gutterLightbulbKey), findsOneWidget);
        final CodiconIcon icon = _codiconIn(
          tester,
          find.byKey(_gutterLightbulbKey),
        );
        expect(icon.icon?.codePoint, Codicon.lightbulbSparkle.codePoint);
      },
    );

    testWidgets(
      'without glyphMargin the port falls back to the content widget',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, FocusNode focus}) env =
            await _pump(
              tester,
              text: 'bar\n foo\nbaz',
              actions: const <CodeAction>[
                CodeAction(title: 'Fix it', kind: 'quickfix'),
              ],
            );
        env.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
        ]);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        // Upstream defaults `glyphMargin` to true and renders the decoration
        // in the glyph margin; the port defaults to false and keeps the
        // content-widget bulb so the lightbulb stays reachable.
        expect(find.byKey(_gutterLightbulbKey), findsNothing);
        expect(find.byKey(_lightbulbKey), findsOneWidget);
      },
    );
  });
}
