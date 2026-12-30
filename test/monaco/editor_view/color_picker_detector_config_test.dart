// `ColorDetector.onDidChangeConfiguration` — the option changes that re-run
// `updateColors`.
//
// Derived from `src/vs/editor/contrib/colorPicker/browser/colorDetector.ts`
// (commit bfbf12b35b9), lines 66-92:
//
//   const prevIsEnabled = this._isColorDecoratorsEnabled;
//   this._isColorDecoratorsEnabled = this.isEnabled();
//   this._defaultColorDecoratorsEnablement = this._editor.getOption(EditorOption.defaultColorDecorators);
//   const updatedColorDecoratorsSetting =
//       prevIsEnabled !== this._isColorDecoratorsEnabled
//       || e.hasChanged(EditorOption.colorDecoratorsLimit);
//   const updatedDefaultColorDecoratorsSetting =
//       e.hasChanged(EditorOption.defaultColorDecorators);
//   if (updatedColorDecoratorsSetting || updatedDefaultColorDecoratorsSetting) {
//     if (this._isColorDecoratorsEnabled) { this.updateColors(); }
//     else { this.removeAllDecorations(); }
//   }
//
// `color_picker_wiring_test.dart` already pins `defaultColorDecorators`
// (`hasChanged(defaultColorDecorators)` -> re-run / remove). This file pins the
// *other* half of the same handler — the `colorDecorators` enablement flip and
// the `colorDecoratorsLimit` change — which the port implements in
// `SemiCodeEditor` (`_lastColorDecorators` / `_lastColorDecoratorsLimit` /
// `_lastDefaultColorDecorators` -> `_scheduleDocumentColors()`), but which no
// test drove at runtime before.
//
// Expectations are taken from that upstream source, not from this port's code.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';

const String _text = '#ff0000\n#00ff00\n#0000ff';

ValueKey<String> _swatchKey(int index) =>
    ValueKey<String>('monaco-color-swatch-$index');

/// Counts the consecutive `monaco-color-swatch-N` keys the detector produced.
int _swatchCount(WidgetTester tester) {
  int count = 0;
  while (tester.widgetList(find.byKey(_swatchKey(count))).isNotEmpty) {
    count++;
    if (count > 32) break;
  }
  return count;
}

Widget _host(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 540, height: 460, child: child),
      ),
    ),
  ),
);

Future<void> _pumpColors(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}

/// Boots one editor whose only colors come from the built-in default provider
/// (`registerDefaultDocumentColorProvider`), i.e. the `auto` path of
/// `_findColorData`.
Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required DocumentColorService service,
  required MonacoEditorOptions options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: _text,
    languageId: 'css',
    options: options,
  );
  addTearDown(controller.dispose);
  final MonacoDisposable registration = service
      .registerDefaultDocumentColorProvider();
  addTearDown(registration);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, documentColorService: service),
    ),
  );
  await _pumpColors(tester);
  return controller;
}

void main() {
  // -------------------------------------------------------------------------
  // `colorDetector.ts:73` `prevIsEnabled !== this._isColorDecoratorsEnabled`
  // -------------------------------------------------------------------------
  group('editor.colorDecorators enablement flip', () {
    testWidgets('off -> on re-runs the detector and adds the decorations', (
      WidgetTester tester,
    ) async {
      // `isEnabled()` is false while `editor.colorDecorators` is off, so the
      // first configuration change reports `prevIsEnabled !== isEnabled` and
      // takes the `updateColors()` branch.
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        service: service,
        options: MonacoEditorOptions(colorDecorators: false),
      );
      expect(
        _swatchCount(tester),
        0,
        reason: 'no decorations while the feature is off',
      );

      controller.options = controller.options.copyWith(colorDecorators: true);
      await _pumpColors(tester);
      expect(
        _swatchCount(tester),
        3,
        reason: 'updateColors() re-runs and decorates all three literals',
      );
    });

    testWidgets('on -> off removes every decoration', (
      WidgetTester tester,
    ) async {
      // The `else { this.removeAllDecorations(); }` arm of the same handler.
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        service: service,
        options: MonacoEditorOptions(),
      );
      expect(_swatchCount(tester), 3);

      controller.options = controller.options.copyWith(colorDecorators: false);
      await tester.pump();
      await tester.pump();
      expect(
        _swatchCount(tester),
        0,
        reason: 'every decoration is dropped, not just recomputed',
      );
      expect(find.byKey(_swatchKey(0)), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  // `colorDetector.ts:75` `e.hasChanged(EditorOption.colorDecoratorsLimit)`
  // -------------------------------------------------------------------------
  group('editor.colorDecoratorsLimit change', () {
    testWidgets('lowering the limit truncates the reported decorators', (
      WidgetTester tester,
    ) async {
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        service: service,
        options: MonacoEditorOptions(),
      );
      expect(_swatchCount(tester), 3);

      controller.options = controller.options.copyWith(colorDecoratorsLimit: 1);
      await _pumpColors(tester);
      expect(
        _swatchCount(tester),
        1,
        reason:
            'hasChanged(colorDecoratorsLimit) re-runs updateColors and '
            'the new limit truncates to one decorator',
      );
      expect(find.byKey(_swatchKey(1)), findsNothing);
    });

    testWidgets('raising the limit restores the dropped decorators', (
      WidgetTester tester,
    ) async {
      // Upstream re-runs the whole `updateColors`, so a raised cap brings the
      // previously truncated decorators back rather than keeping the old set.
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        service: service,
        options: MonacoEditorOptions(colorDecoratorsLimit: 1),
      );
      expect(_swatchCount(tester), 1);
      expect(find.byKey(_swatchKey(1)), findsNothing);

      controller.options = controller.options.copyWith(colorDecoratorsLimit: 3);
      await _pumpColors(tester);
      expect(_swatchCount(tester), 3);
      expect(find.byKey(_swatchKey(2)), findsOneWidget);
    });
  });
}
