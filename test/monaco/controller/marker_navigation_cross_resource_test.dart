// Cross-resource marker navigation (`gotoError.ts:144-168`).
//
// Expected behavior comes from upstream `MarkerController.navigate(next,
// multiFile)`:
//   * `const model = this._getOrCreateModel(multiFile ? undefined : textModel.uri);`
//   * `model.move(next, textModel, this._editor.getPosition());`
//   * if the selected marker's resource differs from the current model:
//     `this._cleanUp();`
//     `const otherEditor = await this._editorService.openCodeEditor({...}, this._editor);`
//     `if (otherEditor) { MarkerController.get(otherEditor)?.close();
//       MarkerController.get(otherEditor)?.navigate(next, multiFile); }`
//   * otherwise show the widget at the selected marker.
//
// The port maps `openCodeEditor` + `MarkerController.get(otherEditor)` onto the
// `onOpenMarkerEditor` host seam. The multi-file list order is the shared
// `markerModelsProvider` order (upstream: `resource.toString()` order), so
// recursive navigation visits each model in the same cyclic order before
// wrapping.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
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

/// Creates controllers sharing one [MarkerService] with the fixed multi-file
/// model order `[editor0, editor1, ...]`. The default opener mirrors upstream
/// `openCodeEditor`: collapse the target selection onto the marker start and
/// return that editor's marker controller.
({
  MarkerService service,
  List<MonacoEditorController> editors,
  List<({Object model, MarkerData marker})> opened,
})
_createEditors(List<String> texts, {MarkerEditorOpener? openerOverride}) {
  final MarkerService service = MarkerService();
  final List<MonacoEditorController> editors = <MonacoEditorController>[];
  final List<({Object model, MarkerData marker})> opened =
      <({Object model, MarkerData marker})>[];
  Iterable<Object> models() => <Object>[
    for (final MonacoEditorController c in editors) c.model,
  ];
  for (final String text in texts) {
    editors.add(
      MonacoEditorController(
        text: text,
        markerService: service,
        markerModelsProvider: models,
      ),
    );
  }
  MarkerNavigationController? defaultOpener(Object model, MarkerData marker) {
    opened.add((model: model, marker: marker));
    for (final MonacoEditorController c in editors) {
      if (identical(c.model, model)) {
        c.setSelections(<Selection>[
          Selection.collapsed(marker.range.getStartPosition()),
        ]);
        return c.markerNavigationController;
      }
    }
    return null;
  }

  final MarkerEditorOpener opener = openerOverride ?? defaultOpener;
  for (final MonacoEditorController c in editors) {
    c.onOpenMarkerEditor = opener;
  }
  addTearDown(() {
    for (final MonacoEditorController c in editors) {
      c.dispose();
    }
    service.dispose();
  });
  return (service: service, editors: editors, opened: opened);
}

