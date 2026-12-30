// Upstream-derived tests for dragging the references-peek tree rows
// (MON-F-49 referenceSearch, residual "DnD rows not Draggable").
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts`
//       - `ReferencesDragAndDrop` (195-237):
//           - `getDragURI` (201-208): `FileReferences` → `uri.toString()`;
//             `OneReference` → `withSelection(uri, range).toString()`
//             (fragment `startLine,startColumn-endLine,endColumn`,
//             percent-encoded by `URI.toString`); anything else → `null`
//             (the element is not draggable);
//           - `getDragLabel` (210-216): the uri basename of every dragged
//             element joined `', '`, `undefined` for an empty selection;
//           - `onDragStart` (218-233): guards `if (!originalEvent.dataTransfer)`,
//             maps the dragged elements through `getDragURI` with
//             `.filter(Boolean)` and, when `resources.length`, writes
//             `DataTransfers.RESOURCES` = `JSON.stringify(resources)` and
//             `DataTransfers.TEXT` = `resources.join('\n')`;
//           - `onDragOver(): false` / `drop(): void {}` (235-236): the
//             references tree accepts no drops;
//       - the tree is built with `dnd:` (381), so both renderers
//         (`FileReferencesRenderer`, `OneReferenceRenderer`) participate.
//   * `src/vs/platform/opener/common/opener.ts:147-151` — `withSelection`
//     encodes the range into the uri fragment.
//   * `src/vs/base/browser/dnd.ts:54-77` — `DataTransfers.RESOURCES =
//     'ResourceURLs'`, `DataTransfers.TEXT = Mimes.text` (`'text/plain'`).
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesTree.ts` — no
//     drag code and no drag-related CSS/classes; row metadata used by the
//     drag comes from the element classes in `referencesModel.ts`.
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.css` —
//     no drag/cursor rules.
//
// No upstream `.test.ts` covers this drag (the gotoSymbol test directory only
// contains `referencesModel.test.ts`), so these tests derive from the source
// above rather than from an upstream test file.
//
// Flutter approximations (documented, not parity gaps):
//   * Flutter has no native drag ghost / drag label (MON-F-15): the row is
//     re-rendered in the overlay as `feedback`, and `getDragLabel`'s
//     basename join has no browser equivalent to attach it to.
//   * The row `Draggable` uses `affinity: Axis.horizontal`: in the vertically
//     scrolling peek `ListView`, vertical motion keeps scrolling the tree
//     (Flutter's own documented trade-off) while horizontal/diagonal motion
//     starts the row drag. Upstream lists do not scroll by pointer drag, so
//     there is no upstream scroll behaviour to mirror here.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/reference_peek_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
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

const ReferencePeekGeometry _geometry = ReferencePeekGeometry(
  anchorRowTop: 100,
  anchorLineHeight: 18,
  viewportWidth: 400,
  viewportHeight: 300,
);

const ValueKey<String> _targetKey = ValueKey<String>('host-drop-target');
const ValueKey<String> _titleKey = ValueKey<String>(
  'monaco-reference-peek-title',
);
const ValueKey<String> _closeKey = ValueKey<String>(
  'monaco-reference-peek-close',
);
const ValueKey<String> _sashKey = ValueKey<String>(
  'monaco-reference-peek-resize-sash',
);

ReferenceLocation _ref(String uri, int line, int column, [int length = 3]) =>
    ReferenceLocation(
      uri: uri,
      range: Range(line, column, line, column + length),
    );

/// Two file groups: `a.dart` with [aRefs] references, `b.dart` with one.
ReferencesModel _model({int aRefs = 3}) {
  return ReferencesModel(<ReferenceLocation>[
    for (int i = 0; i < aRefs; i++) _ref('file:///a.dart', i + 1, 1),
    _ref('file:///b.dart', 1, 1),
  ], 'References');
}

