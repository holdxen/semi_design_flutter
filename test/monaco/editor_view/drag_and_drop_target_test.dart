// The two visuals of upstream `contrib/dnd` (`src/vs/editor/contrib/dnd/browser/
// dnd.css`): the `.dnd-target` marker at the drop position and the
// `mouseStyle` switch (`copy` with the trigger modifier, `default` otherwise).
//
// `.dnd-target` is `border-right: 2px dotted <theme colour>` on a zero-length
// decoration, so only the dotted border is visible (the CSS `color` styles no
// glyph); there is no dragged-selection shadow upstream and none here.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drag_and_drop.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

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

Widget _view(MonacoEditorController controller) => _host(
  MonacoEditorView(
    document: controller.model,
    controller: controller,
    metrics: _metrics,
    textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
    colors: EditorLayerPalettes.light,
    // `vs`-base `.dnd-target` colour (the widget defaults to it; passed
    // explicitly so the test does not depend on the default).
    dragAndDropTargetColor: const Color(0xFF000000),
  ),
);

RenderEditorLine _firstRow(WidgetTester tester) =>
    tester.renderObject<RenderEditorLine>(
      find.byType(EditorLineWidget).first,
    );

/// The editor root's [MouseRegion], which carries the `mouseStyle` cursor.
MouseRegion _editorMouseRegion(WidgetTester tester) =>
    tester.widget<MouseRegion>(
      find
          .ancestor(
            of: find.byKey(const ValueKey<String>('editor-underlays')),
            matching: find.byType(MouseRegion),
          )
          .first,
    );

/// The `.dnd-target` marker, or null when no drop position is shown.
Positioned? _dndTarget(WidgetTester tester) {
  final Finder marker = find.byKey(
    const ValueKey<String>('dnd-target-indicator'),
  );
  if (marker.evaluate().isEmpty) return null;
  return tester.widget<Positioned>(
    find.ancestor(of: marker, matching: find.byType(Positioned)).first,
  );
}

/// Presses [fromColumn] of line 1 and moves to [toColumn], leaving the gesture
/// open so the in-flight visuals can be observed.
Future<TestGesture> _startMouseDrag(
  WidgetTester tester, {
  required int fromColumn,
  required int toColumn,
}) async {
  final RenderEditorLine row = _firstRow(tester);
  final TestGesture gesture = await tester.startGesture(
    Offset(row.localOffsetOfColumn(fromColumn), 10),
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryButton,
  );
  await gesture.moveTo(Offset(row.localOffsetOfColumn(toColumn), 10));
  await tester.pump();
  return gesture;
}

/// `dnd.ts` `hasTriggerModifier`: Alt on macOS, Ctrl elsewhere.
LogicalKeyboardKey get _triggerKey =>
    defaultTargetPlatform == TargetPlatform.macOS
    ? LogicalKeyboardKey.altLeft
    : LogicalKeyboardKey.controlLeft;

void main() {
  testWidgets('the .dnd-target marker follows a drag outside the selection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    expect(_dndTarget(tester), isNull, reason: 'no drag, no marker');
    // The x of column 10 in the painted row; a click there must land on column
    // 10, and the marker must be centred on the same position.
    final RenderEditorLine row = _firstRow(tester);
    final double columnX = row.localOffsetOfColumn(10);
    await tester.tapAt(Offset(columnX, 10));
    await tester.pump();
    expect(controller.primarySelection.getPosition().column, 10);
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    final TestGesture gesture = await _startMouseDrag(
      tester,
      fromColumn: 3,
      toColumn: 10,
    );
    final Positioned? marker = _dndTarget(tester);
    expect(marker, isNotNull);
    // The 2px border is centred on the target position like a caret.
    expect(marker!.left, columnX - 1);
    expect(marker.top, 0);
    expect(marker.width, 2);
    expect(marker.height, 20);
    final CustomPaint paint = tester.widget<CustomPaint>(
      find.byKey(const ValueKey<String>('dnd-target-indicator')),
    );
    expect(
      (paint.painter! as DragAndDropTargetPainter).color,
      const Color(0xFF000000),
      reason: 'vs-base .dnd-target is black',
    );

    await gesture.up();
    await tester.pump();
    expect(_dndTarget(tester), isNull, reason: 'the drop clears the marker');
  });

  testWidgets('the marker is removed while the pointer is over the selection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    // Columns 2..13: pressing at 3 and moving to 8 stays inside the selection.
    controller.setSelections(<Selection>[Selection(1, 2, 1, 13)]);

    final TestGesture gesture = await _startMouseDrag(
      tester,
      fromColumn: 3,
      toColumn: 8,
    );
    expect(
      _dndTarget(tester),
      isNull,
      reason: '`_onEditorMouseDrag` removes the decoration over the selection',
    );
    await gesture.up();
    await tester.pump();
  });

  testWidgets('a drag with the trigger modifier shows the copy cursor', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    expect(
      _editorMouseRegion(tester).cursor,
      SystemMouseCursors.text,
      reason: '`mouseStyle` is `text` at rest',
    );

    await tester.sendKeyDownEvent(_triggerKey);
    final TestGesture gesture = await _startMouseDrag(
      tester,
      fromColumn: 3,
      toColumn: 10,
    );
    expect(
      _editorMouseRegion(tester).cursor,
      SystemMouseCursors.copy,
      reason: '`dnd.ts` sets `mouseStyle: copy` while the trigger is held',
    );
    await gesture.up();
    await tester.sendKeyUpEvent(_triggerKey);
    await tester.pump();
    expect(
      _editorMouseRegion(tester).cursor,
      SystemMouseCursors.text,
      reason: 'the drop restores `mouseStyle: text`',
    );
  });

  testWidgets('a drag without the trigger modifier shows the default cursor', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    final TestGesture gesture = await _startMouseDrag(
      tester,
      fromColumn: 3,
      toColumn: 10,
    );
    expect(
      _editorMouseRegion(tester).cursor,
      SystemMouseCursors.basic,
      reason: "`dnd.ts` sets `mouseStyle: 'default'`, Monaco's arrow cursor",
    );
    await gesture.up();
    await tester.pump();
  });

  testWidgets('dragAndDrop: false shows neither marker nor cursor change', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghijkl',
      options: MonacoEditorOptions.defaults.copyWith(dragAndDrop: false),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    final TestGesture gesture = await _startMouseDrag(
      tester,
      fromColumn: 3,
      toColumn: 10,
    );
    expect(_dndTarget(tester), isNull);
    expect(_editorMouseRegion(tester).cursor, SystemMouseCursors.text);
    await gesture.up();
    await tester.pump();
  });

  test('.dnd-target border colour matches dnd.css per theme base', () {
    expect(
      dragAndDropTargetBorderColor(isDark: false),
      const Color(0xFF000000),
      reason: 'vs / hc-light: `border-right: 2px dotted black`',
    );
    expect(
      dragAndDropTargetBorderColor(isDark: true),
      const Color(0xFFAEAFAD),
      reason: 'vs-dark: `border-right: 2px dotted #AEAFAD`',
    );
    expect(
      dragAndDropTargetBorderColor(isDark: true, isHighContrast: true),
      const Color(0xFFFFFFFF),
      reason: 'hc-black: `border-right: 2px dotted #fff`',
    );
    expect(
      dragAndDropTargetBorderColor(isDark: false, isHighContrast: true),
      const Color(0xFF000000),
      reason: 'hc-light: `border-right: 2px dotted black`',
    );
  });
}
