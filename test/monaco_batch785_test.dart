// Replay test for batch785: indexTreeModel.ts.
// Feeds the recorded TS truth into the Dart port with an equivalent headless
// environment and asserts exact payload equality.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/index_tree_model.dart'
    as sut;

// ---- Helpers ---------------------------------------------------------------

class _Emitter {
  final List<void Function(Object)> listeners = <void Function(Object)>[];
  Object get event => (void Function(Object) listener, [Object? thisArgs, Object? disposables]) {
        listeners.add(listener);
        return Object();
      };
  void fire(Object v) {
    for (final void Function(Object) l in listeners) {
      l(v);
    }
  }
}

class _EventBufferer {
  final List<List<void Function()>> buffers = <List<void Function()>>[];

  Object wrap(Object event) => (void Function(Object) listener,
      [Object? thisArgs, Object? disposables]) {
        // ignore: avoid_dynamic_calls
        (event as Object Function(void Function(Object), [Object?, Object?]))(
          (Object v) {
            if (buffers.isNotEmpty) {
              buffers.last.add(() => listener(v));
            } else {
              listener(v);
            }
          },
        );
        return Object();
      };

  Object bufferEvents(Object Function() fn) {
    buffers.add(<void Function()>[]);
    try {
      return fn();
    } finally {
      final List<void Function()> buffered = buffers.removeLast();
      for (final void Function() cb in buffered) {
        cb();
      }
    }
  }
}

class _Delayer {
  Object? task;
  void trigger(void Function() task) {
    this.task = task;
  }
  void cancel() {
    task = null;
  }
}

