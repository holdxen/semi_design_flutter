// 1:1 replay of contrib/structural_diff/common/structuralDiff.ts: compute flow
// (no providers, pre-cancelled token, disposed model, clamped time budget,
// null/quitEarly text diff, provider errors, innerChanges) and provider-result
// validation (ids, items, ranges, coverage, tags, overlap, completeness).
// Truth: tool/ts2dart/_batch670_truth.cjs -> batch670_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show CancellationError, setUnexpectedErrorHandler;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show StructuralDiffClassification, StructuralDiffTag, SymbolKind;
import 'package:semi_design_flutter/src/monaco/editor/contrib/structural_diff/common/structural_diff.dart'
    show
        StructuralDiff,
        StructuralDiffContext,
        StructuralDiffCoverage,
        StructuralDiffItem,
        StructuralDiffNode,
        StructuralDiffProvider,
        StructuralDiffResult,
        StructuralDiffs,
        TimeoutError,
        validateStructuralDiff;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch670_truth.json').readAsStringSync())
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

Map<String, Object?> _case(String name) => _t[name] as Map<String, Object?>;

class _FakeDisposable implements IDisposable {
  @override
  void dispose() {}
}

class _FakeToken implements CancellationToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final void Function() l in _listeners.toList()) {
      l();
    }
  }

  @override
  bool get isCancellationRequested => _cancelled;

  @override
  IDisposable onCancellationRequested(dynamic listener,
      [dynamic thisArgs, List<IDisposable>? disposables]) {
    final void Function() cb = () => (listener as Function)(null);
    if (_cancelled) cb(); else _listeners.add(cb);
    return _FakeDisposable();
  }
}

class _FakeModel {
  _FakeModel(String text, this.uri, {this.disposed = false}) {
    _lines = text.split('\n');
    _lineCount = _lines.length;
    while (_lines.length < 12) {
      _lines.add('');
    }
  }

  late final List<String> _lines;
  late final int _lineCount;
  final String uri;
  final bool disposed;
  int _version = 1;

  bool isDisposed() => disposed;
  Object getVersionId() => _version;
  void change() => _version++;
  IDisposable onDidChangeContent(dynamic cb) => _FakeDisposable();
  IDisposable onWillDispose(dynamic cb) => _FakeDisposable();
  IDisposable onDidChangeLanguage(dynamic cb) => _FakeDisposable();

  int getOffsetAt(dynamic pos) {
    int off = 0;
    for (int i = 1; i < (pos.lineNumber as int); i++) {
      off += _lines[i - 1].length + 1;
    }
    return off + (pos.column as int) - 1;
  }

  Position getPositionAt(int offset) {
    int rest = offset;
    for (int i = 0; i < _lines.length; i++) {
      final int len = _lines[i].length;
      if (i == _lines.length - 1) {
        return Position(i + 1, rest + 1 > len + 1 ? len + 1 : rest + 1);
      }
      if (rest <= len) return Position(i + 1, rest + 1);
      rest -= len + 1;
    }
    return Position(1, 1);
  }

  Range getFullModelRange() => Range(
      1,
      1,
      _lineCount,
      _lineCount == 1 ? _lines[0].length + 1 : 1);
}

class _FakeRegistry {
  _FakeRegistry(this.providers);
  final List<dynamic> providers;
  List<dynamic> ordered(dynamic model) => providers;
}

class _FakeMapping {
  _FakeMapping(this.originalRange, this.modifiedRange);
  final IRange originalRange;
  final IRange modifiedRange;
}

class _FakeTextDiffChange {
  _FakeTextDiffChange({this.innerChanges, required this.mapping});
  final List<dynamic>? innerChanges;
  final _FakeMapping mapping;

  Object toRangeMapping() => mapping;
}

class _FakeTextDiff {
  _FakeTextDiff({required this.quitEarly, required this.changes});
  final bool quitEarly;
  final List<dynamic> changes;
}

