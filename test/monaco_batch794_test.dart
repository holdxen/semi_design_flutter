// Replay test for batch794: modelInjectedText.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch794_truth.cjs: a journaling fake TextModel emits
// the official ModelRawChange queues at each operation, the 1:1-translated
// `mapChange` maps them, and asserts/steps/changeQueues are compared against
// JSON produced from the REAL TS test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_events.dart'
    show RawContentChangedType;
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/model_injected_text.test.dart'
    as sut;

class _Env {
  final List<Object?> steps = <Object?>[];
  final List<Object?> asserts = <Object?>[];
  final List<Object?> changeQueues = <Object?>[];
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map<String, Object?>) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.toList()..sort();
    for (final String k in keys) {
      final Object? val = v[k];
      if (val is Function) continue;
      out[k] = _norm(val);
    }
    return out;
  }
  if (v is sut.DecorationCarrier) {
    return <String, Object?>{'description': v.description, 'range': v.range};
  }
  return v.toString();
}

sut.RawChange _change(int type, [Map<String, Object?> extra = const <String, Object?>{}]) =>
    sut.RawChange(
      type,
      lineNumber: (extra['lineNumber'] as num?)?.toInt(),
      lineNumberPostEdit: (extra['lineNumberPostEdit'] as num?)?.toInt(),
      fromLineNumber: (extra['fromLineNumber'] as num?)?.toInt(),
      count: (extra['count'] as num?)?.toInt(),
    );

Map<String, List<sut.RawChange>> _queues() => <String, List<sut.RawChange>>{
      'initialDecoration': <sut.RawChange>[
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 1, 'lineNumberPostEdit': 1}),
      ],
      'decorationChange': <sut.RawChange>[
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 1, 'lineNumberPostEdit': 1}),
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 2, 'lineNumberPostEdit': 2}),
      ],
      'simpleInsert': <sut.RawChange>[
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 2, 'lineNumberPostEdit': 2}),
      ],
      'multiLineInsert': <sut.RawChange>[
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 2, 'lineNumberPostEdit': 2}),
        _change(RawContentChangedType.LinesInserted, <String, Object?>{'fromLineNumber': 3, 'count': 3}),
      ],
      'multiLineReplace': <sut.RawChange>[
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 5, 'lineNumberPostEdit': 5}),
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 4, 'lineNumberPostEdit': 4}),
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 3, 'lineNumberPostEdit': 3}),
        _change(RawContentChangedType.LinesInserted, <String, Object?>{'fromLineNumber': 6, 'count': 11}),
      ],
      'undo': <sut.RawChange>[
        _change(RawContentChangedType.LineChanged, <String, Object?>{'lineNumber': 2, 'lineNumberPostEdit': 2}),
        _change(RawContentChangedType.LinesDeleted),
      ],
    };

Object? _normQueue(List<sut.RawChange> q) => q.map((sut.RawChange c) {
      final Map<String, Object?> m = <String, Object?>{'changeType': c.changeType};
      if (c.lineNumber != null) m['lineNumber'] = c.lineNumber;
      if (c.lineNumberPostEdit != null) m['lineNumberPostEdit'] = c.lineNumberPostEdit;
      if (c.fromLineNumber != null) m['fromLineNumber'] = c.fromLineNumber;
      if (c.count != null) m['count'] = c.count;
      return m;
    }).toList();

class _FakeModel {
  _FakeModel(this.env, this.queues);
  final _Env env;
  final Map<String, List<sut.RawChange>> queues;
  final List<Object> viewModels = <Object>[];
  int? _deltaCount;

  void registerViewModel(Object vm) => viewModels.add(vm);
  void unregisterViewModel(Object vm) {
    final int i = viewModels.indexOf(vm);
    if (i >= 0) viewModels.removeAt(i);
  }

  void _emit(List<sut.RawChange> q) {
    env.changeQueues.add(_normQueue(q));
    for (final Object vm in viewModels) {
      final Map<String, Object?> m = vm as Map<String, Object?>;
      (m['onChanges'] as void Function(List<Object?>))(q);
    }
  }

