// Production-wiring proof for the candidate-scored provider gate that
// `SemiCodeEditor` publishes behind the editor context menu.
//
// Upstream: `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:
// 2407-2414`
//     this._hasCompletionItemProvider.set(
//         this._languageFeaturesService.completionProvider.has(model));
//     this._hasCodeActionsProvider.set(
//         this._languageFeaturesService.codeActionProvider.has(model));
//     ...
//     this._hasHoverProvider.set(
//         this._languageFeaturesService.hoverProvider.has(model));
// `LanguageFeatureRegistry.has(model)` is `all(model).length > 0`
// (`languageFeatureRegistry.ts:92-94`) and `all` scores the model candidate
// (`:104-120` → `_updateScores`, `:171-203`), so both keys are candidate-aware.
//
// The port's `_contextMenuItems` gates its three code-action entries
// (`源代码操作…`, `重构…`, `组织导入`) on that same key. A `{scheme: 'file'}`
// registration carries no `language`, so the language-id-only
// `hasProvidersFor` cannot see it — `LanguageSelector.matches` compares only
// `languageId` / `pattern` — while the candidate path scores it 10 against the
// controller's `documentUri`.
//
// RED without the `semi_code_editor.dart` hunk: the gated entries never render.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');

class _CodeActionProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <CodeAction>[
    CodeAction(
      title: 'Fix it',
      // The context menu "Source Action..." entry requests `source` actions
      // (upstream `SourceAction`); a quickfix alone would be filtered out.
      kind: 'source.organizeImports',
    ),
  ];
}

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  required CodeActionService codeActionService,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'abc\ndef',
    languageId: 'dart',
    documentUri: 'file:///work/main.dart',
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        codeActionService: codeActionService,
      ),
      height: 240,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return controller;
}

Future<void> _openWithKeyboard(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.shiftLeft,
  ], command: LogicalKeyboardKey.f10);
}

void main() {
  testWidgets(
    'a scheme-scoped code action provider enables the code-action menu entries',
    (WidgetTester tester) async {
      final CodeActionService codeActions = CodeActionService();
      codeActions.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _CodeActionProvider(),
      );
      await _pump(tester, codeActionService: codeActions);
      await _openWithKeyboard(tester);

      expect(find.byKey(_menuKey), findsOneWidget);
      expect(
        find.text('源代码操作…'),
        findsOneWidget,
        reason:
            'the gate is `codeActionProvider.has(model)` '
            '(codeEditorWidget.ts:2408): a `{scheme: "file"}` registration '
            'scores 10 against the controller documentUri, while the legacy '
            'language-id-only hasProvidersFor cannot see a filter with no '
            '`language` and would leave every gated entry hidden',
      );
      expect(find.text('组织导入'), findsOneWidget);
      expect(find.text('重构…'), findsOneWidget);
    },
  );

  testWidgets('a scheme mismatch still hides the code-action menu entries', (
    WidgetTester tester,
  ) async {
    // The complementary exclusion: the same registration cannot match a
    // document on another scheme, so `has(model)` stays false and the
    // entries stay hidden — the gate is a real score, not a presence check.
    final CodeActionService codeActions = CodeActionService();
    codeActions.registry.register(
      selector: const LanguageSelector.filter(scheme: 'untitled'),
      provider: _CodeActionProvider(),
    );
    await _pump(tester, codeActionService: codeActions);
    await _openWithKeyboard(tester);

    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.text('源代码操作…'), findsNothing);
    expect(find.text('组织导入'), findsNothing);
    expect(find.text('重构…'), findsNothing);
  });
}
