// batch806 replay: renameSymbolProcessor.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/test/browser/rename_symbol_processor.test.dart'
    as sut;

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is num || v is String || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()..sort();
    for (final String k in keys) {
      out[k] = _norm(v[k]);
    }
    return out;
  }
  return v.toString();
}

class ReplayEnv {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
}

sut.RenameSymbolTestEnvironment makeEnv(ReplayEnv env) =>
    sut.RenameSymbolTestEnvironment(
      createTextModel: (List<String> lines, String languageId,
              Map<String, Object?> opts) {
        env.calls.add(<Object?>['createTextModel', lines, languageId, _norm(opts)]);
      },
      inferRename: (List<sut.Identifier> identifiers, List<String> lines,
              sut.Range range, String newName) {
        env.calls.add(<Object?>[
          'inferRename',
          identifiers.map((sut.Identifier id) => id.toFingerprint()).toList(),
          lines,
          range.toFingerprint(),
          newName,
          <String, Object?>{}, // wordPattern (RegExp) -> {} in JS norm
        ]);
      },
      assertOk: (bool value) =>
          env.asserts.add(<Object?>['ok', 'EXPECTED', value ? true : 'falsy']),
      strictEqual: (Object? expected) =>
          env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expected)]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch806_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  final Map<String, void Function()> cases = <String, void Function()>{
    'Full identifier rename': sut.fullIdentifierRename,
    'Prefix rename - replacement': sut.prefixRenameReplacement,
    'Prefix rename - full line': sut.prefixRenameFullLine,
    'Insertion - with whitespace': sut.insertionWithWhitespace,
    'Insertion - with whitespace - full line': sut.insertionWithWhitespaceFullLine,
    'Insertion - no word': sut.insertionNoWord,
    'Insertion - no word - full line': sut.insertionNoWordFullLine,
    'Suffix rename - replacement': sut.suffixRenameReplacement,
    'Suffix rename - full line': sut.suffixRenameFullLine,
    'Prefix and suffix rename - full line': sut.prefixAndSuffixRenameFullLine,
    'Prefix and suffix rename - replacement': sut.prefixAndSuffixRenameReplacement,
    'No rename - different identifiers - replacement':
        sut.noRenameDifferentIdentifiersReplacement,
    'No rename - different identifiers - full line':
        sut.noRenameDifferentIdentifiersFullLine,
    'Suffix insertion': sut.suffixInsertion,
  };

  for (final MapEntry<String, void Function()> entry in cases.entries) {
    final String name = entry.key;
    final ReplayEnv env = ReplayEnv();
    sut.configureRenameSymbolTestEnvironment(makeEnv(env));
    entry.value();
    final Object? actual = _norm(<String, Object?>{
      'calls': env.calls,
      'asserts': env.asserts,
    });
    test('batch806: $name', () {
      expect(actual, equals(expected[name]));
    });
  }
}
