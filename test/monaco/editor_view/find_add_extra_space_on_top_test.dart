// `editor.find.addExtraSpaceOnTop` (VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/find/browser/findWidget.ts`):
//
// ```
// // :284-286 (constructor)
// if (this._codeEditor.getOption(EditorOption.find).addExtraSpaceOnTop) {
//     this._viewZone = new FindWidgetViewZone(0); // Put it before the first line then users can scroll beyond the first line.
// }
// // :217-227 (onDidChangeConfiguration)
// const addExtraSpaceOnTop = this._codeEditor.getOption(EditorOption.find).addExtraSpaceOnTop;
// if (addExtraSpaceOnTop && !this._viewZone) { this._viewZone = new FindWidgetViewZone(0); this._showViewZone(); }
// if (!addExtraSpaceOnTop && this._viewZone) { this._removeViewZone(); }
// // :649-653 `_layoutViewZone`
// if (!addExtraSpaceOnTop) { this._removeViewZone(); return; }
// ```
//
// // :697-715 `_showViewZone` (zone added while the widget is visible)
// let scrollAdjustment = this._getHeight();
// // if the editor has top padding, factor that into the zone height
// scrollAdjustment -= this._codeEditor.getOption(EditorOption.padding).top;
// if (scrollAdjustment <= 0) { return; }
// viewZone.heightInPx = scrollAdjustment;
// this._viewZoneId = accessor.addZone(viewZone);
// // ... and, for an existing zone, `accessor.layoutZone` with the new height
// ```
//
// `_showViewZone` adds a zone before line 1 whose height is the widget's
// height minus the editor's top padding and shifts the scroll top by the same
// amount, so the widget never covers the first lines; `_removeViewZone` takes
// it away when the widget is hidden or the option is off. Without the zone
// the bar overlays the content.
//
// The widget itself is an overlay at the editor's top-right
// (`src/vs/editor/browser/viewParts/overlayWidgets/overlayWidgets.ts`
// `_renderWidget`):
//
// ```
// const maxRight = (2 * this._verticalScrollbarWidth) + this._minimapWidth;
// ... domNode.setTop(0); ... domNode.setRight(maxRight);
// ```
//
// with `margin-top: 4px` (`findWidget.css`), and `_getHeight()` starts from
// that margin: `totalheight += 4; // find input margin top`.
//
// The port lays the bar and the viewpart out in one pass
// (`FindWidgetViewZoneLayout`): the bar is placed like the overlay and the
// content starts below a band of exactly the rendered bar's height (minus the
// padding), so no fixed guess is needed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _toggleReplaceKey = ValueKey<String>(
  'monaco-find-toggle-replace',
);

/// The y of the editor's first row: the band the Find widget reserves sits
/// above the whole viewpart, so the gutter's top is its height.
double _firstRowTop(WidgetTester tester) =>
    tester.getTopLeft(find.byType(EditorLineNumberGutter)).dy;

/// The rendered Find bar (its `Material`).
Rect _barRect(WidgetTester tester) => tester.getRect(
  // Ancestors are reported outermost first; the last `Material` above the
  // search field is the bar's own.
  find
      .ancestor(of: find.byKey(_searchKey), matching: find.byType(Material))
      .last,
);

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  MonacoFindOptions find = const MonacoFindOptions(),
  double paddingTop = 0,
  bool minimap = false,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'foo bar\nfoo',
    options: MonacoEditorOptions(
      find: find,
      paddingTop: paddingTop,
      minimap: minimap,
    ),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 500,
          height: 240,
          child: SemiCodeEditor(controller: controller),
        ),
      ),
    ),
  );
  await tester.pump();
  return controller;
}

Future<void> _showFind(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(
    controller.executeCommand('editor.actions.findWithArgs', <String, Object?>{
      'searchString': 'foo',
    }),
    isTrue,
  );
  await tester.pump();
  await tester.pump();
  expect(find.byKey(_searchKey), findsOneWidget);
}