/// The peek on the left, a host `DragTarget<Object>` on the right — the
/// standard seam a drop handler uses (the port hands drag payloads to
/// `DragTarget`s as one typed value; see `EditorDataTransfer.tryFrom`).
///
/// Returns a one-element box the `DragTarget` writes the accepted payload
/// into (index 0 stays null until a drop happens).
Future<List<Object?>> _pumpHost(
  WidgetTester tester,
  ReferencePeekController controller, {
  void Function(OneReference reference)? onPreviewReference,
  void Function(OneReference reference)? onOpenReference,
}) async {
  final List<Object?> dropped = <Object?>[null];
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        // Modal routes hand their content tight full-screen constraints, so
        // an `Align` first loosens them for the fixed-size host below.
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 460,
            height: 300,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 400,
                  height: 300,
                  // `ReferencePeekWidget` positions itself with a `Positioned`
                  // child (zone-widget geometry), so it needs a `Stack`.
                  child: Stack(
                    children: <Widget>[
                      ReferencePeekWidget(
                        controller: controller,
                        theme: _theme,
                        geometry: _geometry,
                        onPreviewReference: onPreviewReference,
                        onOpenReference: onOpenReference,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: DragTarget<Object>(
                    key: _targetKey,
                    onWillAcceptWithDetails: (
                      DragTargetDetails<Object> details,
                    ) => true,
                    onAcceptWithDetails: (DragTargetDetails<Object> details) {
                      final Object data = details.data;
                      dropped[0] = data is EditorDataTransfer ? data : null;
                    },
                    builder:
                        (
                          BuildContext context,
                          List<Object?> candidateData,
                          List<Object?> rejectedData,
                        ) => const SizedBox.expand(
                          child: ColoredBox(color: Color(0xFF202020)),
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return dropped;
}

Draggable<Object> _draggableOf(WidgetTester tester, Finder finder) {
  return tester.widget<Draggable<Object>>(finder);
}

String _resourcesJson(EditorDataTransfer transfer) =>
    transfer.getString(referencePeekDragResourcesMimeType)!;

String _textOf(EditorDataTransfer transfer) =>
    transfer.getString(referencePeekDragTextMimeType)!;

void main() {
  group('row drag payload (ReferencesDragAndDrop.onDragStart)', () {
    testWidgets('a reference row Draggable carries the ResourceURLs JSON and '
        'text/plain for its single uri+range', (WidgetTester tester) async {
      final ReferencesModel model = _model(aRefs: 2);
      addTearDown(model.dispose);
      final OneReference reference = model.groups.first.children.first;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      await _pumpHost(tester, controller);

      // One `Draggable` per tree row (both renderers participate upstream):
      // 2 file rows + 3 reference rows.
      expect(find.byType(Draggable<Object>), findsNWidgets(5));

      final Draggable<Object> drag = _draggableOf(
        tester,
        find.byKey(
          ValueKey<String>('monaco-reference-peek-ref-drag-${reference.id}'),
        ),
      );
      final Object? data = drag.data;
      expect(data, isA<EditorDataTransfer>());
      final EditorDataTransfer transfer = data! as EditorDataTransfer;

      // Upstream: `JSON.stringify(resources)` where the single resource is
      // `withSelection(uri, range).toString()` — fragment
      // `startLine,startColumn-endLine,endColumn`, percent-encoded by
      // `URI.toString` (`encodeURIComponent` escapes `,`).
      expect(
        _resourcesJson(transfer),
        jsonEncode(<String>['file:///a.dart#1%2C1-1%2C4']),
      );
      // Upstream: `resources.join('\n')`.
      expect(_textOf(transfer), 'file:///a.dart#1%2C1-1%2C4');
      expect(referencePeekDragResourcesMimeType, 'ResourceURLs');
      expect(referencePeekDragTextMimeType, 'text/plain');
    });

    testWidgets('a file row Draggable carries only the uri (getDragURI for '
        'FileReferences)', (WidgetTester tester) async {
      final ReferencesModel model = _model();
      addTearDown(model.dispose);
      final FileReferences group = model.groups.first;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      await _pumpHost(tester, controller);

      final Draggable<Object> drag = _draggableOf(
        tester,
        find.byKey(
          ValueKey<String>('monaco-reference-peek-file-drag-${group.uri}'),
        ),
      );
      final EditorDataTransfer transfer = drag.data! as EditorDataTransfer;
      expect(_resourcesJson(transfer), jsonEncode(<String>['file:///a.dart']));
      expect(_textOf(transfer), 'file:///a.dart');
    });

    test('a multi-element drag serialises every element (upstream '
        '`data.elements` supports multi-selection; the port tree is '
        'single-select, so multi is exercised on the payload builder)', () {
      const ReferencePeekDragAndDrop dnd = ReferencePeekDragAndDrop();
      final ReferencesModel model = _model(aRefs: 1);
      addTearDown(model.dispose);
      final FileReferences group = model.groups.first;
      final OneReference reference = group.children.single;
      final EditorDataTransfer? transfer = referencePeekDragTransfer(
        dnd.onDragStart(<Object>[group, reference]),
      );
      expect(transfer, isNotNull);
      expect(
        _resourcesJson(transfer!),
        jsonEncode(<String>['file:///a.dart', 'file:///a.dart#1%2C1-1%2C4']),
      );
      expect(_textOf(transfer), 'file:///a.dart\nfile:///a.dart#1%2C1-1%2C4');
      // `getDragURI` null (root model, unknown element) → upstream writes
      // nothing and the row is not draggable.
      expect(
        referencePeekDragTransfer(dnd.onDragStart(<Object>[model])),
        isNull,
      );
      expect(
        referencePeekDragTransfer(dnd.onDragStart(const <Object>[])),
        isNull,
      );
    });
  });

  group('which rows are draggable', () {
    testWidgets('only tree rows with a drag target are Draggable — the head, '
        'the close button and the resize sash are not', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = _model(aRefs: 2);
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      await _pumpHost(tester, controller);

      // Rows: 2 file rows + 3 reference rows (upstream `dnd` covers both
      // renderers; `ReferencesModel` itself is never rendered as a row).
      expect(find.byType(Draggable<Object>), findsNWidgets(5));
      expect(
        find.descendant(
          of: find.byKey(_titleKey),
          matching: find.byType(Draggable<Object>),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_closeKey),
          matching: find.byType(Draggable<Object>),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_sashKey),
          matching: find.byType(Draggable<Object>),
        ),
        findsNothing,
      );
    });

    testWidgets('the rows stay tappable and double-tappable after the '
        'Draggable wrap', (WidgetTester tester) async {
      final ReferencesModel model = _model(aRefs: 1);
      addTearDown(model.dispose);
      final FileReferences group = model.groups.first;
      final OneReference reference = group.children.single;
      OneReference? previewed;
      OneReference? opened;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: reference,
      );
      addTearDown(controller.dispose);
      await _pumpHost(
        tester,
        controller,
        onPreviewReference: (OneReference ref) => previewed = ref,
        onOpenReference: (OneReference ref) => opened = ref,
      );

      final Finder fileRow = find.byKey(
        ValueKey<String>('monaco-reference-peek-file-${group.uri}'),
      );
      final Finder refRow = find.byKey(
        ValueKey<String>('monaco-reference-peek-ref-${reference.id}'),
      );

      // A single tap still collapses the group (SemiGestureDetector's serial
      // tap; the row also has an `onDoubleTap`, so the tap lands after
      // `kDoubleTapTimeout`).
      await tester.tap(fileRow);
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.isCollapsed(group), isTrue);
      await tester.tap(fileRow);
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.isCollapsed(group), isFalse);

      // A tap on a reference selects it and reports the preview.
      await tester.tap(refRow);
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.selected, same(reference));
      expect(previewed, same(reference));

      // A double-click on a reference opens it (`onDidOpen`, pinned).
      await tester.tap(refRow);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(refRow);
      await tester.pump(const Duration(milliseconds: 400));
      expect(opened, same(reference));
    });
  });

  group('drag gestures', () {
    testWidgets('a horizontal drag of a row delivers the payload to a host '
        'DragTarget', (WidgetTester tester) async {
      final ReferencesModel model = _model(aRefs: 2);
      addTearDown(model.dispose);
      final OneReference reference = model.groups.first.children.first;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      final List<Object?> dropped = await _pumpHost(tester, controller);

      final Finder row = find.byKey(
        ValueKey<String>('monaco-reference-peek-ref-${reference.id}'),
      );
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(row),
      );
      await tester.pump();
      // Past the touch slop in the horizontal direction: the row drag wins the
      // arena over the tree's vertical scroll.
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.byKey(_targetKey)));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(dropped[0], isA<EditorDataTransfer>());
      final EditorDataTransfer transfer = dropped[0]! as EditorDataTransfer;
      expect(
        _resourcesJson(transfer),
        jsonEncode(<String>['file:///a.dart#1%2C1-1%2C4']),
      );
      expect(_textOf(transfer), 'file:///a.dart#1%2C1-1%2C4');
      // The original row is still in the tree (`childWhenDragging` keeps it).
      expect(row, findsOneWidget);
    });

    testWidgets('a vertical drag on a row scrolls the tree instead of '
        'starting a row drag (horizontal affinity)', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = _model(aRefs: 20);
      addTearDown(model.dispose);
      final OneReference reference = model.groups.first.children.first;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      final List<Object?> dropped = await _pumpHost(tester, controller);

      final Finder row = find.byKey(
        ValueKey<String>('monaco-reference-peek-ref-${reference.id}'),
      );
      await tester.drag(row, const Offset(0, -80));
      await tester.pump();

      expect(dropped[0], isNull);
      final ScrollableState scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollable.position.pixels, greaterThan(0));
    });
  });
}
