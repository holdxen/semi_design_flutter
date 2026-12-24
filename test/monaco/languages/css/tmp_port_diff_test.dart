import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'css_test_support.dart';

void main() {
  test('diff uncovered', () {
    final Map<String, dynamic> ref = jsonDecode(File('test/monaco/languages/css/reference/upstream_scss_less_selection_colors_reference.json').readAsStringSync()) as Map<String, dynamic>;
    final List<String> out = <String>[];
    final String? want = Platform.environment['DIFF_NAME'];
    for (final dynamic e in ref['selectionCases'] as List<dynamic>) {
      final Map<String, dynamic> c = e as Map<String, dynamic>;
      if (c['covered'] == true) continue;
      if (want != null && c['name'] != want) continue;
      final String text = c['text'] as String;
      final String lang = c['language'] as String;
      final CssLanguageService svc = CssLanguageService(languageId: lang);
      final List<dynamic> positions = c['positions'] as List<dynamic>;
      final List<CssSelectionRange> actual = svc.selectionRanges(text, <Position>[
        for (final dynamic p in positions) Position((p as List<dynamic>)[0] as int, p[1] as int),
      ]);
      final List<dynamic> expected = c['chains'] as List<dynamic>;
      final List<String> diffs = <String>[];
      for (int i = 0; i < positions.length; i++) {
        final String a = jsonEncode(selectionChainToJson(actual[i]));
        final String x = jsonEncode(expected[i]);
        if (a != x) {
          diffs.add('  pos ${positions[i]}:\n    exp $x\n    act $a');
        }
      }
      out.add('\n===== ${c['name']} ($lang) positions=${positions.length} mismatches=${diffs.length} =====');
      out.addAll(diffs.take(14));
      if (diffs.length > 14) out.add('  ... ${diffs.length - 14} more');
    }
    for (final dynamic e in ref['colorCases'] as List<dynamic>) {
      final Map<String, dynamic> c = e as Map<String, dynamic>;
      if (c['covered'] == true) continue;
      if (want != null && c['name'] != want) continue;
      final String text = c['text'] as String;
      final CssLanguageService svc = CssLanguageService(languageId: c['language'] as String);
      final List<CssColorInformation> actual = svc.documentColors(text);
      final List<dynamic> exp = c['colors'] as List<dynamic>;
      String sig(List<dynamic> cs) => cs.map((dynamic x) { final Map<String, dynamic> m = x as Map<String, dynamic>; return '${m['range']}'; }).join(' | ');
      out.add('\n===== COLOR ${c['name']} (${c['language']}) =====');
      out.add('  exp ${sig(exp)}');
      out.add('  act ${sig(<Map<String, dynamic>>[for (final CssColorInformation i in actual) <String, dynamic>{'range': rangeList(i.range)}])}');
    }
    writeFile('/tmp/port_diff.txt', out.join('\n'));
  });
}

void writeFile(String path, String content) {
  File(path).writeAsStringSync(content);
}
