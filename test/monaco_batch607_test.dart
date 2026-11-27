// 1:1 replay of deprecated language monaco.contribution.ts re-exports.
// Truth: tool/ts2dart/_batch607_truth.cjs -> batch607_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/deprecated/language/css/monaco.contribution.dart'
    as css;
import '../lib/src/monaco/deprecated/language/html/monaco.contribution.dart'
    as html;
import '../lib/src/monaco/deprecated/language/json/monaco.contribution.dart'
    as json;
import '../lib/src/monaco/deprecated/language/typescript/monaco.contribution.dart'
    as typescript;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch607_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Map<String, String Function()> paths = <String, String Function()>{
    'css': css.deprecatedRegisterPath,
    'html': html.deprecatedRegisterPath,
    'json': json.deprecatedRegisterPath,
    'typescript': typescript.deprecatedRegisterPath,
  };
  for (final MapEntry<String, String Function()> entry in paths.entries) {
    test('${entry.key} re-export matches real TS truth', () {
      final String path = entry.value();
      expect(path.contains('languages/features/${entry.key}/register'),
          expected[entry.key]);
    });
  }
}
