// Widget-level drag-and-drop into `MonacoEditorView`.
//
// These tests drive a real `Draggable` over the editor's `DragTarget`: the
// pointer position is mapped to a model position, the drop indicator is
// painted at that position, and releasing applies the default provider edit.
// They also cover read-only / disabled rejection, drag-leave cleanup, Escape
// during a drag and Escape while async providers resolve.
import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const ValueKey<String> _sourceKey = ValueKey<String>('drag-source');
const ValueKey<String> _indicatorKey = ValueKey<String>(
  'drop-target-indicator',
);

/// The host gives the `Draggable` an `Overlay` (required for the drag avatar)
/// and lays the source out to the left of the editor so dragging between them
/// enters and leaves the `DragTarget` region.
Widget _host({
  required MonacoEditorController controller,
  required Object data,
  DropIntoEditorController? drop,
  bool dropEnabled = true,
  Widget Function(Widget editor)? wrapEditor,
}) {
  final Widget editor = MonacoEditorView(
    document: controller.model,
    controller: controller,
    metrics: _metrics,
    textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
    colors: EditorLayerPalettes.light,
    dropIntoEditor: drop,
    dropIntoEditorEnabled: dropEnabled,
  );
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Overlay(
        initialEntries: <OverlayEntry>[
          OverlayEntry(
            builder: (BuildContext context) => Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 520,
                height: 260,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 60,
                      height: 260,
                      child: Center(
                        child: Draggable<Object>(
                          data: data,
                          feedback: const SizedBox(
                            width: 24,
                            height: 16,
                            child: ColoredBox(color: Color(0x55000000)),
                          ),
                          child: Container(
                            key: _sourceKey,
                            width: 40,
                            height: 20,
                            color: const Color(0xFFCCCCCC),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: wrapEditor == null ? editor : wrapEditor(editor),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> _focusEditor(WidgetTester tester) async {
  final Finder focusInEditor = find.descendant(
    of: find.byType(MonacoEditorView),
    matching: find.byType(Focus),
  );
  final Focus focus = tester
      .widgetList<Focus>(focusInEditor)
      .firstWhere((Focus f) => f.canRequestFocus);
  focus.focusNode?.requestFocus();
  await tester.pump();
}

/// The global point that maps to model position [line]:[column].
///
/// Uses the materialized row's own glyph offsets and the fixed line layout,
/// like `drag_selection_test`: rows are positioned by paint offsets (not by
/// layout), so `RenderEditorLine.localToGlobal` does not carry their y; the
/// row's `lineHeight` from the view's metrics does. The drop point is
/// `lineHeight / 2` down the row.
({double x, double y}) _pointForPosition(
  WidgetTester tester,
  int line,
  int column,
) {
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
    find.byWidgetPredicate(
      (Widget w) => w is EditorLineWidget && w.line.lineNumber == line,
    ),
  );
  final Rect editor = tester.getRect(find.byType(MonacoEditorView));
  return (
    x: editor.left + row.localOffsetOfColumn(column) + 0.1,
    y:
        editor.top +
        view.metrics.paddingTop +
        (line - 1) * view.metrics.lineHeight +
        view.metrics.lineHeight / 2,
  );
}

/// Starts a drag from the source, past Flutter's drag slop, and returns the
/// active gesture plus the source centre (for leaving the target again).
Future<({TestGesture gesture, Offset source})> _startDrag(
  WidgetTester tester,
) async {
  final Offset source = tester.getCenter(find.byKey(_sourceKey));
  final TestGesture gesture = await tester.startGesture(
    source,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await gesture.moveTo(source + const Offset(12, 0));
  await tester.pump();
  return (gesture: gesture, source: source);
}

Future<void> _dragTo(
  WidgetTester tester,
  TestGesture gesture,
  int line,
  int column,
) async {
  final ({double x, double y}) target = _pointForPosition(tester, line, column);
  await gesture.moveTo(Offset(target.x, target.y));
  await tester.pump();
}

class _GateDropProvider implements DocumentDropEditProvider {
  final String insertText = 'ASYNC';
  final Completer<void> gate = Completer<void>();
  int calls = 0;
  int disposed = 0;
  CancellationToken? seenToken;

  @override
  String? get id => 'gate';

  @override
  List<String>? get dropMimeTypes => null;

  @override
  List<HierarchicalKind> get providedDropEditKinds => const <HierarchicalKind>[
    HierarchicalKind('custom.gate'),
  ];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    calls++;
    seenToken = token;
    await gate.future;
    return DocumentDropEditsSession(<DocumentDropEdit>[
      DocumentDropEdit(
        insertText: insertText,
        title: 'Gate',
        kind: const HierarchicalKind('custom.gate'),
      ),
    ], onDispose: () => disposed++);
  }
}

void main() {
  testWidgets(
    'dragging text over the editor shows an indicator at the drop position and drops it',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller: controller, data: 'X'));
      await tester.pump();

      final ({TestGesture gesture, Offset source}) started = await _startDrag(
        tester,
      );
      await _dragTo(tester, started.gesture, 1, 2);

      final Finder indicator = find.byKey(_indicatorKey);
      expect(
        indicator,
        findsOneWidget,
        reason: 'drag-over paints the drop indicator',
      );
      final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
        find.byWidgetPredicate(
          (Widget w) => w is EditorLineWidget && w.line.lineNumber == 1,
        ),
      );
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final double columnLeft = editor.left + row.localOffsetOfColumn(2);
      final double lineTop = editor.top + _metrics.paddingTop;
      final Rect rect = tester.getRect(indicator);
      expect(rect.center.dx, closeTo(columnLeft, 1.5));
      expect(rect.top, closeTo(lineTop, 1.0));
      expect(rect.height, closeTo(_metrics.lineHeight, 0.01));

      await started.gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(controller.value, 'aXbc\ndef');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
      );
      expect(
        find.byKey(_indicatorKey),
        findsNothing,
        reason: 'drop removes the indicator',
      );
    },
  );

  testWidgets(
    'the drop position maps to the model position on the second line',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller: controller, data: 'X'));
      await tester.pump();

      final ({TestGesture gesture, Offset source}) started = await _startDrag(
        tester,
      );
      await _dragTo(tester, started.gesture, 2, 2);
      expect(find.byKey(_indicatorKey), findsOneWidget);
      await started.gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(controller.value, 'abc\ndXef');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 3)),
      );
    },
  );

  testWidgets('the indicator follows the pointer across rows while dragging', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller: controller, data: 'X'));
    await tester.pump();

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 1, 2);
    expect(find.byKey(_indicatorKey), findsOneWidget);
    final Rect firstRect = tester.getRect(find.byKey(_indicatorKey));

    // Move within the editor without leaving it: the indicator must follow the
    // pointer, not stay on the position where the drag first entered.
    await _dragTo(tester, started.gesture, 2, 3);
    final Rect secondRect = tester.getRect(find.byKey(_indicatorKey));
    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    final RenderEditorLine row2 = tester.renderObject<RenderEditorLine>(
      find.byWidgetPredicate(
        (Widget w) => w is EditorLineWidget && w.line.lineNumber == 2,
      ),
    );
    expect(secondRect.top, greaterThan(firstRect.top));
    expect(
      secondRect.center.dx,
      closeTo(editor.left + row2.localOffsetOfColumn(3), 1.5),
    );
    expect(
      secondRect.top,
      closeTo(editor.top + _metrics.paddingTop + _metrics.lineHeight, 1.0),
    );

    await started.gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(controller.value, 'abc\ndeXf');
  });

  testWidgets('dropping a uri-list payload inserts filesystem paths', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'open()',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        controller: controller,
        data: EditorDataTransfer.uriList(<String>['file:///tmp/a.dart']),
      ),
    );
    await tester.pump();

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 1, 6);
    expect(find.byKey(_indicatorKey), findsOneWidget);
    await started.gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(controller.value, 'open(/tmp/a.dart)');
  });

  testWidgets('dropping a text/uri-list map keeps the URI list entry', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        controller: controller,
        data: <String, Object?>{
          'text': 'https://example.com',
          'uri-list': 'https://example.com',
        },
      ),
    );
    await tester.pump();

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 1, 1);
    await started.gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(controller.value, 'https://example.com');
  });

  testWidgets('dropping onto a selection replaces it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
    await tester.pumpWidget(_host(controller: controller, data: 'Z'));
    await tester.pump();

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 1, 3);
    await started.gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(controller.value, 'aZef');
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 3)),
    );
  });

  testWidgets('dropping on a multi-cursor selection replaces every selection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef\nghijkl',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection(1, 1, 1, 3),
      Selection(2, 2, 2, 5),
    ]);
    await tester.pumpWidget(_host(controller: controller, data: 'X'));
    await tester.pump();

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 2, 3);
    await started.gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(controller.value, 'Xcdef\ngXkl');
    expect(controller.selections, hasLength(2));
  });

  testWidgets(
    'dragging away clears the indicator and a drop outside does nothing',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller: controller, data: 'X'));
      await tester.pump();

      final ({TestGesture gesture, Offset source}) started = await _startDrag(
        tester,
      );
      await _dragTo(tester, started.gesture, 1, 2);
      expect(find.byKey(_indicatorKey), findsOneWidget);

      // Move back over the drag source, outside the editor's DragTarget.
      await started.gesture.moveTo(started.source);
      await tester.pump();
      expect(
        find.byKey(_indicatorKey),
        findsNothing,
        reason: 'leave clears the indicator',
      );

      await started.gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(controller.value, 'abc');
    },
  );

  testWidgets(
    'Escape during the drag clears the indicator and suppresses the drop',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller: controller, data: 'X'));
      await tester.pump();
      await _focusEditor(tester);

      final ({TestGesture gesture, Offset source}) started = await _startDrag(
        tester,
      );
      await _dragTo(tester, started.gesture, 1, 2);
      expect(find.byKey(_indicatorKey), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_indicatorKey), findsNothing);

      await started.gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        controller.value,
        'abc',
        reason: 'Escape cancelled the drag before drop',
      );
    },
  );

  testWidgets('Escape while async providers resolve cancels the drop', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final DropIntoEditorController drop = DropIntoEditorController(
      includeDefaultProviders: false,
    );
    addTearDown(drop.dispose);
    final _GateDropProvider provider = _GateDropProvider();
    drop.registerDropProvider(provider);
    await tester.pumpWidget(
      _host(controller: controller, data: 'X', drop: drop),
    );
    await tester.pump();
    await _focusEditor(tester);

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 1, 2);
    await started.gesture.up();
    await tester.pump();
    await tester.pump();
    expect(provider.calls, 1);
    expect(drop.isBusy, isTrue);
    expect(find.byKey(_indicatorKey), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(drop.isBusy, isFalse);
    expect(provider.seenToken?.isCancelled, isTrue);

    provider.gate.complete();
    await tester.pump(const Duration(milliseconds: 20));
    expect(controller.value, 'abc');
    expect(provider.disposed, 1);
  });

  testWidgets('read-only editor rejects drops and never paints an indicator', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller: controller, data: 'X'));
    await tester.pump();

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 1, 2);
    // A second move over the read-only target must not break Flutter's
    // rejected-drag bookkeeping (it stays rejected; no indicator appears).
    await _dragTo(tester, started.gesture, 1, 3);
    expect(find.byKey(_indicatorKey), findsNothing);
    await started.gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(controller.value, 'abc');
  });

  testWidgets('dropIntoEditorEnabled: false ignores drags', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(controller: controller, data: 'X', dropEnabled: false),
    );
    await tester.pump();

    final ({TestGesture gesture, Offset source}) started = await _startDrag(
      tester,
    );
    await _dragTo(tester, started.gesture, 1, 2);
    expect(find.byKey(_indicatorKey), findsNothing);
    await started.gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(controller.value, 'abc');
  });

  testWidgets(
    'dropping on a read-only controller with a custom drop controller does nothing',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      await tester.pumpWidget(
        _host(controller: controller, data: 'X', drop: drop),
      );
      await tester.pump();

      final ({TestGesture gesture, Offset source}) started = await _startDrag(
        tester,
      );
      await _dragTo(tester, started.gesture, 1, 2);
      expect(find.byKey(_indicatorKey), findsNothing);
      await started.gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(controller.value, 'abc');
    },
  );

  testWidgets(
    'a host DragTarget<String> receives plain-string drags (the built-in target defers)',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      String? hostAccepted;
      Widget wrap(Widget editor) => DragTarget<String>(
        onWillAcceptWithDetails: (DragTargetDetails<String> details) =>
            details.data.isNotEmpty,
        onAcceptWithDetails: (DragTargetDetails<String> details) {
          hostAccepted = details.data;
        },
        builder: (
          BuildContext context,
          List<String?> candidateData,
          List<dynamic> rejectedData,
        ) => editor,
      );

      await tester.pumpWidget(
        _host(controller: controller, data: 'XY', wrapEditor: wrap),
      );
      await tester.pump();

      final ({TestGesture gesture, Offset source}) started = await _startDrag(
        tester,
      );
      await _dragTo(tester, started.gesture, 1, 2);
      expect(
        find.byKey(_indicatorKey),
        findsNothing,
        reason: 'the inner target defers plain String drags to the host target',
      );
      await started.gesture.up();
      await tester.pump();
      expect(hostAccepted, 'XY');
      expect(controller.value, 'abc');
    },
  );

  testWidgets(
    'rich payloads still reach the built-in target under a host DragTarget<String>',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      String? hostAccepted;
      Widget wrap(Widget editor) => DragTarget<String>(
        onWillAcceptWithDetails: (DragTargetDetails<String> details) =>
            details.data.isNotEmpty,
        onAcceptWithDetails: (DragTargetDetails<String> details) {
          hostAccepted = details.data;
        },
        builder: (
          BuildContext context,
          List<String?> candidateData,
          List<dynamic> rejectedData,
        ) => editor,
      );

      // The host's DragTarget<String> rejects an EditorDataTransfer by type, so
      // the built-in target handles the drop at the pointer through providers.
      await tester.pumpWidget(
        _host(
          controller: controller,
          data: EditorDataTransfer.uriList(<String>['file:///tmp/a.dart']),
          wrapEditor: wrap,
        ),
      );
      await tester.pump();

      final ({TestGesture gesture, Offset source}) started = await _startDrag(
        tester,
      );
      await _dragTo(tester, started.gesture, 1, 2);
      expect(find.byKey(_indicatorKey), findsOneWidget);
      await started.gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(hostAccepted, isNull);
      expect(controller.value, 'a/tmp/a.dartbc');
    },
  );
}