/// Standard LCS diff — equivalent to the truth harness's lcsDiff.
bool _computeDiff(List<String> original, List<String> modified,
    List<sut.DiffChange> out) {
  final int n = original.length, m = modified.length;
  final List<List<int>> dp = List<List<int>>.generate(
      n + 1, (_) => List<int>.filled(m + 1, 0));
  for (int i = n - 1; i >= 0; i--) {
    for (int j = m - 1; j >= 0; j--) {
      dp[i][j] = original[i] == modified[j]
          ? dp[i + 1][j + 1] + 1
          : (dp[i + 1][j] > dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
    }
  }
  int i = 0, j = 0, startO = 0, startM = 0;
  bool inChange = false;
  while (i < n && j < m) {
    if (original[i] == modified[j]) {
      if (inChange) {
        out.add(sut.DiffChange(startO, i - startO, startM, j - startM));
        inChange = false;
      }
      i++;
      j++;
      startO = i;
      startM = j;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      if (!inChange) {
        startO = i;
        startM = j;
        inChange = true;
      }
      i++;
    } else {
      if (!inChange) {
        startO = i;
        startM = j;
        inChange = true;
      }
      j++;
    }
  }
  if (i < n || j < m) {
    out.add(sut.DiffChange(startO, n - startO, startM, m - startM));
  } else if (inChange) {
    out.add(sut.DiffChange(startO, i - startO, startM, j - startM));
  }
  return false; // quitEarly
}

class _Env {
  _Env();
  sut.IndexTreeModelEnvironment build() => sut.IndexTreeModelEnvironment(
        newEmitter: () => _Emitter(),
        fire: (Object emitter, Object event) =>
            (emitter as _Emitter).fire(event),
        emitterEvent: (Object emitter) => (emitter as _Emitter).event,
        newEventBufferer: () => _EventBufferer(),
        wrapEvent: (Object bufferer, Object event) =>
            (bufferer as _EventBufferer).wrap(event),
        bufferEvents: (Object bufferer, Object Function() fn) =>
            (bufferer as _EventBufferer).bufferEvents(fn),
        newDelayer: () => _Delayer(),
        delayerTrigger: (Object d, void Function() task) =>
            (d as _Delayer).trigger(task),
        delayerCancel: (Object d) => (d as _Delayer).cancel(),
        computeDiff: _computeDiff,
      );
}

// Serializers (verbatim from official test's toElements).
Object? _toElements(sut.IndexTreeNode<Object?, Object?> node) =>
    node.children.isNotEmpty
        ? <String, Object?>{
            'e': node.element,
            'children': node.children.map(_toElements).toList(),
          }
        : node.element;

List<Object?> _visibleList(sut.IndexTreeModel<Object?, Object?> model) {
  final List<Object?> list = <Object?>[];
  void visit(sut.IndexTreeNode<Object?, Object?> node) {
    if (!node.visible) return;
    list.add(node.element);
    if (!node.collapsed) node.children.forEach(visit);
  }
  model.getNode().children.forEach(visit);
  return list;
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map((Object? x) => _norm(x)).toList();
  if (v is Map<String, Object?>) {
    return v.map((String k, Object? value) =>
        MapEntry<String, Object?>(k, _norm(value)));
  }
  return v.toString();
}

// Filter carrier matching TS ITreeFilter.filter.
class _EvenFilter extends sut.TreeFilter<Object?, Object?> {
  @override
  Object filter(Object? element, int parentVisibility) =>
      (element as int) % 2 == 0;
}

class _NumberIdProvider {
  String getId(Object? n) => n.toString();
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch785_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Map<String, Object?>> expected =
      <String, Map<String, Object?>>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    expected[pair[0] as String] = pair[1] as Map<String, Object?>;
  }

  // Build result payload in the same shape as the truth harness.
  Map<String, Object?> payload(
    sut.IndexTreeModel<Object?, Object?> model, [
    List<Object?>? before,
    List<Object?>? after,
  ]) {
    final Map<String, Object?> result = <String, Object?>{
      'tree': _toElements(model.getNode()),
    };
    if (before != null) result['before'] = before;
    if (after != null) result['after'] = after;
    if (before == null && after == null) {
      result['list'] = _visibleList(model);
    }
    return <String, Object?>{
      'journal': <Object?>[],
      'result': _norm(result),
    };
  }

  sut.IndexTreeModel<Object?, Object?> makeModel([
    sut.IndexTreeModelOptions<Object?, Object?>? options,
  ]) {
    final sut.IndexTreeModelEnvironment env = _Env().build();
    sut.indexTreeModelEnvironment = env;
    return sut.IndexTreeModel<Object?, Object?>('test', -1, options);
  }

  sut.TreeElement<Object?> el(Object? element,
          [List<sut.TreeElement<Object?>>? children, bool? collapsed]) =>
      sut.TreeElement<Object?>(element,
          children: children, collapsed: collapsed);

  group('batch785 replay', () {
    test('ctor', () {
      expect(payload(makeModel()), expected['ctor']);
    });

    test('insert', () {
      final sut.IndexTreeModel<Object?, Object?> model = makeModel();
      model.splice(<int>[0], 0, <sut.TreeElement<Object?>>[
        el(0), el(1), el(2),
      ]);
      expect(payload(model), expected['insert']);
    });

    test('insert_smart', () {
      final sut.IndexTreeModel<Object?, Object?> model = makeModel();
      final _NumberIdProvider provider = _NumberIdProvider();
      model.splice(<int>[0], 0, <sut.TreeElement<Object?>>[
        el(0), el(1), el(2),
      ], sut.SpliceOptions<Object?, Object?>(getId: provider.getId));
      expect(payload(model), expected['insert_smart']);
    });

    test('deep_insert', () {
      final sut.IndexTreeModel<Object?, Object?> model = makeModel();
      model.splice(<int>[0], 0, <sut.TreeElement<Object?>>[
        el(0, <sut.TreeElement<Object?>>[
          el(1),
          el(2, <sut.TreeElement<Object?>>[el(3)]),
        ]),
      ]);
      expect(payload(model), expected['deep_insert']);
    });

    test('delete', () {
      final sut.IndexTreeModel<Object?, Object?> model = makeModel();
      model.splice(<int>[0], 0, <sut.TreeElement<Object?>>[
        el(0), el(1), el(2), el(3),
      ]);
      model.splice(<int>[1], 2);
      expect(payload(model), expected['delete']);
    });

    test('collapse', () {
      final sut.IndexTreeModel<Object?, Object?> model = makeModel();
      model.splice(<int>[0], 0, <sut.TreeElement<Object?>>[
        el(0, <sut.TreeElement<Object?>>[
          el(1),
          el(2, <sut.TreeElement<Object?>>[el(3)]),
        ]),
      ]);
      final List<Object?> before = _visibleList(model);
      model.setCollapsed(<int>[0], true);
      final List<Object?> after = _visibleList(model);
      expect(payload(model, before, after), expected['collapse']);
    });

    test('expand', () {
      final sut.IndexTreeModel<Object?, Object?> model = makeModel();
      model.splice(<int>[0], 0, <sut.TreeElement<Object?>>[
        el(0, <sut.TreeElement<Object?>>[
          el(1, <sut.TreeElement<Object?>>[el(2)], true),
        ]),
      ]);
      final List<Object?> before = _visibleList(model);
      model.setCollapsed(<int>[0, 0], false);
      final List<Object?> after = _visibleList(model);
      expect(payload(model, before, after), expected['expand']);
    });

    test('simple_filter', () {
      final sut.IndexTreeModel<Object?, Object?> model = makeModel(
          sut.IndexTreeModelOptions<Object?, Object?>(filter: _EvenFilter()));
      model.splice(<int>[0], 0, <sut.TreeElement<Object?>>[
        el(0), el(1), el(2), el(3), el(4),
      ]);
      expect(payload(model), expected['simple_filter']);
    });
  });
}
