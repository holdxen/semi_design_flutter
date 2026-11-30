// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/contrib/suggest/test/browser/
// wordDistance.test.ts @bfbf12b (batch850, record-replay).
// Do not edit by hand - regenerate with tool/ts2dart/_gen_batch850.py.
//
// The official test body was executed against the REAL TypeScript
// `EditorWorkerService` (the test's own subclass), the REAL `EditorWorker`,
// the REAL `WordDistance` and a REAL `TextModel`; only the editor, the
// `createCodeEditorServices` / `instantiateTextModel` helpers and
// `CompletionItem` were replaced by minimal shims. Every official
// `assert.ok` ran for real, and the observed calls/results were recorded.
//
// This file re-creates the official fixture 1:1 (model with languageId
// 'bracketMode' + registered brackets, editor options `suggest.localityBonus`,
// position (2,2), the `EditorWorkerService` subclass that synchronises a real
// `EditorWorker` and overrides `computeWordRanges`), then drives the REAL
// ported `EditorWorkerService` + `EditorWorker` + `WordDistance` + `TextModel`
// + `BracketSelectionRangeProvider`.
//
// Dart adaptation: `WordDistance`'s default bracket provider adapts the real
// `TextModel` to the ported smart-select carrier interfaces (Dart has no
// structural typing); see wordDistance.dart. No expectation is hard-coded
// below: setup values, call sequences/results and assertion booleans all come
// from `_truthJson`.
//
// Dependency fix required by the real bracket-pair path: `TextModel` subscribed
// to the bracket-pair colorization event with a zero-argument closure, while
// Dart's `Emitter` delivers the event value. The closure now takes the unused
// argument (`(Object? _)`) - a signature-only change with no semantic effect.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/browser/services/editor_worker_service.dart'
    show EditorWorkerService;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange;
import 'package:semi_design_flutter/src/monaco/editor/common/core/word_helper.dart'
    show DEFAULT_WORD_REGEXP;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/model/mirror_text_model.dart'
    show IModelChangedEvent, IModelContentChange;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/services/editor_web_worker.dart'
    show EditorWorker;
import 'package:semi_design_flutter/src/monaco/editor/common/services/language_features_service.dart'
    show LanguageFeaturesService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/model.dart'
    show IModelServiceType, ITextModelForModelService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/text_model_sync/text_model_sync.protocol.dart'
    show RawModelData;
import 'package:semi_design_flutter/src/monaco/editor/common/services/text_resource_configuration.dart'
    show ITextResourceConfigurationServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/word_distance.dart'
    show WordDistance;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/log/common/log.dart'
    show NullLogService;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

// ===========================================================================
// Recorded truth (tool/ts2dart/_batch850_truth.cjs).
// ===========================================================================
const String _truthJson = r'''{"source":"wordDistance.test.ts","cases":[["suggest, word distance > Suggest locality bonus can boost current word #90515",{"setup":{"text":"function abc(aa, ab){\na\n}","languageId":"bracketMode","uri":"test:/some.path","position":[2,2],"options":{"suggest":{"localityBonus":true}},"syncCalls":[{"call":"EditorWorker.$acceptNewModel","args":{"url":"test:/some.path","lines":["function abc(aa, ab){","a","}"],"EOL":"\n","versionId":1}}]},"calls":[{"call":"canComputeWordRanges","args":{"uri":"test:/some.path"},"result":true},{"call":"EditorWorker.$computeWordRanges","args":{"modelUrl":"test:/some.path","range":"[1,22 -> 3,1]","wordDef":"(-?\\d*\\.\\d\\w*)|([^\\`\\~\\!\\@\\#\\$\\%\\^\\&\\*\\(\\)\\-\\=\\+\\[\\{\\]\\}\\\\\\|\\;\\:\\'\\\"\\,\\.\\<\\>\\/\\?\\s]+)","wordDefFlags":"g"},"result":[["a",["[2,1 -> 2,2]"]],["aa",["[1,14 -> 1,16]"]],["ab",["[1,18 -> 1,20]"]],["abc",["[1,10 -> 1,13]"]],["function",["[1,1 -> 1,9]"]]]},{"call":"WordDistance.create","args":{"localityBonus":true,"hasModel":true,"uri":"test:/some.path","position":[2,2]},"result":"computed"},{"call":"distance","args":{"anchor":[2,2],"label":"a","kind":0},"result":2097152},{"call":"distance","args":{"anchor":[2,2],"label":"aa","kind":0},"result":4},{"call":"distance","args":{"anchor":[2,2],"label":"ab","kind":0},"result":4}],"asserts":[{"type":"ok","value":true},{"type":"ok","value":true}]}]]}''';
final Map<String, Object?> _truth =
    (jsonDecode(_truthJson) as Map).cast<String, Object?>();

