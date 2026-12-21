// Runtime wiring for cross-resource marker navigation (`gotoError.ts:144-168`).
//
// `MonacoLanguageRuntime` attaches controllers and supplies `markerModelsProvider`
// over `attachedModels`. Its default `onOpenMarkerEditor` mirrors upstream
// `ICodeEditorService.openCodeEditor` + `MarkerController.get(otherEditor)`:
// resolve the already-attached controller for the target model, collapse its
// selection onto the marker start (upstream `options.selection = marker`) and
// return its marker controller so the source controller can `close()` and
// recurse `navigate(next, multiFile)` on it.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/runtime/monaco_language_runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MarkerData _marker(
  int line,
  String message, {
  MarkerSeverity severity = MarkerSeverity.error,
}) => MarkerData(
  range: Range(line, 1, line, 2),
  severity: severity,
  message: message,
);

List<String> _messages(Iterable<MarkerData> markers) => <String>[
  for (final MarkerData marker in markers) marker.message,
];

void main() {
  group('MonacoLanguageRuntime cross-resource marker navigation', () {
    test('default opener follows attached controllers and wraps across three models', () {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final MonacoEditorController a = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\n',
        documentName: 'a.txt',
      );
      final MonacoEditorController b = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\n',
        documentName: 'b.txt',
      );
      final MonacoEditorController c = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\n',
        documentName: 'c.txt',
      );
      addTearDown(() async {
        await runtime.dispose();
        a.dispose();
        b.dispose();
        c.dispose();
      });
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(b.model, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      runtime.markerService.setMarkers(c.model, 'test', <MarkerData>[
        _marker(2, 'c-2'),
      ]);

      // Attached order is [a, b, c]; the resources are `inmemory://model/a.txt`
      // < b.txt < c.txt. b's cursor is after its own marker: upstream
      // `_initIdx` finds no marker at/after the cursor in b's resource and
      // wraps forward to index 0 of the whole list (a's marker), not to the
      // next resource c (markerNavigationService.ts:162-164).
      b.setSelections(<Selection>[Selection.collapsed(const Position(3, 1))]);
      MarkerCoordinate? selected = b.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(b.markerNavigation, isNull);
      expect(b.primarySelection.getPosition(), const Position(3, 1));
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
      expect(a.primarySelection.getPosition(), const Position(2, 1));
      // The multi-file list is ordered by resource URI, not attachment order.
      expect(_messages(a.markerNavigationMarkers), <String>[
        'a-2',
        'b-2',
        'c-2',
      ]);

      // A -> B.
      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(selected.model, same(b.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      expect(b.primarySelection.getPosition(), const Position(2, 1));

      // B -> C closes the loop.
      selected = b.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'c-2');
      expect(b.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'c-2');

      // C -> wrap to A.
      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(c.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
      expect(a.primarySelection.getPosition(), const Position(2, 1));
      expect(_messages(a.markerNavigationMarkers), <String>[
        'a-2',
        'b-2',
        'c-2',
      ]);
    });

    test('default opener follows prev across attached controllers and wraps backward', () {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final MonacoEditorController a = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\ndddd\n',
        documentName: 'a.txt',
      );
      final MonacoEditorController b = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\ndddd\n',
        documentName: 'b.txt',
      );
      final MonacoEditorController c = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\ndddd\n',
        documentName: 'c.txt',
      );
      addTearDown(() async {
        await runtime.dispose();
        a.dispose();
        b.dispose();
        c.dispose();
      });
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(b.model, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      runtime.markerService.setMarkers(c.model, 'test', <MarkerData>[
        _marker(1, 'c-1'),
        _marker(3, 'c-3', severity: MarkerSeverity.info),
      ]);

      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(a.markersNavigationVisible, isTrue);

      // Backward from A's first marker wraps to the last marker of c.
      selected = a.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'c-3');
      expect(selected.model, same(c.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'c-3');
      expect(c.primarySelection.getPosition(), const Position(3, 1));
      expect(_messages(c.markerNavigationMarkers), <String>[
        'a-2',
        'b-2',
        'c-1',
        'c-3',
      ]);

      // Inside C, then across to B, then A.
      selected = c.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'c-1');
      expect(c.markersNavigationVisible, isTrue);

      selected = c.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(selected.model, same(b.model));
      expect(c.markersNavigationVisible, isFalse);
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      expect(b.primarySelection.getPosition(), const Position(2, 1));

      selected = b.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
    });

    test(
      'legacy onOpenMarkerDocument alone keeps the host-driven hand-off',
      () {
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
        final List<({Object model, MarkerData marker})> legacy =
            <({Object model, MarkerData marker})>[];
        final MonacoEditorController a = runtime.createController(
          text: 'aaaa\nbbbb\ncccc\n',
          documentName: 'a.txt',
          onOpenMarkerDocument: (Object model, MarkerData marker) =>
              legacy.add((model: model, marker: marker)),
        );
        final MonacoEditorController b = runtime.createController(
          text: 'aaaa\nbbbb\ncccc\n',
          documentName: 'b.txt',
        );
        addTearDown(() async {
          await runtime.dispose();
          a.dispose();
          b.dispose();
        });
        runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
          _marker(2, 'a-2'),
        ]);
        runtime.markerService.setMarkers(b.model, 'test', <MarkerData>[
          _marker(2, 'b-2'),
        ]);
        a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

        a.navigateMarker(next: true, multiFile: true); // a-2 popup on a
        final MarkerCoordinate? selected = a.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(selected!.marker.message, 'b-2');
        expect(legacy, hasLength(1));
        expect(legacy.single.model, same(b.model));
        expect(legacy.single.marker.message, 'b-2');
        // A legacy-callback-only host keeps the pre-seam behavior: the source
        // popup closes, the host is notified, and nothing navigates the target.
        expect(a.markersNavigationVisible, isFalse);
        expect(b.markersNavigationVisible, isFalse);
        expect(b.markerNavigation, isNull);
        expect(b.primarySelection.getPosition(), const Position(1, 1));
        expect(a.primarySelection.getPosition(), const Position(2, 1));

        // Adding the opener as well opts into the upstream continuation while
        // the legacy callback keeps receiving the notification.
        a.onOpenMarkerEditor = (Object model, MarkerData marker) {
          b.setSelections(<Selection>[
            Selection.collapsed(marker.range.getStartPosition()),
          ]);
          return b.markerNavigationController;
        };
        a.navigateMarker(next: true, multiFile: true); // a-2 again
        final MarkerCoordinate? second = a.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(second!.marker.message, 'b-2');
        expect(legacy, hasLength(2));
        expect(legacy.last.marker.message, 'b-2');
        expect(a.markersNavigationVisible, isFalse);
        expect(b.markersNavigationVisible, isTrue);
        expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
        expect(b.primarySelection.getPosition(), const Position(2, 1));
      },
    );

    test(
      'createController onOpenMarkerEditor replaces the runtime default',
      () {
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
        final List<String> opened = <String>[];
        final MonacoEditorController a = runtime.createController(
          text: 'aaaa\nbbbb\ncccc\n',
          documentName: 'a.txt',
          onOpenMarkerEditor: (Object model, MarkerData marker) {
            opened.add(marker.message);
            return null;
          },
        );
        final MonacoEditorController b = runtime.createController(
          text: 'aaaa\nbbbb\ncccc\n',
          documentName: 'b.txt',
        );
        addTearDown(() async {
          await runtime.dispose();
          a.dispose();
          b.dispose();
        });
        runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
          _marker(2, 'a-2'),
        ]);
        runtime.markerService.setMarkers(b.model, 'test', <MarkerData>[
          _marker(2, 'b-2'),
        ]);
        a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

        a.navigateMarker(next: true, multiFile: true); // a-2
        final MarkerCoordinate? selected = a.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(selected!.marker.message, 'b-2');
        expect(opened, <String>['b-2']);
        // The custom opener returned null, so the runtime default did not run.
        expect(a.markersNavigationVisible, isFalse);
        expect(b.markersNavigationVisible, isFalse);
        expect(b.markerNavigation, isNull);
        expect(b.primarySelection.getPosition(), const Position(1, 1));
      },
    );

    test('attachTo installs the default opener on an existing controller', () {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final MonacoEditorController a = MonacoEditorController(
        text: 'aaaa\nbbbb\ncccc\n',
        markerModelsProvider: () => runtime.attachedModels,
      );
      final MonacoEditorController b = MonacoEditorController(
        text: 'aaaa\nbbbb\ncccc\n',
        markerModelsProvider: () => runtime.attachedModels,
      );
      runtime.attachTo(a, documentName: 'a.txt');
      runtime.attachTo(b, documentName: 'b.txt');
      addTearDown(() async {
        await runtime.dispose();
        a.dispose();
        b.dispose();
      });
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(b.model, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      a.navigateMarker(next: true, multiFile: true); // a-2
      final MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'b-2');
      expect(a.markersNavigationVisible, isFalse);
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      expect(b.primarySelection.getPosition(), const Position(2, 1));
    });
  });
}
