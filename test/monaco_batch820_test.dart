// batch820 replay: indentation.test.ts (pure data suites)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/indentation/test/browser/indentation.test.dart'
    as sut;

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is num || v is String || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()..sort();
    for (final String k in keys) { out[k] = _norm(v[k]); }
    return out;
  }
  return v.toString();
}

class ReplayEnv {
  final List<Object?> calls = <Object?>[];
}

sut.IndentationEnv makeEnv(ReplayEnv env) => sut.IndentationEnv(
      record: (List<Object?> call) => env.calls.add(call),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch820_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }
  for (final sut.IndentationCase c in sut.indentationCases) {
    final ReplayEnv env = ReplayEnv();
    sut.configureIndentationEnv(makeEnv(env));
    sut.runIndentationCase(c);
    final Object? actual = _norm(<String, Object?>{
      'skipped': c.skipped, 'calls': env.calls,
    });
    test('batch820: ${c.name}', () {
      expect(actual, equals(expected[c.name]));
    });
  }
}
