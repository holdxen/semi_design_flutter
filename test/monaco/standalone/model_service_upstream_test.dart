// Upstream-derived tests for `MonacoModelService` / `MonacoModel`
// (MON-CORE-16).
//
// Expectations come from VS Code HEAD (`bfbf12b35b9`):
//   * `src/vs/editor/common/services/modelService.ts` — `_models` is keyed by
//     `MODEL_ID(resource) = resource.toString()`; `createModel` throws
//     `'ModelService: Cannot add model because it already exists!'` for a
//     duplicate URI; `getModel`/`getModels` expose live models;
//     `destroyModel` -> `model.dispose()`; `_onWillDispose` deletes the entry
//     and fires `onModelRemoved` (so listeners see the model already gone);
//     `_onDidChangeLanguage` fires `onModelLanguageChanged({model,
//     oldLanguageId})`; `ITextModel.setLanguage` (`tokenizationTextModelPart.ts`)
//     is a no-op when the language id is unchanged;
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts` — model events
//     (`onDidCreateModel`, `onWillDisposeModel`, `onDidChangeModelLanguage`,
//     `getModel`, `getModels`, `setModelLanguage`);
//   * real runtime probes at HEAD / Monaco 0.57: duplicate creation throws the
//     message above; `model.dispose()` removes the model and fires
//     `onWillDisposeModel` with `getModel(uri) === null`; same-language writes
//     do not emit; `isDisposed` is true after dispose.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

void main() {
  group('MonacoModelService lifecycle', () {
    test('createModel registers by URI and fires onDidCreateModel', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);
      final List<MonacoModel> created = <MonacoModel>[];
      service.addCreateListener(created.add);

      final MonacoModel model = service.createModel(
        id: 'file:///project/a.dart',
        text: 'void main() {}',
        languageId: 'dart',
      );

      expect(model.id, 'file:///project/a.dart');
      expect(model.uri, 'file:///project/a.dart');
      expect(model.languageId, 'dart');
      expect(model.document.getValue(), 'void main() {}');
      expect(service.getModel('file:///project/a.dart'), same(model));
      expect(service.models, <MonacoModel>[model]);
      expect(service.getModel('file:///project/missing.dart'), isNull);
      expect(created, <MonacoModel>[model]);
      // Upstream fires onModelAdded after the model is in `_models`, so a
      // listener can already look it up.
      final List<MonacoModel?> seenInListener = <MonacoModel?>[];
      service.addCreateListener(
        (MonacoModel m) => seenInListener.add(service.getModel(m.id)),
      );
      final MonacoModel second = service.createModel(id: 'file:///b.dart');
      expect(seenInListener, <MonacoModel?>[second]);
    });

    test('creating a model whose URI already exists throws', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);
      final MonacoModel original = service.createModel(
        id: 'file:///project/a.dart',
        text: 'original',
      );
      int created = 0;
      service.addCreateListener((MonacoModel m) => created++);

      expect(
        () => service.createModel(id: 'file:///project/a.dart', text: 'dup'),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('Cannot add model because it already exists'),
          ),
        ),
      );
      expect(service.getModel('file:///project/a.dart'), same(original));
      expect(original.document.getValue(), 'original');
      expect(service.models, hasLength(1));
      expect(created, 0);
    });

    test('removeModel disposes the model and removes it before notifying', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);
      final MonacoModel model = service.createModel(
        id: 'file:///life.txt',
        text: 'life',
      );
      final List<MonacoModel> disposed = <MonacoModel>[];
      final List<MonacoModel?> getModelDuringEvent = <MonacoModel?>[];
      final List<bool> inModelsDuringEvent = <bool>[];
      service.addWillDisposeListener((MonacoModel m) {
        disposed.add(m);
        getModelDuringEvent.add(service.getModel(m.id));
        inModelsDuringEvent.add(service.models.contains(m));
      });

      service.removeModel('file:///life.txt');

      // Upstream `_onWillDispose` deletes the map entry before firing
      // `onModelRemoved`.
      expect(disposed, <MonacoModel>[model]);
      expect(getModelDuringEvent, <MonacoModel?>[null]);
      expect(inModelsDuringEvent, <bool>[false]);
      expect(service.getModel('file:///life.txt'), isNull);
      expect(service.models, isEmpty);
      expect(model.isDisposed, isTrue);

      // Removing again is a no-op and does not fire again.
      service.removeModel('file:///life.txt');
      expect(disposed, hasLength(1));
      // Disposing the model reference directly is now a no-op as well.
      model.dispose();
      expect(disposed, hasLength(1));
    });

    test(
      'direct model.dispose() removes it, like upstream ITextModel.dispose',
      () {
        final MonacoModelService service = MonacoModelService();
        addTearDown(service.dispose);
        final MonacoModel model = service.createModel(
          id: 'file:///direct.txt',
          text: 'direct',
        );
        final List<MonacoModel> disposed = <MonacoModel>[];
        service.addWillDisposeListener(disposed.add);

        model.dispose();

        expect(disposed, <MonacoModel>[model]);
        expect(service.getModel('file:///direct.txt'), isNull);
        expect(service.models, isEmpty);
        expect(model.isDisposed, isTrue);
      },
    );

    test('a model can be recreated after disposal under the same URI', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);
      final MonacoModel first = service.createModel(
        id: 'file:///again.txt',
        text: 'first',
      );
      service.removeModel('file:///again.txt');

      final MonacoModel second = service.createModel(
        id: 'file:///again.txt',
        text: 'second',
      );

      expect(second, isNot(same(first)));
      expect(first.isDisposed, isTrue);
      expect(second.isDisposed, isFalse);
      expect(service.getModel('file:///again.txt'), same(second));
      expect(second.document.getValue(), 'second');
    });

    test('removeModel for an unknown id is a no-op', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);
      int disposed = 0;
      service.addWillDisposeListener((MonacoModel m) => disposed++);
      service.removeModel('file:///missing.txt');
      expect(disposed, 0);
      expect(service.models, isEmpty);
    });

    test('service.dispose() disposes every model and stops events', () {
      final MonacoModelService service = MonacoModelService();
      final MonacoModel a = service.createModel(id: 'file:///a.txt', text: 'a');
      final MonacoModel b = service.createModel(id: 'file:///b.txt', text: 'b');
      final List<String> disposed = <String>[];
      service.addWillDisposeListener((MonacoModel m) => disposed.add(m.id));

      service.dispose();

      expect(disposed, <String>['file:///a.txt', 'file:///b.txt']);
      expect(a.isDisposed, isTrue);
      expect(b.isDisposed, isTrue);
      expect(service.models, isEmpty);
      service.dispose();
      expect(disposed, hasLength(2));
      // Listeners were released by dispose, so later activity cannot fire.
      service.createModel(id: 'file:///c.txt', text: 'c');
      expect(disposed, hasLength(2));
    });

    test('owned documents are disposed; caller-owned documents stay alive', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);

      final MonacoModel owned = service.createModel(
        id: 'file:///owned.txt',
        text: 'owned',
      );
      int ownedEvents = 0;
      owned.document.addContentListener((DocumentContentChangedEvent e) {
        ownedEvents++;
      });
      service.removeModel('file:///owned.txt');
      // `Document.dispose` releases content listeners; the owned document was
      // disposed together with the model.
      owned.document.setValue('owned-after');
      expect(ownedEvents, 0);

      final Document externalDocument = Document.create('external');
      final MonacoModel external = service.createModel(
        id: 'file:///external.txt',
        document: externalDocument,
      );
      int externalEvents = 0;
      externalDocument.addContentListener((DocumentContentChangedEvent e) {
        externalEvents++;
      });
      service.removeModel('file:///external.txt');
      expect(external.isDisposed, isTrue);
      // The caller still owns this document and its listeners.
      externalDocument.setValue('external-after');
      expect(externalEvents, 1);
      expect(externalDocument.getValue(), 'external-after');
    });
  });

  group('MonacoModelService language binding', () {
    test(
      'setModelLanguage is a no-op for the same id and notifies on change',
      () {
        final MonacoModelService service = MonacoModelService();
        addTearDown(service.dispose);
        final List<(MonacoModel, String)> changes = <(MonacoModel, String)>[];
        service.addLanguageListener(
          (MonacoModel model, String languageId) =>
              changes.add((model, languageId)),
        );
        final MonacoModel model = service.createModel(
          id: 'file:///lang.txt',
          languageId: 'plaintext',
        );

        service.setModelLanguage(model, 'plaintext');
        expect(changes, isEmpty);
        expect(model.languageId, 'plaintext');

        service.setModelLanguage(model, 'dart');
        expect(model.languageId, 'dart');
        expect(changes, <(MonacoModel, String)>[(model, 'dart')]);

        service.setModelLanguage(model, 'dart');
        expect(changes, hasLength(1));

        // Writing the model's language directly is upstream ITextModel.setLanguage
        // and must notify the service as well.
        model.languageId = 'javascript';
        expect(model.languageId, 'javascript');
        expect(changes.last, (model, 'javascript'));
      },
    );

    test('language changes after the model is disposed do not notify', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);
      final List<String> changes = <String>[];
      service.addLanguageListener(
        (MonacoModel model, String languageId) => changes.add(languageId),
      );
      final MonacoModel model = service.createModel(
        id: 'file:///lang.txt',
        languageId: 'plaintext',
      );
      service.removeModel('file:///lang.txt');

      model.languageId = 'dart';
      expect(changes, isEmpty);
    });

    test('a model not owned by the service does not emit service events', () {
      final MonacoModelService service = MonacoModelService();
      addTearDown(service.dispose);
      final List<String> languages = <String>[];
      final List<MonacoModel> disposed = <MonacoModel>[];
      service.addLanguageListener(
        (MonacoModel model, String languageId) => languages.add(languageId),
      );
      service.addWillDisposeListener(disposed.add);

      final MonacoModel external = MonacoModel(
        id: 'file:///external.txt',
        document: Document.create('x'),
        languageId: 'plaintext',
      );
      service.setModelLanguage(external, 'dart');
      expect(external.languageId, 'dart');
      expect(languages, isEmpty);
      external.dispose();
      expect(external.isDisposed, isTrue);
      expect(disposed, isEmpty);
    });
  });
}