class _FakeWorker {
  _FakeWorker({this.textDiff, this.quitEarly = false, this.innerChanges});
  Object? textDiff;
  bool quitEarly;
  List<dynamic>? innerChanges;
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  Future<dynamic> computeDiff(
      Object? o, Object? m, Map<String, Object?> options, String kind) async {
    calls.add(<String, Object?>{
      'o': o.toString(),
      'm': m.toString(),
      'options': options,
      'kind': kind,
    });
    if (identical(textDiff, false)) {
      return null;
    }
    return _FakeTextDiff(
      quitEarly: quitEarly,
      changes: <dynamic>[
        _FakeTextDiffChange(
          innerChanges: innerChanges,
          mapping: _FakeMapping(Range(1, 7, 1, 8), Range(1, 7, 1, 8)),
        ),
      ],
    );
  }
}

Map<String, Object?> _rangeJson(Object? range) {
  final IRange r = range as IRange;
  return <String, Object?>{
    'startLineNumber': r.startLineNumber,
    'startColumn': r.startColumn,
    'endLineNumber': r.endLineNumber,
    'endColumn': r.endColumn,
  };
}

Map<String, Object?> _itemJson(StructuralDiffItem? item) {
  if (item == null) return <String, Object?>{};
  final Map<String, Object?> m = <String, Object?>{
    'name': item.name,
    'kind': item.kind,
    'range': _rangeJson(item.range),
  };
  if (item.detail != null) m['detail'] = item.detail;
  if (item.selectionRange != null) {
    m['selectionRange'] = _rangeJson(item.selectionRange);
  }
  return m;
}

Map<String, Object?> _coverageJson(StructuralDiffCoverage c) {
  final Map<String, Object?> m = <String, Object?>{
    'textChangeIndex': c.textChangeIndex,
    'range': _rangeJson(c.range),
    'classification': c.classification,
  };
  if (c.tags != null) m['tags'] = c.tags;
  return m;
}

Map<String, Object?> _nodeJson(StructuralDiffNode node) {
  final Map<String, Object?> m = <String, Object?>{'id': node.id};
  if (node.originalItem != null) {
    m['originalItem'] = _itemJson(node.originalItem);
  }
  if (node.modifiedItem != null) {
    m['modifiedItem'] = _itemJson(node.modifiedItem);
  }
  m['originalChanges'] =
      node.originalChanges.map((StructuralDiffCoverage c) => _coverageJson(c)).toList();
  m['modifiedChanges'] =
      node.modifiedChanges.map((StructuralDiffCoverage c) => _coverageJson(c)).toList();
  m['children'] =
      node.children.map((StructuralDiffNode n) => _nodeJson(n)).toList();
  return m;
}

Map<String, Object?> _resultJson(StructuralDiffResult result) {
  return <String, Object?>{
    'root': _nodeJson(result.root),
    'isIncomplete': result.isIncomplete,
    'context': <String, Object?>{
      'changes': result.context.changes
          .map((StructuralDiffChange c) => <String, Object?>{
                'originalRange': _rangeJson(c.originalRange),
                'modifiedRange': _rangeJson(c.modifiedRange),
              })
          .toList(),
    },
  };
}

Map<String, Object?> _errorJson(Object? e) {
  if (e == null) return <String, Object?>{};
  if (e is CancellationError) {
    return <String, Object?>{'message': '', 'name': 'CancellationError'};
  }
  if (e is TimeoutError) {
    return <String, Object?>{'message': e.message, 'name': 'TimeoutError'};
  }
  if (e is StateError) {
    return <String, Object?>{'message': e.message, 'name': 'Error'};
  }
  String message;
  try {
    final Object? m = (e as dynamic).message;
    message = m is String ? m : e.toString();
  } catch (_) {
    message = e.toString();
  }
  return <String, Object?>{'message': message, 'name': 'Error'};
}

typedef StructuralDiffChange = ({
  IRange originalRange,
  IRange modifiedRange
});

StructuralDiffItem _item(String name, IRange range,
        [int kind = 0, IRange? selectionRange]) =>
    StructuralDiffItem(
        name: name, kind: kind, range: range, selectionRange: selectionRange);

