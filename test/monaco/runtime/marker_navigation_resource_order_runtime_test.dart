// Runtime resource-name wiring for marker navigation
// (`gotoError.ts:144-168`, `markerNavigationService.ts:52-60,122-211`).
//
// `MonacoLanguageRuntime.attachTo` installs `MarkerResourceNameProvider` on
// the controller's `MarkerNavigationController`: a model's resource name is
// the URI the runtime assigned to it (explicit `uri`, then `uriResolver`, then
// documentName, then `inmemory://model/<n>`). Multi-file marker lists
// therefore follow upstream `resource.toString()` ordering regardless of
// attachment order or provider order, and `_initIdx` binary-searches those
// URIs.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/runtime/monaco_language_runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _text = 'aaaa\nbbbb\ncccc\ndddd\neeee\nffff\ngggg\nhhhh\n';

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

({MonacoLanguageRuntime runtime, List<MonacoEditorController> controllers})
_runtimeWith(List<String> documentNames) {
  final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
  final List<MonacoEditorController> controllers = <MonacoEditorController>[
    for (final String name in documentNames)
      runtime.createController(text: _text, documentName: name),
  ];
  addTearDown(() async {
    await runtime.dispose();
    for (final MonacoEditorController c in controllers) {
      c.dispose();
    }
  });
  return (runtime: runtime, controllers: controllers);
}

