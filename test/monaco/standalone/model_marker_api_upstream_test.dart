// Upstream-derived tests for the standalone model/marker API surface of
// `Monaco` (MON-CORE-16).
//
// Upstream sources (VS Code HEAD `bfbf12b35b9`):
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts`:
//       - `createModel` / `getModel` / `getModels` / `setModelLanguage`;
//       - `setModelMarkers(model, owner, markers)` -> `markerService.changeOne`;
//       - `removeAllMarkers(owner)` -> `markerService.changeAll(owner, [])`
//         (owner-wide, not per model);
//       - `getModelMarkers({owner, resource, take})` -> `markerService.read`;
//       - `onDidChangeMarkers` -> `markerService.onMarkerChanged`;
//       - `onDidCreateModel` -> `modelService.onModelAdded`;
//       - `onWillDisposeModel` -> `modelService.onModelRemoved`;
//       - `onDidChangeModelLanguage` -> `modelService.onModelLanguageChanged`;
//   * `src/vs/editor/common/services/modelService.ts` for lifecycle errors and
//     event ordering (see `model_service_upstream_test.dart`);
//   * real Monaco 0.57 / HEAD runtime probes for marker values, duplicate
//     errors and event ordering.
//
// Dart shape difference accepted by MON-CORE-16 D1: `onDidChangeMarkers`
// carries the affected `MonacoModel?` (one event per resource changed by one
// operation) instead of `readonly URI[]`, and events are synchronous. The
// tests below pin the *behavior*: events fire only for real changes, identify
// the affected model when it belongs to the facade, and never duplicate.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MarkerData marker(
  String message, {
  MarkerSeverity severity = MarkerSeverity.error,
  int startLine = 1,
  int startColumn = 1,
  int endLine = 1,
  int endColumn = 2,
  String? source,
  Object? code,
  Set<MarkerTag> tags = const <MarkerTag>{},
  int? modelVersionId,
}) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: severity,
  message: message,
  source: source,
  code: code,
  tags: tags,
  modelVersionId: modelVersionId,
);

void main() {
  group('Monaco model lifecycle', () {
    test('createModel/getModel/getModels and onDidCreateModel', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final List<MonacoModel> created = <MonacoModel>[];
      final MonacoSubscription subscription = monaco.onDidCreateModel.listen(
        created.add,
      );

      final MonacoModel a = monaco.createModel(
        id: 'file:///a.dart',
        text: 'a',
        languageId: 'dart',
      );
      final MonacoModel b = monaco.createModel(id: 'file:///b.dart', text: 'b');

      expect(monaco.getModel('file:///a.dart'), same(a));
      expect(monaco.getModel('file:///b.dart'), same(b));
      expect(monaco.getModels().toList(), <MonacoModel>[a, b]);
      expect(created, <MonacoModel>[a, b]);
      expect(a.uri, 'file:///a.dart');
      expect(a.id, 'file:///a.dart');
      expect(a.document.getValue(), 'a');

      subscription.dispose();
      monaco.createModel(id: 'file:///c.dart');
      expect(created, <MonacoModel>[a, b]);
    });

    test('duplicate URI throws and leaves the existing model untouched', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel original = monaco.createModel(
        id: 'file:///a.dart',
        text: 'original',
      );
      final List<MonacoModel> created = <MonacoModel>[];
      monaco.onDidCreateModel.listen(created.add);

      expect(
        () => monaco.createModel(id: 'file:///a.dart', text: 'replacement'),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('Cannot add model because it already exists'),
          ),
        ),
      );
      expect(monaco.getModel('file:///a.dart'), same(original));
      expect(original.document.getValue(), 'original');
      expect(monaco.getModels(), hasLength(1));
      expect(created, isEmpty);
    });

    test(
      'direct model.dispose() removes it and fires onWillDisposeModel once',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel model = monaco.createModel(
          id: 'file:///life.txt',
          text: 'life',
        );
        final List<MonacoModel> disposed = <MonacoModel>[];
        final List<MonacoModel?> getModelDuringEvent = <MonacoModel?>[];
        monaco.onWillDisposeModel.listen((MonacoModel m) {
          disposed.add(m);
          getModelDuringEvent.add(monaco.getModel(m.id));
        });

        model.dispose();

        expect(disposed, <MonacoModel>[model]);
        expect(getModelDuringEvent, <MonacoModel?>[null]);
        expect(monaco.getModel('file:///life.txt'), isNull);
        expect(monaco.getModels(), isEmpty);
        expect(model.isDisposed, isTrue);

        // Disposing again does not fire again; the URI can be reused.
        model.dispose();
        expect(disposed, hasLength(1));
        final MonacoModel recreated = monaco.createModel(
          id: 'file:///life.txt',
          text: 'recreated',
        );
        expect(monaco.getModel('file:///life.txt'), same(recreated));
      },
    );

    test('disposeModel disposes the model, fires onWillDisposeModel and is idempotent', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel model = monaco.createModel(
        id: 'file:///dispose.txt',
        text: 'dispose',
      );
      final List<MonacoModel> disposed = <MonacoModel>[];
      monaco.onWillDisposeModel.listen(disposed.add);

      monaco.disposeModel(model);

      expect(disposed, <MonacoModel>[model]);
      expect(monaco.getModel('file:///dispose.txt'), isNull);
      expect(model.isDisposed, isTrue);

      monaco.disposeModel(model);
      expect(disposed, hasLength(1));
    });

    test(
      'disposeModel on a stale reference leaves the replacement model alive',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel stale = monaco.createModel(
          id: 'file:///reused.txt',
          text: 'old',
        );
        stale.dispose();
        final MonacoModel replacement = monaco.createModel(
          id: 'file:///reused.txt',
          text: 'new',
        );
        final List<MonacoModel> disposed = <MonacoModel>[];
        monaco.onWillDisposeModel.listen(disposed.add);

        monaco.disposeModel(stale);

        expect(disposed, isEmpty);
        expect(monaco.getModel('file:///reused.txt'), same(replacement));
        expect(replacement.isDisposed, isFalse);
      },
    );

    test(
      'Monaco.dispose() disposes remaining models and fires disposal events',
      () {
        final Monaco monaco = Monaco();
        final MonacoModel a = monaco.createModel(id: 'file:///a.txt');
        final MonacoModel b = monaco.createModel(id: 'file:///b.txt');
        final List<MonacoModel> disposed = <MonacoModel>[];
        monaco.onWillDisposeModel.listen(disposed.add);

        monaco.dispose();

        expect(disposed.map((MonacoModel m) => m.id), <String>[
          'file:///a.txt',
          'file:///b.txt',
        ]);
        expect(a.isDisposed, isTrue);
        expect(b.isDisposed, isTrue);
        expect(monaco.getModels(), isEmpty);
      },
    );
  });

  group('standalone language binding', () {
    test(
      'model language changes propagate to editors created for the model',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final List<(MonacoModel, String)> languageEvents =
            <(MonacoModel, String)>[];
        final MonacoSubscription subscription = monaco.onDidChangeModelLanguage
            .listen(languageEvents.add);

        final MonacoModel model = monaco.createModel(
          id: 'file:///a.dart',
          text: 'void main() {}',
          languageId: 'dart',
        );
        final MonacoEditorController controller = monaco.createEditor(
          model: model.document,
        );
        // Upstream editor creation with an existing model keeps its language.
        expect(controller.languageId, 'dart');

        monaco.setModelLanguage(model, 'dart');
        expect(languageEvents, isEmpty);

        monaco.setModelLanguage(model, 'javascript');
        expect(model.languageId, 'javascript');
        expect(controller.languageId, 'javascript');
        expect(languageEvents, <(MonacoModel, String)>[(model, 'javascript')]);

        // Direct ITextModel.setLanguage-like assignment also propagates.
        model.languageId = 'typescript';
        expect(controller.languageId, 'typescript');
        expect(languageEvents.last, (model, 'typescript'));

        subscription.dispose();
        monaco.setModelLanguage(model, 'json');
        expect(languageEvents, hasLength(2));
        expect(controller.languageId, 'json');
      },
    );

    test(
      'attachEditor follows model language changes (widget-owned controllers)',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel model = monaco.createModel(
          id: 'file:///attached.ts',
          text: 'x',
          languageId: 'typescript',
        );
        final MonacoEditorController controller = MonacoEditorController(
          model: model.document,
        );
        addTearDown(controller.dispose);
        expect(controller.languageId, 'plaintext');
        monaco.attachEditor(controller);
        expect(controller.languageId, 'typescript');

        monaco.setModelLanguage(model, 'javascript');
        expect(controller.languageId, 'javascript');
      },
    );

    test('MonacoEditorAPI exposes model/marker functions and events', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorAPI api = monaco.createMonacoEditorAPI();

      final List<MonacoModel> created = <MonacoModel>[];
      final MonacoSubscription createSub = api.onDidCreateModel.listen(
        created.add,
      );
      final MonacoModel model = api.createModel(
        id: 'api.dart',
        text: 'x',
        languageId: 'dart',
      );
      expect(created, <MonacoModel>[model]);
      expect(api.getModel('api.dart'), same(model));
      expect(api.getModels().toList(), <MonacoModel>[model]);
      createSub.dispose();

      final MonacoEditorController editor = api.create(model: model.document);
      expect(editor.languageId, 'dart');

      final List<(MonacoModel, String)> languages = <(MonacoModel, String)>[];
      final MonacoSubscription languageSub = api.onDidChangeModelLanguage
          .listen(languages.add);
      api.setModelLanguage(model, 'javascript');
      expect(editor.languageId, 'javascript');
      expect(languages, <(MonacoModel, String)>[(model, 'javascript')]);
      languageSub.dispose();

      final List<MonacoModel?> markerEvents = <MonacoModel?>[];
      final MonacoSubscription markerSub = api.onDidChangeMarkers.listen(
        markerEvents.add,
      );
      api.setModelMarkers(model, 'owner', <MarkerData>[marker('e')]);
      expect(api.getModelMarkers(model, owner: 'owner').single.message, 'e');
      expect(markerEvents, <MonacoModel?>[model]);
      api.removeAllMarkers(owner: 'owner');
      expect(api.getModelMarkers(model), isEmpty);
      expect(markerEvents, <MonacoModel?>[model, model]);
      markerSub.dispose();

      final List<MonacoModel> disposed = <MonacoModel>[];
      final MonacoSubscription disposeSub = api.onWillDisposeModel.listen(
        disposed.add,
      );
      model.dispose();
      expect(disposed, <MonacoModel>[model]);
      disposeSub.dispose();
    });
  });

  group('standalone marker API', () {
    test(
      'set/get markers with owner, severity, tags, range and take filters',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel a = monaco.createModel(id: 'file:///a.dart');
        final MonacoModel b = monaco.createModel(id: 'file:///b.dart');

        monaco.setModelMarkers(a, 'o1', <MarkerData>[
          marker(
            'e',
            severity: MarkerSeverity.error,
            startLine: 2,
            startColumn: 3,
            endLine: 2,
            endColumn: 5,
            source: 'me',
            code: '0',
            tags: <MarkerTag>{MarkerTag.unnecessary, MarkerTag.deprecated},
            modelVersionId: 42,
          ),
          marker(
            'w',
            severity: MarkerSeverity.warning,
            startLine: 0,
            startColumn: 0,
            endLine: 0,
            endColumn: 0,
          ),
          // Empty message is dropped by upstream `_toMarker`, but the non-empty
          // input still counts as a change.
          marker(''),
        ]);
        monaco.setModelMarkers(a, 'o2', <MarkerData>[
          marker('hint', severity: MarkerSeverity.hint),
        ]);
        monaco.setModelMarkers(b, 'o1', <MarkerData>[
          marker('b', severity: MarkerSeverity.error),
        ]);

        // Owner insertion order for resource a: o1 then o2.
        final List<MarkerData> allA = monaco.getModelMarkers(a);
        expect(allA.map((MarkerData m) => m.message).toList(), <String>[
          'e',
          'w',
          'hint',
        ]);
        expect(
          monaco
              .getModelMarkers(a, owner: 'o1')
              .map((MarkerData m) => m.message),
          <String>['e', 'w'],
        );
        final MarkerData e = monaco
            .getModelMarkers(a, owner: 'o1')
            .firstWhere((MarkerData m) => m.message == 'e');
        expect(e.range, Range(2, 3, 2, 5));
        expect(e.source, 'me');
        expect(e.code, '0');
        expect(e.tags, <MarkerTag>{
          MarkerTag.unnecessary,
          MarkerTag.deprecated,
        });
        expect(e.modelVersionId, 42);

        // Upstream `_toMarker` range clamp for the second marker.
        final MarkerData w = monaco
            .getModelMarkers(a, owner: 'o1')
            .firstWhere((MarkerData m) => m.message == 'w');
        expect(w.range, Range(1, 1, 1, 1));

        expect(
          monaco
              .getModelMarkers(a, severity: MarkerSeverity.error)
              .map((MarkerData m) => m.message),
          <String>['e'],
        );
        expect(
          monaco
              .getModelMarkers(
                a,
                severities: <MarkerSeverity>{
                  MarkerSeverity.error,
                  MarkerSeverity.warning,
                },
              )
              .map((MarkerData m) => m.message),
          <String>['e', 'w'],
        );
        expect(
          monaco.getModelMarkers(a, take: 1).map((MarkerData m) => m.message),
          <String>['e'],
        );

        // Other resources keep their own markers.
        expect(
          monaco.getModelMarkers(b).map((MarkerData m) => m.message),
          <String>['b'],
        );
      },
    );

    test('removeAllMarkers scopes by owner and model like upstream', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel a = monaco.createModel(id: 'file:///a.dart');
      final MonacoModel b = monaco.createModel(id: 'file:///b.dart');
      monaco.setModelMarkers(a, 'o1', <MarkerData>[marker('a1')]);
      monaco.setModelMarkers(a, 'o2', <MarkerData>[marker('a2')]);
      monaco.setModelMarkers(b, 'o1', <MarkerData>[marker('b1')]);
      monaco.setModelMarkers(b, 'o2', <MarkerData>[marker('b2')]);

      monaco.removeAllMarkers(model: a, owner: 'o1');
      expect(monaco.getModelMarkers(a, owner: 'o1'), isEmpty);
      expect(monaco.getModelMarkers(a, owner: 'o2'), hasLength(1));
      expect(monaco.getModelMarkers(b, owner: 'o1'), hasLength(1));

      // Upstream `removeAllMarkers(owner)` clears that owner everywhere.
      monaco.removeAllMarkers(owner: 'o1');
      expect(monaco.getModelMarkers(a, owner: 'o1'), isEmpty);
      expect(monaco.getModelMarkers(b, owner: 'o1'), isEmpty);
      expect(monaco.getModelMarkers(a, owner: 'o2'), hasLength(1));
      expect(monaco.getModelMarkers(b, owner: 'o2'), hasLength(1));

      // Closing one model clears only that model.
      monaco.removeAllMarkers(model: a);
      expect(monaco.getModelMarkers(a), isEmpty);
      expect(monaco.getModelMarkers(b), hasLength(1));

      // No arguments clears everything.
      monaco.removeAllMarkers();
      expect(monaco.getModelMarkers(b), isEmpty);
    });

    test('onDidChangeMarkers fires once per actual change with affected models', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel a = monaco.createModel(id: 'file:///a.dart');
      final MonacoModel b = monaco.createModel(id: 'file:///b.dart');
      final List<MonacoModel?> events = <MonacoModel?>[];
      final MonacoSubscription subscription = monaco.onDidChangeMarkers.listen(
        events.add,
      );

      monaco.setModelMarkers(a, 'o1', <MarkerData>[marker('a')]);
      expect(events, <MonacoModel?>[a]);

      // Replacing one owner's markers is one event, not one per owner/listener.
      monaco.setModelMarkers(a, 'o1', <MarkerData>[marker('a'), marker('a2')]);
      expect(events, <MonacoModel?>[a, a]);

      monaco.setModelMarkers(a, 'o2', <MarkerData>[marker('hint')]);
      expect(events, <MonacoModel?>[a, a, a]);

      // Clearing an owner that has no markers is silence.
      monaco.setModelMarkers(a, 'o1', const <MarkerData>[]);
      expect(events, <MonacoModel?>[a, a, a, a]);
      monaco.setModelMarkers(a, 'o1', const <MarkerData>[]);
      expect(events, hasLength(4));

      // Cross-resource owner clear: one event per affected model, in owner
      // resource insertion order.
      monaco.setModelMarkers(b, 'o2', <MarkerData>[marker('b')]);
      events.clear();
      monaco.removeAllMarkers(owner: 'o2');
      expect(events, <MonacoModel?>[a, b]);

      // Repeating the owner clear emits nothing.
      monaco.removeAllMarkers(owner: 'o2');
      expect(events, hasLength(2));

      subscription.dispose();
      monaco.setModelMarkers(a, 'o3', <MarkerData>[marker('after')]);
      expect(events, hasLength(2));
    });

    test('direct MarkerService writes map resources back to models', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel a = monaco.createModel(id: 'file:///a.dart');
      final List<MonacoModel?> events = <MonacoModel?>[];
      monaco.onDidChangeMarkers.listen(events.add);

      // Resource identity is `MonacoModel.document` (the same key
      // `Monaco.setModelMarkers` and the LSP binding use).
      monaco.markers.setMarkers(a.document, 'host', <MarkerData>[
        marker('doc'),
      ]);
      expect(events.last, a);
      expect(
        monaco
            .getModelMarkers(a, owner: 'host')
            .map((MarkerData m) => m.message),
        <String>['doc'],
      );

      // Non-document keys are distinct resources; their events cannot be
      // attributed to a model, so they report null.
      monaco.markers.setMarkers(a, 'host', <MarkerData>[marker('model')]);
      expect(events.last, isNull);
      monaco.markers.setMarkers(a.uri, 'host', <MarkerData>[marker('uri')]);
      expect(events.last, isNull);
      final Document orphan = Document.create('orphan');
      monaco.markers.setMarkers(orphan, 'host', <MarkerData>[marker('orphan')]);
      expect(events.last, isNull);

      // The model-keyed resource still only has its document-keyed markers.
      expect(
        monaco
            .getModelMarkers(a, owner: 'host')
            .map((MarkerData m) => m.message),
        <String>['doc'],
      );
      expect(
        monaco.getModelMarkers(a, owner: 'host').first.range,
        Range(1, 1, 1, 2),
      );
    });

    test('disposeModel clears that model markers and reports the model', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel a = monaco.createModel(id: 'file:///a.dart');
      final MonacoModel b = monaco.createModel(id: 'file:///b.dart');
      monaco.setModelMarkers(a, 'o1', <MarkerData>[marker('a')]);
      monaco.setModelMarkers(b, 'o1', <MarkerData>[marker('b')]);
      final List<MonacoModel?> events = <MonacoModel?>[];
      monaco.onDidChangeMarkers.listen(events.add);

      monaco.disposeModel(a);

      expect(monaco.getModelMarkers(a), isEmpty);
      expect(monaco.getModelMarkers(b, owner: 'o1'), hasLength(1));
      expect(events, <MonacoModel?>[a]);
      expect(monaco.getModel(a.id), isNull);
    });
  });
}
