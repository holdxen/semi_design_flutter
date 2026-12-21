// Runtime default marker opener for controller-less models
// (`gotoError.ts:155-166`, `markerNavigationService.ts:52-60`).
//
// Upstream a marker belongs to a resource URI. Navigating to a marker of
// another resource asks
// `ICodeEditorService.openCodeEditor({resource: marker.resource, options:
// {pinned: false, revealIfOpened: true, selectionRevealType: NearTop,
// selection: marker}}, this._editor)` and, when an editor is returned, closes
// and re-navigates its `MarkerController` (`gotoError.ts:155-166`). A marker
// resource therefore does not need an editor open to be part of the
// multi-file marker list or to be navigable: `IModelService` holds the model
// by URI; opening the editor creates the UI.
//
// In this port a model is a `Document` and only attached controllers get a
// runtime URI. `MonacoLanguageRuntime.registerModel` is the model-service
// equivalent for a document that exists in the marker service without a
// controller: it gives the model a resource URI + language, includes it in the
// runtime's multi-file marker lists (ordered by `marker.resource.toString()`
// like upstream), and lets the default opener create + attach a controller on
// demand. The runtime layer has no Flutter view, so the created controller is a
// headless editor; `options.onMarkerControllerOpened` is the host hook that can
// show it and perform upstream's `selectionRevealType: NearTop` reveal (which
// the runtime cannot do without a view). Without a registration the hand-off
// stays host-driven (`if (otherEditor)` is false, `gotoError.ts:163`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/runtime/language_runtime_options.dart';
import 'package:semi_design_flutter/src/monaco/runtime/monaco_language_runtime.dart';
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

