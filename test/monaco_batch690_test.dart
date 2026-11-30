// 1:1 replay of codeActionModel.ts: constants, empty state and Invoke trigger.
// Truth: batch690_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption, ShowLightbulbIconMode;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show CodeActionTriggerType;
import 'package:semi_design_flutter/src/monaco/editor/contrib/code_action/browser/code_action_model.dart'
    as ca;
import 'package:semi_design_flutter/src/monaco/editor/contrib/code_action/common/types.dart'
    show CodeActionTrigger, CodeActionTriggerSource;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch690_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

class _FakeModel {
  Object get uri => 'file:/a.ts';
  String getLineContent(int line) => 'abc';
}

class _LightbulbOptions {
  _LightbulbOptions(this.enabled);
  final String enabled;
}

class _Editor {
  _Editor()
      : selection = Selection(1, 2, 1, 2),
        model = _FakeModel();
  final Selection selection;
  final _FakeModel model;
  bool hasModel() => true;
  Object getModel() => model;
  Object getSelection() => selection;
  Object getOption(Object id) => id == EditorOption.lightbulb
      ? _LightbulbOptions(ShowLightbulbIconMode.Off)
      : false;
  Object onDidChangeCursorPosition(dynamic cb) => _D();
  Object onDidChangeModel(dynamic cb) => _D();
  Object onDidChangeModelLanguage(dynamic cb) => _D();
  Object onDidChangeConfiguration(dynamic cb) => _D();
}

class _D implements IDisposable {
  @override
  void dispose() {}
}

class _Registry {
  Object onDidChange(dynamic cb) => _D();
  bool has(dynamic model) => true;
  List<dynamic> all(dynamic model) => <dynamic>[];
}

class _Markers {
  Object onMarkerChanged(dynamic cb) => _D();
  List<dynamic> read(dynamic opts) => <dynamic>[];
}

class _ContextKeys {
  Object createKey(dynamic id) => _Key();
}

class _Key {
  void set(Object? value) {}
  void reset() {}
}

void main() {
  ca.codeActionsProvider = (
    dynamic registry,
    dynamic model,
    dynamic selection,
    dynamic trigger,
    dynamic progress,
    dynamic token,
  ) async => <String, Object?>{
    'allActions': <dynamic>[],
    'validActions': <dynamic>[],
    'documentation': <dynamic>[],
    'hasAutoFix': false,
    'hasAIFix': false,
    'allAIFixes': false,
    'dispose': () {},
  };
  test('constants and empty state', () {
    expect(<String, Object?>{
      'supported': ca.SUPPORTED_CODE_ACTIONS,
      'applyFixAll': ca.APPLY_FIX_ALL_COMMAND_ID,
    }, equals(_t['constants']));
    expect(ca.CodeActionsState.Empty, equals(_t['stateEmpty']));
  });

  test('invoke trigger', () {
    final List<Map<String, Object?>> signals = <Map<String, Object?>>[];
    final ca.CodeActionModel model = ca.CodeActionModel(
        _Editor(), _Registry(), _Markers(), _ContextKeys());
    model.onDidChangeState((Map<String, Object?> state) {
      final Object? pos = state['position'];
      signals.add(<String, Object?>{
        'type': state['type'],
        'position': pos == null
            ? null
            : <Object?>[(pos as Position).lineNumber, pos.column],
      });
    });
    model.trigger(CodeActionTrigger(
      type: CodeActionTriggerType.Invoke,
      triggerAction: CodeActionTriggerSource.Default,
    ));
    expect(signals, equals(_t['triggerInvoke']));
  });
}