void main() {
  for (final Object? rawCase in (_truth['cases'] as List)) {
    final List<Object?> entry = rawCase as List<Object?>;
    final String name = entry[0] as String;
    final Map<String, Object?> data =
        (entry[1] as Map).cast<String, Object?>();
    test(name, () => _runCase(data));
  }
}

void _runCase(Map<String, Object?> data) async {
  final Map<String, Object?> setup =
      (data['setup'] as Map).cast<String, Object?>();
  final List<Object?> calls = (data['calls'] as List).cast<Object?>();
  final List<Object?> asserts = (data['asserts'] as List).cast<Object?>();

  final String text = setup['text'] as String;
  final String languageId = setup['languageId'] as String;
  final String uriString = setup['uri'] as String;
  final List<Object?> position = (setup['position'] as List).cast<Object?>();
  final Map<String, Object?> options =
      (setup['options'] as Map).cast<String, Object?>();
  final Map<String, Object?> suggestOptions =
      (options['suggest'] as Map).cast<String, Object?>();

  final TextModel model = _createTextModel(text, languageId, uriString);
  final _FakeEditor editor = _FakeEditor(model);
  editor.updateOptions(<String, Object?>{
    'suggest': <String, Object?>{
      'localityBonus': suggestOptions['localityBonus'],
    },
  });
  editor.setPosition(
      Position(_intOf(position[0]), _intOf(position[1])));

  // ---- setup metadata must match the recorded fixture. --------------------
  _expectEqual(model.getValue(), text, 'model text');
  _expectEqual(model.getLanguageId(), languageId, 'model languageId');
  _expectEqual(model.uri.toString(), uriString, 'model uri');
  _expectEqual(editor.getPosition()!.lineNumber, _intOf(position[0]),
      'editor position line');
  _expectEqual(editor.getPosition()!.column, _intOf(position[1]),
      'editor position column');
  _expectEqual(editor.localityBonus, suggestOptions['localityBonus'],
      'editor suggest.localityBonus');

  final _TestEditorWorkerService service =
      _TestEditorWorkerService(model);

  // ---- WordDistance.create (real ported implementation). -----------------
  final WordDistance distance = await WordDistance.create(service, editor);

  final Map<String, Object?> createCall = _callOf(calls, 'WordDistance.create');
  final String expectedCreate = createCall['result'] as String;
  final String actualCreate =
      identical(distance, WordDistance.None) ? 'none' : 'computed';
  final Map<String, Object?> createArgs =
      (createCall['args'] as Map).cast<String, Object?>();
  _expectEqual(actualCreate, expectedCreate, 'WordDistance.create result');
  _expectEqual(editor.localityBonus, createArgs['localityBonus'],
      'create localityBonus arg');
  _expectEqual(model.uri.toString(), createArgs['uri'], 'create uri arg');
  _expectEqual(jsonEncode(<Object?>[
    editor.getPosition()!.lineNumber,
    editor.getPosition()!.column,
  ]), jsonEncode(createArgs['position']), 'create position arg');

  // ---- service calls observed during create (worker really executed). ----
  final List<Object?> expectedServiceCalls = calls.where((Object? raw) {
    final Map<String, Object?> c = (raw as Map).cast<String, Object?>();
    return c['call'] == 'canComputeWordRanges' ||
        c['call'] == 'EditorWorker.\$computeWordRanges';
  }).toList();
  _expectEqual(jsonEncode(service.recordedCalls),
      jsonEncode(expectedServiceCalls), 'service calls');

  // ---- distance calls (values must come from the real implementation). ---
  final List<Object?> distanceCalls = calls
      .where((Object? c) => (c as Map)['call'] == 'distance')
      .toList();
  final List<int> distances = <int>[];
  for (final Object? rawCall in distanceCalls) {
    final Map<String, Object?> call = (rawCall as Map).cast<String, Object?>();
    final Map<String, Object?> args =
        (call['args'] as Map).cast<String, Object?>();
    final List<Object?> anchor = (args['anchor'] as List).cast<Object?>();
    final _Completion completion = _Completion(
        args['label'] as String, _intOf(args['kind']));
    final int actual = distance.distance(
        Position(_intOf(anchor[0]), _intOf(anchor[1])), completion);
    _expectEqual(actual, call['result'], 'distance ${args['label']}');
    distances.add(actual);
  }

  // ---- official assertion results. ---------------------------------------
  _expectEqual(distances.length, 3, 'distance call count');
  _expectEqual(asserts.length, 2, 'assert count');
  final List<bool> computedAsserts = <bool>[
    distances[0] > distances[1], // assert.ok(d1 > d2)
    distances[1] == distances[2], // assert.ok(d2 === d3)
  ];
  for (int i = 0; i < asserts.length; i++) {
    final Map<String, Object?> a = (asserts[i] as Map).cast<String, Object?>();
    _expectEqual(a['type'], 'ok', 'assert#$i type');
    _expectEqual(computedAsserts[i], a['value'], 'assert#$i value');
  }

  service.dispose();
  model.dispose();
}

