// Widget-level reveal acceptance for `contrib/lineSelection`
// (`expandLineSelection`, Cmd/Ctrl+L) — MON-F-36.
//
// The controller tests (`test/monaco/controller/line_selection_test.dart`) pin
// the selection transformation. These tests pin the *widget* contract the
// closure plan asks for:
//   * a real Cmd+L key press resolves through the keybinding path and expands
//     the selection;
//   * the active end of the primary selection is scrolled into view through
//     `ViewLayout.scrollOffsetToReveal` (observed on `EditorScrollState` and
//     checked with the current `ViewLayout` API);
//   * multi-cursor expansion works per cursor, reports every selection to the
//     host, and still reveals the primary active end;
//   * the action remains available on a read-only model.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const double _lineHeight = 20;
const double _fontSize = 14;
const double _viewportWidth = 500;
const double _viewportHeight = 120;
const int _lineCount = 40;

String _document() =>
    List<String>.generate(_lineCount, (int i) => 'line $i').join('\n');

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection _sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

ViewLayout _layoutFor(EditorScrollState scroll) => ViewLayout.forRowCount(
  metrics: EditorLineMetrics.resolve(
    fontSize: _fontSize,
    lineHeight: _lineHeight,
    measuredCharWidth: 8,
  ),
  viewLineCount: _lineCount,
  scrollTop: scroll.scrollTop,
  viewportHeight: scroll.viewportHeight,
);

/// Asserts that [line] is fully inside the viewport using the current
/// `ViewLayout` API (the same vertical authority the reveal logic uses).
void _expectLineVisible(EditorScrollState scroll, int line) {
  final ViewLayout layout = _layoutFor(scroll);
  final double top = layout.lineTop(line);
  final double bottom = layout.lineBottom(line);
  expect(
    top,
    greaterThanOrEqualTo(layout.scrollTop - 0.001),
    reason: 'line $line top=$top above scrollTop=${layout.scrollTop}',
  );
  expect(
    bottom,
    lessThanOrEqualTo(layout.scrollTop + layout.viewportHeight + 0.001),
    reason:
        'line $line bottom=$bottom below viewport '
        '${layout.scrollTop + layout.viewportHeight}',
  );
}

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required EditorScrollState scroll,
  MonacoEditorController? controller,
  String? text,
  bool readOnly = false,
  ValueChanged<Selection>? onSelectionChanged,
  ValueChanged<List<Selection>>? onSelectionsChanged,
}) async {
  final MonacoEditorController c =
      controller ??
      MonacoEditorController(
        text: text ?? _document(),
        options: MonacoEditorOptions(
          fontSize: _fontSize,
          lineHeight: _lineHeight,
          readOnly: readOnly,
        ),
      );
  final FocusNode focus = FocusNode();
  addTearDown(() {
    if (controller == null) c.dispose();
    focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: _viewportWidth,
              height: _viewportHeight,
              child: SemiCodeEditor(
                controller: c,
                focusNode: focus,
                scrollState: scroll,
                onSelectionChanged: onSelectionChanged,
                onSelectionsChanged: onSelectionsChanged,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return c;
}

Future<void> _pressExpandLineSelection(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await tester.pump();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('Cmd+L expands the selection and scrolls the active end into '
      'view', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final List<Selection> reportedSelections = <Selection>[];
    final List<List<Selection>> reportedLists = <List<Selection>>[];
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      scroll: scroll,
      onSelectionChanged: reportedSelections.add,
      onSelectionsChanged: reportedLists.add,
    );
    controller.setSelections(<Selection>[_caret(1, 1)]);
    await tester.pump();
    expect(scroll.scrollTop, 0);
    expect(scroll.viewportHeight, closeTo(_viewportHeight, 0.001));

    // The first six lines are visible (120 / 20). Expanding past line 6 must
    // scroll minimally so the active end (line 7, then 11) stays visible.
    for (int press = 1; press <= 10; press++) {
      await _pressExpandLineSelection(tester);
      expect(
        controller.primarySelection,
        _sel(1, 1, press + 1, 1),
        reason: 'press $press should extend to line ${press + 1}',
      );
      _expectLineVisible(scroll, press + 1);
    }

    expect(controller.primarySelection, _sel(1, 1, 11, 1));
    expect(scroll.scrollTop, greaterThan(0));
    // Minimal-scroll rule: line 11's bottom sits on the viewport bottom.
    final ViewLayout layout = _layoutFor(scroll);
    expect(
      layout.lineBottom(11),
      closeTo(layout.scrollTop + layout.viewportHeight, 0.001),
    );
    expect(reportedSelections.last, _sel(1, 1, 11, 1));
    expect(reportedLists.last, <Selection>[_sel(1, 1, 11, 1)]);

    // Shrinking the viewport-side selection back to the top scrolls up again.
    controller.setSelections(<Selection>[_caret(1, 1)]);
    await tester.pump();
    expect(scroll.scrollTop, 0);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('multi-cursor: every cursor expands and the primary active end '
      'drives the reveal', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final List<List<Selection>> reportedLists = <List<Selection>>[];
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      scroll: scroll,
      onSelectionsChanged: reportedLists.add,
    );
    // Normalisation orders cursors by start position: (1,1) is primary,
    // (20,1) is the secondary cursor.
    controller.setSelections(<Selection>[_caret(1, 1), _caret(20, 1)]);
    await tester.pump();
    expect(controller.selections.length, 2);
    expect(scroll.scrollTop, 0);

    for (int press = 1; press <= 8; press++) {
      await _pressExpandLineSelection(tester);
    }

    expect(controller.selections, <Selection>[
      _sel(1, 1, 9, 1),
      _sel(20, 1, 28, 1),
    ]);
    // The primary active end (line 9) is revealed even though the secondary
    // cursor is far below the viewport.
    expect(scroll.scrollTop, greaterThan(0));
    _expectLineVisible(scroll, 9);
    expect(reportedLists.last, <Selection>[
      _sel(1, 1, 9, 1),
      _sel(20, 1, 28, 1),
    ]);

    // A second multi-cursor reveal: the primary cursor is already far down, so
    // replacing the cursor set with a lower primary scrolls to it as well.
    controller.setSelections(<Selection>[_caret(30, 1), _caret(35, 1)]);
    await tester.pump();
    _expectLineVisible(scroll, 30);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('works on a read-only model through the keybinding path', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      scroll: scroll,
      readOnly: true,
    );
    controller.setSelections(<Selection>[_caret(1, 1)]);
    await tester.pump();

    for (int press = 1; press <= 10; press++) {
      await _pressExpandLineSelection(tester);
    }
    expect(controller.value, _document());
    expect(controller.primarySelection, _sel(1, 1, 11, 1));
    expect(scroll.scrollTop, greaterThan(0));
    _expectLineVisible(scroll, 11);
    debugDefaultTargetPlatformOverride = null;
  });
}
