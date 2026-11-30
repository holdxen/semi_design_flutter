// 1:1 replay of parameterHints.ts.
// Truth: tool/ts2dart/_batch525_truth.cjs -> batch525_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/parameter_hints/browser/parameter_hints.dart'
    show ParameterHintsController, TriggerParameterHintsAction, registerParameterHints;
import '../lib/src/monaco/editor/common/languages.dart'
    show SignatureHelpTriggerKind;
import '../lib/src/monaco/editor/contrib/parameter_hints/browser/parameter_hints_model.dart'
    show TriggerContext;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch525_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Noop {
  void dispose() {}
}

class _Model {
  _Model(this.events);
  final List<String> events;
  Object onChangedHints(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  void cancel() => events.add('cancel');
  void trigger(TriggerContext ctx, int delay) =>
      events.add('trigger:${ctx.triggerKind}:$delay');
}

class _Editor {
  _Editor(this.events);
  final List<String> events;
  ParameterHintsController? controller;
  Object? getContribution(String id) => controller;
  void addContribution(Object d) {}
  Object onDidBlurEditorWidget(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object onDidChangeConfiguration(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object onDidChangeModel(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object onDidChangeModelLanguage(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object onDidChangeCursorSelection(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object onDidChangeModelContent(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object onDidType(Object cb) => (dynamic l, [dynamic a, dynamic b]) => _Noop();
  Object? getModel() => null;
}

class _LangFeatures {
  Object get signatureHelpProvider => _Provider();
}

class _Provider {
  Object get onDidChange => (dynamic l, [dynamic a, dynamic b]) => _Noop();
}

class _Widget {
  _Widget(this.events);
  final List<String> events;
  void show() {}
  void render(Object data) {}
  void hide() {}
  void previous() => events.add('prev');
  void next() => events.add('next');
}

class _InstService {
  _InstService(this.events);
  final List<String> events;
  Object createInstance(Object type, Object editor, Object model) => _Widget(events);
}

class _Accessor implements ServicesAccessor {
  @override
  Object? get(Object id) => null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ParameterHintsController matches real TS truth', () {
    final List<String> events = <String>[];
    final _Editor editor = _Editor(events);
    final ParameterHintsController controller = ParameterHintsController(
      editor,
      _InstService(events),
      _LangFeatures(),
      _Model(events),
    );
    editor.controller = controller;
    controller.widget.value;
    controller.cancel();
    controller.previous();
    controller.next();
    controller.trigger(TriggerContext(SignatureHelpTriggerKind.Invoke));
    final List<dynamic> expectedController =
        (expected['controller'] as List<dynamic>).skip(3).toList();
    expect(events, expectedController, reason: 'controller');
  });

  test('TriggerParameterHintsAction matches real TS truth', () {
    final List<String> events = <String>[];
    final _Editor editor = _Editor(events);
    final ParameterHintsController controller = ParameterHintsController(
      editor,
      _InstService(events),
      _LangFeatures(),
      _Model(events),
    );
    editor.controller = controller;
    TriggerParameterHintsAction().run(_Accessor(), editor, null);
    expect(events, expected['action'], reason: 'action');
    registerParameterHints();
  });
}