StructuralDiffCoverage _cov(int index, IRange range,
        [int classification = 5, List<int>? tags]) =>
    StructuralDiffCoverage(
        textChangeIndex: index,
        range: range,
        classification: classification,
        tags: tags);

StructuralDiffNode _node(String id, StructuralDiffItem? o, StructuralDiffItem? m,
        [List<StructuralDiffCoverage>? oc,
        List<StructuralDiffCoverage>? mc,
        List<StructuralDiffNode>? children]) =>
    StructuralDiffNode(
        id: id,
        originalItem: o,
        modifiedItem: m,
        originalChanges: oc,
        modifiedChanges: mc,
        children: children);

final Range _rng = Range(1, 7, 1, 8);
final Range _full = Range(1, 1, 2, 1);

StructuralDiffContext _context() => StructuralDiffContext(
    changes: <StructuralDiffChange>[
      (originalRange: _rng, modifiedRange: _rng),
    ]);

StructuralDiffNode _fullRoot() =>
    _node('file', _item('file.ts', _full), _item('file.ts', _full));

StructuralDiff _validDiff() => StructuralDiff(root: _fullRoot(), isIncomplete: true);

Future<Map<String, Object?>> _runCompute(String name) async {
  final bool inner = name == 'innerChangesPath';
  final _FakeModel original = _FakeModel(
      inner ? 'abc\ndef' : 'const value = 1;\n', 'original:/file.ts',
      disposed: name == 'disposedOriginal');
  final _FakeModel modified = _FakeModel(
      inner ? 'abc\ndxf' : 'const value = 2;\n', 'modified:/file.ts');
  final _FakeToken token = _FakeToken();
  if (name == 'preCancelledToken') token.cancel();

  final Object? setting = switch (name) {
    'budgetInvalid' => 'abc',
    'budgetNegative' => -1,
    'budgetLarge' => 1e12,
    _ => null,
  };
  final _FakeWorker worker = _FakeWorker(
    textDiff: name == 'nullTextDiff'
        ? false
        : (name == 'innerChangesPath'
            ? <String, Object?>{}
            : null),
    quitEarly: name == 'quitEarly',
    innerChanges: name == 'innerChangesPath'
        ? <dynamic>[
            _FakeMapping(Range(2, 2, 2, 3), Range(2, 2, 2, 3)),
          ]
        : null,
  );

  final List<dynamic> providers = switch (name) {
    'noProviders' => <dynamic>[],
    'providerReturnsUndefined' => <dynamic>[
        StructuralDiffProvider((o, m, ctx, token) async => null),
      ],
    'providerThrows' => <dynamic>[
        StructuralDiffProvider((o, m, ctx, token) async {
          throw StateError('provider boom');
        }),
        StructuralDiffProvider((o, m, ctx, token) async => StructuralDiff(
              root: _node('file', _item('f', _full), _item('f', _full)),
              isIncomplete: true,
            )),
      ],
    'providerThrowsAll' => <dynamic>[
        StructuralDiffProvider((o, m, ctx, token) async {
          throw StateError('only boom');
        }),
      ],
    'cancelledWhileComputing' => <dynamic>[
        StructuralDiffProvider((o, m, ctx, token) async {
          throw CancellationError();
        }),
      ],
    'innerChangesPath' => <dynamic>[
        StructuralDiffProvider((o, m, ctx, token) async => StructuralDiff(
              root: _node(
                  'file',
                  _item('f', (o as _FakeModel).getFullModelRange()),
                  _item('f', (m as _FakeModel).getFullModelRange()),
                  ctx.changes
                      .asMap()
                      .entries
                      .map((MapEntry<int, StructuralDiffChange> e) =>
                          _cov(e.key, e.value.originalRange))
                      .toList(),
                  ctx.changes
                      .asMap()
                      .entries
                      .map((MapEntry<int, StructuralDiffChange> e) =>
                          _cov(e.key, e.value.modifiedRange))
                      .toList()),
              isIncomplete: false,
            )),
      ],
    _ => <dynamic>[
        StructuralDiffProvider((o, m, ctx, token) async => StructuralDiff(
              root: _node(
                  'file',
                  _item('file.ts', (o as _FakeModel).getFullModelRange()),
                  _item('file.ts', (m as _FakeModel).getFullModelRange()),
                  ctx.changes
                      .asMap()
                      .entries
                      .map((MapEntry<int, StructuralDiffChange> e) =>
                          _cov(e.key, e.value.originalRange))
                      .toList(),
                  ctx.changes
                      .asMap()
                      .entries
                      .map((MapEntry<int, StructuralDiffChange> e) =>
                          _cov(e.key, e.value.modifiedRange))
                      .toList()),
              isIncomplete: false,
            )),
      ],
  };

  final Map<String, Object?> providerErrors = <String, Object?>{};
  final List<Map<String, Object?>> errors = <Map<String, Object?>>[];
  StructuralDiffResult? result;
  Map<String, Object?>? error;
  try {
    result = await StructuralDiffs.compute(
      worker,
      _FakeConfig(setting),
      _FakeRegistry(providers),
      original,
      modified,
      token,
      (Object? e) {
        errors.add(_errorJson(e));
      },
    );
  } catch (e) {
    error = _errorJson(e);
  }
  providerErrors['list'] = errors;
  return <String, Object?>{
    'result': result == null ? null : _resultJson(result),
    if (error != null) 'error': error,
    'calls': <String, Object?>{
      'worker': worker.calls,
      'provider': <Object?>[],
      'providerErrors': errors,
    },
  };
}

