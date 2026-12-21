// Marker navigation (`contrib/gotoError`).
//
// Expected behavior comes from:
//   * `src/vs/editor/contrib/gotoError/browser/markerNavigationService.ts`
//     (`MarkerList`: severity/position ordering, hint exclusion, `_initIdx`,
//     wrap-around `move`, empty-marker word expansion, `find`, `matches`);
//   * `src/vs/editor/contrib/gotoError/browser/gotoError.ts` (`navigate`,
//     cursor placement, popup state, close, cross-file hand-off and
//     `closeMarkersNavigation`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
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
  List<MarkerRelatedInformation> related = const <MarkerRelatedInformation>[],
}) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: severity,
  message: message,
  source: source,
  code: code,
  relatedInformation: related,
);

List<String> _messages(Iterable<MarkerData> markers) => <String>[
  for (final MarkerData marker in markers) marker.message,
];

bool _isCollapsed(Selection selection) =>
    selection.startLineNumber == selection.endLineNumber &&
    selection.startColumn == selection.endColumn;

/// Controller plus its marker service; markers are registered against the
/// controller's document (the model key used by `MarkerService`).
({MonacoEditorController controller, MarkerService service, Document model})
_controller({
  String text = 'aaa\nbbb\nccc\nddd\n',
  bool readOnly = false,
  MarkerSortOrder order = MarkerSortOrder.severity,
  Iterable<Object> Function()? modelsProvider,
  void Function(Object model, MarkerData marker)? onOpenMarkerDocument,
  String? documentName,
}) {
  final MarkerService service = MarkerService();
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(readOnly: readOnly),
    markerService: service,
    markerNavigationOrder: order,
    markerModelsProvider: modelsProvider,
    onOpenMarkerDocument: onOpenMarkerDocument,
    documentName: documentName,
  );
  addTearDown(() {
    controller.dispose();
    service.dispose();
  });
  return (controller: controller, service: service, model: controller.model);
}

