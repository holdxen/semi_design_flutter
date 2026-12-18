// Cross-editor drops: a port extension on top of `contrib/dnd`.
//
// Upstream's drag and drop contribution is per editor: `mouseHandler.start`
// arms the drag and `emitMouseDrop` reports the release to the same editor, so
// a pointer-up outside is a cancelled drag. The port additionally lets a
// second registered editor apply the drop; the edit is split by editor —
// target inserts (recording the target's own undo step) and a move deletes
// the source (recording the source's own undo step).
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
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

Widget _host(MonacoEditorView source, MonacoEditorView target) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 500,
        height: 240,
        child: Row(
          children: <Widget>[
            Expanded(child: source),
            Expanded(child: target),
          ],
        ),
      ),
    ),
  ),
);

MonacoEditorView _view(MonacoEditorController controller) => MonacoEditorView(
  document: controller.model,
  controller: controller,
  metrics: _metrics,
  textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
  colors: EditorLayerPalettes.light,
);

/// The first painted row of editor [index] (0 = source, 1 = target).
Finder _rowFinder(WidgetTester tester, int index) => find
    .descendant(
      of: find.byType(MonacoEditorView).at(index),
      matching: find.byType(EditorLineWidget),
    )
    .first;

/// The global position of [column] on line 1 of editor [index].
Offset _columnGlobal(WidgetTester tester, int index, int column) {
  final Finder rowFinder = _rowFinder(tester, index);
  final RenderEditorLine row = tester.renderObject<RenderEditorLine>(rowFinder);
  return tester.getTopLeft(rowFinder) +
      Offset(row.localOffsetOfColumn(column), 10);
}

LogicalKeyboardKey get _triggerKey =>
    defaultTargetPlatform == TargetPlatform.macOS
    ? LogicalKeyboardKey.altLeft
    : LogicalKeyboardKey.controlLeft;

void main() {
  testWidgets('a cross-editor move inserts in the target and deletes in source', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController source = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    final MonacoEditorController target = MonacoEditorController(text: 'XYZ');
    addTearDown(source.dispose);
    addTearDown(target.dispose);
    await tester.pumpWidget(_host(_view(source), _view(target)));
    await tester.pump();
    source.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    final TestGesture gesture = await tester.startGesture(
      _columnGlobal(tester, 0, 3),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    // Arm the drag inside the source, then leave it for the target.
    await gesture.moveTo(_columnGlobal(tester, 0, 10));
    await tester.pump();
    await gesture.moveTo(_columnGlobal(tester, 1, 2));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(target.value, 'XbcdYZ', reason: 'the target inserted the text');
    expect(
      target.primarySelection,
      Selection(1, 2, 1, 5),
      reason: '`computeCursorState`: the inserted text stays selected',
    );
    expect(source.value, 'aefghijkl', reason: 'the move deleted the source');

    // Each editor records its own undo step.
    target.undo();
    await tester.pump();
    expect(target.value, 'XYZ');
    source.undo();
    await tester.pump();
    expect(source.value, 'abcdefghijkl');
  });

  testWidgets('a cross-editor copy keeps the source selection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController source = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    final MonacoEditorController target = MonacoEditorController(text: 'XYZ');
    addTearDown(source.dispose);
    addTearDown(target.dispose);
    await tester.pumpWidget(_host(_view(source), _view(target)));
    await tester.pump();
    source.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    final TestGesture gesture = await tester.startGesture(
      _columnGlobal(tester, 0, 3),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await gesture.moveTo(_columnGlobal(tester, 0, 10));
    await tester.pump();
    await gesture.moveTo(_columnGlobal(tester, 1, 2));
    await tester.pump();
    // The trigger modifier is pressed during the drag (`_modifierPressed`).
    await tester.sendKeyDownEvent(_triggerKey);
    await gesture.up();
    await tester.sendKeyUpEvent(_triggerKey);
    await tester.pump();

    expect(target.value, 'XbcdYZ');
    expect(source.value, 'abcdefghijkl', reason: 'copy keeps the source');
    expect(source.primarySelection, Selection(1, 2, 1, 5));

    target.undo();
    await tester.pump();
    expect(target.value, 'XYZ');
  });

  testWidgets('a read-only target rejects the cross-editor drop', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController source = MonacoEditorController(
      text: 'abcdefghijkl',
    );
    final MonacoEditorController target = MonacoEditorController(
      text: 'XYZ',
      options: MonacoEditorOptions.defaults.copyWith(readOnly: true),
    );
    addTearDown(source.dispose);
    addTearDown(target.dispose);
    await tester.pumpWidget(_host(_view(source), _view(target)));
    await tester.pump();
    source.setSelections(<Selection>[Selection(1, 2, 1, 5)]);

    final TestGesture gesture = await tester.startGesture(
      _columnGlobal(tester, 0, 3),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await gesture.moveTo(_columnGlobal(tester, 0, 10));
    await tester.pump();
    await gesture.moveTo(_columnGlobal(tester, 1, 2));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(target.value, 'XYZ', reason: 'read-only target rejects the edit');
    expect(
      source.value,
      'abcdefghijkl',
      reason: 'a rejected drop must not delete the source either',
    );
  });
}
