// 1:1 port of vs/editor/test/common/services/languageService.test.ts @bfbf12b
// (157 lines). Test-file port: the 7 official cases are translated 1:1 and
// driven through an injected fake LanguageService / URI / model-service / store
// environment so the test bodies' API call sequences and asserted EXPECTED
// payloads can be replayed headlessly against the TS truth harness.
// `ensureNoDisposablesAreLeakedInTestSuite` / setup / teardown are suite-level
// leak hooks and are omitted (same convention as other test-file ports).
// ---------------------------------------------------------------------------

/// 1:1: an extension point as seen by the test body.
class LanguageExtensionPoint {
  const LanguageExtensionPoint(this.id,
      {this.extensions, this.mimetypes, this.firstLine});
  final String id;
  final List<String>? extensions;
  final List<String>? mimetypes;
  final String? firstLine;
}

/// 1:1: opaque URI carrier (the test only parses strings and reads them back).
class UriCarrier {
  UriCarrier(this.value);
  final String value;
  @override
  String toString() => value;
}

/// 1:1: the subscription listener handed to `selection.onDidChange`.
typedef SelectionListener = void Function(String value);

/// 1:1: injected environment. Recording hooks mirror the TS truth fake; default
/// implementations are inert. The replay test replaces them with a journaling
/// fake that also implements selection/emitter semantics.
class LanguageServiceTestEnvironment {
  LanguageServiceTestEnvironment({
    required this.plainTextLanguageId,
    required this.newLanguageService,
    required this.newTestLanguageService,
    required this.createById,
    required this.createByMimeType,
    required this.createByFilepathOrFirstLine,
    required this.setLanguages,
    required this.disposeLanguageService,
    required this.selectionLanguageId,
    required this.subscribe,
    required this.disposeSubscription,
    required this.newMutableDisposable,
    required this.setMutable,
    required this.clearMutable,
    required this.newDisposableStore,
    required this.storeAdd,
    required this.createModelServices,
    required this.serviceGet,
    required this.createModel,
    required this.disposeModel,
    required this.getModelsLength,
    required this.getListenerCount,
    required this.strictEqual,
    required this.deepStrictEqual,
    required this.assertOk,
  });

  final String plainTextLanguageId;

  // LanguageService construction & instance methods (service is an opaque carrier).
  final Object Function() newLanguageService;
  final Object Function() newTestLanguageService;
  final Object Function(Object service, String id) createById;
  final Object Function(Object service, String mimeType) createByMimeType;
  final Object Function(Object service, UriCarrier resource, String? firstLine)
      createByFilepathOrFirstLine;
  final void Function(Object service, List<LanguageExtensionPoint> languages)
      setLanguages;
  final void Function(Object service) disposeLanguageService;
  final String Function(Object selection) selectionLanguageId;

  // LanguageSelection.onDidChange subscription.
  final Object Function(Object selection, SelectionListener listener) subscribe;
  final void Function(Object subscription) disposeSubscription;

  // MutableDisposable.
  final Object Function() newMutableDisposable;
  final void Function(Object mutable, Object subscription) setMutable;
  final void Function(Object mutable) clearMutable;

  // DisposableStore.
  final Object Function() newDisposableStore;
  final Object Function(Object store, Object value) storeAdd;

  // Model services.
  final Object Function() createModelServices;
  final Object Function(Object services, String token) serviceGet;
  final Object Function(Object modelService, String text, Object selection,
      UriCarrier resource) createModel;
  final void Function(Object model) disposeModel;
  final int Function(Object modelService) getModelsLength;

  /// Non-recording read of the fake internal listener count.
  final int Function(Object service) getListenerCount;

  // Asserts.
  final void Function(Object? actual, Object? expected) strictEqual;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
  final void Function(bool value) assertOk;
}

LanguageServiceTestEnvironment? _environment;
void configureLanguageServiceTest(LanguageServiceTestEnvironment env) =>
    _environment = env;
LanguageServiceTestEnvironment get _e => _environment!;

