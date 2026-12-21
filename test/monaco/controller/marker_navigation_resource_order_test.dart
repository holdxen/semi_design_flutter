// Marker list resource ordering, `_initIdx` and `find` semantics
// (`contrib/gotoError/browser/markerNavigationService.ts`).
//
// Expected behavior comes from upstream:
//   * `compareMarker` sorts by `resource.toString()` before severity/position
//     (`markerNavigationService.ts:52-60`);
//   * `_initIdx` (`:122-174`): a model with no markers binary-searches its
//     resource (`binarySearch2`) and takes the insertion point forward /
//     `(length + insertion - 1) % length` backward; a model with markers scans
//     from its first marker (empty ranges word-expanded through the current
//     model), checks each marker's range *before* breaking on a resource
//     change, and wraps to index 0 / length - 1 of the whole list when no
//     marker is at/after the cursor;
//   * `find` (`:200-211`) starts at the queried resource's first marker and
//     keeps scanning across resource boundaries to the end of the list.
//
// Upstream marker resources are URIs and the port's model is a `Document`, so
// `MarkerList` takes resource names through `MarkerResourceNameProvider`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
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

MarkerData _markerRange(
  int startLine,
  int startColumn,
  int endLine,
  int endColumn,
  String message,
) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: MarkerSeverity.error,
  message: message,
);

List<String> _messages(Iterable<MarkerData> markers) => <String>[
  for (final MarkerData marker in markers) marker.message,
];

