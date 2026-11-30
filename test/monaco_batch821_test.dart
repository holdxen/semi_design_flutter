// batch821 replay: moveLinesCommand.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/lines_operations/test/browser/move_lines_command.test.dart'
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

sut.MoveLinesEnv makeEnv(ReplayEnv env) => sut.MoveLinesEnv(
      record: (List<Object?> call) => env.calls.add(call),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch821_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }
  for (final sut.MoveLinesCase c in sut.moveLinesCases) {
    final ReplayEnv env = ReplayEnv();
    sut.configureMoveLinesEnv(makeEnv(env));
    sut.runMoveLinesCase(c);
    final Object? actual = _norm(env.calls);
    test('batch821: ${c.name}', () {
      expect(actual, equals((expected[c.name] as Map<String, Object?>)['calls']));
    });
  }
}