void main() {
  group('default (addExtraSpaceOnTop: true)', () {
    testWidgets('showing the Find widget reserves a band above the first row', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(tester);
      final double before = _firstRowTop(tester);

      // `_showViewZone`: the zone before line 1 keeps the widget off the text.
      await _showFind(tester, controller);
      final double withFind = _firstRowTop(tester);
      expect(withFind, greaterThan(before));

      // The replace part grows the widget, and `_showViewZone` re-lays the
      // zone out with the new height (`accessor.layoutZone`).
      await tester.tap(find.byKey(_toggleReplaceKey));
      await tester.pump();
      await tester.pump();
      expect(_firstRowTop(tester), greaterThan(withFind));

      // Hiding the widget removes the zone (`_removeViewZone`).
      controller.executeCommand('closeFindWidget');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_searchKey), findsNothing);
      expect(_firstRowTop(tester), before);
    });
  });

  group('addExtraSpaceOnTop: false', () {
    testWidgets('the Find bar overlays the content without moving the rows', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        find: const MonacoFindOptions(addExtraSpaceOnTop: false),
      );
      final double before = _firstRowTop(tester);

      // No `FindWidgetViewZone` is created, so nothing is reserved.
      await _showFind(tester, controller);
      expect(_firstRowTop(tester), before);
      // ...and the bar still sits at the top of the viewpart.
      final double barTop = tester.getTopLeft(find.byKey(_searchKey)).dy;
      expect(barTop, greaterThanOrEqualTo(before));

      await tester.tap(find.byKey(_toggleReplaceKey));
      await tester.pump();
      await tester.pump();
      expect(_firstRowTop(tester), before);
    });

    testWidgets('turning the option on while visible reserves the band', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        find: const MonacoFindOptions(addExtraSpaceOnTop: false),
      );
      final double before = _firstRowTop(tester);
      await _showFind(tester, controller);
      expect(_firstRowTop(tester), before);

      // `:217-227`: `addExtraSpaceOnTop && !this._viewZone` ->
      // `_showViewZone()`.
      controller.options = controller.options.copyWith(
        find: controller.options.find.copyWith(addExtraSpaceOnTop: true),
      );
      await tester.pump();
      await tester.pump();
      expect(_firstRowTop(tester), greaterThan(before));
    });
  });

  testWidgets('turning the option off while visible removes the band', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    final double before = _firstRowTop(tester);
    await _showFind(tester, controller);
    expect(_firstRowTop(tester), greaterThan(before));

    // `:217-227`: `!addExtraSpaceOnTop && this._viewZone` -> `_removeViewZone()`.
    controller.options = controller.options.copyWith(
      find: controller.options.find.copyWith(addExtraSpaceOnTop: false),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_firstRowTop(tester), before);
  });

  group('view zone height (`_showViewZone`)', () {
    testWidgets('the band is exactly the rendered bar height', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(tester);
      await _showFind(tester, controller);

      final Rect bar = _barRect(tester);
      // The overlay sits at the top-right of the editor (`right: 8`), and the
      // first row starts right below it: no gap, no overlap.
      final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
      // `domNode.setTop(0)` + `margin-top: 4px`; `setRight(maxRight)` with no
      // minimap is two scrollbar widths (14px each).
      expect(bar.top, closeTo(editor.top + 4, 0.01));
      expect(bar.right, closeTo(editor.right - 2 * 14, 0.01));
      expect(_firstRowTop(tester), closeTo(bar.bottom, 0.01));
    });

    testWidgets('with a minimap the bar sits one scrollbar width to its left', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        minimap: true,
      );
      await _showFind(tester, controller);

      // `maxRight = 2 * verticalScrollbarWidth + minimapWidth`
      // (`overlayWidgets.ts:183`), measured from the **editor's** right
      // edge. The strip's own left edge (`minimapLeft`,
      // `editorOptions.ts:2999`) is one scrollbar width further right, so it
      // is no longer the offset base.
      final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
      final Rect minimap = tester.getRect(
        find.byKey(const ValueKey<String>('monaco-minimap')),
      );
      expect(
        _barRect(tester).right,
        closeTo(editor.right - 2 * 14 - minimap.width, 0.01),
      );
    });

    testWidgets('expanding the replace part re-lays the zone out', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(tester);
      await _showFind(tester, controller);
      final double collapsed = _barRect(tester).height;

      // `_showViewZone` on an existing zone: `accessor.layoutZone(...)` with
      // the widget's new height.
      await tester.tap(find.byKey(_toggleReplaceKey));
      await tester.pump();
      await tester.pump();
      expect(_barRect(tester).height, greaterThan(collapsed));
      expect(_firstRowTop(tester), closeTo(_barRect(tester).bottom, 0.01));
    });

    testWidgets('the editor top padding is factored into the zone height', (
      WidgetTester tester,
    ) async {
      const double padding = 12;
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        paddingTop: padding,
      );
      await _showFind(tester, controller);

      // `scrollAdjustment -= padding.top`: the bar covers the padding first,
      // so the viewpart keeps that much of its height.
      expect(
        _firstRowTop(tester),
        closeTo(_barRect(tester).bottom - padding, 0.01),
      );
    });

    testWidgets('no zone is added when the padding already covers the bar', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(tester);
      await _showFind(tester, controller);
      final double barHeight = _barRect(tester).height;

      // `if (scrollAdjustment <= 0) { return; }`
      final MonacoEditorController padded = await _pumpEditor(
        tester,
        paddingTop: barHeight + 24,
      );
      await _showFind(tester, padded);
      expect(_firstRowTop(tester), closeTo(0, 0.01));
    });
  });

  group('option plumbing', () {
    test('addExtraSpaceOnTop defaults to true and reaches optionValue', () {
      const MonacoFindOptions options = MonacoFindOptions();
      expect(options.addExtraSpaceOnTop, isTrue);
      final MonacoEditorOptions editor = MonacoEditorOptions();
      expect(
        editor.optionValue('find'),
        containsPair('addExtraSpaceOnTop', true),
      );

      final MonacoEditorOptions off = editor.copyWith(
        find: editor.find.copyWith(addExtraSpaceOnTop: false),
      );
      expect(
        off.optionValue('find'),
        containsPair('addExtraSpaceOnTop', false),
      );
      expect(off.find.addExtraSpaceOnTop, isFalse);
      expect(off.find == editor.find, isFalse);
      expect(off.find.copyWith(addExtraSpaceOnTop: true), editor.find);
    });
  });
}