Map<String, Object?> _callOf(List<Object?> calls, String name) {
  for (final Object? c in calls) {
    final Map<String, Object?> call = (c as Map).cast<String, Object?>();
    if (call['call'] == name) {
      return call;
    }
  }
  fail('missing recorded call: $name');
}

void _expectEqual(Object? actual, Object? expected, String step) {
  final String a = jsonEncode(actual);
  final String e = jsonEncode(expected);
  if (a != e) {
    fail('mismatch at $step:\n  expected: $e\n  actual:   $a');
  }
}

int _intOf(Object? v) => (v as num).toInt();

String _rangeNorm(IRange r) =>
    '[${r.startLineNumber},${r.startColumn} -> '
    '${r.endLineNumber},${r.endColumn}]';

List<Object?> _wordRangesNorm(Map<String, List<IRange>>? m) {
  if (m == null) {
    return <Object?>[];
  }
  final List<String> keys = m.keys.toList()..sort();
  return keys
      .map<Object?>((String k) =>
          <Object?>[k, m[k]!.map<Object?>((IRange r) => _rangeNorm(r)).toList()])
      .toList();
}

// ===========================================================================
// Official fixture, reproduced 1:1.
// ===========================================================================

/// The test's `class extends EditorWorkerService` subclass: a real
/// `EditorWorker` synchronised with the model, and `computeWordRanges`
/// overridden to call `EditorWorker.$computeWordRanges` with
/// `DEFAULT_WORD_REGEXP.source/flags` (`flags === 'g'`).
class _TestEditorWorkerService extends EditorWorkerService {
  _TestEditorWorkerService(TextModel model)
      : super(
          _ModelService(model),
          _ConfigurationService(),
          NullLogService(),
          _languageConfigurationServiceForTest,
          LanguageFeaturesService(),
          null,
        ) {
    _worker.$acceptNewModel(RawModelData(
      url: model.uri.toString(),
      lines: model.getLinesContent(),
      EOL: model.getEOL(),
      versionId: model.getVersionId(),
    ));
    model.onDidChangeContent((Map<String, dynamic> e) {
      _worker.$acceptModelChanged(
          model.uri.toString(), _ModelChangedEventFromMap(e));
    });
  }

  late final EditorWorker _worker = EditorWorker();

  final List<Object?> recordedCalls = <Object?>[];

  @override
  bool canComputeWordRanges(URI resource) {
    final bool result = super.canComputeWordRanges(resource);
    recordedCalls.add(<String, Object?>{
      'call': 'canComputeWordRanges',
      'args': <String, Object?>{'uri': resource.toString()},
      'result': result,
    });
    return result;
  }

  @override
  Future<Map<String, List<IRange>>?> computeWordRanges(
      URI resource, IRange range) async {
    final Map<String, List<IRange>> result = await _worker.$computeWordRanges(
      resource.toString(),
      range,
      DEFAULT_WORD_REGEXP.source,
      DEFAULT_WORD_REGEXP.flags,
    );
    recordedCalls.add(<String, Object?>{
      'call': 'EditorWorker.\$computeWordRanges',
      'args': <String, Object?>{
        'modelUrl': resource.toString(),
        'range': _rangeNorm(range),
        'wordDef': DEFAULT_WORD_REGEXP.source,
        'wordDefFlags': DEFAULT_WORD_REGEXP.flags,
      },
      'result': _wordRangesNorm(result),
    });
    return result;
  }
}

/// Fake editor shim: only the `WordDistance.create` surface + event getters.
class _FakeEditor {
  _FakeEditor(this.model);

  final TextModel model;
  Position _position = Position(1, 1);
  bool localityBonus = false;

  void updateOptions(Map<String, Object?> options) {
    final Object? suggest = options['suggest'];
    if (suggest is Map && suggest['localityBonus'] is bool) {
      localityBonus = suggest['localityBonus'] as bool;
    }
  }

  void setPosition(Position position) {
    _position = Position(position.lineNumber, position.column);
  }

  Position? getPosition() => _position;

  bool hasModel() => true;

  TextModel? getModel() => model;

  Object? getOption(int id) =>
      id == EditorOption.suggest ? _SuggestOptions(localityBonus) : null;

  // Event getter placeholders (unused by the official test).
  Event<Object?> get onDidChangeModelContent => _noopEventOf<Object?>();
  Event<Object?> get onDidChangeCursorSelection => _noopEventOf<Object?>();
  Event<Object?> get onDidChangeModel => _noopEventOf<Object?>();
  Event<void> get onDidDispose => _noopEventOf<void>();
  Event<String> get onDidType => _noopEventOf<String>();
  Event<Object?> get onDidPaste => _noopEventOf<Object?>();

