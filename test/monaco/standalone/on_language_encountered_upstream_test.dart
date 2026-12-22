// Upstream-derived tests for the wave130 MON-CORE-01 gap:
// `monaco.languages.onLanguageEncountered` and the `requestBasicLanguageFeatures`
// event behind it.
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:61-96`
//     `onLanguage(languageId, callback)` subscribes to
//     `languageService.onDidRequestRichLanguageFeatures`;
//     `onLanguageEncountered(languageId, callback)` subscribes to
//     `languageService.onDidRequestBasicLanguageFeatures`. Both docs say the
//     language must be "associated for the first time with a text model";
//     the `onLanguageEncountered` doc adds "or when a language is encountered
//     during the tokenization of another language" (`:82-84`). Both dispose
//     the listener *before* invoking the callback (single-shot, never fires
//     for an id already requested). Public declarations:
//     `monaco.d.ts:6672-6683` (onLanguage at `:6676`, onLanguageEncountered
//     at `:6683`), exported on
//     `monaco.languages` at `standaloneLanguages.ts:766,768` (`:770` for
//     `getEncodedLanguageId`).
//   * `src/vs/editor/common/services/languageService.ts:20-24,133-150`
//     `onDidRequestBasicLanguageFeatures`/`onDidRequestRichLanguageFeatures`;
//     `requestBasicLanguageFeatures(languageId)` adds to
//     `_requestedBasicLanguages` and fires once per id;
//     `requestRichLanguageFeatures(languageId)` adds to
//     `_requestedRichLanguages`, then **calls `requestBasicLanguageFeatures`
//     first** (`:145`), then `TokenizationRegistry.getOrCreate(languageId)`
//     (`:148`), then fires `_onDidRequestRichLanguageFeatures`.
//   * `src/vs/editor/common/languages/language.ts:48-69`
//     interface docs: basic features are "language configuration related
//     features" (superset of `onDidRequestRichLanguageFeatures`; emitted
//     when embedded languages are encountered, e.g. JS inside Markdown, or a
//     language is associated with a text model); rich features are
//     tokenizers/providers (subset of basic features).
//   * `src/vs/editor/common/model/textModel.ts:406,2101`
//     `requestRichLanguageFeatures` on model construction and on
//     `setLanguage`; this is the model-association trigger that also requests
//     basic features upstream.
//   * `src/vs/editor/standalone/common/monarch/monarchLexer.ts:878-887`
//     and `src/vs/workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:327`
//     the embedded-language tokenization trigger:
//     `this._languageService.requestBasicLanguageFeatures(languageId)`.
//   * Upstream `Emitter.fire` (`src/vs/base/common/event.ts:1411-1431`)
//     delivers the snapshot of listeners present when fire started (a
//     listener added during the pass is not called in that pass), and
//     `standaloneLanguages.ts:90-93` removes the self-disposing listener
//     before calling back.
//
// Port notes pinned below:
//   * The port drives both events from model association (model creation,
//     `setModelLanguage`, and `createEditor` since upstream
//     `createEditor` creates a text model). Rich requests ask for basic
//     features first, so onLanguageEncountered fires before onLanguage, both
//     before `onDidCreateModel` listeners.
//   * Upstream's embedded-language tokenization trigger is NOT wired yet:
//     the port's builtin HTML tokenizer embeds CSS/JavaScript/JSON without
//     calling the language registry (no Monarch lexer / TextMate language
//     hook). `MonacoLanguageRegistry.requestBasicLanguageFeatures` is public
//     so a tokenizer can fire the same event; the tests below drive the
//     encounter through that seam where no model association exists.
//   * Explicit unregistered ids kept verbatim by the port (e.g. `dart`) are
//     encountered by the model-association path, matching the port's
//     `onLanguage` deviation; upstream `createById` would have turned an
//     unknown id into `plaintext` first.
//   * `requestBasicLanguageFeatures` accepts any id without a registration
//     check, exactly like upstream's `ILanguageService` method.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

void main() {
  late Monaco monaco;
  int nextModel = 0;

  setUp(() {
    monaco = Monaco();
    nextModel = 0;
  });

  tearDown(() {
    monaco.dispose();
  });

  MonacoModel create({String? uri, String? languageId, String text = ''}) {
    return monaco.createModel(
      id: uri ?? 'file:///model-${nextModel++}',
      text: text,
      languageId: languageId,
    );
  }

  group('onLanguageEncountered (first basic-language request)', () {
    test('fires once on the first model with that language, then detaches', () {
      final List<String> calls = <String>[];
      final MonacoSubscription subscription = monaco.languages
          .onLanguageEncountered('mylang', () => calls.add('mylang'));
      final MonacoSubscription registration = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'mylang',
          extensions: <String>['.mylang'],
        ),
      );
      // Registration itself does not request basic language features.
      expect(calls, isEmpty);

      final MonacoModel first = create(uri: 'file:///a.mylang');
      expect(first.languageId, 'mylang');
      expect(calls, <String>['mylang']);

      // Subsequent models/requests for the same language are not re-emitted.
      final MonacoModel second = create(uri: 'file:///b.mylang');
      expect(second.languageId, 'mylang');
      expect(calls, <String>['mylang']);
      // The subscription disposed itself before invoking the callback.
      subscription.dispose();
      first.dispose();
      second.dispose();
      create(uri: 'file:///c.mylang').dispose();
      expect(calls, <String>['mylang']);
      registration.dispose();
    });

    test('all listeners for the id fire once in registration order', () {
      final List<int> calls = <int>[];
      final MonacoSubscription first = monaco.languages.onLanguageEncountered(
        'multi',
        () => calls.add(1),
      );
      final MonacoSubscription second = monaco.languages.onLanguageEncountered(
        'multi',
        () => calls.add(2),
      );
      final MonacoSubscription otherLanguage = monaco.languages
          .onLanguageEncountered('other', () => calls.add(9));
      create(languageId: 'multi').dispose();
      expect(calls, <int>[1, 2]);
      create(languageId: 'multi').dispose();
      expect(calls, <int>[1, 2]);
      first.dispose();
      second.dispose();
      otherLanguage.dispose();
    });

    test('the same callback subscribed twice fires twice', () {
      int calls = 0;
      void callback() => calls += 1;
      final MonacoSubscription first = monaco.languages.onLanguageEncountered(
        'twice',
        callback,
      );
      final MonacoSubscription second = monaco.languages.onLanguageEncountered(
        'twice',
        callback,
      );
      create(languageId: 'twice').dispose();
      expect(calls, 2);
      first.dispose();
      second.dispose();
    });

    test('a subscription disposed before the request never fires', () {
      final List<int> calls = <int>[];
      final MonacoSubscription disposed = monaco.languages
          .onLanguageEncountered('pre', () => calls.add(1));
      disposed.dispose();
      final MonacoSubscription kept = monaco.languages.onLanguageEncountered(
        'pre',
        () => calls.add(2),
      );
      create(languageId: 'pre').dispose();
      expect(calls, <int>[2]);
      kept.dispose();
    });

    test(
      'subscribing after the language was already encountered never fires',
      () {
        create(languageId: 'already').dispose();
        final List<int> calls = <int>[];
        final MonacoSubscription subscription = monaco.languages
            .onLanguageEncountered('already', () => calls.add(1));
        create(languageId: 'already').dispose();
        expect(calls, isEmpty);
        subscription.dispose();
      },
    );

    test('a listener added during the pass does not fire in that pass', () {
      // Upstream `Emitter.fire` delivers the snapshot of listeners present
      // when the fire started; the request set already contains the id, so
      // the late listener never fires at all.
      final List<String> calls = <String>[];
      late MonacoSubscription lateSubscription;
      final MonacoSubscription first = monaco.languages.onLanguageEncountered(
        'during',
        () {
          calls.add('first');
          lateSubscription = monaco.languages.onLanguageEncountered(
            'during',
            () => calls.add('late'),
          );
        },
      );
      create(languageId: 'during').dispose();
      expect(calls, <String>['first']);
      lateSubscription.dispose();
      first.dispose();
    });

    test('a self-disposing callback does not break the request', () {
      int calls = 0;
      late MonacoSubscription subscription;
      subscription = monaco.languages.onLanguageEncountered('self', () {
        calls += 1;
        subscription.dispose();
      });
      create(languageId: 'self').dispose();
      expect(calls, 1);
      subscription.dispose();
      create(languageId: 'self').dispose();
      expect(calls, 1);
    });

    test('registering or disposing a language does not fire it', () {
      final List<String> calls = <String>[];
      final MonacoSubscription subscription = monaco.languages
          .onLanguageEncountered('regonly', () => calls.add('regonly'));
      final MonacoSubscription registration = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'regonly'),
      );
      expect(calls, isEmpty);
      registration.dispose();
      expect(calls, isEmpty);
      // The listener is still live and fires on the first model association.
      create(languageId: 'regonly').dispose();
      expect(calls, <String>['regonly']);
      subscription.dispose();
    });
  });

  group('onLanguageEncountered vs onLanguage and model association', () {
    test('fires before onLanguage; both before onDidCreateModel', () {
      final List<String> calls = <String>[];
      // Subscribe in both orders to show the ordering comes from the service,
      // not from listener registration order.
      final MonacoSubscription rich = monaco.languages.onLanguage(
        'order',
        () => calls.add('language'),
      );
      final MonacoSubscription encountered = monaco.languages
          .onLanguageEncountered('order', () => calls.add('encountered'));
      final MonacoSubscription created = monaco.onDidCreateModel.listen((
        MonacoModel model,
      ) {
        if (model.languageId == 'order') calls.add('model-created');
      });

      create(languageId: 'order').dispose();
      expect(calls, <String>['encountered', 'language', 'model-created']);

      // A second model for the same id re-fires neither language event; the
      // created event still fires for the model itself.
      create(languageId: 'order').dispose();
      expect(calls, <String>[
        'encountered',
        'language',
        'model-created',
        'model-created',
      ]);
      encountered.dispose();
      rich.dispose();
      created.dispose();
    });

    test('onLanguageEncountered callback runs before onLanguage callback', () {
      final List<String> calls = <String>[];
      final MonacoSubscription rich = monaco.languages.onLanguage('order2', () {
        calls.add('rich');
        expect(calls, <String>['basic', 'rich']);
      });
      final MonacoSubscription basic = monaco.languages.onLanguageEncountered(
        'order2',
        () {
          calls.add('basic');
          expect(calls, <String>['basic']);
        },
      );
      create(languageId: 'order2').dispose();
      expect(calls, <String>['basic', 'rich']);
      basic.dispose();
      rich.dispose();
    });

    test('disposing one event subscription does not cancel the other', () {
      final List<String> calls = <String>[];
      final MonacoSubscription encountered = monaco.languages
          .onLanguageEncountered('independent', () => calls.add('encountered'));
      final MonacoSubscription rich = monaco.languages.onLanguage(
        'independent',
        () => calls.add('language'),
      );
      encountered.dispose();
      create(languageId: 'independent').dispose();
      expect(calls, <String>['language']);
      rich.dispose();
    });

    test('setModelLanguage requests basic features for the new language', () {
      final List<String> calls = <String>[];
      final MonacoSubscription subscription = monaco.languages
          .onLanguageEncountered('switch-target', () => calls.add('target'));
      final MonacoModel model = create(uri: 'file:///x.txt');
      expect(model.languageId, 'plaintext');
      expect(calls, isEmpty);

      monaco.setModelLanguage(model, 'switch-target');
      expect(model.languageId, 'switch-target');
      expect(calls, <String>['target']);

      // Moving away and back does not request the language a second time, so
      // a listener added after the first request never fires.
      monaco.setModelLanguage(model, 'json');
      final List<String> late = <String>[];
      final MonacoSubscription lateSubscription = monaco.languages
          .onLanguageEncountered('switch-target', () => late.add('late'));
      monaco.setModelLanguage(model, 'switch-target');
      expect(late, isEmpty);
      lateSubscription.dispose();
      model.dispose();
      subscription.dispose();
    });

    test('a model inferred with a built-in language fires its listeners', () {
      final List<String> calls = <String>[];
      final MonacoSubscription jsonSubscription = monaco.languages
          .onLanguageEncountered('json', () => calls.add('json'));
      final MonacoSubscription plaintextSubscription = monaco.languages
          .onLanguageEncountered('plaintext', () => calls.add('plaintext'));
      create(uri: 'file:///data.json').dispose();
      expect(calls, <String>['json']);
      // The plaintext language was not requested by a `.json` model.
      expect(calls, isNot(contains('plaintext')));
      create(uri: 'file:///readme.unknown').dispose();
      expect(calls, <String>['json', 'plaintext']);
      jsonSubscription.dispose();
      plaintextSubscription.dispose();
    });

    test('createEditor requests basic features for its resolved language', () {
      final MonacoSubscription registration = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'mylang',
          mimetypes: <String>['text/x-mylang'],
        ),
      );
      final List<String> calls = <String>[];
      final MonacoSubscription mylangListener = monaco.languages
          .onLanguageEncountered('mylang', () => calls.add('mylang'));
      final MonacoSubscription plaintextListener = monaco.languages
          .onLanguageEncountered('plaintext', () => calls.add('plaintext'));
      // Upstream `createEditor` without a model creates a text model
      // (`standaloneCodeEditor.ts:473-476`), so its TextModel requests rich
      // features for the resolved language (mime mapped first), which asks
      // for basic features first.
      final MonacoEditorController first = monaco.createEditor(
        text: 'x',
        languageId: 'text/x-mylang',
      );
      expect(first.languageId, 'mylang');
      expect(calls, <String>['mylang']);
      first.dispose();
      final MonacoEditorController second = monaco.createEditor(
        text: 'y',
        languageId: 'mylang',
      );
      expect(second.languageId, 'mylang');
      expect(calls, <String>['mylang']);
      second.dispose();
      final MonacoEditorController plainEditor = monaco.createEditor(text: 'z');
      expect(plainEditor.languageId, 'plaintext');
      expect(calls, <String>['mylang', 'plaintext']);
      plainEditor.dispose();
      mylangListener.dispose();
      plaintextListener.dispose();
      registration.dispose();
    });

    test(
      'onLanguageEncountered accepts an unregistered explicit id kept verbatim',
      () {
        // Port deviation: `dart` is kept verbatim by createModel instead of
        // upstream's plaintext fallback, so its basic request carries `dart`.
        final List<String> calls = <String>[];
        final MonacoSubscription subscription = monaco.languages
            .onLanguageEncountered('dart', () => calls.add('dart'));
        create(languageId: 'dart').dispose();
        expect(calls, <String>['dart']);
        subscription.dispose();
        // The request is keyed by the actual model language id, not aliases.
        final List<String> aliasCalls = <String>[];
        final MonacoSubscription aliasSubscription = monaco.languages
            .onLanguageEncountered('JSON', () => aliasCalls.add('JSON'));
        create(uri: 'file:///data2.json').dispose();
        expect(aliasCalls, isEmpty);
        aliasSubscription.dispose();
      },
    );
  });

  group('requestBasicLanguageFeatures (embedded-encounter seam)', () {
    test('records the encounter without requesting rich features', () {
      final List<String> calls = <String>[];
      final MonacoSubscription encountered = monaco.languages
          .onLanguageEncountered('embedded', () => calls.add('encountered'));
      final MonacoSubscription rich = monaco.languages.onLanguage(
        'embedded',
        () => calls.add('rich'),
      );

      // A tokenizer reporting an embedded language (upstream
      // `monarchLexer.ts:883`) fires only the basic event.
      monaco.languages.requestBasicLanguageFeatures('embedded');
      expect(calls, <String>['encountered']);
      // Repeated basic requests are no-ops (`_requestedBasicLanguages` set).
      monaco.languages.requestBasicLanguageFeatures('embedded');
      expect(calls, <String>['encountered']);

      // A later model association requests rich features for the id, which
      // calls `requestBasicLanguageFeatures` again: already recorded, so only
      // the rich listener fires now.
      create(languageId: 'embedded').dispose();
      expect(calls, <String>['encountered', 'rich']);
      encountered.dispose();
      rich.dispose();
    });

    test('a basic request satisfies a later listener only via its id', () {
      monaco.languages.requestBasicLanguageFeatures('embedded2');
      final List<String> calls = <String>[];
      final MonacoSubscription late = monaco.languages.onLanguageEncountered(
        'embedded2',
        () => calls.add('late'),
      );
      // Rich association still fires onLanguage (rich was never requested
      // before), but the encounter is already recorded.
      final MonacoSubscription rich = monaco.languages.onLanguage(
        'embedded2',
        () => calls.add('rich'),
      );
      create(languageId: 'embedded2').dispose();
      expect(calls, <String>['rich']);
      // Direct basic requests do not re-fire either.
      monaco.languages.requestBasicLanguageFeatures('embedded2');
      expect(calls, <String>['rich']);
      late.dispose();
      rich.dispose();
    });

    test('an unregistered id is accepted without a registration check', () {
      final List<String> calls = <String>[];
      final MonacoSubscription subscription = monaco.languages
          .onLanguageEncountered('not-registered', () => calls.add('hit'));
      expect(
        monaco.languages.isRegisteredLanguageId('not-registered'),
        isFalse,
      );
      monaco.languages.requestBasicLanguageFeatures('not-registered');
      expect(calls, <String>['hit']);
      subscription.dispose();
    });

    test(
      'requestRichLanguageFeatures calls requestBasicLanguageFeatures first',
      () {
        final List<String> calls = <String>[];
        final MonacoSubscription basic = monaco.languages.onLanguageEncountered(
          'direct-rich',
          () {
            calls.add('basic');
            expect(calls, isNot(contains('rich')));
          },
        );
        final MonacoSubscription rich = monaco.languages.onLanguage(
          'direct-rich',
          () => calls.add('rich'),
        );
        // Calling the rich request directly mirrors the upstream service path
        // used by TextModel construction / setLanguage.
        monaco.languages.requestRichLanguageFeatures('direct-rich');
        expect(calls, <String>['basic', 'rich']);
        // Both requests are now recorded; repeating either is a no-op.
        monaco.languages.requestRichLanguageFeatures('direct-rich');
        monaco.languages.requestBasicLanguageFeatures('direct-rich');
        expect(calls, <String>['basic', 'rich']);
        basic.dispose();
        rich.dispose();
      },
    );
  });
}
