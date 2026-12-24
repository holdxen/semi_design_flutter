// Upstream-derived tests for the remaining MON-F-49 reference-peek residuals.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesController.ts`:
//       - `_peekMode` (`toggleWidget(range, modelPromise, peekMode)`): a
//         `kind: 'goto'` event (`revealReference` on Enter / double-click with
//         `pinned: true`) is `_gotoReference(element, pinned: true)` when
//         `peekMode` and `openReference(element, false, true)` otherwise;
//       - `revealReference` / `openReferenceToSide` `when`:
//         `referenceSearchVisible && WorkbenchListFocusContextKey &&
//         !WorkbenchTreeElementCanCollapse && !WorkbenchTreeElementCanExpand`;
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts`:
//       - `LayoutData` (`ratio` 0.7, `heightInLines` 18, `fromJSON` defaults);
//       - SplitView views: preview `minimumSize: 200`, tree `minimumSize: 100`;
//         `onDidSashChange`: `ratio = getViewSize(0) / width`;
//       - `ZoneWidget` height sash / `_getResizeBounds` `(minLines: 5,
//         maxLines: 35)`, rounding toward zero;
//       - `ReferencesDragAndDrop`: `getDragURI` (FileReferences uri;
//         OneReference `withSelection`), `getDragLabel`, `onDragStart`
//         (`DataTransfers.RESOURCES` JSON + `DataTransfers.TEXT` newline list);
//       - `onDidOpen` from the tree: single click (`pinned: false`,
//         `sideBySide: false`) → `'show'`; Ctrl/Cmd/Alt click → `'side'`;
//         double-click (`pinned: true`) → `'goto'`;
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesTree.ts` +
//     `platform/list/browser/listService.ts`:
//       - tree context keys `treeElementCanCollapse` / `treeElementCanExpand`
//         (`node.collapsible && !node.collapsed` / `node.collapsible &&
//         node.collapsed`) and `listFocus` (`WorkbenchListFocusContextKey` =
//         `listFocus && !inputFocus && !treestickyScrollFocused`);
//       - `WorkbenchAsyncDataTree` keyboard support: ArrowUp/Down move focus,
//         ArrowLeft/Right collapse/expand, Space toggles, Enter opens a
//         focused reference (`list.select` does not toggle file nodes because
//         `expandOnlyOnTwistieClick` defaults to true).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/reference_peek_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show referenceSearchVisibleContextKey;
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

final SemiCodeTheme _theme = SemiCodeTheme.fromThemeColors(const <String, int>{
  'editor.background': 0xFF1E1E1E,
  'editor.foreground': 0xFFD4D4D4,
  'peekView.border': 0xFF59A4F9,
  'peekViewTitle.background': 0xFF252526,
  'peekViewTitleLabel.foreground': 0xFFFFFFFF,
  'peekViewTitleDescription.foreground': 0xB2CCCCCC,
  'peekViewResult.background': 0xFF252526,
  'peekViewResult.fileForeground': 0xFFFFFFFF,
  'peekViewResult.lineForeground': 0xFFBBBBBB,
  'peekViewResult.selectionBackground': 0x333399FF,
  'peekViewResult.selectionForeground': 0xFFFFFFFF,
  'peekViewResult.matchHighlightBackground': 0x4CEA5C00,
  'peekViewEditor.background': 0xFF001F33,
});

ReferenceLocation _ref(String uri, int line, int column, [int length = 3]) =>
    ReferenceLocation(
      uri: uri,
      range: Range(line, column, line, column + length),
    );

/// Two file groups: a.dart (2 references), b.dart (3 references).
///
/// Flattened rows: `[a.dart, a@1, a@2, b.dart, b@1, b@2, b@3]` (indices
/// 0..6). `a@1` is the first reference and the default selection/focus.
ReferencesModel _multiGroupModel() => ReferencesModel(<ReferenceLocation>[
  _ref('file:///a.dart', 1, 1),
  _ref('file:///a.dart', 2, 1),
  _ref('file:///b.dart', 1, 1),
  _ref('file:///b.dart', 2, 1),
  _ref('file:///b.dart', 3, 1),
], 'References');

/// Single file group: references render at the root without a file row.
ReferencesModel _singleGroupModel() => ReferencesModel(<ReferenceLocation>[
  _ref('file:///a.dart', 1, 1),
  _ref('file:///a.dart', 2, 1),
], 'References');

const ReferencePeekGeometry _roomyGeometry = ReferencePeekGeometry(
  anchorRowTop: 100,
  anchorLineHeight: 18,
  viewportWidth: 400,
  viewportHeight: 2000,
);

double _peakHeightForLines(int heightInLines) =>
    22 + heightInLines * referencePeekRowHeight;

Future<void> _pump(
  WidgetTester tester,
  ReferencePeekController controller, {
  SemiCodeTheme? theme,
  ReferencePeekGeometry geometry = _roomyGeometry,
  int? heightInLines,
  bool autofocus = false,
  VoidCallback? onClose,
  void Function(OneReference reference)? onOpenReference,
  void Function(OneReference reference)? onRevealReference,
  void Function(OneReference reference)? onGotoReference,
  void Function(OneReference reference)? onOpenReferenceToSide,
  void Function(OneReference reference)? onPreviewReference,
  ValueChanged<Map<String, Object?>>? onContextKeysChanged,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 2000,
          child: Stack(
            children: <Widget>[
              ReferencePeekWidget(
                controller: controller,
                theme: theme ?? _theme,
                geometry: geometry,
                heightInLines: heightInLines,
                autofocus: autofocus,
                onClose: onClose,
                onOpenReference: onOpenReference,
                onRevealReference: onRevealReference,
                onGotoReference: onGotoReference,
                onOpenReferenceToSide: onOpenReferenceToSide,
                onPreviewReference: onPreviewReference,
                onContextKeysChanged: onContextKeysChanged,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

String _refRowKey(OneReference reference) =>
    'monaco-reference-peek-ref-${reference.id}';

void main() {
  group('LayoutData and sash resize (referencesWidget.ts / zoneWidget.ts)', () {
    test('defaults, JSON round trip and the upstream `||` fallbacks', () {
      final ReferencePeekLayoutData data = ReferencePeekLayoutData();
      expect(data.ratio, referencePeekDefaultRatio);
      expect(data.heightInLines, referencePeekDefaultHeightInLines);
      expect(data.ratio, 0.7);
      expect(data.heightInLines, 18);

      // Missing / malformed payloads fall back to `ratio || 0.7`,
      // `heightInLines || 18`.
      expect(ReferencePeekLayoutData.fromJson('{}'), data);
      expect(ReferencePeekLayoutData.fromJson('not json'), data);
      expect(ReferencePeekLayoutData.fromJson('[1, 2]'), data);
      expect(
        ReferencePeekLayoutData.fromJson('{"ratio": 0, "heightInLines": 0}'),
        data,
      );

      final ReferencePeekLayoutData parsed = ReferencePeekLayoutData.fromJson(
        '{"ratio": 0.55, "heightInLines": 9}',
      );
      expect(parsed.ratio, 0.55);
      expect(parsed.heightInLines, 9);

      // JS `0.55 || 0.7` and `-3 || 18`: negative numbers are truthy and kept.
      final ReferencePeekLayoutData negative = ReferencePeekLayoutData.fromJson(
        '{"ratio": -0.5, "heightInLines": -3}',
      );
      expect(negative.ratio, -0.5);
      expect(negative.heightInLines, -3);

      expect(
        ReferencePeekLayoutData.fromJson(
          data.copyWith(ratio: 0.4, heightInLines: 7).toJson(),
        ),
        ReferencePeekLayoutData(ratio: 0.4, heightInLines: 7),
      );
      expect(data.copyWith(ratio: 0.5).heightInLines, 18);
      expect(
        jsonDecode(data.copyWith(ratio: 0.4, heightInLines: 7).toJson()),
        <String, Object?>{'ratio': 0.4, 'heightInLines': 7},
      );
    });

    test('split widths and horizontal sash ratio honour the minimum sizes', () {
      // `_fillBody`: preview `minimumSize: 200`, tree `minimumSize: 100`.
      expect(referencePeekDefaultRatio, 0.7);
      expect(referencePeekPreviewMinWidth, 200);
      expect(referencePeekTreeMinWidth, 100);

      // 400 * 0.7 = 280; tree 120.
      expect(referencePeekPreviewWidth(width: 400), 280);
      expect(referencePeekTreeWidth(width: 400), 120);
      // The preview cannot shrink below 200 / the tree below 100.
      expect(referencePeekPreviewWidth(width: 400, ratio: 0.1), 200);
      expect(referencePeekPreviewWidth(width: 400, ratio: 0.99), 300);
      expect(referencePeekTreeWidth(width: 400, ratio: 0.99), 100);
      // A widget narrower than both minimums cannot honour them; the width
      // is clamped to the available space.
      expect(referencePeekPreviewWidth(width: 250, ratio: 0.7), 175);

      // `onDidSashChange`: `ratio = getViewSize(0) / width`.
      expect(
        referencePeekRatioForSash(width: 400, startRatio: 0.7, deltaX: 20),
        0.75,
      );
      // Dragging past the tree's 100px minimum stops at preview width 300.
      expect(
        referencePeekRatioForSash(width: 400, startRatio: 0.7, deltaX: 100),
        0.75,
      );
      // Dragging left stops at the preview's 200px minimum.
      expect(
        referencePeekRatioForSash(width: 400, startRatio: 0.7, deltaX: -100),
        0.5,
      );
      expect(
        referencePeekRatioForSash(width: 1000, startRatio: 0.7, deltaX: 500),
        0.9,
      );
      expect(
        referencePeekRatioForSash(width: 0, startRatio: 0.7, deltaX: 10),
        0.7,
      );
    });

    test('height sash rounds toward zero and enforces (5, 35) bounds', () {
      // `ZoneWidget._getResizeBounds()`: `{ minLines: 5, maxLines: 35 }`.
      expect(referencePeekMinHeightInLines, 5);
      expect(referencePeekMaxHeightInLines, 35);

      // lineDelta = deltaY / lineHeight; negative → ceil, positive → floor.
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 18,
          deltaY: 69,
          lineHeight: 18,
        ),
        21, // floor(69 / 18 = 3.83) = 3
      );
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 18,
          deltaY: 17,
          lineHeight: 18,
        ),
        18, // floor(0.94) = 0
      );
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 18,
          deltaY: -23,
          lineHeight: 18,
        ),
        17, // ceil(-1.28) = -1
      );
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 18,
          deltaY: -10,
          lineHeight: 18,
        ),
        18, // ceil(-0.55) = 0
      );
      // Bounds are strict: 5 and 35 are rejected.
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 6,
          deltaY: -23,
          lineHeight: 18,
        ),
        6, // next 5 is not > 5
      );
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 34,
          deltaY: 18,
          lineHeight: 18,
        ),
        34, // next 35 is not < 35
      );
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 34,
          deltaY: -18,
          lineHeight: 18,
        ),
        33,
      );
      expect(
        referencePeekHeightInLinesForSash(
          startHeightInLines: 18,
          deltaY: 69,
          lineHeight: 0,
        ),
        18,
      );
    });

    test(
      'controller sash drags update LayoutData and notify only on change',
      () {
        final ReferencesModel model = _multiGroupModel();
        addTearDown(model.dispose);
        final ReferencePeekController controller = ReferencePeekController(
          model: model,
        );
        addTearDown(controller.dispose);
        int notifications = 0;
        controller.addListener(() => notifications++);

        controller.dragHorizontalSash(deltaX: 20, width: 400);
        expect(controller.layoutData.ratio, 0.75);
        expect(notifications, 1);
        // Already at the tree minimum: no change, no notification.
        controller.dragHorizontalSash(deltaX: 20, width: 400);
        expect(controller.layoutData.ratio, 0.75);
        expect(notifications, 1);

        controller.dragVerticalSash(
          startHeightInLines: 18,
          deltaY: 69,
          lineHeight: 18,
        );
        expect(controller.layoutData.heightInLines, 21);
        expect(notifications, 2);
        controller.dragVerticalSash(
          startHeightInLines: 18,
          deltaY: 69,
          lineHeight: 18,
        );
        expect(notifications, 2);
        // Out-of-bounds drags keep the stored height.
        controller.dragVerticalSash(
          startHeightInLines: 21,
          deltaY: -1000,
          lineHeight: 18,
        );
        expect(controller.layoutData.heightInLines, 21);
        expect(notifications, 2);
      },
    );

    testWidgets('placement follows LayoutData.heightInLines and an explicit '
        'heightInLines override', (WidgetTester tester) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        layoutData: ReferencePeekLayoutData(heightInLines: 21),
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      final Finder positioned = find.byKey(
        const ValueKey<String>('monaco-reference-peek-positioned'),
      );
      expect(
        tester.widget<Positioned>(positioned).height,
        _peakHeightForLines(21),
      );

      // An explicit widget height takes precedence over the controller's
      // LayoutData (the host can pin the height).
      await _pump(tester, controller, heightInLines: 20);
      expect(
        tester.widget<Positioned>(positioned).height,
        _peakHeightForLines(20),
      );
    });

    testWidgets('dragging the bottom sash resizes the overlay through the '
        'ZoneWidget bounds', (WidgetTester tester) async {
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller, autofocus: true);
      await tester.pump();
      final Finder positioned = find.byKey(
        const ValueKey<String>('monaco-reference-peek-positioned'),
      );
      expect(
        tester.widget<Positioned>(positioned).height,
        _peakHeightForLines(18),
      );

      final Finder sash = find.byKey(
        const ValueKey<String>('monaco-reference-peek-resize-sash'),
      );
      expect(sash, findsOneWidget);
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(sash),
      );
      // Only the vertical drag recognizer is in the sash's arena, so it wins
      // on down and the first move is already an update (20 / 18 = 1.11 →
      // floor 1 → 19 lines).
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      expect(controller.layoutData.heightInLines, 19);
      // The next 69px brings the drag-start delta to 89px:
      // floor(89 / 18 = 4.94) = 4 → 18 + 4 = 22 lines.
      await gesture.moveBy(const Offset(0, 69));
      await tester.pump();
      expect(controller.layoutData.heightInLines, 22);
      expect(
        tester.widget<Positioned>(positioned).height,
        _peakHeightForLines(22),
      );
      await gesture.up();
      await tester.pump();
    });
  });

  group('ReferencesDragAndDrop (referencesWidget.ts)', () {
    test('getDragURI: file uri, withSelection reference uri, or null', () {
      const ReferencePeekDragAndDrop dnd = ReferencePeekDragAndDrop();
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final OneReference first = a.children[0];
      // `FileReferences` → `element.uri.toString()`.
      expect(dnd.getDragURI(a), 'file:///a.dart');
      // `withSelection(uri, range)`: fragment `startLine,startColumn-
      // endLine,endColumn`, percent-encoded by `URI.toString()`.
      expect(dnd.getDragURI(first), 'file:///a.dart#1%2C1-1%2C4');
      expect(dnd.getDragURI('not a tree element'), isNull);

      // `URI.with({ fragment })` replaces an existing fragment.
      final ReferencesModel withFragment = ReferencesModel(<ReferenceLocation>[
        ReferenceLocation(uri: 'file:///a.dart#old', range: Range(2, 3, 2, 6)),
      ], 'fragment');
      addTearDown(withFragment.dispose);
      expect(
        dnd.getDragURI(withFragment.references.single),
        'file:///a.dart#2%2C3-2%2C6',
      );
    });

    test('getDragLabel joins uri basenames and is undefined when empty', () {
      const ReferencePeekDragAndDrop dnd = ReferencePeekDragAndDrop();
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final FileReferences b = model.groups[1];
      expect(dnd.getDragLabel(<Object>[a, b.children.first]), 'a.dart, b.dart');
      expect(dnd.getDragLabel(<Object>[a.children.first]), 'a.dart');
      expect(dnd.getDragLabel(const <Object>[]), isNull);
    });

    test(
      'onDragStart builds the ResourceURLs JSON and text/plain payloads',
      () {
        const ReferencePeekDragAndDrop dnd = ReferencePeekDragAndDrop();
        final ReferencesModel model = _multiGroupModel();
        addTearDown(model.dispose);
        final FileReferences a = model.groups[0];
        final OneReference first = a.children.first;
        final List<Object> elements = <Object>[a, first];
        final ReferencePeekDragData? data = dnd.onDragStart(elements);
        expect(data, isNotNull);
        expect(data!.resources, <String>[
          'file:///a.dart',
          'file:///a.dart#1%2C1-1%2C4',
        ]);
        expect(
          data.resourcesJson,
          jsonEncode(<String>['file:///a.dart', 'file:///a.dart#1%2C1-1%2C4']),
        );
        expect(data.text, 'file:///a.dart\nfile:///a.dart#1%2C1-1%2C4');
        expect(referencePeekDragResourcesMimeType, 'ResourceURLs');
        expect(referencePeekDragTextMimeType, 'text/plain');

        // No element with a drag uri: `if (resources.length)` skips the writes.
        expect(dnd.onDragStart(const <Object>[]), isNull);
        expect(dnd.onDragStart(<Object>['not a tree element']), isNull);
        // An empty uri is filtered by JS `filter(Boolean)`.
        final ReferencesModel emptyUri = ReferencesModel(<ReferenceLocation>[
          _ref('', 1, 1),
        ], 'empty');
        addTearDown(emptyUri.dispose);
        expect(dnd.onDragStart(<Object>[emptyUri.groups.single]), isNull);
      },
    );

    test('onDragOver is false, drop and dispose are no-ops', () {
      const ReferencePeekDragAndDrop dnd = ReferencePeekDragAndDrop();
      expect(dnd.onDragOver(), isFalse);
      dnd.drop();
      dnd.dispose();
    });
  });

  group('_peekMode (referencesController.ts revealReference/openReference)', () {
    test('defaults to findReferences mode and models the goto decision', () {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      expect(controller.peekMode, isFalse);
      expect(controller.gotoAction, ReferencePeekGotoAction.openAndClosePeek);
      int notifications = 0;
      controller.addListener(() => notifications++);
      controller.setPeekMode(true);
      expect(controller.peekMode, isTrue);
      expect(controller.gotoAction, ReferencePeekGotoAction.gotoAndKeepPeek);
      expect(notifications, 1);
      controller.setPeekMode(true);
      expect(notifications, 1);

      final ReferencePeekController peek = ReferencePeekController(
        model: model,
        peekMode: true,
      );
      addTearDown(peek.dispose);
      expect(peek.gotoAction, ReferencePeekGotoAction.gotoAndKeepPeek);
      peek.setPeekMode(false);
      expect(peek.gotoAction, ReferencePeekGotoAction.openAndClosePeek);
      peek.reopen(peekMode: true);
      expect(peek.peekMode, isTrue);
    });

    testWidgets('peek mode Enter reveals the preview then routes goto to '
        'onGotoReference and keeps the peek open', (WidgetTester tester) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final OneReference target = model.references.last;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: target,
        peekMode: true,
      );
      addTearDown(controller.dispose);
      final List<String> events = <String>[];
      await _pump(
        tester,
        controller,
        autofocus: true,
        onPreviewReference: (OneReference reference) =>
            events.add('preview:${reference.id}'),
        onGotoReference: (OneReference reference) =>
            events.add('goto:${reference.id}'),
        onRevealReference: (OneReference reference) =>
            events.add('reveal:${reference.id}'),
        onOpenReference: (OneReference reference) =>
            events.add('open:${reference.id}'),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      // `ReferenceWidget.revealReference` → `_revealReference` (preview) →
      // `onDidSelectReference(kind: 'goto')` → `_gotoReference`.
      expect(events, <String>['preview:${target.id}', 'goto:${target.id}']);
      expect(controller.isOpen, isTrue);
      expect(controller.selected, same(target));
    });

    testWidgets('non-peek mode Enter ignores onGotoReference and uses '
        'onRevealReference', (WidgetTester tester) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final OneReference target = model.references.first;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: target,
      );
      addTearDown(controller.dispose);
      OneReference? revealed;
      OneReference? gotoed;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onRevealReference: (OneReference reference) => revealed = reference,
        onGotoReference: (OneReference reference) => gotoed = reference,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(revealed, same(target));
      expect(gotoed, isNull);
    });

    testWidgets('peek mode without onGotoReference falls back to the reveal '
        'callback', (WidgetTester tester) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final OneReference target = model.references.first;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: target,
        peekMode: true,
      );
      addTearDown(controller.dispose);
      OneReference? revealed;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onRevealReference: (OneReference reference) => revealed = reference,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(revealed, same(target));
    });

    testWidgets('double-click is a goto event: onGotoReference in peek mode, '
        'onOpenReference otherwise', (WidgetTester tester) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final OneReference target = model.references.first;

      // peek mode
      final ReferencePeekController peek = ReferencePeekController(
        model: model,
        selected: target,
        peekMode: true,
      );
      addTearDown(peek.dispose);
      OneReference? peekGoto;
      OneReference? peekOpen;
      await _pump(
        tester,
        peek,
        autofocus: true,
        onGotoReference: (OneReference reference) => peekGoto = reference,
        onOpenReference: (OneReference reference) => peekOpen = reference,
      );
      await tester.pump();
      final Finder targetRow = find.byKey(ValueKey<String>(_refRowKey(target)));
      await tester.tap(targetRow);
      await tester.pump();
      await tester.tap(targetRow);
      await tester.pump();
      expect(peekGoto, same(target));
      expect(peekOpen, isNull);

      // default mode
      final ReferencePeekController normal = ReferencePeekController(
        model: model,
        selected: target,
      );
      addTearDown(normal.dispose);
      OneReference? normalGoto;
      OneReference? normalOpen;
      await _pump(
        tester,
        normal,
        autofocus: true,
        onGotoReference: (OneReference reference) => normalGoto = reference,
        onOpenReference: (OneReference reference) => normalOpen = reference,
      );
      await tester.pump();
      final Finder normalRow = find.byKey(ValueKey<String>(_refRowKey(target)));
      await tester.tap(normalRow);
      await tester.pump();
      await tester.tap(normalRow);
      await tester.pump();
      expect(normalOpen, same(target));
      expect(normalGoto, isNull);
    });

    testWidgets('Ctrl+click on a reference row is a side event and selects it '
        'without revealing the preview', (WidgetTester tester) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final OneReference first = model.references.first;
      final OneReference second = model.references.last;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: first,
      );
      addTearDown(controller.dispose);
      OneReference? side;
      OneReference? previewed;
      await _pump(
        tester,
        controller,
        onOpenReferenceToSide: (OneReference reference) => side = reference,
        onPreviewReference: (OneReference reference) => previewed = reference,
      );
      final Finder row = find.byKey(ValueKey<String>(_refRowKey(second)));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(row);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(side, same(second));
      expect(controller.selected, same(second));
      expect(previewed, isNull);
    });

    testWidgets('a plain single click is a show event: select + preview only', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final OneReference first = model.references.first;
      final OneReference second = model.references.last;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: first,
      );
      addTearDown(controller.dispose);
      OneReference? previewed;
      OneReference? opened;
      await _pump(
        tester,
        controller,
        onPreviewReference: (OneReference reference) => previewed = reference,
        onOpenReference: (OneReference reference) => opened = reference,
      );
      await tester.tap(find.byKey(ValueKey<String>(_refRowKey(second))));
      await tester.pump();
      expect(controller.selected, same(second));
      expect(previewed, same(second));
      expect(opened, isNull);
    });

    testWidgets('title click opens the focused reference (or the focused file '
        "node's first child) and a modifier click is a side event", (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final FileReferences b = model.groups[1];
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: a.children[0],
      );
      addTearDown(controller.dispose);
      final List<OneReference> opened = <OneReference>[];
      final List<OneReference> side = <OneReference>[];
      await _pump(
        tester,
        controller,
        autofocus: true,
        onOpenReference: opened.add,
        onOpenReferenceToSide: side.add,
      );
      await tester.pump();
      final Finder title = find.byKey(
        const ValueKey<String>('monaco-reference-peek-title'),
      );

      // `_onTitleClick` → `_getFocusedReference()`; the focused a@1 reference.
      await tester.tap(title);
      await tester.pump();
      expect(opened, <OneReference>[a.children[0]]);
      expect(side, isEmpty);
      expect(controller.isOpen, isTrue);

      // Focus the b.dart file row: `_getFocusedReference` falls back to its
      // first child reference.
      controller.select(b.children[0]);
      controller.moveFocusRow(next: false);
      expect(controller.focusedRow!.isFile, isTrue);
      expect(controller.focusedRow!.group, same(b));
      await tester.pump();
      await tester.tap(title);
      await tester.pump();
      expect(opened.last, same(b.children[0]));

      // Ctrl/Cmd/Alt title click → `kind: 'side'` → `openReferenceToSide`.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(title);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(side, <OneReference>[b.children[0]]);
      expect(opened, hasLength(2));
    });

    testWidgets('Ctrl+double-click on a reference row is a side event and not '
        'a goto', (WidgetTester tester) async {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final OneReference target = model.references.first;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: target,
      );
      addTearDown(controller.dispose);
      final List<OneReference> side = <OneReference>[];
      final List<OneReference> opened = <OneReference>[];
      await _pump(
        tester,
        controller,
        autofocus: true,
        onOpenReferenceToSide: side.add,
        onOpenReference: opened.add,
      );
      await tester.pump();
      final Finder row = find.byKey(ValueKey<String>(_refRowKey(target)));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      // Upstream `onMouseDblClick` sets `sideBySide` for the modifiers; it is
      // still a `'side'` event rather than `'goto'`.
      expect(side, isNotEmpty);
      expect(opened, isEmpty);
    });
  });

  group('context keys (listFocus, CanCollapse, CanExpand)', () {
    test('context key names and the composite listFocus expression', () {
      expect(referenceSearchVisibleContextKey, 'referenceSearchVisible');
      expect(referencePeekListFocusContextKey, 'listFocus');
      expect(
        referencePeekTreeElementCanCollapseContextKey,
        'treeElementCanCollapse',
      );
      expect(
        referencePeekTreeElementCanExpandContextKey,
        'treeElementCanExpand',
      );
      // `WorkbenchListFocusContextKey` =
      // `listFocus && !inputFocus && !treestickyScrollFocused`.
      expect(
        referencePeekContextKeys(visible: true, listFocus: true),
        <String, Object?>{
          'referenceSearchVisible': true,
          'listFocus': true,
          'treeElementCanCollapse': false,
          'treeElementCanExpand': false,
          'hasSymbols': false,
        },
      );
      expect(
        referencePeekContextKeys(
          visible: true,
          listFocus: true,
          inputFocused: true,
        )['listFocus'],
        isFalse,
      );
      expect(
        referencePeekContextKeys(
          visible: true,
          listFocus: true,
          stickyScrollFocused: true,
        )['listFocus'],
        isFalse,
      );
      expect(
        referencePeekContextKeys(visible: false, listFocus: true)['listFocus'],
        isTrue,
      );
      expect(
        referencePeekContextKeys(
          visible: true,
          canCollapse: true,
        )['treeElementCanCollapse'],
        isTrue,
      );
      expect(
        referencePeekContextKeys(
          visible: true,
          canExpand: true,
        )['treeElementCanExpand'],
        isTrue,
      );
    });

    test(
      'controller derives collapse/expand keys from the focused file row',
      () {
        final ReferencesModel model = _multiGroupModel();
        addTearDown(model.dispose);
        final FileReferences a = model.groups[0];
        final ReferencePeekController controller = ReferencePeekController(
          model: model,
          selected: a.children.first,
        );
        addTearDown(controller.dispose);

        // A reference row is not collapsible.
        expect(controller.focusedRow!.isFile, isFalse);
        expect(controller.treeElementCanCollapse, isFalse);
        expect(controller.treeElementCanExpand, isFalse);
        expect(controller.contextKeys(listFocus: true), <String, Object?>{
          'referenceSearchVisible': true,
          'listFocus': true,
          'treeElementCanCollapse': false,
          'treeElementCanExpand': false,
          'hasSymbols': false,
        });

        // Up from the first reference focuses the expanded a.dart file row.
        controller.moveFocusRow(next: false);
        expect(controller.focusedRow!.isFile, isTrue);
        expect(controller.focusedRow!.group, same(a));
        expect(controller.treeElementCanCollapse, isTrue);
        expect(controller.treeElementCanExpand, isFalse);

        // Collapsing flips the two keys.
        controller.collapseFocusedRow();
        expect(controller.isCollapsed(a), isTrue);
        expect(controller.treeElementCanCollapse, isFalse);
        expect(controller.treeElementCanExpand, isTrue);
        expect(controller.contextKeys(listFocus: false)['listFocus'], isFalse);
        expect(
          controller.contextKeys(listFocus: false)['treeElementCanExpand'],
          isTrue,
        );

        controller.expandFocusedRow();
        expect(controller.treeElementCanCollapse, isTrue);
        expect(controller.treeElementCanExpand, isFalse);

        // A focused reference clears both.
        controller.moveFocusRow(next: true);
        expect(controller.focusedRow!.reference, same(a.children.first));
        expect(controller.treeElementCanCollapse, isFalse);
        expect(controller.treeElementCanExpand, isFalse);
      },
    );

    testWidgets('widget publishes context keys and follows focus and the '
        'focused row', (WidgetTester tester) async {
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: a.children.first,
      );
      addTearDown(controller.dispose);
      final List<Map<String, Object?>> maps = <Map<String, Object?>>[];
      await _pump(
        tester,
        controller,
        autofocus: true,
        onContextKeysChanged: maps.add,
      );
      await tester.pump();
      expect(maps, isNotEmpty);
      expect(maps.last, <String, Object?>{
        'referenceSearchVisible': true,
        'listFocus': true,
        'treeElementCanCollapse': false,
        'treeElementCanExpand': false,
        'hasSymbols': false,
      });

      // ArrowUp focuses the expanded a.dart file row.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(maps.last['listFocus'], isTrue);
      expect(maps.last['treeElementCanCollapse'], isTrue);
      expect(maps.last['treeElementCanExpand'], isFalse);

      // ArrowLeft collapses it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(maps.last['treeElementCanCollapse'], isFalse);
      expect(maps.last['treeElementCanExpand'], isTrue);

      // Losing widget focus clears the composite listFocus key.
      _focusNodeUnfocus();
      await tester.pump();
      expect(maps.last['listFocus'], isFalse);
      expect(maps.last['referenceSearchVisible'], isTrue);
    });
  });

  group('tree list keyboard (list.focus/collapse/expand/toggle)', () {
    test('moveFocusRow walks visible rows without wrapping and selects only '
        'references', () {
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final FileReferences b = model.groups[1];
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: a.children[0],
      );
      addTearDown(controller.dispose);
      expect(controller.rows.map((ReferencePeekRow row) => row.id), <String>[
        'file:///a.dart',
        a.children[0].id,
        a.children[1].id,
        'file:///b.dart',
        b.children[0].id,
        b.children[1].id,
        b.children[2].id,
      ]);

      final ReferencePeekRow? a2 = controller.moveFocusRow(next: true);
      expect(a2!.reference, same(a.children[1]));
      expect(controller.selected, same(a.children[1]));

      final ReferencePeekRow? fileB = controller.moveFocusRow(next: true);
      expect(fileB!.isFile, isTrue);
      expect(fileB.group, same(b));
      // Focusing a file node does not change the revealed reference.
      expect(controller.selected, same(a.children[1]));

      final ReferencePeekRow? b1 = controller.moveFocusRow(next: true);
      expect(b1!.reference, same(b.children[0]));
      expect(controller.selected, same(b.children[0]));
      expect(
        controller.moveFocusRow(next: true)!.reference,
        same(b.children[1]),
      );
      expect(
        controller.moveFocusRow(next: true)!.reference,
        same(b.children[2]),
      );
      // At the end: focusNext(1, loop: false) clamps on the last row.
      expect(
        controller.moveFocusRow(next: true)!.reference,
        same(b.children[2]),
      );
      expect(controller.selected, same(b.children[2]));

      // Walk back up to the first row and clamp there too.
      for (int i = 0; i < 10; i++) {
        controller.moveFocusRow(next: false);
      }
      expect(controller.focusedRow!.isFile, isTrue);
      expect(controller.focusedRow!.group, same(a));
    });

    test('select expands a collapsed parent and focuses the reference', () {
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: a.children[0],
      );
      addTearDown(controller.dispose);
      controller.toggleGroup(a);
      expect(controller.isCollapsed(a), isTrue);
      expect(controller.rows, hasLength(5)); // b.dart row + 3 b refs + file a

      controller.select(a.children[1]);
      expect(controller.isCollapsed(a), isFalse);
      expect(controller.focusedRow!.reference, same(a.children[1]));
      expect(controller.rows, hasLength(7));
    });

    test('collapse/expand/toggle follow the tree keyboard commands', () {
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final FileReferences b = model.groups[1];
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: a.children[0],
      );
      addTearDown(controller.dispose);

      // Left on a reference: `tree.collapse(OneReference)` is false, then
      // focus moves to the visible parent file row.
      controller.collapseFocusedRow();
      expect(controller.focusedRow!.isFile, isTrue);
      expect(controller.focusedRow!.group, same(a));
      expect(controller.selected, same(a.children[0]));

      // Left on the expanded file row collapses it.
      controller.collapseFocusedRow();
      expect(controller.isCollapsed(a), isTrue);
      expect(controller.focusedRow!.group, same(a));
      expect(
        controller.rows.where((ReferencePeekRow row) => row.group == a),
        hasLength(1),
      );
      // Left on an already collapsed top-level node has no visible parent.
      controller.collapseFocusedRow();
      expect(controller.focusedRow!.group, same(a));
      expect(controller.isCollapsed(a), isTrue);

      // Right on the collapsed file row expands it (focus stays on the row).
      controller.expandFocusedRow();
      expect(controller.isCollapsed(a), isFalse);
      expect(controller.focusedRow!.isFile, isTrue);
      // Right on the now expanded file row focuses its first child reference
      // and selects/reveals it.
      final ReferencePeekRow? child = controller.expandFocusedRow();
      expect(child!.reference, same(a.children[0]));
      expect(controller.selected, same(a.children[0]));
      // Right on a reference has no children: no move.
      expect(controller.expandFocusedRow()!.reference, same(a.children[0]));

      // Space on a reference falls back to `selectElement` (selects it).
      controller.select(b.children[0]);
      controller.moveFocusRow(next: false);
      expect(controller.focusedRow!.isFile, isTrue);
      expect(controller.focusedRow!.group, same(b));
      // Space on the file row toggles it closed …
      controller.toggleExpandFocusedRow();
      expect(controller.isCollapsed(b), isTrue);
      expect(controller.focusedRow!.group, same(b));
      // … and again opens it.
      controller.toggleExpandFocusedRow();
      expect(controller.isCollapsed(b), isFalse);
      // Space on a reference (not collapsible) keeps it focused/selected.
      controller.moveFocusRow(next: true);
      expect(controller.focusedRow!.reference, same(b.children[0]));
      controller.toggleExpandFocusedRow();
      expect(controller.focusedRow!.reference, same(b.children[0]));
      expect(controller.selected, same(b.children[0]));
    });

    test('single-file results have no file rows: a reference stays focused and '
        'collapse/toggle only select it', () {
      final ReferencesModel model = _singleGroupModel();
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      controller.collapseFocusedRow();
      expect(controller.focusedRow!.reference, same(model.references.first));
      expect(controller.rows, hasLength(2));
      controller.toggleExpandFocusedRow();
      expect(controller.focusedRow!.reference, same(model.references.first));
      expect(controller.treeElementCanCollapse, isFalse);
      expect(controller.treeElementCanExpand, isFalse);
    });

    testWidgets('ArrowUp/Down move the focused row, ArrowLeft/Right collapse/'
        'expand, Space toggles/selects and Enter opens only a focused '
        'reference', (WidgetTester tester) async {
      final ReferencesModel model = _multiGroupModel();
      addTearDown(model.dispose);
      final FileReferences a = model.groups[0];
      final OneReference a1 = a.children[0];
      final OneReference a2 = a.children[1];
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: a1,
      );
      addTearDown(controller.dispose);
      final List<OneReference> previewed = <OneReference>[];
      final List<OneReference> revealed = <OneReference>[];
      final List<OneReference> opened = <OneReference>[];
      await _pump(
        tester,
        controller,
        autofocus: true,
        onPreviewReference: previewed.add,
        onRevealReference: revealed.add,
        onOpenReference: opened.add,
      );
      await tester.pump();
      expect(controller.focusedRow!.reference, same(a1));

      // Down: a1 → a2 (a reference reveals in the preview, as the keyboard
      // selection `show` event does).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.focusedRow!.reference, same(a2));
      expect(controller.selected, same(a2));
      expect(previewed.last, same(a2));

      // Up: a2 → a1 (reference) → a.dart (file row).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.focusedRow!.reference, same(a1));
      expect(previewed.last, same(a1));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.focusedRow!.isFile, isTrue);
      expect(controller.focusedRow!.group, same(a));
      expect(controller.treeElementCanCollapse, isTrue);

      // Enter is gated off while a collapsible file node has focus.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(revealed, isEmpty);
      expect(opened, isEmpty);

      // Left collapses the file row; Enter is still gated off (CanExpand).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(controller.isCollapsed(a), isTrue);
      expect(controller.treeElementCanExpand, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(revealed, isEmpty);
      expect(opened, isEmpty);

      // Right expands it (focus stays on the file row), Right again focuses
      // the first child reference and reveals it in the preview.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.isCollapsed(a), isFalse);
      expect(controller.focusedRow!.isFile, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.focusedRow!.reference, same(a1));
      expect(previewed.last, same(a1));

      // Space on a reference selects/reveals it but does not open it.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(revealed, isEmpty);
      expect(opened, isEmpty);
      expect(previewed.last, same(a1));

      // Up to the file row, Space toggles the group closed and open again.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.focusedRow!.isFile, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(controller.isCollapsed(a), isTrue);
      expect(controller.focusedRow!.isFile, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(controller.isCollapsed(a), isFalse);

      // Right focuses the first reference; Enter now fires revealReference.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.focusedRow!.reference, same(a1));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(revealed, <OneReference>[a1]);
      expect(opened, isEmpty);
    });
  });
}

/// Clears the peek's FocusNode so `listFocus` drops out of the composite key.
void _focusNodeUnfocus() {
  FocusManager.instance.primaryFocus?.unfocus();
}