  void dispose() {}
}

class _SuggestOptions {
  _SuggestOptions(this.localityBonus);
  final bool localityBonus;
}

/// The suggestion completion object consumed structurally by `distance`
/// (`{ label, kind }`).
class _Completion {
  _Completion(this.label, this.kind);
  final String label;
  final int kind;
}

// ===========================================================================
// Real TextModel fixture (languageId 'bracketMode', registered brackets,
// fake language/instantiation services, real language configuration registry).
// ===========================================================================

final LanguageConfigurationRegistry _bracketRegistry =
    LanguageConfigurationRegistry();

final _TestLanguageConfigurationService _languageConfigurationServiceForTest =
    _TestLanguageConfigurationService(_bracketRegistry);

TextModel _createTextModel(String text, String languageId, String uriString) {
  _languageConfigurationServiceForTest.registerConfiguration(
    'bracketMode',
    LanguageConfiguration(brackets: <List<String>>[
      <String>['{', '}'],
      <String>['[', ']'],
      <String>['(', ')'],
    ]),
  );
  return TextModel(
    text,
    languageId,
    TextModel.DEFAULT_CREATION_OPTIONS,
    associatedResource: URI.parse(uriString),
    undoRedoService: UndoRedoService(_DialogService(), _NotificationService()),
    languageService: _LanguageService(),
    languageConfigurationService: _languageConfigurationServiceForTest,
    instantiationService: _InstantiationService(),
  );
}

class _TestLanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {
  _TestLanguageConfigurationService(this._registry);

  final LanguageConfigurationRegistry _registry;

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _noopEventOf<LanguageConfigurationServiceChangeEvent>();

  @override
  IDisposable registerConfiguration(
          String languageId, LanguageConfiguration configuration,
          [int? priority]) =>
      _registry.registerConfiguration(languageId, configuration, priority ?? 0);

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _registry.getLanguageConfiguration(languageId) ??
      ResolvedLanguageConfiguration('unknown', LanguageConfiguration());
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'bracketMode';
}

class _LanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  Event<String> get onDidRequestBasicLanguageFeatures =>
      _noopEventOf<String>();

  @override
  Event<String> get onDidRequestRichLanguageFeatures => _noopEventOf<String>();

  @override
  Event<void> get onDidChange => _noopEventOf<void>();

  @override
  void requestBasicLanguageFeatures(String languageId) {}

  @override
  void requestRichLanguageFeatures(String languageId) {}
}

class _ModelService implements IModelServiceType {
  _ModelService(this.model);

  final TextModel model;

  @override
  ITextModelForModelService? getModel(URI resource) =>
      resource.toString() == model.uri.toString() ? model : null;

  @override
  List<ITextModelForModelService> getModels() =>
      <ITextModelForModelService>[model];

  @override
  Event<ITextModelForModelService> get onModelRemoved =>
      _noopEventOf<ITextModelForModelService>();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ConfigurationService implements ITextResourceConfigurationServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InstantiationService implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DialogService {
  Future<Map<String, Object?>> confirm(Object? options) async =>
      <String, Object?>{'confirmed': true};
  Future<Object?> show(Object? options) async => null;
}

class _NotificationService {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
  void notify(Object? m) {}
}

/// Adapter from the ported `TextModel.onDidChangeContent` map payload to the
/// `IModelChangedEvent` interface (same as textModelSync.impl.dart).
class _ModelChangedEventFromMap implements IModelChangedEvent {
  _ModelChangedEventFromMap(this._e);

  final Map<String, dynamic> _e;

  @override
  List<IModelContentChange> get changes => (_e['changes'] as List)
      .map<IModelContentChange>(
          (dynamic c) => _ModelContentChangeFromMap(c as Map<String, dynamic>))
      .toList();

  @override
  String get eol => _e['eol'] as String;

  @override
  int get versionId => _e['versionId'] as int;

  @override
  bool get isUndoing => _e['isUndoing'] as bool? ?? false;

  @override
  bool get isRedoing => _e['isRedoing'] as bool? ?? false;
}

class _ModelContentChangeFromMap implements IModelContentChange {
  _ModelContentChangeFromMap(this._c);

  final Map<String, dynamic> _c;

  @override
  IRange get range => _c['range'] as IRange;

  @override
  int get rangeOffset => _c['rangeOffset'] as int;

  @override
  int get rangeLength => _c['rangeLength'] as int;

  @override
  String get text => _c['text'] as String;
}

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

Event<T> _noopEventOf<T>() =>
    (dynamic listener, [dynamic thisArgs, dynamic disposables]) => const _Noop();
