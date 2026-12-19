// Upstream-derived tests for the standalone `editor.suggestFontSize` /
// `editor.suggestLineHeight` options:
//  * `suggestWidget.ts` `getLayoutInfo` (`:962-976`):
//    `itemHeight = clamp(editor.suggestLineHeight || fontInfo.lineHeight, 8, 1000)`;
//    the status bar keeps one itemHeight when it is visible;
//  * `suggestWidgetRenderer.ts:138-139` and `suggestWidgetDetails.ts:95-96`:
//    the row/details font is `editor.suggestFontSize || fontInfo.fontSize`;
//  * `suggest.css:208`: the inline details label is 85% of the row font;
//    `suggest.css:53`: the status bar is 80% of it;
//  * `editorOptions.ts:6906-6916`: both options default to `0`, range `0..1000`.
//
// The port resolves `fontInfo.fontSize`/`fontInfo.lineHeight` into
// `EditorLineMetrics` (`_metrics`), so `0` must fall back to those values.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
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
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

Finder _suggestItem(int index) =>
    find.byKey(ValueKey<String>('monaco-suggest-item-$index'));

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

Future<void> _mount(
  WidgetTester tester, {
  required MonacoEditorOptions options,
}) async {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ItemsProvider(<CompletionItem>[
      const CompletionItem(label: 'alpha', detail: 'a detail'),
    ]),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: 'a',
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, completionService: service)),
  );
  await tester.pump();
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  await tester.pump();
  expect(
    controller.executeCommand(MonacoViewCommands.triggerSuggest),
    isTrue,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 30));
  await tester.pump();
  expect(_suggestItem(0), findsOneWidget);
}

/// The `Text` widget of the suggestion label (plain or rich `Text.rich`).
Text _label(WidgetTester tester) => tester.widget<Text>(find.text('alpha'));

/// The inline details label is the outermost `Text` for the `detail` string.
Text _inlineDetail(WidgetTester tester) =>
    tester.widget<Text>(find.text('a detail'));

void main() {
  testWidgets('0 falls back to the editor font size and line height', (
    WidgetTester tester,
  ) async {
    await _mount(
      tester,
      options: MonacoEditorOptions(
        fontSize: 18,
        lineHeight: 30,
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      ),
    );

    // `getLayoutInfo`: suggestLineHeight 0 -> fontInfo.lineHeight (30).
    expect(tester.getSize(_suggestItem(0)).height, 30);
    // `suggestWidgetRenderer`: suggestFontSize 0 -> fontInfo.fontSize (18).
    expect(_label(tester).style?.fontSize, 18);
    // suggest.css: the inline details label is 85% of the row font.
    expect(_inlineDetail(tester).style?.fontSize, closeTo(18 * 0.85, 0.001));
  });

  testWidgets('explicit suggestFontSize/suggestLineHeight drive the suggest widget', (
    WidgetTester tester,
  ) async {
    await _mount(
      tester,
      options: MonacoEditorOptions(
        fontSize: 14,
        lineHeight: 22,
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        extraOptions: <String, Object?>{
          'suggestFontSize': 20,
          'suggestLineHeight': 34,
        },
      ),
    );

    expect(tester.getSize(_suggestItem(0)).height, 34);
    expect(_label(tester).style?.fontSize, 20);
    expect(_inlineDetail(tester).style?.fontSize, closeTo(20 * 0.85, 0.001));
  });

  testWidgets('the status bar shares one item height and 80% of the row font', (
    WidgetTester tester,
  ) async {
    await _mount(
      tester,
      options: MonacoEditorOptions(
        fontSize: 14,
        lineHeight: 22,
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(showStatusBar: true),
        extraOptions: <String, Object?>{
          'suggestFontSize': 20,
          'suggestLineHeight': 34,
        },
      ),
    );

    // `getLayoutInfo`: statusBarHeight is one itemHeight (34) when visible.
    expect(
      tester
          .getSize(
            find.byKey(
              const ValueKey<String>('monaco-suggest-status-bar'),
            ),
          )
          .height,
      34,
    );
    // suggest.css: `.suggest-status-bar { font-size: 80%; }`.
    final Iterable<Text> texts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('monaco-suggest-status-bar'),
            ),
            matching: find.byType(Text),
          ),
        )
        .where((Text text) => text.style?.fontSize != null);
    expect(texts, isNotEmpty);
    for (final Text text in texts) {
      expect(text.style!.fontSize, closeTo(20 * 0.8, 0.001));
    }
  });
}
