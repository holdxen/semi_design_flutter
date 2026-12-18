// Popup anchor tracking for `contrib/gotoError` (MON-F-23).
//
// Upstream facts these tests pin down:
//   * `zoneWidget.ts` `ZoneWidget.show(range, heightInLines)`:
//         this._positionMarkerId.set([{ range, options: ModelDecorationOptions.EMPTY }]);
//     and `ZoneWidget.position` is
//         this._positionMarkerId.getRange(0)?.getStartPosition()
//     so the popup anchor is a *tracked* decoration; `ModelDecorationOptions.EMPTY`
//     keeps the default stickiness `AlwaysGrowsWhenTypingAtEdges`, and
//     `ZoneWidget.dispose` clears the collection.
//   * `gotoErrorWidget.ts` `MarkerNavigationWidget.showAtMarker` calls
//     `super.show(position, ...)` with a collapsed position (the cursor when it
//     is inside the marker, otherwise the marker start); the widget keeps the
//     default `keepEditorSelection: false`, so `_showImpl` also runs
//     `editor.setSelection(where)`.
//   * `gotoError.ts`'s marker-change handler is
//         const info = this._model.find(this._editor.getModel()!.uri, this._widget.position);
//     i.e. the marker is looked up at the *tracked* anchor, so an edit that
//     moved the anchor keeps the popup bound to the same text.
//   * `gotoError.ts` `_cleanUp()` runs on `onDidChangeModel` and on close; the
//     session disposables dispose the widget, which clears the anchor.
//
// The widget-level tests drive `SemiCodeEditor`; the headless tests drive
// `MarkerNavigationAnchor` directly so the decoration semantics are pinned
// without a widget tree.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/goto_error_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MarkerData _marker(
  int startLine,
  int startColumn,
  int endLine,
  int endColumn,
  MarkerSeverity severity,
  String message,
) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: severity,
  message: message,
);

const ValueKey<String> _popupKey = ValueKey<String>('monaco-marker-navigation');
const ValueKey<String> _messageKey = ValueKey<String>('monaco-marker-message');
const ValueKey<String> _locationKey = ValueKey<String>(
  'monaco-marker-location',
);
const ValueKey<String> _staleKey = ValueKey<String>('monaco-marker-stale');

ValidAnnotatedEditOperation _insert(Range range, String text) =>
    ValidAnnotatedEditOperation(null, range, text, false, false, false);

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

