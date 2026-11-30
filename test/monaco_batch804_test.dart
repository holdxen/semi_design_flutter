// batch804 replay: indentationLineProcessor.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/indentation/test/browser/indentation_line_processor.test.dart'
    as sut;

/// Recursively normalize a value for JSON comparison (sort map keys).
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

class _Env {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
}

class _Tokens implements sut.FakeProcessedTokens {
  const _Tokens();
  @override
  String getLineContent() => 'PLACEHOLDER';
}

class _Context implements sut.FakeProcessedContext {
  const _Context();
  @override
  sut.FakeProcessedTokens get beforeRangeProcessedTokens => const _Tokens();
  @override
  sut.FakeProcessedTokens get afterRangeProcessedTokens => const _Tokens();
  @override
  sut.FakeProcessedTokens get previousLineProcessedTokens => const _Tokens();
}

class _Processor implements sut.FakeContextProcessor {
  _Processor(this._env);
  final _Env _env;
  @override
  sut.FakeProcessedContext getProcessedTokenContextAroundRange(List<int> range) {
    _env.calls.add(<Object?>['getProcessedTokenContextAroundRange', range]);
    return const _Context();
  }
}

class _Rules implements sut.FakeRulesSupport {
  _Rules(this._env);
  final _Env _env;
  @override
  bool shouldIncrease(int lineNumber) {
    _env.calls.add(<Object?>['shouldIncrease', lineNumber, null]);
    return false;
  }

  @override
  bool shouldDecrease(int lineNumber) {
    _env.calls.add(<Object?>['shouldDecrease', lineNumber, null]);
    return false;
  }

  @override
  bool shouldIndentNextLine(int lineNumber) {
    _env.calls.add(<Object?>['shouldIndentNextLine', lineNumber, null]);
    return false;
  }
}

List<List<Object?>> _fingerprint(List<List<sut.StandardTokenTypeData>> tokens) =>
    tokens
        .map((List<sut.StandardTokenTypeData> line) => line
            .map((sut.StandardTokenTypeData t) => t.toFingerprint())
            .toList())
        .toList();

void main() {
  final String truthPath =
      '${Directory.current.path}/tool/ts2dart/batch804_truth.json';
  final Map<String, Object?> truthData =
      jsonDecode(File(truthPath).readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  final List<void Function()> cases = <void Function()>[
    sut.bracketsInsideOfString,
    sut.bracketsInsideOfComment,
    sut.bracketsInsideOfRegex,
    sut.shouldIncreaseCase,
    sut.shouldDecreaseCase,
    sut.shouldIncreaseNextLineCase,
  ];
  final List<String> names = <String>[
    'brackets inside of string',
    'brackets inside of comment',
    'brackets inside of regex',
    'should increase',
    'should decrease',
    'should increase next line',
  ];

  sut.IndentationTestEnvironment makeEnv(_Env env) =>
      sut.IndentationTestEnvironment(
      registerLanguage: (String id) =>
          env.calls.add(<Object?>['registerLanguage', id]),
      registerLanguageConfiguration: (String id) =>
          env.calls.add(<Object?>['registerLanguageConfiguration', id]),
      newServiceCollection: (int n) =>
          env.calls.add(<Object?>['newServiceCollection', n]),
      createTextModel: (List<String> lines, String languageId,
              Map<String, Object?> opts) {
        env.calls.add(
            <Object?>['createTextModel', lines, languageId, _norm(opts)]);
        return Object();
      },
      withTestCodeEditor: (Map<String, Object?> opts, void Function() cb) {
        env.calls.add(<Object?>['withTestCodeEditor', _norm(opts)]);
        cb();
      },
      registerTokenizationSupport: (String languageId,
              List<List<sut.StandardTokenTypeData>> tokens) {
        env.calls.add(<Object?>[
          'registerTokenizationSupport',
          languageId,
          _fingerprint(tokens),
        ]);
      },
      instGet: (String token) {
        env.calls.add(<Object?>['instGet', token]);
        return Object();
      },
      getLanguageConfiguration: (String languageId) =>
          env.calls.add(<Object?>['getLanguageConfiguration', languageId]),
      newContextProcessor: (String languageId) {
        env.calls.add(<Object?>['newIndentationContextProcessor', languageId]);
        return _Processor(env);
      },
      newRulesSupport: (String languageId) {
        env.calls.add(<Object?>['newProcessedIndentRulesSupport', languageId]);
        return _Rules(env);
      },
      strictEqual: (Object? actual, Object? expectedValue) =>
          env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expectedValue)]),
    );

  for (int i = 0; i < cases.length; i++) {
    final String name = names[i];
    test('batch804: $name', () {
      final _Env env = _Env();
      sut.configureIndentationTestEnvironment(makeEnv(env));
      cases[i]();
      final Object? actual = _norm(<String, Object?>{
        'calls': env.calls,
        'asserts': env.asserts,
      });
      expect(actual, equals(expected[name]));
    });
  }
}