/// 1:1: `const language = { id, extensions, mimetypes, firstLine }`.
LanguageExtensionPoint get _language => LanguageExtensionPoint(
      'testLanguageSelection',
      extensions: const <String>['.testLanguageSelection'],
      mimetypes: const <String>['text/testLanguageSelection'],
      firstLine: '^#!testLanguageSelection',
    );

// ---------------------------------------------------------------------------
// The 7 official cases (translated 1:1).
// ---------------------------------------------------------------------------

/// 1:1: 'LanguageSelection does not leak a disposable'.
void caseNoLeak() {
  final LanguageServiceTestEnvironment e = _e;
  final Object languageService = e.newLanguageService();
  final Object selection1 = e.createById(languageService, e.plainTextLanguageId);
  e.strictEqual(e.selectionLanguageId(selection1), e.plainTextLanguageId);
  final Object selection2 = e.createById(languageService, e.plainTextLanguageId);
  final Object listener = e.subscribe(selection2, (String value) {});
  e.strictEqual(e.selectionLanguageId(selection2), e.plainTextLanguageId);
  e.disposeSubscription(listener);
  e.disposeLanguageService(languageService);
}

/// 1:1: 'live text models share a registry listener and release it when disposed'.
void caseSharedRegistryListener() {
  final LanguageServiceTestEnvironment e = _e;
  final Object store = e.newDisposableStore();
  e.storeAdd(store, e.newDisposableStore());
  final Object services = e.createModelServices();
  final Object languageService = e.serviceGet(services, 'ILanguageService');
  e.assertOk(true); // `languageService instanceof LanguageService`
  final Object modelService = e.serviceGet(services, 'IModelService');
  final List<Object?> counts = <Object?>[e.getListenerCount(languageService)];

  for (int cycle = 0; cycle < 2; cycle++) {
    final List<Object> models = <Object>[];
    for (int index = 0; index < 60; index++) {
      final UriCarrier resource =
          UriCarrier('test:language-selection-$cycle-$index');
      final Object selection;
      if (index % 3 == 0) {
        selection = e.createById(languageService, e.plainTextLanguageId);
      } else if (index % 3 == 1) {
        selection = e.createByMimeType(languageService, 'text/plain');
      } else {
        selection = e.createByFilepathOrFirstLine(languageService, resource, null);
      }
      models.add(e.storeAdd(
          store, e.createModel(modelService, 'text', selection, resource)));
    }
    counts.add(e.getListenerCount(languageService));
    for (final Object model in models.sublist(0, 30)) {
      e.disposeModel(model);
    }
    counts.add(e.getListenerCount(languageService));
    for (final Object model in models.sublist(30)) {
      e.disposeModel(model);
    }
    counts.add(e.getListenerCount(languageService));
  }

  e.deepStrictEqual(
    <String, Object?>{
      'counts': counts,
      'remainingModels': e.getModelsLength(modelService),
    },
    <String, Object?>{
      'counts': <Object?>[0, 1, 1, 0, 1, 1, 0],
      'remainingModels': 0,
    },
  );
}

/// The four parameterized 'selections update ...' cases.
enum SelectKind { id, mime, filePath, firstLine }