class _FakeConfig {
  _FakeConfig(this.value);
  final Object? value;
  Object? getValue(Object? uri, String key) => value;
}

void _checkValidation(String name, StructuralDiff diff) {
  Object? error;
  try {
    validateStructuralDiff(
        diff, _context(), _FakeModel('const value = 1;\n', 'original:/file.ts'),
        _FakeModel('const value = 2;\n', 'modified:/file.ts'));
  } catch (e) {
    error = e;
  }
  final Map<String, Object?> expected = _case(name);
  final List<Object?> expectedErrors =
      (expected['errors'] as List<Object?>?) ?? <Object?>[];
  final List<Object?> actualErrors =
      error == null ? <Object?>[] : <Object?>[_errorJson(error)];
  expect(actualErrors, equals(expectedErrors), reason: name);
  expect(error == null, equals(expected['hasResult']), reason: name);
}

void main() {
  // The TS source reports provider errors through an async rethrow;
  // suppress the synchronous Dart equivalent so replay can observe them.
  setUnexpectedErrorHandler((Object? error) {});

  group('batch670 compute', () {
    test('no providers, cancellation and disposal', () async {
      for (final String name in <String>[
        'noProviders',
        'preCancelledToken',
        'disposedOriginal',
      ]) {
        expect(await _runCompute(name), equals(_case(name)), reason: name);
      }
    });

    test('clamped time budget and worker options', () async {
      for (final String name in <String>[
        'defaultBudget',
        'budgetInvalid',
        'budgetNegative',
        'budgetLarge',
      ]) {
        expect(await _runCompute(name), equals(_case(name)), reason: name);
      }
    });

    test('text diff failures and provider selection', () async {
      for (final String name in <String>[
        'nullTextDiff',
        'quitEarly',
        'providerReturnsUndefined',
        'providerThrows',
        'providerThrowsAll',
        'cancelledWhileComputing',
      ]) {
        expect(await _runCompute(name), equals(_case(name)), reason: name);
      }
    });

    test('innerChanges path', () async {
      expect(await _runCompute('innerChangesPath'),
          equals(_case('innerChangesPath')));
    });
  });

  group('batch670 validation', () {
    test('valid results', () {
      _checkValidation('validIncomplete', _validDiff());
      _checkValidation('validNested', (() {
        final StructuralDiff d = _validDiff();
        d.root.children.add(_node(
            'child', _item('value', _rng, 12), _item('value', _rng, 12),
            <StructuralDiffCoverage>[_cov(0, _rng)],
            <StructuralDiffCoverage>[_cov(0, _rng)]));
        return d;
      })());
    });

    test('item and node errors', () {
      _checkValidation('notBooleanIncomplete',
          StructuralDiff(root: _fullRoot(), isIncomplete: 'false'));
      _checkValidation('rootNotFile', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalItem!.kind = SymbolKind.Class;
        return d;
      })());
      _checkValidation('rootNotFullRange', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalItem!.range = Range(1, 1, 1, 2);
        return d;
      })());
      _checkValidation('duplicateIds', (() {
        final StructuralDiff d = _validDiff();
        d.root.children
            .add(_node('file', _item('value', _rng, 12), _item('value', _rng, 12)));
        return d;
      })());
      _checkValidation('nodeWithoutItems', (() {
        final StructuralDiff d = _validDiff();
        d.root.children.add(_node('orphan', null, null));
        return d;
      })());
      _checkValidation('invalidItemName', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalItem!.name = 42;
        return d;
      })());
      _checkValidation('invalidItemKind', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalItem!.kind = 999;
        return d;
      })());
      _checkValidation('itemOutsideDocument', (() {
        final StructuralDiff d = _validDiff();
        d.root.modifiedItem!.range = Range(9, 1, 9, 2);
        return d;
      })());
      _checkValidation('selectionRangeNotContained', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalItem!.selectionRange = Range(8, 1, 8, 2);
        return d;
      })());
      _checkValidation('childNotContained', (() {
        final StructuralDiff d = _validDiff();
        d.root.children.add(_node(
            'parent', _item('p', Range(1, 7, 1, 9), 12),
            _item('p', Range(1, 7, 1, 9), 12),
            <StructuralDiffCoverage>[], <StructuralDiffCoverage>[],
            <StructuralDiffNode>[
              _node('child', _item('c', Range(1, 1, 1, 2), 12),
                  _item('c', Range(1, 1, 1, 2), 12)),
            ]));
        return d;
      })());
      _checkValidation('unchangedChild', (() {
        final StructuralDiff d = _validDiff();
        d.root.children.add(_node(
            'child',
            _item('value', Range(1, 1, 1, 2), 12),
            _item('value', Range(1, 1, 1, 2), 12)));
        return d;
      })());
      _checkValidation('changesWithoutItem', (() {
        final StructuralDiff d = _validDiff();
        d.root.modifiedItem = null;
        d.root.modifiedChanges = <StructuralDiffCoverage>[_cov(0, _rng)];
        return d;
      })());
    });

    test('coverage and completeness errors', () {
      _checkValidation('coverageMissingChange', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalChanges = <StructuralDiffCoverage>[_cov(99, _rng)];
        return d;
      })());
      _checkValidation('coverageEmptyRange', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalChanges = <StructuralDiffCoverage>[
          _cov(0, Range(1, 1, 1, 1)),
        ];
        return d;
      })());
      _checkValidation('coverageOutsideChange', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalChanges = <StructuralDiffCoverage>[
          _cov(0, Range(1, 1, 1, 2)),
        ];
        return d;
      })());
      _checkValidation('coverageOutsideItem', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalChanges = <StructuralDiffCoverage>[
          _cov(0, Range(1, 16, 1, 17)),
        ];
        return d;
      })());
      _checkValidation('invalidClassification', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalChanges = <StructuralDiffCoverage>[
          _cov(0, _rng, 999),
        ];
        return d;
      })());
      _checkValidation('invalidTags', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalChanges = <StructuralDiffCoverage>[
          _cov(0, _rng, StructuralDiffClassification.Other, <int>[999]),
        ];
        return d;
      })());
      _checkValidation('overlappingCoverage', (() {
        final StructuralDiff d = _validDiff();
        d.root.originalChanges = <StructuralDiffCoverage>[
          _cov(0, _rng),
          _cov(0, _rng),
        ];
        return d;
      })());
      _checkValidation('incompleteCoverage', (() {
        final StructuralDiff d = _validDiff();
        d.isIncomplete = false;
        return d;
      })());
      // Keep the imported enum referenced in the replay (truth uses it too).
      expect(StructuralDiffTag.Test, equals(1));
    });
  });
}
