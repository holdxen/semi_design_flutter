// Upstream-derived tests for `contrib/fontZoom` (MON-F-21).
//
// Upstream `src/vs/editor/contrib/fontZoom/browser/fontZoom.ts` registers three
// editor actions (`editor.action.fontZoomIn` / `fontZoomOut` / `fontZoomReset`)
// that mutate the global `EditorZoom` level
// (`src/vs/editor/common/config/editorZoom.ts`, clamped to [-5, 20],
// no-op when unchanged). Every editor recomputes its font metrics from
// `1 + zoomLevel * 0.1` (`src/vs/editor/common/config/fontInfo.ts`).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoEditorOptions;
import 'package:semi_design_flutter/src/monaco/controller/editor_zoom.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 160, child: child),
    ),
  ),
);

void main() {
  setUp(EditorZoom.instance.resetForTests);
  tearDown(EditorZoom.instance.resetForTests);

  group('EditorZoom (editorZoom.ts)', () {
    test('defaults to 0 and a 100% multiplier', () {
      expect(EditorZoom.instance.zoomLevel, 0);
      expect(EditorZoom.instance.zoomLevelMultiplier, 1.0);
      expect(EditorZoom.effectiveZoomMultiplier(0), 1.0);
    });

    test('clamps the level to [-5, 20]', () {
      EditorZoom.instance.setZoomLevel(99);
      expect(EditorZoom.instance.zoomLevel, EditorZoom.maxZoomLevel);
      EditorZoom.instance.setZoomLevel(-99);
      expect(EditorZoom.instance.zoomLevel, EditorZoom.minZoomLevel);
      expect(EditorZoom.instance.zoomLevelMultiplier, closeTo(0.5, 1e-9));
    });

    test('fires onDidChangeZoomLevel only when the level changes', () {
      int notifications = 0;
      void listener() => notifications++;
      EditorZoom.instance.onDidChangeZoomLevel.addListener(listener);
      addTearDown(
        () => EditorZoom.instance.onDidChangeZoomLevel.removeListener(listener),
      );

      EditorZoom.instance.setZoomLevel(0); // unchanged -> no notification
      expect(notifications, 0);
      EditorZoom.instance.setZoomLevel(2);
      expect(notifications, 1);
      EditorZoom.instance.setZoomLevel(2); // unchanged
      expect(notifications, 1);
      EditorZoom.instance.setZoomLevel(3);
      expect(notifications, 2);
    });

    test('effective multiplier sums the per-editor option and global level', () {
      expect(EditorZoom.effectiveZoomMultiplier(2), closeTo(1.2, 1e-9));
      EditorZoom.instance.setZoomLevel(3);
      expect(EditorZoom.effectiveZoomMultiplier(2), closeTo(1.5, 1e-9));
      expect(EditorZoom.effectiveZoomMultiplier(0), closeTo(1.3, 1e-9));
    });
  });

  group('fontZoom commands (fontZoom.ts)', () {
    test('setup: all three commands are registered', () {
      final MonacoEditorController controller =
          MonacoEditorController(text: '');
      addTearDown(controller.dispose);
      expect(controller.isCommandRegistered('editor.action.fontZoomIn'), isTrue);
      expect(
        controller.isCommandRegistered('editor.action.fontZoomOut'),
        isTrue,
      );
      expect(
        controller.isCommandRegistered('editor.action.fontZoomReset'),
        isTrue,
      );
    });

    test('fontZoomIn/Out step the global level by one and reset zeroes it', () {
      final MonacoEditorController controller =
          MonacoEditorController(text: '');
      addTearDown(controller.dispose);

      expect(
        controller.executeCommand('editor.action.fontZoomIn'),
        isTrue,
      );
      expect(EditorZoom.instance.zoomLevel, 1);
      controller.executeCommand('editor.action.fontZoomIn');
      expect(EditorZoom.instance.zoomLevel, 2);

      controller.executeCommand('editor.action.fontZoomOut');
      expect(EditorZoom.instance.zoomLevel, 1);

      controller.executeCommand('editor.action.fontZoomReset');
      expect(EditorZoom.instance.zoomLevel, 0);
    });

    test('commands clamp at the upstream bounds', () {
      final MonacoEditorController controller =
          MonacoEditorController(text: '');
      addTearDown(controller.dispose);
      EditorZoom.instance.setZoomLevel(EditorZoom.maxZoomLevel);
      controller.executeCommand('editor.action.fontZoomIn');
      expect(EditorZoom.instance.zoomLevel, EditorZoom.maxZoomLevel);

      EditorZoom.instance.setZoomLevel(EditorZoom.minZoomLevel);
      controller.executeCommand('editor.action.fontZoomOut');
      expect(EditorZoom.instance.zoomLevel, EditorZoom.minZoomLevel);
    });

    test('commands remain available on a read-only editor (no precondition)',
        () {
      final MonacoEditorController controller =
          MonacoEditorController(
            text: '',
            options: MonacoEditorOptions(readOnly: true),
          );
      addTearDown(controller.dispose);
      expect(
        controller.executeCommand('editor.action.fontZoomIn'),
        isTrue,
      );
      expect(EditorZoom.instance.zoomLevel, 1);
    });

    testWidgets('one command zooms every mounted editor (global service)',
        (WidgetTester tester) async {
      // Two editors share the process-wide EditorZoom, like upstream editors
      // sharing the `EditorZoom` service. A command executed through one
      // controller reaches the other editor through the shared notifier.
      final MonacoEditorController first = MonacoEditorController(
        text: 'line 1\nline 2',
      );
      final MonacoEditorController second = MonacoEditorController(
        text: 'other 1\nother 2',
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await tester.pumpWidget(
        _host(
          Row(
            children: <Widget>[
              Expanded(child: SemiCodeEditor(controller: first)),
              Expanded(child: SemiCodeEditor(controller: second)),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(first.executeCommand('editor.action.fontZoomIn'), isTrue);
      await tester.pump();
      expect(EditorZoom.instance.zoomLevel, 1);
      expect(tester.takeException(), isNull);

      // Unmount both editors; their zoom listeners must detach cleanly and the
      // global service keeps working for headless controllers.
      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      expect(second.executeCommand('editor.action.fontZoomReset'), isTrue);
      await tester.pump();
      expect(EditorZoom.instance.zoomLevel, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('widget integration', () {
    testWidgets('fontZoomIn rebuilds a mounted editor without errors', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'line 1\nline 2',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller)),
      );
      await tester.pump();

      expect(controller.executeCommand('editor.action.fontZoomIn'), isTrue);
      await tester.pump();
      expect(EditorZoom.instance.zoomLevel, 1);
      expect(tester.takeException(), isNull);

      expect(controller.executeCommand('editor.action.fontZoomReset'), isTrue);
      await tester.pump();
      expect(EditorZoom.instance.zoomLevel, 0);
      expect(tester.takeException(), isNull);
    });
  });
}
