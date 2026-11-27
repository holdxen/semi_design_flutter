// 1:1 replay of monaco-editor/src/languages/features/register.all.ts.
// Truth: tool/ts2dart/_batch605_truth.cjs -> batch605_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/languages/features/register.all.dart'
    show LanguageFeaturesRegistration, registerAllLanguageFeatures;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch605_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('register.all matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final LanguageFeaturesRegistration result = registerAllLanguageFeatures((String path) {
      events.add(path);
      return path.split('/')[2];
    });
    expect(events, expected['imports']);
    expect(<String>[
      result.css as String,
      result.html as String,
      result.json as String,
      result.typescript as String,
    ]..sort(), expected['exports']);
  });
}

