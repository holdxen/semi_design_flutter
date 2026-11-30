// 1:1 replay of findDecorations.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_decorations.dart'
    as fd;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch714_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

String _r(Object? range) {
  if (range == null) return 'null';
  if (range is Range) {
    return '${range.startLineNumber}:${range.startColumn}-${range.endLineNumber}:${range.endColumn}';
  }
  return 'undefined:undefined-undefined:undefined';
}

class _Editor {
  _Editor(this.calls) : model = _Model(calls);
  final List<Object?> calls;
  final _Model model;
  Position getPosition() => Position(1, 1);
  _Model getModel() => model;
  Map<String, Object?> getLayoutInfo() => <String, Object?>{'height': 1000};
  void removeDecorations(List<String> ids) =>
      calls.add('removeDecorations,${jsonEncode(ids)}');
  void changeDecorations(void Function(dynamic accessor) cb) => cb(_Accessor(calls, model));
}

class _Model {
  _Model(this.calls);
  final List<Object?> calls;
  final Map<String, Range> decorations = <String, Range>{};
  final Map<String, Object?> options = <String, Object?>{};
  int _next = 1;
  int getLineCount() => 100;
  int getLineMaxColumn(int line) => 50;
  Range? getDecorationRange(String id) => decorations[id];
  List<Object?> getDecorationsInRange(Range range) => decorations.entries
      .where((MapEntry<String, Range> e) =>
          range.startLineNumber <= e.value.endLineNumber &&
          range.endLineNumber >= e.value.startLineNumber)
      .map((MapEntry<String, Range> e) => <String, Object?>{
            'id': e.key,
            'options': options[e.key],
          })
      .toList();
}

class _Accessor {
  _Accessor(this.calls, this.model);
  final List<Object?> calls;
  final _Model model;
  List<String> deltaDecorations(List<String> old, List<Object?> neu) {
    calls.add('delta,${old.length},${neu.length},'
        '${neu.map((Object? d) => _r((d as Map<String, Object?>)['range'] as Range)).join('|')}');
    for (final String id in old) {
      model.decorations.remove(id);
      model.options.remove(id);
    }
    final List<String> ids = <String>[];
    for (final Object? d in neu) {
      final String id = 'match${model._next++}';
      final Map<String, Object?> m = d as Map<String, Object?>;
      model.decorations[id] = m['range'] as Range;
      model.options[id] = m['options'];
      ids.add(id);
    }
    return ids;
  }
  String addDecoration(Range range, Object opts) {
    final String id = 'add${model._next++}';
    model.decorations[id] = range;
    model.options[id] = opts;
    calls.add('add,${_r(range)},${(opts as Map<String, Object?>)['description']}');
    return id;
  }
  void removeDecoration(String id) {
    model.decorations.remove(id);
    calls.add('remove,$id');
  }
  void changeDecorationOptions(String id, Object opts) =>
      calls.add('changeOptions,$id,${(opts as Map<String, Object?>)['description']}');
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late _Editor editor;
  setUp(() {
    calls = <Object?>[];
    editor = _Editor(calls);
  });

  fd.FindDecorations mk() => fd.FindDecorations(editor);
  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('constructor and reset', () {
    final fd.FindDecorations d = mk();
    final List<Object?> actual = <Object?>[
      <Object?>['val', d.getCount().toString()],
      <Object?>['val', _r(d.getFindScope())],
      <Object?>['val', _r(d.getStartPosition())],
    ];
    d.reset();
    actual.add(<Object?>['val', d.getCount().toString()]);
    d.dispose();
    actual.add(<Object?>['vals', jsonEncode(strings())]);
    expect(actual, equals(expected['constructor and reset']));
  });

  test('set matches and scopes', () {
    final fd.FindDecorations d = mk();
    d.set(<fd.FindMatch>[
      fd.FindMatch(Range(1, 1, 1, 3)),
      fd.FindMatch(Range(2, 1, 2, 4)),
    ], <Range>[Range(1, 1, 3, 1)]);
    expect(
      <Object?>[
        <Object?>['val', d.getCount().toString()],
        <Object?>['vals', jsonEncode(strings())],
        <Object?>['val', _r(d.getFindScopes()!.first)],
      ],
      equals(expected['set matches and scopes']),
    );
  });

  test('current match', () {
    final fd.FindDecorations d = mk();
    d.set(<fd.FindMatch>[
      fd.FindMatch(Range(1, 1, 1, 3)),
      fd.FindMatch(Range(2, 1, 2, 4)),
    ], null);
    calls.clear();
    final int pos = d.setCurrentFindMatch(Range(2, 1, 2, 4));
    expect(
      <Object?>[
        <Object?>['val', pos.toString()],
        <Object?>['vals', jsonEncode(strings())],
        <Object?>['val', d.getCurrentMatchesPosition(Range(2, 1, 2, 4)).toString()],
      ],
      equals(expected['current match']),
    );
  });

  test('navigation', () {
    final fd.FindDecorations d = mk();
    d.set(<fd.FindMatch>[
      fd.FindMatch(Range(1, 1, 1, 3)),
      fd.FindMatch(Range(2, 1, 2, 4)),
      fd.FindMatch(Range(5, 1, 5, 3)),
    ], null);
    expect(
      <Object?>[
        <Object?>['val', _r(d.matchBeforePosition(Position(2, 3)))],
        <Object?>['val', _r(d.matchAfterPosition(Position(2, 1)))],
        <Object?>['val', _r(d.matchAfterPosition(Position(6, 1)))],
      ],
      equals(expected['navigation']),
    );
  });

  test('approximate overview', () {
    final fd.FindDecorations d = mk();
    final List<fd.FindMatch> matches = <fd.FindMatch>[];
    for (int i = 0; i < 1001; i++) {
      matches.add(fd.FindMatch(Range(i + 1, 1, i + 1, 2)));
    }
    d.set(matches, null);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) {
          final String s = c.toString();
          final List<String> parts = s.split(',');
          return parts.take(3).join(',');
        }).toList())],
      ],
      equals(expected['approximate overview']),
    );
  });
}
