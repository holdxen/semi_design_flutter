// Widget-level behavior for `contrib/gotoError` (marker navigation).
//
// Covers the marker popup rendered by SemiCodeEditor and the default chords:
//   * Alt+F8 / Shift+Alt+F8 navigate within the current document;
//   * F8 / Shift+F8 navigate across files (`markerModelsProvider`);
//   * the popup shows file title, "N of M problems", message, details and
//     location, updates when markers change and stales when the shown marker
//     disappears;
//   * the close button and Escape close the popup (`closeMarkersNavigation`);
//   * read-only models and no-marker documents behave like upstream.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MarkerData _marker(
  int startLine,
  int startColumn,
  int endLine,
  int endColumn,
  MarkerSeverity severity,
  String message, {
  String? source,
  Object? code,
}) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: severity,
  message: message,
  source: source,
  code: code,
);

const ValueKey<String> _popupKey = ValueKey<String>('monaco-marker-navigation');
const ValueKey<String> _closeKey = ValueKey<String>(
  'monaco-marker-navigation-close',
);

Future<void> _pumpEditor(
  WidgetTester tester, {
  required MonacoEditorController controller,
  required MarkerService service,
  FocusNode? focusNode,
}) async {
  final FocusNode focus = focusNode ?? FocusNode();
  addTearDown(() {
    if (focusNode == null) focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 320,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            markers: service,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool alt = false,
  bool shift = false,
}) async {
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.pump();
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  late MarkerService service;
  late MonacoEditorController controller;

  setUp(() {
    service = MarkerService();
    addTearDown(service.dispose);
  });

  Future<void> pump({
    String text = 'aaa\nbbb\nccc\nddd\n',
    bool readOnly = false,
    MarkerSortOrder order = MarkerSortOrder.severity,
    Iterable<Object> Function()? modelsProvider,
    void Function(Object model, MarkerData marker)? onOpenMarkerDocument,
    String? documentName,
  }) async {
    controller = MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(readOnly: readOnly),
      markerModelsProvider: modelsProvider,
      onOpenMarkerDocument: onOpenMarkerDocument,
      markerNavigationOrder: order,
      documentName: documentName,
    );
    addTearDown(controller.dispose);
  }

  testWidgets('Alt+F8 moves to the next marker and shows the popup', (
    WidgetTester tester,
  ) async {
    await pump(documentName: '/work/lib/main.dart');
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(
        3,
        2,
        3,
        4,
        MarkerSeverity.warning,
        'Unused variable',
        source: 'dart',
        code: 'unused',
      ),
      _marker(2, 3, 2, 5, MarkerSeverity.error, 'Undefined name'),
    ]);
    await _pumpEditor(tester, controller: controller, service: service);

    expect(find.byKey(_popupKey), findsNothing);

    // Alt+F8 -> editor.action.marker.next. Severity order puts the error first.
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(find.byKey(_popupKey), findsOneWidget);
    expect(controller.primarySelection.getPosition(), const Position(2, 3));
    expect(_textOf(tester, 'monaco-marker-title'), 'main.dart');
    expect(_textOf(tester, 'monaco-marker-index'), '1 of 2 problems');
    expect(_textOf(tester, 'monaco-marker-message'), 'Undefined name');
    expect(_textOf(tester, 'monaco-marker-location'), 'Line 2, Column 3');
    expect(
      find.byKey(const ValueKey<String>('monaco-marker-details')),
      findsNothing,
    );

    // Alt+F8 again -> warning marker with source/code details.
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(_textOf(tester, 'monaco-marker-index'), '2 of 2 problems');
    expect(_textOf(tester, 'monaco-marker-message'), 'Unused variable');
    expect(_textOf(tester, 'monaco-marker-location'), 'Line 3, Column 2');
    expect(_textOf(tester, 'monaco-marker-details'), 'dart(unused)');
    expect(controller.primarySelection.getPosition(), const Position(3, 2));

    // Alt+F8 wraps to the first marker.
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(_textOf(tester, 'monaco-marker-index'), '1 of 2 problems');
    expect(controller.primarySelection.getPosition(), const Position(2, 3));

    // Shift+Alt+F8 -> prev wraps to the last marker.
    await _press(tester, LogicalKeyboardKey.f8, alt: true, shift: true);
    expect(_textOf(tester, 'monaco-marker-index'), '2 of 2 problems');
    expect(_textOf(tester, 'monaco-marker-message'), 'Unused variable');
    expect(controller.primarySelection.getPosition(), const Position(3, 2));
  });

  testWidgets('F8 / Shift+F8 navigate in files and wrap', (
    WidgetTester tester,
  ) async {
    await pump();
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(2, 1, 2, 2, MarkerSeverity.error, 'error-2'),
      _marker(4, 1, 4, 2, MarkerSeverity.info, 'info-4'),
    ]);
    await _pumpEditor(tester, controller: controller, service: service);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();

    // F8 -> nextInFiles.
    await _press(tester, LogicalKeyboardKey.f8);
    expect(_textOf(tester, 'monaco-marker-message'), 'error-2');
    expect(controller.primarySelection.getPosition(), const Position(2, 1));

    await _press(tester, LogicalKeyboardKey.f8);
    expect(_textOf(tester, 'monaco-marker-message'), 'info-4');

    await _press(tester, LogicalKeyboardKey.f8);
    expect(_textOf(tester, 'monaco-marker-message'), 'error-2');

    // Shift+F8 -> prevInFiles wraps backward.
    await _press(tester, LogicalKeyboardKey.f8, shift: true);
    expect(_textOf(tester, 'monaco-marker-message'), 'info-4');
    expect(controller.primarySelection.getPosition(), const Position(4, 1));
  });

  testWidgets('F8 hands a marker of another document to the host', (
    WidgetTester tester,
  ) async {
    final Document other = Document.create('xxx\nyyy\n');
    final List<({Object model, MarkerData marker})> opened =
        <({Object model, MarkerData marker})>[];
    await pump(
      modelsProvider: () => <Object>[other],
      onOpenMarkerDocument: (Object model, MarkerData marker) =>
          opened.add((model: model, marker: marker)),
    );
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(2, 1, 2, 2, MarkerSeverity.error, 'current-2'),
    ]);
    service.setMarkers(other, 'test', <MarkerData>[
      _marker(1, 1, 1, 2, MarkerSeverity.error, 'other-1'),
    ]);
    await _pumpEditor(tester, controller: controller, service: service);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(3, 1)),
    ]);
    await tester.pump();

    // Upstream `_initIdx` (markerNavigationService.ts:162-164): the current
    // resource has markers and cursor 3:1 is after all of them, so the forward
    // move wraps to index 0 of the multi-file list — current-2, a same-document
    // marker — and shows the local popup instead of handing a foreign resource
    // to the host.
    await _press(tester, LogicalKeyboardKey.f8);
    expect(opened, isEmpty);
    expect(find.byKey(_popupKey), findsOneWidget);
    expect(_textOf(tester, 'monaco-marker-message'), 'current-2');
    expect(controller.primarySelection.getPosition(), const Position(2, 1));

    // Moving on advances to the other document's marker and hands it to the
    // host; the local popup closes and the selection stays on current-2.
    await _press(tester, LogicalKeyboardKey.f8);
    expect(opened, hasLength(1));
    expect(opened.single.model, same(other));
    expect(opened.single.marker.message, 'other-1');
    expect(find.byKey(_popupKey), findsNothing);
    expect(controller.primarySelection.getPosition(), const Position(2, 1));

    // Alt+F8 (single file) never selects another document's marker.
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(find.byKey(_popupKey), findsOneWidget);
    expect(_textOf(tester, 'monaco-marker-message'), 'current-2');
    expect(opened, hasLength(1));
  });

  testWidgets('Escape and the close button close the popup', (
    WidgetTester tester,
  ) async {
    await pump();
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(2, 1, 2, 2, MarkerSeverity.error, 'error-2'),
    ]);
    await _pumpEditor(tester, controller: controller, service: service);

    await _press(tester, LogicalKeyboardKey.f8);
    expect(find.byKey(_popupKey), findsOneWidget);

    // Escape -> closeMarkersNavigation.
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.byKey(_popupKey), findsNothing);
    expect(controller.markersNavigationVisible, isFalse);
    // The cursor stays where the navigation put it.
    expect(controller.primarySelection.getPosition(), const Position(2, 1));

    // Shift+Escape is the secondary close chord.
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(find.byKey(_popupKey), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape, shift: true);
    expect(find.byKey(_popupKey), findsNothing);

    // Close button.
    await _press(tester, LogicalKeyboardKey.f8);
    expect(find.byKey(_popupKey), findsOneWidget);
    await tester.tap(find.byKey(_closeKey));
    await tester.pump();
    expect(find.byKey(_popupKey), findsNothing);
    expect(controller.markersNavigationVisible, isFalse);
  });

  testWidgets('no markers leaves the cursor alone and shows no popup', (
    WidgetTester tester,
  ) async {
    await pump(text: 'abc\ndef\n');
    await _pumpEditor(tester, controller: controller, service: service);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();

    await _press(tester, LogicalKeyboardKey.f8);
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    await _press(tester, LogicalKeyboardKey.f8, shift: true);
    await _press(tester, LogicalKeyboardKey.f8, alt: true, shift: true);
    expect(find.byKey(_popupKey), findsNothing);
    expect(controller.primarySelection.getPosition(), const Position(1, 2));
  });

  testWidgets('marker navigation works on a read-only model', (
    WidgetTester tester,
  ) async {
    await pump(readOnly: true);
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(3, 2, 3, 4, MarkerSeverity.error, 'readonly-error'),
    ]);
    await _pumpEditor(tester, controller: controller, service: service);

    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(find.byKey(_popupKey), findsOneWidget);
    expect(_textOf(tester, 'monaco-marker-message'), 'readonly-error');
    expect(controller.primarySelection.getPosition(), const Position(3, 2));
    expect(controller.value, 'aaa\nbbb\nccc\nddd\n');
  });

  testWidgets('popup updates when markers change and stales when removed', (
    WidgetTester tester,
  ) async {
    await pump();
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(2, 1, 2, 2, MarkerSeverity.error, 'first message'),
    ]);
    await _pumpEditor(tester, controller: controller, service: service);
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(_textOf(tester, 'monaco-marker-message'), 'first message');

    // Replace the marker at the popup anchor: the widget follows.
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(2, 1, 2, 2, MarkerSeverity.warning, 'updated message'),
      _marker(4, 1, 4, 2, MarkerSeverity.error, 'second error'),
    ]);
    await tester.pump();
    expect(_textOf(tester, 'monaco-marker-message'), 'updated message');
    expect(_textOf(tester, 'monaco-marker-index'), '2 of 2 problems');
    expect(
      find.byKey(const ValueKey<String>('monaco-marker-stale')),
      findsNothing,
    );

    // Remove it: the widget stays with the stale notice.
    service.setMarkers(controller.model, 'test', <MarkerData>[
      _marker(4, 1, 4, 2, MarkerSeverity.error, 'second error'),
    ]);
    await tester.pump();
    expect(find.byKey(_popupKey), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-marker-stale')),
      findsOneWidget,
    );
    expect(_textOf(tester, 'monaco-marker-message'), 'updated message');

    // The next navigation recovers from the stale state.
    await _press(tester, LogicalKeyboardKey.f8, alt: true);
    expect(_textOf(tester, 'monaco-marker-message'), 'second error');
    expect(
      find.byKey(const ValueKey<String>('monaco-marker-stale')),
      findsNothing,
    );
  });
}
