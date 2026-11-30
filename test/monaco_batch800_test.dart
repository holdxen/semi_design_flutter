// Replay test for batch800: standaloneLanguages.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch800_truth.cjs: journaling fakes for score /
// TokenizationSupportAdapter record the call fingerprints of the 3 official
// cases; asserted EXPECTED payloads are compared against JSON produced from
// the real TS test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/standalone/test/browser/standalone_languages.test.dart'
    as sut;

class _Env {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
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
  return v.toString();
}

sut.StandaloneLanguagesTestEnvironment _build(_Env env) =>
    sut.StandaloneLanguagesTestEnvironment(
      languageId: 'tttt',
      score: (Object selector, String uri, String language) =>
          env.calls.add(<Object?>['score', _norm(selector), uri, language]),
      newAdapter: (String languageId) =>
          env.calls.add(<Object?>['newAdapter', languageId]),
      tokenize: (List<sut.ProviderToken> tokens) => env.calls.add(<Object?>[
            'tokenize',
            tokens
                .map((sut.ProviderToken t) => <String, Object?>{
                      'startIndex': t.startIndex,
                      'scopes': t.scopes,
                    })
                .toList(),
          ]),
      tokenizeEncoded: (List<sut.ProviderToken> tokens) => env.calls.add(<Object?>[
            'tokenizeEncoded',
            tokens
                .map((sut.ProviderToken t) => <String, Object?>{
                      'startIndex': t.startIndex,
                      'scopes': t.scopes,
                    })
                .toList(),
          ]),
      deepStrictEqual: (Object? actual, Object? expected) =>
          env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected)]),
    );

Object? _runCase(String name) {
  final _Env env = _Env();
  sut.configureStandaloneLanguagesTest(_build(env));
  sut.runCase(name);
  return <String, Object?>{
    'calls': env.calls,
    'asserts': env.asserts,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch800_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch800 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        expect(_runCase(name), equals(byName[name]), reason: name);
      });
    }
  });
}