  Object deltaDecorations(Object oldIds, List<Object> newDecorations) {
    final List<sut.RawChange> q = _deltaCount == null
        ? queues['initialDecoration']!
        : queues['decorationChange']!;
    _deltaCount = (_deltaCount ?? 0) + 1;
    _emit(q);
    return List<Object>.generate(newDecorations.length, (int i) => 'id$i');
  }

  void applyEdits(List<sut.EditOperationCarrier> edits) {
    _emit(queues['simpleInsert']!);
    env.steps.add(<Object?>['applyEdits', edits.map((sut.EditOperationCarrier e) => e.text).toList()]);
  }

  void pushEditOperations(Object? before, List<sut.EditOperationCarrier> edits, Object? after) {
    final List<sut.RawChange> q = edits[0].text == '\n\n\n'
        ? queues['multiLineInsert']!
        : queues['multiLineReplace']!;
    _emit(q);
    env.steps.add(<Object?>['pushEditOperations', edits.map((sut.EditOperationCarrier e) => e.text).toList()]);
  }

  Object? undo() {
    _emit(queues['undo']!);
    env.steps.add(<Object?>['undo']);
    return null;
  }

  List<sut.DecorationCarrier> getAllDecorations() => <sut.DecorationCarrier>[
        sut.DecorationCarrier('test1', '[2,1 -> 2,1]'),
        sut.DecorationCarrier('test2', '[2,2 -> 5,6]'),
      ];
}

sut.InjectedTextTestEnvironment _build(_Env env) {
  final Map<String, List<sut.RawChange>> queues = _queues();
  return sut.InjectedTextTestEnvironment(
    createTextModel: (String text) => _FakeModel(env, queues),
    replaceOperation: (sut.RangeCarrier range, String text) =>
        sut.EditOperationCarrier(range, text),
    range: (int sl, int sc, int el, int ec) => sut.RangeCarrier(sl, sc, el, ec),
    registerViewModel: (Object model, Object vm) =>
        (model as _FakeModel).registerViewModel(vm),
    unregisterViewModel: (Object model, Object vm) =>
        (model as _FakeModel).unregisterViewModel(vm),
    deltaDecorations: (Object model, Object oldIds, List<Object> newDecorations) =>
        (model as _FakeModel).deltaDecorations(oldIds, newDecorations),
    applyEdits: (Object model, List<sut.EditOperationCarrier> edits) =>
        (model as _FakeModel).applyEdits(edits),
    pushEditOperations: (Object model, Object? before, List<sut.EditOperationCarrier> edits, Object? after) =>
        (model as _FakeModel).pushEditOperations(before, edits, after),
    undo: (Object model) => (model as _FakeModel).undo(),
    getAllDecorations: (Object model) => (model as _FakeModel).getAllDecorations(),
    deepStrictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['deepStrictEqual', _norm(actual), _norm(expected)]),
    strictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['strictEqual', _norm(actual), _norm(expected)]),
  );
}

Object? _runCase(String name) {
  if (name == 'mapChangeBranches') {
    final List<Object?> out = <Object?>[];
    out.add(_norm(sut.mapChange(_change(RawContentChangedType.LineChanged,
        <String, Object?>{'lineNumber': 7, 'lineNumberPostEdit': 9}))));
    out.add(_norm(sut.mapChange(_change(RawContentChangedType.LinesInserted,
        <String, Object?>{'fromLineNumber': 4, 'count': 6}))));
    out.add(_norm(sut.mapChange(_change(RawContentChangedType.LinesDeleted))));
    out.add(_norm(sut.mapChange(_change(RawContentChangedType.EOLChanged))));
    out.add(_norm(sut.mapChange(_change(RawContentChangedType.Flush))));
    out.add(_norm(sut.mapChange(_change(999))));
    return out;
  }
  final _Env env = _Env();
  sut.configureInjectedTextTest(_build(env));
  sut.runCase(name);
  return <String, Object?>{
    'asserts': env.asserts,
    'steps': env.steps,
    'changeQueues': env.changeQueues,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch794_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch794 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        expect(_runCase(name), equals(byName[name]), reason: name);
      });
    }
  });
}