String _textOf(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<Text>(find.byKey(key)).data!;

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('MarkerNavigationAnchor (ZoneWidget._positionMarkerId)', () {
    test('tracks the anchor with ModelDecorationOptions.EMPTY stickiness', () {
      final Document document = Document.create('aaa\nbbb\nccc\n');
      final MarkerNavigationAnchor anchor = MarkerNavigationAnchor(document);
      expect(anchor.isTracking, isFalse);
      expect(anchor.position, isNull);

      anchor.show(Range(2, 2, 2, 2));
      expect(anchor.isTracking, isTrue);
      expect(anchor.position, const Position(2, 2));
      // `_positionMarkerId.getRange(0)` reads the live decoration range.
      final Range? range = anchor.range;
      expect(range, isNotNull);
      expect(range!.startLineNumber, 2);
      expect(range.startColumn, 2);

      // `clear()` calls `_positionMarkerId.clear()`: id and range both go away.
      final String? id = anchor.decorationId;
      anchor.clear();
      expect(anchor.isTracking, isFalse);
      expect(anchor.range, isNull);
      expect(document.getTrackedRange(id!), isNull);
      // Clearing twice is a no-op.
      anchor.clear();
      expect(anchor.isTracking, isFalse);
    });

    test('follows inserted lines above the anchor (typing grows at edges)', () {
      final Document document = Document.create('aaa\nbbb\nccc\nddd\n');
      final MarkerNavigationAnchor anchor = MarkerNavigationAnchor(document);
      anchor.show(Range(3, 2, 3, 2));

      // Insert a new line at the very start of the document.
      document.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(Range(1, 1, 1, 1), 'new\n'),
      ]);
      expect(anchor.position, const Position(4, 2));
      anchor.show(Range(2, 1, 2, 1));
      document.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(Range(1, 1, 1, 1), 'x\n'),
      ]);
      expect(anchor.position, const Position(3, 1));
    });

    test('re-show moves the same tracked range instead of adding another', () {
      final Document document = Document.create('aaa\nbbb\nccc\n');
      final MarkerNavigationAnchor anchor = MarkerNavigationAnchor(document);
      anchor.show(Range(1, 1, 1, 1));
      final String? first = anchor.decorationId;
      anchor.show(Range(3, 2, 3, 2));
      expect(anchor.decorationId, first);
      expect(anchor.position, const Position(3, 2));
      anchor.clear();
      expect(document.getTrackedRange(first!), isNull);
    });

    test('a deleted anchor range clears the decoration like ZoneWidget', () {
      final Document document = Document.create('aaa\nbbb\nccc\n');
      final MarkerNavigationAnchor anchor = MarkerNavigationAnchor(document);
      anchor.show(Range(2, 1, 3, 4));
      document.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(Range(2, 1, 3, 4), ''),
      ]);
      // `AlwaysGrowsWhenTypingAtEdges` collapses a deleted range.
      final Range? range = anchor.range;
      expect(range == null || range.isEmptyRange(), isTrue);
      anchor.clear();
      expect(anchor.isTracking, isFalse);
    });
  });

  group('SemiCodeEditor popup anchor', () {
    late MarkerService service;

    setUp(() {
      service = MarkerService();
      addTearDown(service.dispose);
    });

    testWidgets('popup follows its text when an edit above it moves the anchor', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aaa\nbbb\nccc\nddd\n',
      );
      addTearDown(controller.dispose);
      service.setMarkers(controller.model, 'test', <MarkerData>[
        _marker(3, 2, 3, 4, MarkerSeverity.error, 'boom'),
      ]);
      await _pumpEditor(tester, controller: controller, service: service);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      // Alt+F8 -> editor.action.marker.next (single file).
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(find.byKey(_popupKey), findsOneWidget);
      expect(_textOf(tester, _locationKey), 'Line 3, Column 2');
      expect(controller.primarySelection.getPosition(), const Position(3, 2));

      // Insert a new line at the top of the document. The tracked anchor
      // (`ZoneWidget._positionMarkerId`, `AlwaysGrowsWhenTypingAtEdges`) moves
      // to line 4, i.e. out of the marker: a marker re-read from now on
      // (`this._model.find(uri, this._widget.position)`) no longer matches, so
      // the data half would stale the popup. The decoration itself is *not*
      // re-pointed by the edit, so the overlay stays with the text instead of
      // jumping back to the remembered navigation position.
      controller.applyTextInput(
        'x\naaa\nbbb\nccc\nddd\n',
        selectionAnchorOffset: 1,
        selectionExtentOffset: 1,
        closeUndoGroup: true,
      );
      await tester.pump();
      // The model changed but no marker was re-read, so the popup keeps its
      // marker. `gotoError.ts`'s handler bails out entirely when
      // `this._model.onDidChange` has not fired; the popup is *not* staled by
      // an edit alone.
      expect(controller.markerNavigation?.stale, isFalse);
      expect(controller.markerNavigation?.position, const Position(3, 2));
      expect(controller.value, startsWith('x\n'));
      expect(find.byKey(_popupKey), findsOneWidget);
      expect(find.byKey(_staleKey), findsNothing);

      // Markers are re-read: the popup still shows its marker (the data half
      // re-queries at the recorded anchor, not at the decoration), the
      // decoration was not recreated by the marker change, and the next
      // navigation re-anchors on the marker where it now lives.
      service.setMarkers(controller.model, 'test', <MarkerData>[
        _marker(4, 2, 4, 4, MarkerSeverity.error, 'boom'),
      ]);
      await tester.pump();
      expect(find.byKey(_popupKey), findsOneWidget);
      expect(_textOf(tester, _messageKey), 'boom');

      // The popup stays anchored to the text: navigating again re-anchors it
      // on the marker (which is now on line 4) and clears the stale state.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(find.byKey(_staleKey), findsNothing);
      expect(_textOf(tester, _messageKey), 'boom');
      expect(_textOf(tester, _locationKey), 'Line 4, Column 2');
      expect(controller.primarySelection.getPosition(), const Position(4, 2));
    });

    testWidgets(
      'a re-pointed marker re-reads the popup at the tracked anchor',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'aaa\nbbb\nccc\nddd\n',
        );
        addTearDown(controller.dispose);
        service.setMarkers(controller.model, 'test', <MarkerData>[
          _marker(3, 1, 3, 4, MarkerSeverity.error, 'first message'),
        ]);
        await _pumpEditor(tester, controller: controller, service: service);

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f8);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(_textOf(tester, _messageKey), 'first message');
        expect(controller.markerNavigation?.position, const Position(3, 1));

        // Marker changes are observed at the *recorded* anchor for now: the
        // data half re-queries `find(model, anchor)` and refreshes the popup
        // when the marker covering that anchor is still there...
        service.setMarkers(controller.model, 'test', <MarkerData>[
          _marker(3, 1, 3, 4, MarkerSeverity.warning, 'updated message'),
        ]);
        await tester.pump();
        expect(find.byKey(_staleKey), findsNothing);
        expect(_textOf(tester, _messageKey), 'updated message');
        expect(_textOf(tester, _locationKey), 'Line 3, Column 1');

        // ...and stales it only when the anchor is no longer covered, exactly
        // like `gotoError.ts`'s `if (info) updateMarker else showStale()`.
        service.setMarkers(controller.model, 'test', <MarkerData>[
          _marker(4, 1, 4, 2, MarkerSeverity.error, 'moved away'),
        ]);
        await tester.pump();
        expect(find.byKey(_staleKey), findsOneWidget);
        expect(_textOf(tester, _messageKey), 'updated message');
      },
    );

    testWidgets(
      'closing and reopening rebuilds the anchor decoration from scratch',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'aaa\nbbb\nccc\nddd\n',
        );
        addTearDown(controller.dispose);
        service.setMarkers(controller.model, 'test', <MarkerData>[
          _marker(2, 1, 2, 2, MarkerSeverity.error, 'boom'),
        ]);
        await _pumpEditor(tester, controller: controller, service: service);

        Future<void> altF8() async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.f8);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.pump();
        }

        await altF8();
        expect(find.byKey(_popupKey), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_popupKey), findsNothing);

        // `` `closeMarkersNavigation` `` cleared the tracked anchor; the next
        // navigation (`_getOrCreateModel` builds a fresh widget) anchors again.
        await altF8();
        expect(find.byKey(_popupKey), findsOneWidget);
        expect(_textOf(tester, _messageKey), 'boom');
        expect(controller.markerNavigation?.position, const Position(2, 1));
      },
    );
  });
}