/// Creates controllers sharing [service] in registration order [names] and
/// installs the resource-name resolver plus an upstream-style opener that
/// collapses the target selection onto the marker start.
({
  MarkerService service,
  List<MonacoEditorController> editors,
  List<MarkerData> opened,
})
_createControllers(List<String> names) {
  final MarkerService service = MarkerService();
  final List<MonacoEditorController> editors = <MonacoEditorController>[];
  final Map<Object, String> resourceNames = Map<Object, String>.identity();
  final List<MarkerData> opened = <MarkerData>[];
  Iterable<Object> models() => <Object>[
    for (final MonacoEditorController c in editors) c.model,
  ];
  for (final String name in names) {
    final MonacoEditorController c = MonacoEditorController(
      text: _text,
      markerService: service,
      markerModelsProvider: models,
    );
    editors.add(c);
    resourceNames[c.model] = name;
  }
  for (final MonacoEditorController c in editors) {
    c.markerNavigationController.resourceNameProvider = (Object model) =>
        resourceNames[model];
    c.onOpenMarkerEditor = (Object model, MarkerData marker) {
      opened.add(marker);
      for (final MonacoEditorController target in editors) {
        if (identical(target.model, model)) {
          target.setSelections(<Selection>[
            Selection.collapsed(marker.range.getStartPosition()),
          ]);
          return target.markerNavigationController;
        }
      }
      return null;
    };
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
  group(
    'MarkerList resource order and _initIdx (markerNavigationService.ts)',
    () {
      test('sorts markers by resource name before severity/position', () {
        final Document c = Document.create(_text);
        final Document a = Document.create(_text);
        final Document b = Document.create(_text);
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(c, 'test', <MarkerData>[
          _marker(1, 'c-1', severity: MarkerSeverity.info),
          _marker(3, 'c-2'),
        ]);
        service.setMarkers(a, 'test', <MarkerData>[
          _marker(2, 'a-2'),
          _marker(1, 'a-1', severity: MarkerSeverity.warning),
        ]);
        service.setMarkers(b, 'test', <MarkerData>[_marker(1, 'b-1')]);
        final Map<Object, String> names = Map<Object, String>.identity()
          ..[c] = 'file:///c.dart'
          ..[a] = 'file:///a.dart'
          ..[b] = 'file:///b.dart';
        // Provider order is [c, a, b]; the resource-name order is a < b < c.
        final MarkerList list = MarkerList(
          markerService: service,
          modelsProvider: () => <Object>[c, a, b],
          resourceNameProvider: (Object model) => names[model],
        );
        addTearDown(list.dispose);

        expect(_messages(list.markers), <String>[
          'a-2',
          'a-1',
          'b-1',
          'c-2',
          'c-1',
        ]);

        // The first marker of b sits at list index 3.
        expect(list.move(true, b, const Position(1, 1)), isTrue);
        expect(list.selected!.marker.message, 'b-1');
        expect(list.selected!.model, same(b));
        expect(list.selected!.index, 3);
        expect(list.selected!.total, 5);
      });

      test(
        'a model without markers binary-searches resources and wraps both ways',
        () {
          final Document a = Document.create(_text);
          final Document c = Document.create(_text);
          final Document e = Document.create(_text);
          final Document b = Document.create(_text);
          final Document d = Document.create(_text);
          final Document aa = Document.create(_text);
          final Document zero = Document.create(_text);
          final MarkerService service = MarkerService();
          addTearDown(service.dispose);
          service.setMarkers(a, 'test', <MarkerData>[_marker(2, 'a-2')]);
          service.setMarkers(c, 'test', <MarkerData>[_marker(2, 'c-2')]);
          service.setMarkers(e, 'test', <MarkerData>[_marker(2, 'e-2')]);
          final Map<Object, String> names = Map<Object, String>.identity()
            ..[a] = 'file:///a.dart'
            ..[b] = 'file:///b.dart'
            ..[c] = 'file:///c.dart'
            ..[d] = 'file:///d.dart'
            ..[e] = 'file:///e.dart'
            ..[aa] = 'file:///aa.dart'
            ..[zero] = 'file:///0.dart';
          // Shuffled provider order; entries sort to [a-2, c-2, e-2].
          final MarkerList list = MarkerList(
            markerService: service,
            modelsProvider: () => <Object>[e, c, a],
            resourceNameProvider: (Object model) => names[model],
          );
          addTearDown(list.dispose);
          expect(_messages(list.markers), <String>['a-2', 'c-2', 'e-2']);

          bool forward(Object model) {
            list.resetIndex();
            return list.move(true, model, const Position(1, 1));
          }

          bool backward(Object model) {
            list.resetIndex();
            return list.move(false, model, const Position(1, 1));
          }

          // b.dart inserts between a.dart and c.dart.
          expect(forward(b), isTrue);
          expect(list.selected!.marker.message, 'c-2');
          expect(list.selected!.model, same(c));
          expect(list.selected!.index, 2);
          expect(list.selected!.total, 3);
          expect(backward(b), isTrue);
          expect(list.selected!.marker.message, 'a-2');
          expect(list.selected!.model, same(a));
          expect(list.selected!.index, 1);

          // d.dart inserts between c.dart and e.dart.
          expect(forward(d), isTrue);
          expect(list.selected!.marker.message, 'e-2');
          expect(list.selected!.index, 3);
          expect(backward(d), isTrue);
          expect(list.selected!.marker.message, 'c-2');
          expect(list.selected!.index, 2);

          // aa.dart sorts between a.dart and c.dart as well.
          expect(forward(aa), isTrue);
          expect(list.selected!.marker.message, 'c-2');
          expect(backward(aa), isTrue);
          expect(list.selected!.marker.message, 'a-2');

          // 0.dart sorts before every resource: forward picks a's marker,
          // backward wraps to the last marker of the whole list.
          expect(forward(zero), isTrue);
          expect(list.selected!.marker.message, 'a-2');
          expect(list.selected!.index, 1);
          expect(backward(zero), isTrue);
          expect(list.selected!.marker.message, 'e-2');
          expect(list.selected!.index, 3);
        },
      );

      test('a model with markers scans from its first marker and wraps to the list ends', () {
        final Document a = Document.create(_text);
        final Document m = Document.create(_text);
        final Document z = Document.create(_text);
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(a, 'test', <MarkerData>[
          _marker(2, 'a-2'),
          _marker(4, 'a-4'),
        ]);
        service.setMarkers(m, 'test', <MarkerData>[
          _marker(3, 'm-3'),
          _marker(5, 'm-5'),
        ]);
        service.setMarkers(z, 'test', <MarkerData>[_marker(1, 'z-1')]);
        final Map<Object, String> names = Map<Object, String>.identity()
          ..[a] = 'file:///a.dart'
          ..[m] = 'file:///m.dart'
          ..[z] = 'file:///z.dart';
        final MarkerList list = MarkerList(
          markerService: service,
          modelsProvider: () => <Object>[z, m, a],
          resourceNameProvider: (Object model) => names[model],
        );
        addTearDown(list.dispose);
        expect(_messages(list.markers), <String>[
          'a-2',
          'a-4',
          'm-3',
          'm-5',
          'z-1',
        ]);

        void select(bool forward, Position position) {
          list.resetIndex();
          expect(list.move(forward, m, position), isTrue);
        }

        // Cursor inside m-3: both directions select it.
        select(false, const Position(3, 1));
        expect(list.selected!.marker.message, 'm-3');
        expect(list.selected!.index, 3);
        expect(list.selected!.total, 5);
        select(true, const Position(3, 1));
        expect(list.selected!.marker.message, 'm-3');

        // Cursor between m-3 and m-5: forward picks m-5, backward goes back
        // one to m-3.
        select(true, const Position(4, 1));
        expect(list.selected!.marker.message, 'm-5');
        expect(list.selected!.index, 4);
        select(false, const Position(4, 1));
        expect(list.selected!.marker.message, 'm-3');
        expect(list.selected!.index, 3);

        // Cursor after every m marker: forward wraps to index 0 of the whole
        // list (a-2), backward wraps to the last marker of the whole list
        // (z-1) — upstream `!found` branch, `:162-164`.
        select(true, const Position(6, 1));
        expect(list.selected!.marker.message, 'a-2');
        expect(list.selected!.model, same(a));
        expect(list.selected!.index, 1);
        select(false, const Position(6, 1));
        expect(list.selected!.marker.message, 'z-1');
        expect(list.selected!.model, same(z));
        expect(list.selected!.index, 5);

        // Cursor before the first m marker: forward picks m-3; backward goes
        // one back from the first m marker to the previous resource's last
        // marker (a-4) — `wentPast && !fwd` at `:165-168`.
        select(true, const Position(1, 1));
        expect(list.selected!.marker.message, 'm-3');
        expect(list.selected!.index, 3);
        select(false, const Position(1, 1));
        expect(list.selected!.marker.message, 'a-4');
        expect(list.selected!.model, same(a));
        expect(list.selected!.index, 2);
      });

      test("the next resource's first marker is hit-tested before the resource break", () {
        final Document a = Document.create(_text);
        final Document b = Document.create(_text);
        final Document c = Document.create(_text);
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(a, 'test', <MarkerData>[_marker(1, 'a-1')]);
        service.setMarkers(b, 'test', <MarkerData>[_marker(2, 'b-2')]);
        service.setMarkers(c, 'test', <MarkerData>[_marker(3, 'c-3')]);
        final Map<Object, String> names = Map<Object, String>.identity()
          ..[a] = 'file:///a.dart'
          ..[b] = 'file:///b.dart'
          ..[c] = 'file:///c.dart';
        final MarkerList list = MarkerList(
          markerService: service,
          modelsProvider: () => <Object>[c, a, b],
          resourceNameProvider: (Object model) => names[model],
        );
        addTearDown(list.dispose);
        expect(_messages(list.markers), <String>['a-1', 'b-2', 'c-3']);

        // On a's model at 2:1 (after a-1): upstream checks b-2's lifted range
        // before breaking on the resource change, so b-2 is selected.
        list.resetIndex();
        expect(list.move(true, a, const Position(2, 1)), isTrue);
        expect(list.selected!.marker.message, 'b-2');
        expect(list.selected!.model, same(b));
        expect(list.selected!.index, 2);
        list.resetIndex();
        expect(list.move(false, a, const Position(2, 1)), isTrue);
        expect(list.selected!.marker.message, 'b-2');
        expect(list.selected!.index, 2);

        // At 2:3 (after b-2's end) no marker matches the range check; the
        // resource break leaves the normal wrap branches: forward a-1,
        // backward c-3.
        list.resetIndex();
        expect(list.move(true, a, const Position(2, 3)), isTrue);
        expect(list.selected!.marker.message, 'a-1');
        expect(list.selected!.index, 1);
        list.resetIndex();
        expect(list.move(false, a, const Position(2, 3)), isTrue);
        expect(list.selected!.marker.message, 'c-3');
        expect(list.selected!.index, 3);
      });

      test('forward insertion at the end mirrors upstream binarySearch2 (_nextIdx = length)', () {
        final Document a = Document.create(_text);
        final Document b = Document.create(_text);
        final Document z = Document.create(_text);
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(a, 'test', <MarkerData>[_marker(2, 'a-2')]);
        service.setMarkers(b, 'test', <MarkerData>[_marker(2, 'b-2')]);
        final Map<Object, String> names = Map<Object, String>.identity()
          ..[a] = 'file:///a.dart'
          ..[b] = 'file:///b.dart'
          ..[z] = 'file:///z.dart';
        final MarkerList list = MarkerList(
          markerService: service,
          modelsProvider: () => <Object>[b, a],
          resourceNameProvider: (Object model) => names[model],
        );
        addTearDown(list.dispose);

        // z.dart sorts after every marked resource, so binarySearch2 returns
        // `~(length) === -(length + 1)`; upstream sets `_nextIdx = length`
        // (`markerNavigationService.ts:127-132`), which leaves `selected`
        // undefined on that move (the move still reports a change).
        expect(list.move(true, z, const Position(1, 1)), isTrue);
        expect(list.selected, isNull);

        // The following move advances from `length` to
        // `(length + 1) % length == 1`, i.e. index 2 of the two-entry list.
        expect(list.move(true, z, const Position(1, 1)), isTrue);
        expect(list.selected!.marker.message, 'b-2');
        expect(list.selected!.index, 2);

        // Backward uses `(length + insertion - 1) % length`, wrapping to the
        // last marker of the whole list in one move.
        list.resetIndex();
        expect(list.move(false, z, const Position(1, 1)), isTrue);
        expect(list.selected!.marker.message, 'b-2');
        expect(list.selected!.index, 2);
      });

      test('find starts at the queried resource and scans across resource boundaries', () {
        final Document a = Document.create(_text);
        final Document b = Document.create(_text);
        final Document c = Document.create(_text);
        final Document d = Document.create(_text);
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(a, 'test', <MarkerData>[
          _markerRange(2, 1, 2, 3, 'a-1'),
        ]);
        service.setMarkers(b, 'test', <MarkerData>[
          _markerRange(5, 1, 5, 3, 'b-1'),
        ]);
        service.setMarkers(c, 'test', <MarkerData>[
          _markerRange(2, 2, 2, 4, 'c-1'),
        ]);
        final Map<Object, String> names = Map<Object, String>.identity()
          ..[a] = 'file:///a.dart'
          ..[b] = 'file:///b.dart'
          ..[c] = 'file:///c.dart'
          ..[d] = 'file:///d.dart';
        final MarkerList list = MarkerList(
          markerService: service,
          modelsProvider: () => <Object>[c, a, b],
          resourceNameProvider: (Object model) => names[model],
        );
        addTearDown(list.dispose);
        expect(_messages(list.markers), <String>['a-1', 'b-1', 'c-1']);

        // Starting at a's first marker stops at a-1 (index 1 / total 3).
        MarkerCoordinate? found = list.find(a, const Position(2, 2));
        expect(found!.marker.message, 'a-1');
        expect(found.model, same(a));
        expect(found.index, 1);
        expect(found.total, 3);

        // Starting at b's first marker: b-1 (line 5) does not match 2:2, but
        // upstream does not break on the resource change, so c-1 matches.
        found = list.find(b, const Position(2, 2));
        expect(found!.marker.message, 'c-1');
        expect(found.model, same(c));
        expect(found.index, 3);
        expect(found.total, 3);

        // Starting at c's first marker, and starting at a and reaching b's
        // range, behave the same way.
        found = list.find(c, const Position(2, 2));
        expect(found!.marker.message, 'c-1');
        expect(found.index, 3);
        found = list.find(a, const Position(5, 2));
        expect(found!.marker.message, 'b-1');
        expect(found.model, same(b));
        expect(found.index, 2);
        expect(found.total, 3);

        // Markers before the queried resource's first marker are not searched,
        // and a queried model with no markers returns null immediately.
        expect(list.find(b, const Position(2, 1)), isNull);
        expect(list.find(c, const Position(5, 2)), isNull);
        expect(list.find(d, const Position(2, 1)), isNull);
      });

      test('marker changes re-sort by resource and reset the index', () {
        final Document a = Document.create(_text);
        final Document b = Document.create(_text);
        final Document c = Document.create(_text);
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(a, 'test', <MarkerData>[_marker(2, 'a-2')]);
        service.setMarkers(c, 'test', <MarkerData>[_marker(2, 'c-2')]);
        final Map<Object, String> names = Map<Object, String>.identity()
          ..[a] = 'file:///a.dart'
          ..[b] = 'file:///b.dart'
          ..[c] = 'file:///c.dart';
        final MarkerList list = MarkerList(
          markerService: service,
          modelsProvider: () => <Object>[c, b, a],
          resourceNameProvider: (Object model) => names[model],
        );
        addTearDown(list.dispose);

        // b has no markers: forward binary-searches to c-2.
        expect(list.move(true, b, const Position(1, 1)), isTrue);
        expect(list.selected!.marker.message, 'c-2');

        // Adding b-1 re-sorts the list to [a-2, b-1, c-2] and resets the index.
        service.setMarkers(b, 'test', <MarkerData>[_marker(1, 'b-1')]);
        expect(list.selected, isNull);
        expect(_messages(list.markers), <String>['a-2', 'b-1', 'c-2']);
        expect(list.move(true, b, const Position(1, 1)), isTrue);
        expect(list.selected!.marker.message, 'b-1');
        expect(list.selected!.model, same(b));
        expect(list.selected!.index, 2);
        expect(list.selected!.total, 3);
      });
    },
  );

  group('MarkerNavigationController resource names', () {
    test('navigate orders resources by name, not registration order, and wraps both ways', () {
      // Registration order z, a, m; resource-name order a, m, z.
      final ({
        MarkerService service,
        List<MonacoEditorController> editors,
        List<MarkerData> opened,
      })
      env = _createControllers(<String>['z.dart', 'a.dart', 'm.dart']);
      final MonacoEditorController z = env.editors[0];
      final MonacoEditorController a = env.editors[1];
      final MonacoEditorController m = env.editors[2];
      env.service.setMarkers(a.model, 'test', <MarkerData>[_marker(2, 'a-2')]);
      env.service.setMarkers(m.model, 'test', <MarkerData>[
        _marker(2, 'm-2'),
        _marker(4, 'm-4'),
      ]);
      env.service.setMarkers(z.model, 'test', <MarkerData>[_marker(2, 'z-2')]);

      // m at 1:1: first m marker is m-2; the list is ordered by resource.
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

      // Next crosses to z, the last resource in name order.
      selected = m.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(env.opened, hasLength(1));
      expect(env.opened.single.message, 'z-2');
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

      // z -> wrap forward to a (index 0), the first resource.
      selected = z.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(z.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
      expect(a.primarySelection.getPosition(), const Position(2, 1));

      // a -> wrap backward to z's marker (last marker of the list).
      selected = a.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isTrue);
      expect(z.markerNavigation!.coordinate.marker.message, 'z-2');
      expect(env.opened, hasLength(3));
      expect(env.opened.last.message, 'z-2');
    });

    test('cursor position chooses markers inside a resource; past-the-end wraps to whole-list ends', () {
      // Registration order z, a, m; entries sort to [a-2, m-2, m-4, z-2].
      final ({
        MarkerService service,
        List<MonacoEditorController> editors,
        List<MarkerData> opened,
      })
      env = _createControllers(<String>['z.dart', 'a.dart', 'm.dart']);
      final MonacoEditorController z = env.editors[0];
      final MonacoEditorController a = env.editors[1];
      final MonacoEditorController m = env.editors[2];
      env.service.setMarkers(a.model, 'test', <MarkerData>[_marker(2, 'a-2')]);
      env.service.setMarkers(m.model, 'test', <MarkerData>[
        _marker(2, 'm-2'),
        _marker(4, 'm-4'),
      ]);
      env.service.setMarkers(z.model, 'test', <MarkerData>[_marker(2, 'z-2')]);

      // Cursor before m's first marker, prev: wentPast steps one back from
      // m-2 to a-2 (the previous resource's last marker).
      m.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      MarkerCoordinate? selected = m.navigateMarker(
        next: false,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(m.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
      expect(a.primarySelection.getPosition(), const Position(2, 1));
      expect(env.opened.last.message, 'a-2');

      // Forward from 1:1 picks m-2 (first marker at/after the cursor).
      m.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      selected = m.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'm-2');
      expect(m.markersNavigationVisible, isTrue);
      expect(m.primarySelection.getPosition(), const Position(2, 1));

      // Cursor between m-2 and m-4: forward picks m-4.
      m.setSelections(<Selection>[Selection.collapsed(const Position(3, 1))]);
      selected = m.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'm-4');
      expect(m.primarySelection.getPosition(), const Position(4, 1));

      // Fresh list with the cursor between the two markers: backward goes
      // one back from m-4 to m-2.
      m.closeMarkersNavigation();
      m.setSelections(<Selection>[Selection.collapsed(const Position(3, 1))]);
      selected = m.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'm-2');
      expect(selected.index, 2);
      expect(m.primarySelection.getPosition(), const Position(2, 1));

      // Cursor after every m marker: forward wraps to index 0 of the whole
      // list (a-2), not to the next resource z.
      m.closeMarkersNavigation();
      m.setSelections(<Selection>[Selection.collapsed(const Position(6, 1))]);
      selected = m.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(m.markersNavigationVisible, isFalse);
      expect(a.markersNavigationVisible, isTrue);
      expect(a.primarySelection.getPosition(), const Position(2, 1));

      // Cursor after every m marker, backward: wraps to the last marker of
      // the whole list (z-2).
      m.setSelections(<Selection>[Selection.collapsed(const Position(6, 1))]);
      selected = m.navigateMarker(next: false, multiFile: true);
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(m.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isTrue);
      expect(z.markerNavigation!.coordinate.marker.message, 'z-2');
      expect(z.primarySelection.getPosition(), const Position(2, 1));
    });

    test(
      'a model without markers binary-searches the next/previous resource',
      () {
        // Registration order c, b, a, 0, z; resource order 0, a, b, c, z.
        final ({
          MarkerService service,
          List<MonacoEditorController> editors,
          List<MarkerData> opened,
        })
        env = _createControllers(<String>[
          'c.dart',
          'b.dart',
          'a.dart',
          '0.dart',
          'z.dart',
        ]);
        final MonacoEditorController c = env.editors[0];
        final MonacoEditorController b = env.editors[1];
        final MonacoEditorController a = env.editors[2];
        final MonacoEditorController zero = env.editors[3];
        final MonacoEditorController z = env.editors[4];
        env.service.setMarkers(a.model, 'test', <MarkerData>[
          _marker(2, 'a-2'),
        ]);
        env.service.setMarkers(c.model, 'test', <MarkerData>[
          _marker(2, 'c-2'),
        ]);

        // b.dart inserts between a-2 and c-2: next -> c-2, prev -> a-2.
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

        b.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
        selected = b.navigateMarker(next: false, multiFile: true);
        expect(selected!.marker.message, 'a-2');
        expect(selected.model, same(a.model));
        expect(b.markersNavigationVisible, isFalse);
        expect(a.markersNavigationVisible, isTrue);
        expect(a.primarySelection.getPosition(), const Position(2, 1));

        // 0.dart sorts before all marked resources: forward picks a-2.
        zero.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        selected = zero.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'a-2');
        expect(selected.model, same(a.model));
        expect(zero.markersNavigationVisible, isFalse);
        expect(a.markersNavigationVisible, isTrue);

        // z.dart sorts after all marked resources: backward wraps to c-2
        // (`(length + insertion - 1) % length`).
        z.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
        selected = z.navigateMarker(next: false, multiFile: true);
        expect(selected!.marker.message, 'c-2');
        expect(selected.model, same(c.model));
        expect(z.markersNavigationVisible, isFalse);
        expect(c.markersNavigationVisible, isTrue);
        expect(c.primarySelection.getPosition(), const Position(2, 1));
      },
    );

    test('changing resourceNameProvider drops the active list', () {
      final ({
        MarkerService service,
        List<MonacoEditorController> editors,
        List<MarkerData> opened,
      })
      env = _createControllers(<String>['z.dart', 'a.dart']);
      final MonacoEditorController z = env.editors[0];
      final MonacoEditorController a = env.editors[1];
      env.service.setMarkers(a.model, 'test', <MarkerData>[_marker(2, 'a-2')]);
      env.service.setMarkers(z.model, 'test', <MarkerData>[_marker(2, 'z-2')]);
      // Provider order [z, a] without resource names: z-2 is index 0.
      for (final MonacoEditorController c in env.editors) {
        c.markerNavigationController.resourceNameProvider = null;
      }
      a.setSelections(<Selection>[Selection.collapsed(const Position(5, 1))]);
      MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'z-2');
      expect(selected.model, same(z.model));
      expect(a.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isTrue);
      expect(_messages(z.markerNavigationMarkers), <String>['z-2', 'a-2']);

      // Installing resource names drops the active list/popup.
      final Map<Object, String> names = Map<Object, String>.identity()
        ..[z.model] = 'file:///z.dart'
        ..[a.model] = 'file:///a.dart';
      for (final MonacoEditorController c in env.editors) {
        c.markerNavigationController.resourceNameProvider = (Object model) =>
            names[model];
      }
      expect(a.markersNavigationVisible, isFalse);
      expect(z.markersNavigationVisible, isFalse);
      expect(z.markerNavigation, isNull);
      expect(z.markerNavigationMarkers, isEmpty);

      // With resource names a < z the list is [a-2, z-2]; a's cursor after its
      // own marker now wraps forward to index 0 — a-2, not z-2.
      a.setSelections(<Selection>[Selection.collapsed(const Position(5, 1))]);
      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(selected.model, same(a.model));
      expect(a.markersNavigationVisible, isTrue);
      expect(_messages(a.markerNavigationMarkers), <String>['a-2', 'z-2']);
    });
  });
}