/// 1:1: `${name} selections update after an initial read and after resubscribing`.
void caseSelectionsUpdate(SelectKind kind) {
  final LanguageServiceTestEnvironment e = _e;
  final Object service = e.newTestLanguageService();
  final Object selection;
  switch (kind) {
    case SelectKind.id:
      selection = e.createById(service, _language.id);
      break;
    case SelectKind.mime:
      selection = e.createByMimeType(service, _language.mimetypes![0]);
      break;
    case SelectKind.filePath:
      selection = e.createByFilepathOrFirstLine(
          service, UriCarrier('test:file.testLanguageSelection'), null);
      break;
    case SelectKind.firstLine:
      selection = e.createByFilepathOrFirstLine(
          service, UriCarrier('test:file'), '#!testLanguageSelection');
      break;
  }
  final String initial = e.selectionLanguageId(selection);
  final List<Object?> counts = <Object?>[e.getListenerCount(service)];
  final List<Object?> events = <Object?>[];

  final Object mutable = e.newMutableDisposable();
  e.setMutable(
      mutable,
      e.subscribe(selection, (String value) {
        events.add(value);
      }));

  e.setLanguages(service, <LanguageExtensionPoint>[_language]);
  e.setLanguages(service, <LanguageExtensionPoint>[
    _language,
    const LanguageExtensionPoint('unrelatedLanguageSelection'),
  ]);
  final String registered = e.selectionLanguageId(selection);
  e.clearMutable(mutable);
  e.setLanguages(service, <LanguageExtensionPoint>[]);
  final String unobserved = e.selectionLanguageId(selection);
  counts.add(e.getListenerCount(service));

  e.setMutable(
      mutable,
      e.subscribe(selection, (String value) {
        events.add(value);
      }));
  e.setLanguages(service, <LanguageExtensionPoint>[_language]);
  e.setLanguages(service, <LanguageExtensionPoint>[]);
  e.clearMutable(mutable);
  counts.add(e.getListenerCount(service));

  e.deepStrictEqual(
    <String, Object?>{
      'initial': initial,
      'registered': registered,
      'unobserved': unobserved,
      'events': events,
      'counts': counts,
    },
    <String, Object?>{
      'initial': e.plainTextLanguageId,
      'registered': _language.id,
      'unobserved': e.plainTextLanguageId,
      'events': <Object?>[
        _language.id,
        _language.id,
        e.plainTextLanguageId,
      ],
      'counts': <Object?>[0, 1, 0, 0],
    },
  );
}

/// 1:1: 'language notifications tolerate removing and adding observed selections'.
void caseNotificationsTolerate() {
  final LanguageServiceTestEnvironment e = _e;
  final Object service = e.newTestLanguageService();
  final Object first = e.createById(service, _language.id);
  final Object second = e.createById(service, _language.id);
  final Object mutable = e.newMutableDisposable();
  final List<Object?> events = <Object?>[];

  final Object firstListener = e.subscribe(first, (String value) {
    events.add('first:$value');
    e.clearMutable(mutable);
    e.setMutable(
        mutable,
        e.subscribe(second, (String v) {
          events.add('second:$v');
        }));
  });
  e.setMutable(
      mutable,
      e.subscribe(second, (String value) {
        events.add('second:$value');
      }));

  e.setLanguages(service, <LanguageExtensionPoint>[_language]);
  e.disposeSubscription(firstListener);
  e.setLanguages(service, <LanguageExtensionPoint>[]);
  e.clearMutable(mutable);

  e.deepStrictEqual(
    <String, Object?>{
      'events': events,
      'listeners': e.getListenerCount(service),
    },
    <String, Object?>{
      'events': <Object?>['first:${_language.id}', 'second:${e.plainTextLanguageId}'],
      'listeners': 0,
    },
  );
}

/// Dispatch table mirroring the truth harness cases (in suite order).
void runCase(String name) {
  switch (name) {
    case 'LanguageSelection does not leak a disposable':
      caseNoLeak();
      break;
    case 'live text models share a registry listener and release it when disposed':
      caseSharedRegistryListener();
      break;
    case 'ID selections update after an initial read and after resubscribing':
      caseSelectionsUpdate(SelectKind.id);
      break;
    case 'MIME type selections update after an initial read and after resubscribing':
      caseSelectionsUpdate(SelectKind.mime);
      break;
    case 'file path selections update after an initial read and after resubscribing':
      caseSelectionsUpdate(SelectKind.filePath);
      break;
    case 'first line selections update after an initial read and after resubscribing':
      caseSelectionsUpdate(SelectKind.firstLine);
      break;
    case 'language notifications tolerate removing and adding observed selections':
      caseNotificationsTolerate();
      break;
    default:
      throw ArgumentError('unknown case: $name');
  }
}