void main() {
  group('MarkerController.navigate cross-resource branch (gotoError.ts)', () {
    test('next on a foreign marker cleans up the source and continues in the target', () {
      final ({
        MarkerService service,
        List<MonacoEditorController> editors,
        List<({Object model, MarkerData marker})> opened,
      })
      env = _createEditors(<String>['aaa\nbbb\nccc\nddd\n', 'xxx\nyyy\nzzz\n']);
      final MonacoEditorController a = env.editors[0];
      final MonacoEditorController b = env.editors[1];
      env.service.setMarkers(a.model, 'test', <MarkerData>[_marker(2, 'a-2')]);
      env.service.setMarkers(b.model, 'test', <MarkerData>[_marker(3, 'b-3')]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      // Show the popup on the current model first so the hand-off also has
      // to tear down an active session.
      MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(a.markersNavigationVisible, isTrue);
      expect(a.primarySelection.getPosition(), const Position(2, 1));

      // Next selects b's marker: `_cleanUp()` on a, open b, `close()` +
      // `navigate(next, multiFile)` on b.
      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'b-3');
      expect(selected.model, same(b.model));
      expect(env.opened, hasLength(1));
      expect(env.opened.single.model, same(b.model));
      expect(env.opened.single.marker.message, 'b-3');

      // Source: popup and marker list are gone; selection stays on a-2.
      expect(a.markersNavigationVisible, isFalse);
      expect(a.markerNavigation, isNull);
      expect(a.markerNavigationMarkers, isEmpty);
      expect(a.primarySelection.getPosition(), const Position(2, 1));

      // Target: popup shown at the selected marker, cursor on its start, and
      // the target's list is the shared multi-file list.
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-3');
      expect(b.markerNavigation!.position, const Position(3, 1));
      expect(b.primarySelection.getPosition(), const Position(3, 1));
      expect(_messages(b.markerNavigationMarkers), <String>['a-2', 'b-3']);
    });

    test('next walks every model in provider order and wraps to the first', () {
      final ({
        MarkerService service,
        List<MonacoEditorController> editors,
        List<({Object model, MarkerData marker})> opened,
      })
      env = _createEditors(<String>[
        'aaa\nbbb\nccc\n',
        'aaa\nbbb\nccc\n',
        'aaa\nbbb\nccc\n',
      ]);
      final MonacoEditorController a = env.editors[0];
      final MonacoEditorController b = env.editors[1];
      final MonacoEditorController c = env.editors[2];
      env.service.setMarkers(a.model, 'test', <MarkerData>[_marker(2, 'a-2')]);
      env.service.setMarkers(b.model, 'test', <MarkerData>[_marker(2, 'b-2')]);
      env.service.setMarkers(c.model, 'test', <MarkerData>[_marker(2, 'c-2')]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      // A starts the popup on its own marker.
      MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(a.markersNavigationVisible, isTrue);
      expect(b.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isFalse);

      // A -> B.
      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(selected.model, same(b.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      // The target's list keeps the shared provider order rather than
      // rotating B to the front.
      expect(_messages(b.markerNavigationMarkers), <String>[
        'a-2',
        'b-2',
        'c-2',
      ]);

      // B -> C.
      selected = b.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'c-2');
      expect(selected.model, same(c.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'c-2');
      expect(_messages(c.markerNavigationMarkers), <String>[
        'a-2',
        'b-2',
        'c-2',
      ]);

      // C -> wrap to A.
      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(c.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
      expect(_messages(a.markerNavigationMarkers), <String>[
        'a-2',
        'b-2',
        'c-2',
      ]);

      // A -> B again: the loop closes.
      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(a.markersNavigationVisible, isFalse);
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
    });

    test('prev crosses to the previous model and wraps backward to the last marker', () {
      final ({
        MarkerService service,
        List<MonacoEditorController> editors,
        List<({Object model, MarkerData marker})> opened,
      })
      env = _createEditors(<String>[
        'aaa\nbbb\nccc\nddd\n',
        'aaa\nbbb\nccc\nddd\n',
        'aaa\nbbb\nccc\nddd\n',
      ]);
      final MonacoEditorController a = env.editors[0];
      final MonacoEditorController b = env.editors[1];
      final MonacoEditorController c = env.editors[2];
      env.service.setMarkers(a.model, 'test', <MarkerData>[_marker(2, 'a-2')]);
      env.service.setMarkers(b.model, 'test', <MarkerData>[_marker(2, 'b-2')]);
      env.service.setMarkers(c.model, 'test', <MarkerData>[
        _marker(1, 'c-1'),
        _marker(4, 'c-4', severity: MarkerSeverity.info),
      ]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(a.markersNavigationVisible, isTrue);

      // Backward from A's first marker wraps to the last marker of the whole
      // list (c-4, the info marker on C's last line).
      selected = a.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'c-4');
      expect(selected.model, same(c.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'c-4');
      expect(c.primarySelection.getPosition(), const Position(4, 1));
      expect(_messages(c.markerNavigationMarkers), <String>[
        'a-2',
        'b-2',
        'c-1',
        'c-4',
      ]);

      // Continue backward inside C.
      selected = c.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'c-1');
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'c-1');
      expect(c.primarySelection.getPosition(), const Position(1, 1));

      // From C's first marker backward crosses to B.
      selected = c.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(selected.model, same(b.model));
      expect(c.markersNavigationVisible, isFalse);
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      expect(b.primarySelection.getPosition(), const Position(2, 1));

      // From B's first marker backward crosses to A.
      selected = b.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');

      // And wraps backward to C's last marker again.
      selected = a.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'c-4');
      expect(a.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'c-4');
    });

    test(
      'legacy onOpenMarkerDocument is still notified alongside the opener',
      () {
        final ({
          MarkerService service,
          List<MonacoEditorController> editors,
          List<({Object model, MarkerData marker})> opened,
        })
        env = _createEditors(<String>['aaa\nbbb\nccc\n', 'xxx\nyyy\nzzz\n']);
        final MonacoEditorController a = env.editors[0];
        final MonacoEditorController b = env.editors[1];
        env.service.setMarkers(a.model, 'test', <MarkerData>[
          _marker(2, 'a-2'),
        ]);
        env.service.setMarkers(b.model, 'test', <MarkerData>[
          _marker(2, 'b-2'),
        ]);
        final List<({Object model, MarkerData marker})> legacy =
            <({Object model, MarkerData marker})>[];
        a.onOpenMarkerDocument = (Object model, MarkerData marker) =>
            legacy.add((model: model, marker: marker));
        a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

        a.navigateMarker(next: true, multiFile: true); // a-2
        final MarkerCoordinate? selected = a.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(selected!.marker.message, 'b-2');
        // The old notification-only callback still receives the same hand-off.
        expect(legacy, hasLength(1));
        expect(legacy.single.model, same(b.model));
        expect(legacy.single.marker.message, 'b-2');
        // The opener continues navigation on the target.
        expect(env.opened.single.marker.message, 'b-2');
        expect(a.markersNavigationVisible, isFalse);
        expect(b.markersNavigationVisible, isTrue);
        expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      },
    );

    test('an opener returning null keeps the host-driven hand-off (no target popup)', () {
      final List<({Object model, MarkerData marker})> calls =
          <({Object model, MarkerData marker})>[];
      final ({
        MarkerService service,
        List<MonacoEditorController> editors,
        List<({Object model, MarkerData marker})> opened,
      })
      env = _createEditors(
        <String>['aaa\nbbb\nccc\n', 'xxx\nyyy\nzzz\n'],
        openerOverride: (Object model, MarkerData marker) {
          calls.add((model: model, marker: marker));
          return null;
        },
      );
      final MonacoEditorController a = env.editors[0];
      final MonacoEditorController b = env.editors[1];
      env.service.setMarkers(a.model, 'test', <MarkerData>[_marker(2, 'a-2')]);
      env.service.setMarkers(b.model, 'test', <MarkerData>[_marker(2, 'b-2')]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      a.navigateMarker(next: true, multiFile: true); // a-2
      final MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'b-2');
      expect(calls, hasLength(1));
      expect(calls.single.model, same(b.model));
      expect(calls.single.marker.message, 'b-2');
      // Upstream `if (otherEditor)`: nothing to close/navigate on the target.
      expect(a.markersNavigationVisible, isFalse);
      expect(b.markersNavigationVisible, isFalse);
      expect(b.markerNavigation, isNull);
      expect(b.primarySelection.getPosition(), const Position(1, 1));
      expect(a.primarySelection.getPosition(), const Position(2, 1));
    });

    test(
      'an asynchronous opener continues navigation after it resolves',
      () async {
        final ({
          MarkerService service,
          List<MonacoEditorController> editors,
          List<({Object model, MarkerData marker})> opened,
        })
        env = _createEditors(<String>['aaa\nbbb\nccc\n', 'xxx\nyyy\nzzz\n']);
        final MonacoEditorController a = env.editors[0];
        final MonacoEditorController b = env.editors[1];
        env.service.setMarkers(a.model, 'test', <MarkerData>[
          _marker(2, 'a-2'),
        ]);
        env.service.setMarkers(b.model, 'test', <MarkerData>[
          _marker(2, 'b-2'),
        ]);
        final Completer<MarkerNavigationController?> completer =
            Completer<MarkerNavigationController?>();
        final List<MarkerData> requested = <MarkerData>[];
        a.onOpenMarkerEditor = (Object model, MarkerData marker) {
          requested.add(marker);
          return completer.future;
        };
        a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

        a.navigateMarker(next: true, multiFile: true); // a-2
        final MarkerCoordinate? selected = a.navigateMarker(
          next: true,
          multiFile: true,
        );
        // The source cleanup is synchronous; the target waits for the opener.
        expect(selected!.marker.message, 'b-2');
        expect(requested.single.message, 'b-2');
        expect(a.markersNavigationVisible, isFalse);
        expect(a.markerNavigation, isNull);
        expect(b.markersNavigationVisible, isFalse);
        expect(b.primarySelection.getPosition(), const Position(1, 1));

        // Resolve as upstream `openCodeEditor` would: reveal the marker by
        // collapsing the target selection onto its start.
        b.setSelections(<Selection>[Selection.collapsed(const Position(2, 1))]);
        completer.complete(b.markerNavigationController);
        await pumpEventQueue();

        expect(b.markersNavigationVisible, isTrue);
        expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
        expect(b.primarySelection.getPosition(), const Position(2, 1));
        expect(b.markerNavigation!.position, const Position(2, 1));
      },
    );

    test('an opener may reuse the same controller after switching its model', () {
      final MarkerService service = MarkerService();
      final Document first = Document.create('aaa\nbbb\nccc\n');
      final Document other = Document.create('xxx\nyyy\nzzz\n');
      final MonacoEditorController c = MonacoEditorController(
        model: first,
        markerService: service,
        markerModelsProvider: () => <Object>[first, other],
      );
      addTearDown(() {
        c.dispose();
        service.dispose();
      });
      service.setMarkers(first, 'test', <MarkerData>[_marker(2, 'first-2')]);
      service.setMarkers(other, 'test', <MarkerData>[_marker(2, 'other-2')]);
      c.onOpenMarkerEditor = (Object model, MarkerData marker) {
        if (!identical(model, other)) return null;
        // Upstream `openCodeEditor` may reuse the editor after a model change:
        // `MarkerController.get(otherEditor)` is then the same contribution.
        c.setModel(other);
        c.setSelections(<Selection>[
          Selection.collapsed(marker.range.getStartPosition()),
        ]);
        return c.markerNavigationController;
      };
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      MarkerCoordinate? selected = c.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'first-2');
      expect(c.markersNavigationVisible, isTrue);

      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'other-2');
      expect(selected.model, same(other));
      // The source popup was cleaned up, then the same controller re-opened the
      // popup for the target model's multi-file list.
      expect(c.model, same(other));
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'other-2');
      expect(c.primarySelection.getPosition(), const Position(2, 1));
      expect(_messages(c.markerNavigationMarkers), <String>[
        'first-2',
        'other-2',
      ]);
    });
  });
}