void main() {
  group('MarkerList (markerNavigationService.ts)', () {
    test('matches(uri) semantics: filtered list vs multi-file list', () {
      final Document a = Document.create('a');
      final Document b = Document.create('b');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final MarkerList single = MarkerList(markerService: service, model: a);
      final MarkerList multi = MarkerList(
        markerService: service,
        modelsProvider: () => <Object>[a, b],
      );
      addTearDown(single.dispose);
      addTearDown(multi.dispose);

      expect(single.matches(a), isTrue);
      expect(single.matches(b), isFalse);
      expect(single.matches(null), isFalse);
      expect(multi.matches(null), isTrue);
      expect(multi.matches(a), isFalse);
    });

    test('sorts by severity then position by default (hints excluded)', () {
      final Document model = Document.create('aaaa\nbbbb\ncccc\ndddd\n');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(4, 1, 4, 2, MarkerSeverity.info, 'info'),
        _marker(3, 1, 3, 2, MarkerSeverity.warning, 'warning-late'),
        _marker(1, 1, 1, 2, MarkerSeverity.error, 'error-first'),
        _marker(2, 1, 2, 2, MarkerSeverity.hint, 'hint'),
        _marker(3, 3, 3, 4, MarkerSeverity.error, 'error-second'),
        _marker(1, 2, 1, 3, MarkerSeverity.warning, 'warning-early'),
      ]);
      final MarkerList list = MarkerList(markerService: service, model: model);
      addTearDown(list.dispose);

      // Severity compare is `b - a` upstream: error, warning, info.
      expect(_messages(list.markers), <String>[
        'error-first',
        'error-second',
        'warning-early',
        'warning-late',
        'info',
      ]);
    });

    test('sorts by position then severity in position order', () {
      final Document model = Document.create('aaaa\nbbbb\ncccc\ndddd\n');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(4, 1, 4, 2, MarkerSeverity.info, 'info'),
        _marker(3, 1, 3, 2, MarkerSeverity.warning, 'warning'),
        _marker(1, 1, 1, 2, MarkerSeverity.error, 'error'),
        _marker(2, 1, 2, 2, MarkerSeverity.info, 'info-early'),
      ]);
      final MarkerList list = MarkerList(
        markerService: service,
        model: model,
        sortOrder: MarkerSortOrder.position,
      );
      addTearDown(list.dispose);

      expect(_messages(list.markers), <String>[
        'error',
        'info-early',
        'warning',
        'info',
      ]);
    });

    test('move() starts from the cursor, cycles and wraps both ways', () {
      final Document model = Document.create('aaa\nbbb\nccc\nddd\n');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(2, 1, 2, 3, MarkerSeverity.error, 'm2'),
        _marker(3, 3, 3, 5, MarkerSeverity.warning, 'm3'),
        _marker(4, 2, 4, 4, MarkerSeverity.info, 'm4'),
      ]);
      final MarkerList list = MarkerList(markerService: service, model: model);
      addTearDown(list.dispose);

      // Cursor before every marker: forward picks the first one.
      expect(list.move(true, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm2');
      expect(list.selected!.index, 1);
      expect(list.selected!.total, 3);

      expect(list.move(true, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm3');
      expect(list.selected!.index, 2);

      expect(list.move(true, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm4');
      expect(list.selected!.index, 3);

      // Wrap forward to the first marker.
      expect(list.move(true, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm2');
      expect(list.selected!.index, 1);

      // Wrap backward to the last marker.
      expect(list.move(false, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm4');
      expect(list.selected!.index, 3);

      // A single-element list stays on the same index (`move` returns false).
      final MarkerList one = MarkerList(markerService: service, model: model);
      addTearDown(one.dispose);
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(2, 1, 2, 3, MarkerSeverity.error, 'only'),
      ]);
      expect(one.move(true, model, const Position(1, 1)), isTrue);
      expect(one.selected!.marker.message, 'only');
      expect(one.move(true, model, const Position(1, 1)), isFalse);
      expect(one.selected!.index, 1);
    });

    test('move() from the cursor picks the containing marker', () {
      final Document model = Document.create('aaa\nbbb\nccc\nddd\n');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(2, 1, 2, 4, MarkerSeverity.error, 'm2'),
        _marker(3, 1, 3, 2, MarkerSeverity.warning, 'm3'),
      ]);
      final MarkerList list = MarkerList(markerService: service, model: model);
      addTearDown(list.dispose);

      // Cursor inside m2 (2:3): forward selects m2 itself.
      expect(list.move(true, model, const Position(2, 3)), isTrue);
      expect(list.selected!.marker.message, 'm2');
      list.resetIndex();

      // Cursor between the markers (2:4 is the last column of 'bbb'; m2 ends
      // at 2:4 which contains the position, so use line 2 column 4 -> m2).
      // Position 2:4 is inside m2; use the start of line 3 column 1? That is
      // inside m3's start, so use 2:4 for m2 and 3:2 for m3.
      expect(list.move(false, model, const Position(3, 2)), isTrue);
      expect(list.selected!.marker.message, 'm3');
      list.resetIndex();

      // Cursor after both markers: forward wraps to the first.
      expect(list.move(true, model, const Position(4, 1)), isTrue);
      expect(list.selected!.marker.message, 'm2');
      list.resetIndex();

      // Cursor after both markers: backward wraps to the last.
      expect(list.move(false, model, const Position(4, 1)), isTrue);
      expect(list.selected!.marker.message, 'm3');
    });

    test(
      'move() backward from between markers selects the previous marker',
      () {
        final Document model = Document.create('aaaa\nbbbb\ncccc\n');
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(model, 'test', <MarkerData>[
          _marker(1, 1, 1, 2, MarkerSeverity.error, 'm1'),
          _marker(2, 2, 2, 3, MarkerSeverity.error, 'm2'),
          _marker(3, 2, 3, 3, MarkerSeverity.error, 'm3'),
        ]);
        final MarkerList list = MarkerList(
          markerService: service,
          model: model,
        );
        addTearDown(list.dispose);

        // Cursor at 2:1 is before m2 and after m1: forward selects m2.
        expect(list.move(true, model, const Position(2, 1)), isTrue);
        expect(list.selected!.marker.message, 'm2');

        // Backward lands on the first marker at/after the cursor (m2) and goes
        // one back: m1.
        list.resetIndex();
        expect(list.move(false, model, const Position(2, 1)), isTrue);
        expect(list.selected!.marker.message, 'm1');
      },
    );

    test(
      'empty marker ranges hit-test as the word at their start position',
      () {
        final Document model = Document.create('foo bar baz\n');
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(model, 'test', <MarkerData>[
          // Empty marker inside 'baz' (columns 9..12).
          _marker(1, 10, 1, 10, MarkerSeverity.error, 'empty-baz'),
        ]);
        final MarkerList list = MarkerList(
          markerService: service,
          model: model,
        );
        addTearDown(list.dispose);

        // 'ba|z' is inside the expanded word range (9..12) but not the empty
        // marker range (10..10), so the hit-test requires the expansion.
        expect(list.move(true, model, const Position(1, 11)), isTrue);
        expect(list.selected!.marker.message, 'empty-baz');
      },
    );

    test(
      'find() returns the marker containing the position with live index',
      () {
        final Document model = Document.create('aaa\nbbb\nccc\n');
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        service.setMarkers(model, 'test', <MarkerData>[
          _marker(1, 1, 1, 2, MarkerSeverity.error, 'm1'),
          _marker(2, 1, 2, 3, MarkerSeverity.warning, 'm2'),
        ]);
        final MarkerList list = MarkerList(
          markerService: service,
          model: model,
        );
        addTearDown(list.dispose);

        final MarkerCoordinate? found = list.find(model, const Position(2, 2));
        expect(found, isNotNull);
        expect(found!.marker.message, 'm2');
        expect(found.index, 2);
        expect(found.total, 2);
        expect(list.find(model, const Position(3, 1)), isNull);
      },
    );

    test('marker changes reset the index and notify listeners', () {
      final Document model = Document.create('aaa\nbbb\n');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'm2'),
      ]);
      final MarkerList list = MarkerList(markerService: service, model: model);
      addTearDown(list.dispose);
      int notifications = 0;
      list.addListener(() => notifications++);

      expect(list.move(true, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm2');

      // Replacing the same markers is not a change (upstream deep equality).
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'm2'),
      ]);
      expect(notifications, 0);

      // A new marker resets the index and notifies.
      service.setMarkers(model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'm2'),
        _marker(1, 1, 1, 2, MarkerSeverity.warning, 'm1'),
      ]);
      expect(notifications, 1);
      expect(list.selected, isNull);

      // The next move re-initialises from the cursor.
      // Order is severity-first: m2 (error) then m1 (warning). From 1:1 the
      // first move picks m2; the following one moves to m1.
      expect(list.move(true, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm2');
      expect(list.selected!.index, 1);
      expect(list.selected!.total, 2);
      expect(list.move(true, model, const Position(1, 1)), isTrue);
      expect(list.selected!.marker.message, 'm1');
      expect(list.selected!.index, 2);
    });
  });

  group('MarkerNavigationController (gotoError.ts navigate)', () {
    test('navigate moves the cursor, shows the popup and cycles markers', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\nccc\nddd\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(3, 2, 3, 4, MarkerSeverity.warning, 'warn-3'),
        _marker(2, 2, 2, 4, MarkerSeverity.error, 'err-2'),
        _marker(4, 1, 4, 3, MarkerSeverity.info, 'info-4'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      MarkerCoordinate? selected = c.navigateMarker(next: true);
      expect(selected, isNotNull);
      expect(selected!.marker.message, 'err-2');
      expect(selected.index, 1);
      expect(selected.total, 3);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.primarySelection.getPosition(), const Position(2, 2));
      expect(_isCollapsed(c.primarySelection), isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'err-2');
      expect(c.markerNavigation!.position, const Position(2, 2));
      expect(c.markerNavigation!.stale, isFalse);
      expect(_messages(c.markerNavigationMarkers), <String>[
        'err-2',
        'warn-3',
        'info-4',
      ]);

      selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'warn-3');
      expect(selected.index, 2);
      expect(c.primarySelection.getPosition(), const Position(3, 2));

      selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'info-4');
      expect(selected.index, 3);

      // Wrap forward.
      selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'err-2');
      expect(selected.index, 1);
      expect(selected.total, 3);

      // Prev wraps to the last marker.
      selected = c.navigateMarker(next: false);
      expect(selected!.marker.message, 'info-4');
      expect(selected.index, 3);

      selected = c.navigateMarker(next: false);
      expect(selected!.marker.message, 'warn-3');
    });

    test('keeps the cursor when it already sits inside the marker', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaaa\nbbbb\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 5, MarkerSeverity.error, 'err'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(2, 3))]);

      final MarkerCoordinate? selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'err');
      expect(c.primarySelection.getPosition(), const Position(2, 3));
      expect(c.markerNavigation!.position, const Position(2, 3));
    });

    test('moving the cursor outside the marker re-anchors the next move', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\nccc\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'm2'),
        _marker(3, 1, 3, 2, MarkerSeverity.warning, 'm3'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      c.navigateMarker(next: true);
      expect(c.markerNavigation!.coordinate.marker.message, 'm2');

      // Cursor moved away: the popup stays visible but the index is reset.
      c.setSelections(<Selection>[Selection.collapsed(const Position(3, 3))]);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'm2');

      // Re-initialising from 3:3 (after m3's start) wraps forward to m2.
      final MarkerCoordinate? selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'm2');
      expect(selected.index, 1);

      // Cursor inside m3 then forward must pick m3 (not m2 again).
      c.setSelections(<Selection>[Selection.collapsed(const Position(3, 2))]);
      final MarkerCoordinate? inside = c.navigateMarker(next: true);
      expect(inside!.marker.message, 'm3');
      expect(c.primarySelection.getPosition(), const Position(3, 2));
    });

    test('no markers is a no-op; commands run but change nothing', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'abc\ndef\n');
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 2))]);

      expect(c.navigateMarker(next: true), isNull);
      expect(c.navigateMarker(next: false), isNull);
      expect(c.navigateMarker(next: true, multiFile: true), isNull);
      expect(c.markersNavigationVisible, isFalse);
      expect(c.markerNavigation, isNull);
      expect(c.markerNavigationMarkers, isEmpty);
      expect(c.primarySelection.getPosition(), const Position(1, 2));

      // The upstream action still runs (navigate is a no-op).
      expect(c.executeCommand('editor.action.marker.next'), isTrue);
      expect(c.executeCommand('editor.action.marker.prevInFiles'), isTrue);
      expect(c.markersNavigationVisible, isFalse);
      expect(c.primarySelection.getPosition(), const Position(1, 2));
    });

    test('hint markers are not navigated', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.hint, 'hint'),
      ]);
      final MonacoEditorController c = env.controller;
      expect(c.navigateMarker(next: true), isNull);
      expect(c.markersNavigationVisible, isFalse);
    });

    test('commands are available on read-only models', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\n', readOnly: true);
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 3, MarkerSeverity.error, 'readonly-error'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      expect(c.executeCommand('editor.action.marker.next'), isTrue);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.primarySelection.getPosition(), const Position(2, 1));
      expect(c.executeCommand('editor.action.marker.prev'), isTrue);
      expect(c.primarySelection.getPosition(), const Position(2, 1));

      expect(c.executeCommand('closeMarkersNavigation'), isTrue);
      expect(c.markersNavigationVisible, isFalse);
      expect(c.markerNavigation, isNull);
      // Closing twice is a harmless no-op.
      expect(c.executeCommand('closeMarkersNavigation'), isTrue);
    });

    test('closeMarkersNavigation hides the popup and drops the list', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'err'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      c.navigateMarker(next: true);
      expect(c.markersNavigationVisible, isTrue);

      c.closeMarkersNavigation();
      expect(c.markersNavigationVisible, isFalse);
      expect(c.markerNavigation, isNull);
      expect(c.markerNavigationMarkers, isEmpty);

      // The cursor selection is untouched by close.
      expect(c.primarySelection.getPosition(), const Position(2, 1));
    });

    test('applies the markersNavigationVisible context key', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'err'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      final ContextKeyService before = ContextKeyService(<String, Object?>{});
      c.applyContextKeys(before);
      expect(before.get('markersNavigationVisible'), isFalse);

      c.navigateMarker(next: true);
      final ContextKeyService after = ContextKeyService(<String, Object?>{});
      c.applyContextKeys(after);
      expect(after.get('markersNavigationVisible'), isTrue);

      c.closeMarkersNavigation();
      final ContextKeyService closed = ContextKeyService(<String, Object?>{});
      c.applyContextKeys(closed);
      expect(closed.get('markersNavigationVisible'), isFalse);
    });

    test('marker updates refresh the popup; removals stale it', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\nccc\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'err-2'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      c.navigateMarker(next: true);
      expect(c.markerNavigation!.stale, isFalse);
      expect(c.markerNavigation!.coordinate.index, 1);
      expect(c.markerNavigation!.coordinate.total, 1);

      // Insert a marker before the shown one: the popup's index/total follow
      // the new list (find at the widget position). Order is severity-first,
      // so the new marker is an error placed before err-2 by position.
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(1, 1, 1, 2, MarkerSeverity.error, 'err-1'),
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'err-2'),
      ]);
      expect(c.markerNavigation!.stale, isFalse);
      expect(c.markerNavigation!.coordinate.marker.message, 'err-2');
      expect(c.markerNavigation!.coordinate.index, 2);
      expect(c.markerNavigation!.coordinate.total, 2);

      // Remove the shown marker: the widget shows the stale state.
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(1, 1, 1, 2, MarkerSeverity.error, 'err-1'),
      ]);
      expect(c.markerNavigation, isNotNull);
      expect(c.markerNavigation!.stale, isTrue);
      // The stale widget keeps the last shown marker and position.
      expect(c.markerNavigation!.coordinate.marker.message, 'err-2');
      expect(c.markerNavigation!.position, const Position(2, 1));

      // The next navigation re-initialises from the stale list.
      final MarkerCoordinate? selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'err-1');
      expect(c.markerNavigation!.stale, isFalse);
    });

    test('attachMarkerService switches the source and drops the popup', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'old-service'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      c.navigateMarker(next: true);
      expect(c.markersNavigationVisible, isTrue);

      final MarkerService other = MarkerService();
      addTearDown(other.dispose);
      other.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'new-service'),
      ]);
      c.attachMarkerService(other);
      expect(c.markersNavigationVisible, isFalse);
      expect(c.markerNavigationMarkers, isEmpty);

      final MarkerCoordinate? selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'new-service');
    });

    test('markerNavigationOrder switches to position order', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(
        text: 'aaa\nbbb\nccc\n',
        order: MarkerSortOrder.position,
      );
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(3, 1, 3, 2, MarkerSeverity.info, 'info-3'),
        _marker(1, 1, 1, 2, MarkerSeverity.warning, 'warn-1'),
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'err-2'),
      ]);
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      c.navigateMarker(next: true);
      expect(_messages(c.markerNavigationMarkers), <String>[
        'warn-1',
        'err-2',
        'info-3',
      ]);
      expect(c.markerNavigation!.coordinate.marker.message, 'warn-1');

      c.markerNavigationOrder = MarkerSortOrder.severity;
      expect(c.markersNavigationVisible, isFalse);
      expect(c.markerNavigationMarkers, isEmpty);
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      c.navigateMarker(next: true);
      expect(c.markerNavigation!.coordinate.marker.message, 'err-2');
      expect(_messages(c.markerNavigationMarkers), <String>[
        'err-2',
        'warn-1',
        'info-3',
      ]);
    });

    test('multi-file navigation reaches markers of other models', () {
      final Document other = Document.create('xxx\nyyy\n');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final MonacoEditorController c = MonacoEditorController(
        text: 'aaa\nbbb\nccc\n',
        markerService: service,
        markerModelsProvider: () => <Object>[other],
      );
      addTearDown(c.dispose);
      service.setMarkers(c.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'current-2'),
      ]);
      service.setMarkers(other, 'test', <MarkerData>[
        _marker(2, 2, 2, 3, MarkerSeverity.error, 'other-2'),
        _marker(1, 1, 1, 2, MarkerSeverity.info, 'other-1'),
      ]);

      c.setSelections(<Selection>[Selection.collapsed(const Position(3, 1))]);

      // Single-file navigation never leaves the current document.
      MarkerCoordinate? selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'current-2');
      expect(c.primarySelection.getPosition(), const Position(2, 1));
      // A single-file list only contains current-document markers.
      expect(_messages(c.markerNavigationMarkers), <String>['current-2']);
      c.closeMarkersNavigation();

      // Multi-file list from 3:1 (after the current marker): upstream
      // `_initIdx` finds no current marker at/after the cursor and wraps
      // forward to the first marker of the whole list (`current-2`), not to the
      // next resource's marker (markerNavigationService.ts:162-164).
      final List<({Object model, MarkerData marker})> opened =
          <({Object model, MarkerData marker})>[];
      c.onOpenMarkerDocument = (Object model, MarkerData marker) =>
          opened.add((model: model, marker: marker));
      c.setSelections(<Selection>[Selection.collapsed(const Position(3, 1))]);
      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'current-2');
      expect(selected.model, same(c.model));
      expect(opened, isEmpty);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.primarySelection.getPosition(), const Position(2, 1));

      // The following move advances through the list to the other resource.
      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'other-2');
      expect(selected.model, same(other));
      expect(opened, hasLength(1));
      expect(opened.single.model, same(other));
      expect(opened.single.marker.message, 'other-2');
      // The current editor's selection is untouched by the cross-resource
      // hand-off and the popup is closed.
      expect(c.primarySelection.getPosition(), const Position(2, 1));
      expect(c.markersNavigationVisible, isFalse);

      // Backward before the first current marker wraps to the last marker of
      // the last model.
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      opened.clear();
      selected = c.navigateMarker(next: false, multiFile: true);
      // Order: current-2 (severity error), other-2 (error), other-1 (info).
      expect(selected!.marker.message, 'other-1');
      expect(opened.single.marker.message, 'other-1');
    });

    test('multi-file forward from inside the current marker walks the list', () {
      final Document other = Document.create('xxx\nyyy\n');
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final List<({Object model, MarkerData marker})> opened =
          <({Object model, MarkerData marker})>[];
      final MonacoEditorController c = MonacoEditorController(
        text: 'aaa\nbbb\nccc\n',
        markerService: service,
        markerModelsProvider: () => <Object>[other],
        onOpenMarkerDocument: (Object model, MarkerData marker) =>
            opened.add((model: model, marker: marker)),
      );
      addTearDown(c.dispose);
      service.setMarkers(c.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 3, MarkerSeverity.error, 'current-2'),
        _marker(3, 1, 3, 2, MarkerSeverity.warning, 'current-3'),
      ]);
      service.setMarkers(other, 'test', <MarkerData>[
        _marker(1, 1, 1, 2, MarkerSeverity.error, 'other-1'),
      ]);

      c.setSelections(<Selection>[Selection.collapsed(const Position(2, 2))]);
      // Cursor inside current-2: first multi-file move selects current-2
      // (same file, popup shown), the second moves to current-3 (still the
      // same file) and the third hands the other model's marker to the host.
      MarkerCoordinate? selected = c.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'current-2');
      expect(c.primarySelection.getPosition(), const Position(2, 2));
      expect(_messages(c.markerNavigationMarkers), <String>[
        'current-2',
        'current-3',
        'other-1',
      ]);

      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'current-3');
      expect(c.primarySelection.getPosition(), const Position(3, 1));
      expect(c.markersNavigationVisible, isTrue);
      expect(opened, isEmpty);

      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'other-1');
      expect(opened.single.marker.message, 'other-1');
      expect(c.markersNavigationVisible, isFalse);
      expect(c.primarySelection.getPosition(), const Position(3, 1));

      // Without a callback the cross-file hand-off still closes the popup and
      // does not move the cursor.
      c.onOpenMarkerDocument = null;
      c.setSelections(<Selection>[Selection.collapsed(const Position(2, 2))]);
      // current-2 (contained) -> current-3 -> other-1 (cross-file, no callback)
      c.navigateMarker(next: true, multiFile: true);
      c.navigateMarker(next: true, multiFile: true);
      selected = c.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'other-1');
      expect(c.primarySelection.getPosition(), const Position(3, 1));
      expect(c.markersNavigationVisible, isFalse);
    });

    test('markerModelsProvider without other models behaves single-file', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'err'),
      ]);
      final MonacoEditorController c = env.controller;
      c.markerModelsProvider = () => const <Object>[];
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      final MarkerCoordinate? selected = c.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'err');
      expect(c.primarySelection.getPosition(), const Position(2, 1));
      expect(c.markersNavigationVisible, isTrue);
    });

    test('documentBaseName exposes the basename for the popup title', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'abc', documentName: '/work/lib/main.dart');
      expect(env.controller.documentBaseName, 'main.dart');
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      unnamed = _controller(text: 'abc');
      expect(unnamed.controller.documentBaseName, 'Untitled');
    });

    test('navigate reveals the marker in the center and focuses the editor', () {
      // `MarkerNavigationWidget.showAtMarker` ends with
      // `revealPositionInCenterIfOutsideViewport(position, ScrollType.Smooth)`
      // and `this.editor.focus();` — both are host hooks here.
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\nccc\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(3, 1, 3, 2, MarkerSeverity.error, 'err-3'),
      ]);
      final MonacoEditorController c = env.controller;
      final List<Position> revealed = <Position>[];
      int focused = 0;
      c.onRevealMarkerInCenterIfOutsideViewport = revealed.add;
      c.onFocusEditorAfterMarkerNavigation = () => focused++;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      final MarkerCoordinate? selected = c.navigateMarker(next: true);
      expect(selected!.marker.message, 'err-3');
      expect(revealed, <Position>[const Position(3, 1)]);
      expect(focused, 1);

      // The hook follows the popup anchor, not the cursor, when navigate keeps
      // the cursor that already sits inside the marker.
      c.setSelections(<Selection>[Selection.collapsed(const Position(3, 2))]);
      final MarkerCoordinate? again = c.showMarkerAt(
        env.service.markersFor(env.model).single,
      );
      expect(again!.marker.message, 'err-3');
      expect(revealed, <Position>[const Position(3, 1), const Position(3, 2)]);
      expect(focused, 2);
    });

    test('showAtMarker shows the popup for a caller-chosen marker', () {
      // `MarkerController.showAtMarker(marker)`: re-anchor the list at the
      // marker, `model.move(true, textModel, marker start)` and show the
      // widget when the selected marker matches.
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\nccc\nddd\n');
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'err-2'),
        _marker(3, 2, 3, 4, MarkerSeverity.warning, 'warn-3'),
        _marker(4, 1, 4, 2, MarkerSeverity.info, 'info-4'),
      ]);
      final MonacoEditorController c = env.controller;
      final List<MarkerData> all = env.service.markersFor(env.model);
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      // The caller picks the warning even though severity order would start
      // with the error.
      final MarkerCoordinate? selected = c.showMarkerAt(all[1]);
      expect(selected, isNotNull);
      expect(selected!.marker.message, 'warn-3');
      expect(selected.index, 2);
      expect(selected.total, 3);
      expect(c.markersNavigationVisible, isTrue);
      expect(c.markerNavigation!.coordinate.marker.message, 'warn-3');
      expect(c.markerNavigation!.position, const Position(3, 2));
      // `ZoneWidget._showImpl` collapses the selection onto the anchor.
      expect(c.primarySelection.getPosition(), const Position(3, 2));
      expect(_isCollapsed(c.primarySelection), isTrue);

      // Showing a marker again keeps the cursor when it is already inside the
      // lifted range.
      c.setSelections(<Selection>[Selection.collapsed(const Position(3, 3))]);
      final MarkerCoordinate? kept = c.showMarkerAt(all[1]);
      expect(kept!.marker.message, 'warn-3');
      expect(c.primarySelection.getPosition(), const Position(3, 3));
      expect(c.markerNavigation!.position, const Position(3, 3));
    });

    test('showAtMarker without markers leaves the popup hidden', () {
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\n');
      final MonacoEditorController c = env.controller;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      final MarkerCoordinate? selected = c.showMarkerAt(
        _marker(2, 1, 2, 2, MarkerSeverity.error, 'gone'),
      );
      expect(selected, isNull);
      expect(c.markersNavigationVisible, isFalse);
      expect(c.markerNavigation, isNull);
      expect(c.primarySelection.getPosition(), const Position(1, 1));
    });

    test('close(focusEditor) hands focus back; related info closes without it', () {
      // `MarkerController.close(focusEditor = true)` → `_editor.focus()`.
      // `onDidSelectRelatedInformation` opens the related editor and then calls
      // `this.close(false)`.
      final ({
        MonacoEditorController controller,
        MarkerService service,
        Document model,
      })
      env = _controller(text: 'aaa\nbbb\nccc\n');
      final MarkerRelatedInformation related = MarkerRelatedInformation(
        resource: Uri.parse('file:///work/lib/other.dart'),
        message: 'see here',
        range: Range(2, 3, 2, 4),
      );
      env.service.setMarkers(env.model, 'test', <MarkerData>[
        _marker(
          2,
          1,
          2,
          2,
          MarkerSeverity.error,
          'err-2',
          related: <MarkerRelatedInformation>[related],
        ),
      ]);
      final MonacoEditorController c = env.controller;
      int focused = 0;
      c.onFocusEditorAfterMarkerNavigation = () => focused++;
      final List<MarkerRelatedInformation> opened =
          <MarkerRelatedInformation>[];
      c.onOpenMarkerRelatedInformation = opened.add;
      c.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      c.navigateMarker(next: true);
      expect(focused, 1); // showAtMarker focuses after revealing.

      c.openMarkerRelatedInformation(related);
      expect(opened, <MarkerRelatedInformation>[related]);
      expect(c.markersNavigationVisible, isFalse);
      // `close(false)` must not take focus back from the related editor.
      expect(focused, 1);
      // The cursor stays on the marker; only the popup goes away.
      expect(c.primarySelection.getPosition(), const Position(2, 1));

      // `close()` (Escape / title close) focuses the editor again.
      c.navigateMarker(next: true);
      expect(focused, 2);
      c.closeMarkersNavigation();
      expect(focused, 3);
      expect(c.markersNavigationVisible, isFalse);
    });
  });
}