void main() {
  group('runtime default marker opener creates controllers on demand', () {
    test(
      'registered model opens a headless controller and keeps navigating',
      () {
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
        final Document other = Document.create('xxx\nyyy\nzzz\n');
        final MonacoEditorController a = runtime.createController(
          text: 'aaaa\nbbbb\ncccc\n',
          documentName: 'a.txt',
        );
        addTearDown(() async {
          // The runtime disposes the controller it creates (`b`); host
          // controllers like `a` stay caller-owned.
          final List<MonacoEditorController> controllers =
              List<MonacoEditorController>.of(runtime.attachedControllers);
          await runtime.dispose();
          for (final MonacoEditorController c in controllers) {
            c.dispose();
          }
        });

        final String registeredUri = runtime.registerModel(
          other,
          uri: 'inmemory://model/b.txt',
        );
        expect(registeredUri, 'inmemory://model/b.txt');
        expect(runtime.registeredModels, <Document>[other]);
        expect(runtime.uriForRegisteredModel(other), 'inmemory://model/b.txt');
        expect(runtime.bindingForModel(other), isNull);
        expect(runtime.attachedControllers, <MonacoEditorController>[a]);
        // `a` keeps the URI derived from its document name; `b`'s registration
        // URI sorts after it (`inmemory://model/a.txt` < `.../b.txt`).
        expect(runtime.uriForModel(a.model), 'inmemory://model/a.txt');

        runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
          _marker(2, 'a-2'),
        ]);
        runtime.markerService.setMarkers(other, 'test', <MarkerData>[
          _marker(3, 'b-3'),
        ]);
        a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

        MarkerCoordinate? selected = a.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(selected!.marker.message, 'a-2');
        expect(a.markersNavigationVisible, isTrue);
        expect(_messages(a.markerNavigationMarkers), <String>['a-2', 'b-3']);

        // The second move selects the registered model's marker.
        selected = a.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'b-3');
        expect(selected.model, same(other));

        // Source cleanup (`gotoError.ts:157`): popup and list are gone, the
        // cursor stays where it was.
        expect(a.markersNavigationVisible, isFalse);
        expect(a.markerNavigation, isNull);
        expect(a.markerNavigationMarkers, isEmpty);
        expect(a.primarySelection.getPosition(), const Position(2, 1));

        // The default opener "opened an editor" for the marker resource by
        // creating and attaching a controller (no Flutter view in this layer).
        expect(runtime.attachedControllers, hasLength(2));
        final MonacoEditorController b = runtime.attachedControllers.last;
        expect(b, isNot(same(a)));
        expect(b.model, same(other));
        expect(runtime.bindingForModel(other)!.controller, same(b));
        expect(runtime.uriForModel(other), 'inmemory://model/b.txt');
        expect(runtime.uriForRegisteredModel(other), isNull);
        expect(runtime.registeredModels, isEmpty); // registration -> binding
        expect(b.languageId, 'plaintext');

        // Selection collapsed onto the marker start (upstream
        // `openCodeEditor({selection: marker})`) ...
        expect(b.primarySelection.getPosition(), const Position(3, 1));
        // ... then the caller's `close()` + `navigate(next, multiFile)`
        // (`gotoError.ts:163-166`) shows the target popup.
        expect(b.markersNavigationVisible, isTrue);
        expect(b.markerNavigation!.coordinate.marker.message, 'b-3');
        expect(b.markerNavigation!.coordinate.model, same(other));
        expect(b.markerNavigation!.position, const Position(3, 1));
        // The target's multi-file list matches the source's URI-ordered list.
        expect(_messages(b.markerNavigationMarkers), <String>['a-2', 'b-3']);

        // The continuation walks back to the attached source controller.
        selected = b.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'a-2');
        expect(selected.model, same(a.model));
        expect(b.markersNavigationVisible, isFalse);
        expect(a.markersNavigationVisible, isTrue);
        expect(a.markerNavigation!.coordinate.marker.message, 'a-2');
        expect(a.primarySelection.getPosition(), const Position(2, 1));
        expect(runtime.attachedControllers, hasLength(2));

        // Wrapping to the registered model again reuses the controller created
        // the first time (`if (otherEditor)` + `MarkerController.get`).
        selected = a.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'b-3');
        expect(a.markersNavigationVisible, isFalse);
        expect(b.markersNavigationVisible, isTrue);
        expect(b.markerNavigation!.coordinate.marker.message, 'b-3');
        expect(b.primarySelection.getPosition(), const Position(3, 1));
        expect(runtime.attachedControllers, hasLength(2));
        expect(runtime.attachedControllers.last, same(b));
      },
    );

    test('the registered language drives JSON diagnostics on the created controller', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final Document other = Document.create('{\n  "a": 1\n}\n');
      final MonacoEditorController a = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\n',
        documentName: 'a.txt',
      );
      addTearDown(() async {
        final List<MonacoEditorController> controllers =
            List<MonacoEditorController>.of(runtime.attachedControllers);
        await runtime.dispose();
        for (final MonacoEditorController c in controllers) {
          c.dispose();
        }
      });
      runtime.registerModel(
        other,
        uri: 'inmemory://model/b.json',
        languageId: 'json',
      );
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(other, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      a.navigateMarker(next: true, multiFile: true); // a-2
      final MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'b-2');
      final MonacoEditorController b = runtime.attachedControllers.last;
      expect(b, isNot(same(a)));
      // The registration's language is used for the on-demand controller, so
      // the runtime binds JSON diagnostics to it on attach.
      expect(b.languageId, 'json');
      expect(runtime.bindingForModel(other)!.hasJsonDiagnostics, isTrue);
      await runtime.bindingForModel(other)!.initialJsonValidation;
      // The valid JSON document publishes no builtin:json diagnostics; host
      // markers are owner-scoped and remain.
      expect(
        runtime.markerService.markersFor(other, owner: 'builtin:json'),
        isEmpty,
      );
      expect(
        runtime.markerService.markersFor(other, owner: 'test'),
        hasLength(1),
      );
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      expect(b.primarySelection.getPosition(), const Position(2, 1));
    });

    test(
      'created controller inherits the source marker order and the host hook '
      'runs before the continuation',
      () {
        final List<String> events = <String>[];
        final List<({MonacoEditorController controller, MarkerData marker})>
        opened = <({MonacoEditorController controller, MarkerData marker})>[];
        final List<Position> callbackSelection = <Position>[];
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: MonacoLanguageRuntimeOptions(
            onMarkerControllerOpened:
                (MonacoEditorController controller, MarkerData marker) {
                  opened.add((controller: controller, marker: marker));
                  events.add('opened:${marker.message}');
                  callbackSelection.add(
                    controller.primarySelection.getPosition(),
                  );
                  // A UI host can wire its view hooks here, before the
                  // continuation's `close()` + `navigate()` run.
                  controller.onRevealMarkerInCenterIfOutsideViewport =
                      (Position position) => events.add(
                        'popup-reveal:${position.lineNumber}:'
                        '${position.column}',
                      );
                  controller.onFocusEditorAfterMarkerNavigation = () =>
                      events.add('focus');
                },
          ),
        );
        final Document other = Document.create('xxx\nyyy\nzzz\n');
        final MonacoEditorController a = runtime.createController(
          text: 'aaaa\nbbbb\ncccc\n',
          documentName: 'a.txt',
          markerNavigationOrder: MarkerSortOrder.position,
        );
        addTearDown(() async {
          final List<MonacoEditorController> controllers =
              List<MonacoEditorController>.of(runtime.attachedControllers);
          await runtime.dispose();
          for (final MonacoEditorController c in controllers) {
            c.dispose();
          }
        });
        runtime.registerModel(other, uri: 'inmemory://model/b.txt');
        runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
          _marker(2, 'a-warn', severity: MarkerSeverity.warning),
          _marker(3, 'a-err'),
        ]);
        runtime.markerService.setMarkers(other, 'test', <MarkerData>[
          _marker(2, 'b-warn', severity: MarkerSeverity.warning),
          _marker(3, 'b-err'),
        ]);
        a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

        // `problems.sortOrder: position`: warnings on line 2 sort before errors
        // on line 3, for each resource in URI order (a.txt < b.txt).
        MarkerCoordinate? selected = a.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(selected!.marker.message, 'a-warn');
        expect(_messages(a.markerNavigationMarkers), <String>[
          'a-warn',
          'a-err',
          'b-warn',
          'b-err',
        ]);
        selected = a.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'a-err');

        // Cross-resource move to b-warn: `openCodeEditor`-equivalent creates
        // the target controller and continues into it.
        selected = a.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'b-warn');
        expect(opened, hasLength(1));
        final MonacoEditorController b = opened.single.controller;
        expect(b.markerNavigationOrder, MarkerSortOrder.position);
        expect(runtime.attachedControllers, <MonacoEditorController>[a, b]);
        // The callback saw the selection already collapsed onto the marker
        // start (upstream `selection: marker`).
        expect(callbackSelection, <Position>[const Position(2, 1)]);
        // The created controller's list uses the source's sort order, so the
        // continuation selects the same marker the source selected.
        expect(_messages(b.markerNavigationMarkers), <String>[
          'a-warn',
          'a-err',
          'b-warn',
          'b-err',
        ]);
        expect(b.markerNavigation!.coordinate.marker.message, 'b-warn');
        expect(b.primarySelection.getPosition(), const Position(2, 1));
        expect(b.markersNavigationVisible, isTrue);
        expect(a.markersNavigationVisible, isFalse);

        // Callback -> target close's focus -> target popup reveal -> target
        // focus (`gotoError.ts:163-166` + `showAtMarker`).
        expect(events, <String>[
          'opened:b-warn',
          'focus',
          'popup-reveal:2:1',
          'focus',
        ]);

        // Staying inside the target does not create another controller, and
        // hopping back to the already-attached source does not call the host
        // hook again.
        selected = b.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'b-err');
        expect(b.markersNavigationVisible, isTrue);
        selected = b.navigateMarker(next: true, multiFile: true);
        expect(selected!.marker.message, 'a-warn');
        expect(selected.model, same(a.model));
        expect(b.markersNavigationVisible, isFalse);
        expect(a.markersNavigationVisible, isTrue);
        expect(opened, hasLength(1));
        expect(runtime.attachedControllers, hasLength(2));
      },
    );

    test('a controller-less model without a registration keeps the host-driven '
        'hand-off', () {
      final List<MonacoEditorController> opened = <MonacoEditorController>[];
      final Document other = Document.create('xxx\nyyy\n');
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: MonacoLanguageRuntimeOptions(
          workspaceRoot: '/work',
          uriResolver: (Document model, String? documentName) =>
              identical(model, other) ? 'file:///work/b.txt' : null,
          onMarkerControllerOpened: (
            MonacoEditorController controller,
            MarkerData marker,
          ) => opened.add(controller),
        ),
      );
      final List<Object> models = <Object>[other];
      final MonacoEditorController a = runtime.createController(
        text: 'aaaa\nbbbb\ncccc\n',
        documentName: 'a.txt',
        // Provider order [other, a] is reversed vs URI order
        // (`file:///work/a.txt` < `file:///work/b.txt`): the resolver gives
        // the linked document its resource name for ordering, but there is
        // no registration, so the default opener must not create an editor.
        markerModelsProvider: () => models,
      );
      models.add(a.model);
      addTearDown(() async {
        final List<MonacoEditorController> controllers =
            List<MonacoEditorController>.of(runtime.attachedControllers);
        await runtime.dispose();
        for (final MonacoEditorController c in controllers) {
          c.dispose();
        }
      });
      expect(runtime.uriForModel(a.model), 'file:///work/a.txt');
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(other, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      MarkerCoordinate? selected = a.navigateMarker(
        next: true,
        multiFile: true,
      );
      expect(selected!.marker.message, 'a-2');
      expect(_messages(a.markerNavigationMarkers), <String>['a-2', 'b-2']);

      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(selected.model, same(other));
      // Upstream `if (otherEditor)` is false: no controller was opened, the
      // local popup is closed, the host callback is not invoked and no
      // controller exists for `other`.
      expect(a.markersNavigationVisible, isFalse);
      expect(a.markerNavigation, isNull);
      expect(a.primarySelection.getPosition(), const Position(2, 1));
      expect(opened, isEmpty);
      expect(runtime.attachedControllers, <MonacoEditorController>[a]);
      expect(runtime.bindingForModel(other), isNull);
      expect(runtime.registeredModels, isEmpty);

      // Registering the model (the host now vouches for its resource URI and
      // language) opts into on-demand opening: the next cross-resource move
      // creates and attaches the controller and continues there.
      runtime.registerModel(other, uri: 'file:///work/b.txt');
      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'a-2');
      expect(a.markersNavigationVisible, isTrue);
      selected = a.navigateMarker(next: true, multiFile: true);
      expect(selected!.marker.message, 'b-2');
      expect(selected.model, same(other));
      expect(opened, hasLength(1));
      final MonacoEditorController b = opened.single;
      expect(runtime.attachedControllers, <MonacoEditorController>[a, b]);
      expect(runtime.uriForModel(other), 'file:///work/b.txt');
      expect(b.markersNavigationVisible, isTrue);
      expect(b.markerNavigation!.coordinate.marker.message, 'b-2');
      expect(b.primarySelection.getPosition(), const Position(2, 1));
      expect(_messages(b.markerNavigationMarkers), <String>['a-2', 'b-2']);
    });

    test('registerModel guards and resource identity across attach', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(workspaceRoot: '/work'),
      );
      final MonacoEditorController a = runtime.createController(
        text: 'aaa\n',
        documentName: 'a.txt',
      );
      final Document other = Document.create('bbb\n');
      final Document third = Document.create('ccc\n');
      addTearDown(() async {
        final List<MonacoEditorController> controllers =
            List<MonacoEditorController>.of(runtime.attachedControllers);
        await runtime.dispose();
        for (final MonacoEditorController c in controllers) {
          c.dispose();
        }
      });

      // Same guards as `attachTo`: no duplicate model / resource URI.
      expect(() => runtime.registerModel(a.model), throwsStateError);
      expect(
        runtime.registerModel(other, uri: 'file:///work/b.txt'),
        'file:///work/b.txt',
      );
      expect(
        () => runtime.registerModel(third, uri: 'file:///work/b.txt'),
        throwsStateError,
      );
      expect(
        () => runtime.registerModel(third, uri: 'FILE:///WORK/B.TXT'),
        throwsStateError,
      );

      // Re-registering the same model replaces its registration.
      expect(
        runtime.registerModel(other, uri: 'file:///work/other.txt'),
        'file:///work/other.txt',
      );
      expect(runtime.uriForRegisteredModel(other), 'file:///work/other.txt');
      expect(runtime.registeredModels, <Document>[other]);
      expect(runtime.unregisterModel(third), isFalse);
      expect(runtime.unregisterModel(other), isTrue);
      expect(runtime.unregisterModel(other), isFalse);
      expect(runtime.registeredModels, isEmpty);

      // A registered model keeps its resource URI when a controller attaches
      // to it later (the registration acts as the model-service record).
      runtime.registerModel(other, uri: 'file:///work/b.txt');
      final MonacoEditorController b = runtime.createController(model: other);
      expect(runtime.uriForModel(other), 'file:///work/b.txt');
      expect(runtime.uriForRegisteredModel(other), isNull);
      expect(runtime.registeredModels, isEmpty);
      expect(runtime.bindingForModel(other)!.controller, same(b));
      expect(() => runtime.registerModel(other), throwsStateError);

      await runtime.dispose();
      expect(
        () => runtime.registerModel(
          Document.create('x\n'),
          uri: 'file:///work/x.txt',
        ),
        throwsStateError,
      );
    });

    test('detaching an opener-created controller disposes it', () {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final Document other = Document.create('xxx\nyyy\n');
      final MonacoEditorController a = runtime.createController(
        text: 'aaa\nbbb\n',
        documentName: 'a.txt',
      );
      addTearDown(() async {
        final List<MonacoEditorController> controllers =
            List<MonacoEditorController>.of(runtime.attachedControllers);
        await runtime.dispose();
        for (final MonacoEditorController c in controllers) {
          c.dispose();
        }
      });
      runtime.registerModel(other, uri: 'inmemory://model/b.txt');
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(other, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);

      a.navigateMarker(next: true, multiFile: true); // a-2
      a.navigateMarker(next: true, multiFile: true); // b-2, creates b
      final MonacoEditorController b = runtime.attachedControllers.last;
      expect(b, isNot(same(a)));
      expect(b.markersNavigationVisible, isTrue);

      runtime.detach(b);
      expect(runtime.bindingFor(b), isNull);
      expect(runtime.attachedControllers, <MonacoEditorController>[a]);
      expect(b.markersNavigationVisible, isFalse);
      // Runtime-owned: detaching it closes the headless editor.
      expect(
        () => b.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]),
        throwsStateError,
      );
      // The host controller is only detached from the runtime, never disposed.
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      expect(a.primarySelection.getPosition(), const Position(1, 1));
    });

    test('dispose disposes only the controllers the opener created', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
      final Document other = Document.create('xxx\nyyy\n');
      final MonacoEditorController a = runtime.createController(
        text: 'aaa\nbbb\n',
        documentName: 'a.txt',
      );
      runtime.registerModel(other, uri: 'inmemory://model/b.txt');
      runtime.markerService.setMarkers(a.model, 'test', <MarkerData>[
        _marker(2, 'a-2'),
      ]);
      runtime.markerService.setMarkers(other, 'test', <MarkerData>[
        _marker(2, 'b-2'),
      ]);
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      a.navigateMarker(next: true, multiFile: true);
      a.navigateMarker(next: true, multiFile: true);
      final MonacoEditorController b = runtime.attachedControllers.last;
      expect(b, isNot(same(a)));
      addTearDown(() {
        a.dispose(); // host controller, not owned by the runtime
      });

      await runtime.dispose();
      expect(runtime.attachedControllers, isEmpty);
      expect(runtime.registeredModels, isEmpty);
      expect(
        () => b.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]),
        throwsStateError,
      );
      // The host-owned controller survives runtime disposal.
      a.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      expect(a.primarySelection.getPosition(), const Position(1, 1));
    });
  });
}
