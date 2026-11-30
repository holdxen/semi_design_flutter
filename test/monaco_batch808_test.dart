// batch808 replay: textToHtmlTokenizer.test.ts
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/text_to_html_tokenizer.test.dart'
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

sut.TextToHtmlTokenizerEnvironment makeEnv(ReplayEnv env) =>
    sut.TextToHtmlTokenizerEnvironment(
      createModelServices: () => env.calls.add(<Object?>['createModelServices']),
      createInstanceMode: () => env.calls.add(<Object?>['createInstance', 'Mode']),
      registryRegister: (String id) =>
          env.calls.add(<Object?>['registryRegister', id]),
      registryGet: (String id) => env.calls.add(<Object?>['registryGet', id]),
      tokenizeToString: (String text) =>
          env.calls.add(<Object?>['_tokenizeToString', text]),
      tokenizeLineToHTML: (String text, sut.TestLineTokens lineTokens,
              List<String?> colorMap, int startOffset, int endOffset,
              int tabSize, bool insertSpaces) {
        env.calls.add(<Object?>[
          'tokenizeLineToHTML',
          text,
          lineTokens.toFingerprint(),
          colorMap,
          startOffset,
          endOffset,
          tabSize,
          insertSpaces,
        ]);
      },
      strictEqual: (Object? expected) =>
          env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expected)]),
    );

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch808_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    expected[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  final Map<String, void Function()> cases = <String, void Function()>{
    'TextToHtmlTokenizer 1': sut.tokenizeToString1,
    'TextToHtmlTokenizer 2': sut.tokenizeToString2,
    'tokenizeLineToHTML': sut.tokenizeLineToHTMLCase,
    'tokenizeLineToHTML handle spaces #35954': sut.handleSpacesCase,
    'tokenizeLineToHTML with tabs and non-zero startOffset #263387':
        sut.tabsStartOffsetCase,
  };

  for (final MapEntry<String, void Function()> entry in cases.entries) {
    final ReplayEnv env = ReplayEnv();
    sut.configureTextToHtmlTokenizerEnvironment(makeEnv(env));
    entry.value();
    final Object? actual = _norm(<String, Object?>{
      'calls': env.calls,
      'asserts': env.asserts,
    });
    test('batch808: ${entry.key}', () {
      expect(actual, equals(expected[entry.key]));
    });
  }
}
