// `editor.dragAndDrop` and `editor.readOnly` through the real `SemiCodeEditor`
// widget: the option the host passes reaches the controller the view gates on,
// so a selection drag either moves the text (default) or keeps selecting.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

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

/// The global position of [column] on line 1 of the painted content.
Offset _columnGlobal(WidgetTester tester, int column) {
  final Finder rowFinder = find.byType(EditorLineWidget).first;
  final RenderEditorLine row = tester.renderObject<RenderEditorLine>(rowFinder);
  return tester.getTopLeft(rowFinder) +
      Offset(row.localOffsetOfColumn(column), 10);
}

/// Selects columns [from]..[to] with a mouse drag, then press-drags from
/// [fromColumn] to [toColumn] a second time \u2014 the press inside the selection
/// is what upstream's drag-and-drop gate looks at.
Future<void> _dragOnSelection(
  WidgetTester tester, {
  required int selectFrom,
  required int selectTo,
  required int fromColumn,
  required int toColumn,
}) async {
  final TestGesture first = await tester.startGesture(
    _columnGlobal(tester, selectFrom),
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryButton,
  );
  await first.moveTo(_columnGlobal(tester, selectTo));
  await tester.pump();
  await first.up();
  await tester.pump();

  final TestGesture second = await tester.startGesture(
    _columnGlobal(tester, fromColumn),
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryButton,
  );
  await second.moveTo(_columnGlobal(tester, toColumn));
  await tester.pump();
  await second.up();
  await tester.pump();
}

void main() {
  testWidgets('the default option moves the selected text', (
    WidgetTester tester,
  ) async {
    final List<String> changed = <String>[];
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          text: 'abcdefghijkl',
          onChanged: changed.add,
        ),
      ),
    );
    await tester.pump();

    await _dragOnSelection(
      tester,
      selectFrom: 2,
      selectTo: 5,
      fromColumn: 3,
      toColumn: 10,
    );

    expect(changed, <String>['aefghibcdjkl']);
  });

  testWidgets('dragAndDrop: false keeps the press a selection drag', (
    WidgetTester tester,
  ) async {
    final List<String> changed = <String>[];
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          text: 'abcdefghijkl',
          options: MonacoEditorOptions(
            dragAndDrop: false,
          ),
          onChanged: changed.add,
        ),
      ),
    );
    await tester.pump();

    await _dragOnSelection(
      tester,
      selectFrom: 2,
      selectTo: 5,
      fromColumn: 3,
      toColumn: 10,
    );

    expect(changed, isEmpty, reason: 'no drag may move the text');
  });

  testWidgets('a read-only editor refuses the drop', (
    WidgetTester tester,
  ) async {
    final List<String> changed = <String>[];
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          text: 'abcdefghijkl',
          options: MonacoEditorOptions(readOnly: true),
          onChanged: changed.add,
        ),
      ),
    );
    await tester.pump();

    await _dragOnSelection(
      tester,
      selectFrom: 2,
      selectTo: 5,
      fromColumn: 3,
      toColumn: 10,
    );

    expect(changed, isEmpty, reason: 'read-only blocks the drop edit');
  });
}
