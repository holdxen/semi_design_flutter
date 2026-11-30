// 1:1 port of vs/editor/standalone/test/browser/standaloneServices.test.ts
// @bfbf12b (125 lines). Test-file port: the 5 InMemoryTextModelService cases
// are translated 1:1 and driven through a journaling fake resolver / model
// service that mirrors the TS truth fake's reference-counted lifecycle.
// The 1 StandaloneKeybindingService case (DOM services) is omitted.
// ---------------------------------------------------------------------------

/// 1:1: a reference to a resolved model.
class ModelRef {
  ModelRef(this.model, this.release);
  final FakeModel model;
  final void Function() release;
  bool disposed = false;
  void dispose() {
    if (disposed) return;
    disposed = true;
    release();
  }
}

/// 1:1: a fake text model with a reference-counted lifecycle.
class FakeModel {
  FakeModel(this.value, this.uri);
  final String value;
  final String uri;
  bool disposed = false;

  String getValue() => value;
  bool isDisposed() => disposed;
}

/// 1:1: injected environment (fake resolver + model service + asserts).
class StandaloneServicesTestEnvironment {
  StandaloneServicesTestEnvironment({
    required this.createSyntheticDocument,
    required this.createModelReference,
    required this.createModel,
    required this.onModelAdded,
    required this.getModel,
    required this.strictEqual,
    required this.deepStrictEqual,
    required this.assertOk,
    required this.assertRejects,
  });

  final Future<ModelRef> Function(String value) createSyntheticDocument;
  final Future<ModelRef> Function(String uri) createModelReference;
  final FakeModel Function(String value, String? uri) createModel;
  final Object Function(void Function(FakeModel) listener) onModelAdded;
  final FakeModel? Function(String uri) getModel;
  final void Function(Object? actual, Object? expected) strictEqual;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
  final void Function() assertOk;
  final Future<void> Function(Future<Object?> promise, Pattern matcher) assertRejects;
}

StandaloneServicesTestEnvironment? _environment;
void configureStandaloneServicesTest(StandaloneServicesTestEnvironment env) =>
    _environment = env;
StandaloneServicesTestEnvironment get _e => _environment!;

/// 1:1: 'owns synthetic documents until the last reference releases (creator first)'.
Future<void> caseOwnsSynthetic(bool releaseCreatorFirst) async {
  final ModelRef owner = await _e.createSyntheticDocument('shared');
  final FakeModel model = owner.model;
  final ModelRef reference = await _e.createModelReference(model.uri);
  if (releaseCreatorFirst) {
    owner.dispose();
  } else {
    reference.dispose();
  }
  _e.strictEqual(model.getValue(), 'shared');
  owner.dispose();
  reference.dispose();
  _e.strictEqual(model.isDisposed(), true);
}

/// 1:1: 'reentrant opens from onModelAdded share the creator reference'.
Future<void> caseReentrant() async {
  Future<ModelRef>? pending;
  _e.onModelAdded((FakeModel model) {
    pending = _e.createModelReference(model.uri);
  });
  await _e.createSyntheticDocument('');
  _e.assertOk();
  final ModelRef reference = await pending!;
  reference.dispose();
  _e.strictEqual(reference.model.isDisposed(), false);
}

/// 1:1: 'does not take ownership of externally created models'.
Future<void> caseExternal() async {
  final FakeModel model = _e.createModel('external', null);
  final ModelRef reference = await _e.createModelReference(model.uri);
  reference.dispose();
  _e.deepStrictEqual(
    <String, Object?>{'disposed': model.isDisposed(), 'content': model.getValue()},
    <String, Object?>{'disposed': false, 'content': 'external'},
  );
}

/// 1:1: 'releases failed acquisitions so a later open can succeed'.
Future<void> caseFailedAcquisition() async {
  await _e.assertRejects(
    _e.createModelReference('inmemory:/later'),
    'Model not found',
  );
  final FakeModel model = _e.createModel('later', 'inmemory:/later');
  final ModelRef reference = await _e.createModelReference(model.uri);
  _e.strictEqual(reference.model, model);
}

final Map<String, Future<void> Function()> _cases =
    <String, Future<void> Function()>{
  'owns synthetic documents until the last reference releases (creator first: false)':
      () => caseOwnsSynthetic(false),
  'owns synthetic documents until the last reference releases (creator first: true)':
      () => caseOwnsSynthetic(true),
  'reentrant opens from onModelAdded share the creator reference': caseReentrant,
  'does not take ownership of externally created models': caseExternal,
  'releases failed acquisitions so a later open can succeed': caseFailedAcquisition,
};

Future<void> runCase(String name) {
  final Future<void> Function()? fn = _cases[name];
  if (fn == null) throw ArgumentError('unknown case: $name');
  return fn();
}