void main() {
  group('MonacoLanguageRuntime marker resource names (URI order)', () {
    test('multi-file marker lists sort by assigned URI, not attach order, and wrap both ways', () {
      // Attach order z, a, m; URI order `inmemory://model/a.txt` < m.txt < z.txt.
      final ({
        MonacoLanguageRuntime runtime,
        List<MonacoEditorController> controllers,
      })
      env = _runtimeWith(<String>['z.txt', 'a.txt', 'm.txt']);
      final MonacoLanguageRuntime runtime = env.runtime;
      final MonacoEditorController z = env.controllers[0];
      final MonacoEditorController a = env.controllers[1];
      final MonacoEditorController m = env.controllers[2];
      expect(runtime.uriForModel(a.model), 'inmemory://model/a.txt');
      expect(runtime.uriForModel(m.model), 'inmemory://model/m.txt');
      expect(runtime.uriForModel(z.model), 'inmemory://model/z.txt');

      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(m.model, 'test', <MarkerData>[
        _marker(2, 'm-2'),
        _marker(4, 'm-4'),
      ]);
      runtime.markerService.setMarkers(z.model, 'test', <MarkerData>[
        _marker(2, 'z-2'),
      ]);

      // m at 1:1: first m marker is m-2; entries sort to
      // [a-2, m-2, m-4, z-2], not attach order.
      m.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      MarkerCoordinate? selected = m.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'm-2');
      expect(selected.index, 2);
      expect(selected.total, 4);
      expect(m.markersNavigationVisible, isTrue);
      expect(_messages(m.markerNavigationMarkers), <String>[
        'a-2',
        'm-2',
        'm-4',
        'z-2',
      ]);

      // Next stays inside m.
      selected = m.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'm-4');
      expect(m.primarySelection.getPosition(), const Position(4, 1));

      // Next crosses to z; the target's shared list keeps the URI order.
      selected = m.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(m.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isTrue);
      expect(z.markerNavigation!.coordinate.marker.message, 'z-2');
      expect(z.primarySelection.getPosition(), const Position(2, 1));
      expect(_messages(z.markerNavigationMarkers), <String>[
        'a-2',
        'm-2',
        'm-4',
        'z-2',
      ]);

      // z -> wrap forward to a (index 0), the first resource by URI.
      selected = z.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(z.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
      expect(a.primarySelection.getPosition(), const Position(2, 1));

      // a -> wrap backward to z's marker (last marker of the whole list).
      selected = a.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isTrue);
      expect(z.markerNavigation!.coordinate.marker.message, 'z-2');

      // From a's first marker backward (cursor 1:1 before it): wentPast goes
      // one back and wraps to the last marker of the whole list (z-2).
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      selected = a.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isTrue);
      expect(z.markerNavigation!.coordinate.marker.message, 'z-2');
    });

    test('a markerless resource binary-searches the next/previous URI and mirrors the insertion-point quirk', () {
      // Attach order c, b, a, 0, z; URI order 0 < a < b < c < z.
      final ({
        MonacoLanguageRuntime runtime,
        List<MonacoEditorController> controllers,
      })
      env = _runtimeWith(<String>['c.txt', 'b.txt', 'a.txt', '0.txt', 'z.txt']);
      final MonacoLanguageRuntime runtime = env.runtime;
      final MonacoEditorController c = env.controllers[0];
      final MonacoEditorController b = env.controllers[1];
      final MonacoEditorController a = env.controllers[2];
      final MonacoEditorController zero = env.controllers[3];
      final MonacoEditorController z = env.controllers[4];
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(c.model, 'test', <MarkerData>[
        _marker(2, 'c-2'),
      ]);

      // b.txt inserts between a-2 and c-2: next -> c-2.
      b.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      MarkerCoordinate? selected = b.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'c-2');
      expect(selected.model, same(c.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.primarySelection.getPosition(), const Position(2, 1));

      // b.txt backward -> a-2.
      b.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      selected = b.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.primarySelection.getPosition(), const Position(2, 1));

      // 0.txt sorts before every marked resource: forward picks a-2.
      zero.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      selected = zero.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(zero.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);

      // z.txt sorts after every marked resource: backward wraps to the last
      // marker (c-2) via `(length + insertion - 1) % length`.
      z.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      selected = z.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'c-2');
      expect(selected.model, same(c.model));
      expect(z.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);

      // Forward from a markerless resource whose insertion point is the list
      // length: upstream binarySearch2 returns `~(length)`, so `_initIdx`
      // sets `_nextIdx = length` (markerNavigationService.ts:127-132). The
      // move has no `selected`, so navigate is a no-op on this press...
      z.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      final MarkerCoordinate? none = z.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(none, isNull);
      expect(z.markersNavigationVisible, isFalse);
      expect(z.primarySelection.getPosition(), const Position(1, 1));

      // ...and the following press advances from `length` to
      // `(length + 1) % length == 1` (c-2, index 2), skipping index 0.
      final MarkerCoordinate? wrapped = z.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(wrapped!.marker.message, 'c-2');
      expect(wrapped.model, same(c.model));
      expect(wrapped.index, 2);
      expect(z.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'c-2');
    });

    test('cursor past a resource marker set wraps to the first/last marker of the whole list', () {
      // Attach order c, a, b; entries sort to [a-2, b-2, c-2].
      final ({
        MonacoLanguageRuntime runtime,
        List<MonacoEditorController> controllers,
      })
      env = _runtimeWith(<String>['c.txt', 'a.txt', 'b.txt']);
      final MonacoLanguageRuntime runtime = env.runtime;
      final MonacoEditorController c = env.controllers[0];
      final MonacoEditorController a = env.controllers[1];
      final MonacoEditorController b = env.controllers[2];
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(b.model, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      runtime.markerService.setMarkers(c.model, 'test', <MarkerData>[
        _marker(2, 'c-2'),
      ]);

      // b at 6:1 is after its own marker: forward wraps to index 0 (a-2),
      // not to the next resource c.
      b.setSelections(<Selection>[Selection.collapsed(const Position(6, 1))]);
      MarkerCoordinate? selected = b.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.primarySelection.getPosition(), const Position(2, 1));

      // b at 6:1 backward: no marker at/after the cursor, wrap to length-1
      // (c-2, the last marker of the whole list).
      b.setSelections(<Selection>[Selection.collapsed(const Position(6, 1))]);
      selected = b.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'c-2');
      expect(selected.model, same(c.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.primarySelection.getPosition(), const Position(2, 1));

      // b at 1:1 before its first marker: forward selects b-2 itself,
      // backward goes one back from b-2 to a-2 (previous resource).
      b.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      selected = b.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(selected.model, same(b.model));
      expect(b.markersNavigationVisible, isTrue);
      expect(b.primarySelection.getPosition(), const Position(2, 1));

      b.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      selected = b.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(b.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
    });

    test('attachTo installs the URI resource-name resolver on existing controllers', () {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final List<MonacoEditorController> controllers = <MonacoEditorController>[
        for (int i = 0; i < 3; i++)
          MonacoEditorController(
            text: _text,
            markerModelsProvider: () => runtime.attachedModels,
          ),
      ];
      final MonacoEditorController z = controllers[0];
      final MonacoEditorController a = controllers[1];
      final MonacoEditorController m = controllers[2];
      // Attach order z, a, m; URI order a < m < z.
      runtime.attachTo(z, documentName: 'z.txt');
      runtime.attachTo(a, documentName: 'a.txt');
      runtime.attachTo(m, documentName: 'm.txt');
      addTearDown(() async {
        await runtime.dispose();
        for (final MonacoEditorController c in controllers) {
          c.dispose();
        }
      });
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(m.model, 'test', <MarkerData>[
        _marker(2, 'm-2'),
      ]);
      runtime.markerService.setMarkers(z.model, 'test', <MarkerData>[
        _marker(2, 'z-2'),
      ]);

      m.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      MarkerCoordinate? selected = m.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'm-2');
      expect(m.markersNavigationVisible, isTrue);
      expect(_messages(m.markerNavigationMarkers), <String>[
        'a-2',
        'm-2',
        'z-2',
      ]);

      // m -> z; the default opener installed by attachTo drives the target.
      selected = m.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(m.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isTrue);
      expect(z.markerNavigation!.coordinate.marker.message, 'z-2');
      expect(z.primarySelection.getPosition(), const Position(2, 1));
    });

    test('explicit uri wins over documentName as the marker resource name', () {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      // documentName order would be a(x) < m < z(y); URI order is
      // file:///work/a.txt(y) < m < file:///work/z.txt(x).
      final MonacoEditorController x = runtime.createController(
        text: _text,
        documentName: 'a.txt',
        uri: 'file:///work/z.txt',
      );
      final MonacoEditorController y = runtime.createController(
        text: _text,
        documentName: 'z.txt',
        uri: 'file:///work/a.txt',
      );
      final MonacoEditorController m = runtime.createController(
        text: _text,
        documentName: 'm.txt',
        uri: 'file:///work/m.txt',
      );
      addTearDown(() async {
        await runtime.dispose();
        x.dispose();
        y.dispose();
        m.dispose();
      });
      expect(runtime.uriForModel(x.model), 'file:///work/z.txt');
      expect(runtime.uriForModel(y.model), 'file:///work/a.txt');
      runtime.markerService.setMarkers(x.model, 'test', <MarkerData>[
        _marker(2, 'x-2'),
      ]);
      runtime.markerService.setMarkers(y.model, 'test', <MarkerData>[
        _marker(2, 'y-2'),
      ]);

      // Sorted by URI: [y-2, x-2]; m's URI file:///work/m.txt inserts between
      // them, so forward picks x-2 (the resource after m by URI).
      m.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      MarkerCoordinate? selected = m.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'x-2');
      expect(selected.model, same(x.model));
      expect(m.markersNavigationVisible, isFalse);
      expect(x.markersNavigationVisible, isTrue);
      expect(y.markersNavigationVisible, isFalse);
      expect(x.markerNavigation!.coordinate.marker.message, 'x-2');
      expect(_messages(x.markerNavigationMarkers), <String>['y-2', 'x-2']);

      // prev -> y-2 (index 0).
      selected = x.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'y-2');
      expect(selected.model, same(y.model));
      expect(x.markersNavigationVisible, isFalse);
      expect(y.markersNavigationVisible, isTrue);
      expect(y.markerNavigation!.coordinate.marker.message, 'y-2');
    });
  });
}
