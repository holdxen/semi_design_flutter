import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_parser.dart';

void main() {
  test('dump uncovered port AST', () {
    final Map<String, dynamic> ref = jsonDecode(File('test/monaco/languages/css/reference/upstream_scss_less_selection_colors_reference.json').readAsStringSync()) as Map<String, dynamic>;
    final List<String> out = <String>[];
    final String? want = Platform.environment['DUMP_NAME'];
    for (final String key in <String>['colorCases', 'selectionCases']) {
      for (final dynamic e in ref[key] as List<dynamic>) {
        final Map<String, dynamic> c = e as Map<String, dynamic>;
        if (c['covered'] == true) continue;
        if (want != null && c['name'] != want) continue;
        final String text = c['text'] as String;
        final CssParseResult r = CssLanguageService(languageId: c['language'] as String).parse(text);
        out.add('\n===== ${c['name']} (${c['language']}) =====');
        void dump(CssNode n, int depth) {
          if (n.start < 0 || n.end < 0) {
            out.add('${'  ' * depth}${n.type.name} [-1,-1]');
            for (final CssNode ch in n.children) {
              dump(ch, depth + 1);
            }
            return;
          }
          final String txt = text.substring(n.start, n.end);
          out.add('${'  ' * depth}${n.type.name} [${n.start},${n.end}] ${jsonEncode(txt.length > 80 ? '${txt.substring(0, 77)}...' : txt)}${n.colorOnlyChildren.isEmpty ? '' : ' colorOnly=${n.colorOnlyChildren.length}'}');
          for (final CssNode ch in n.children) {
            dump(ch, depth + 1);
          }
        }
        dump(r.stylesheet, 0);
      }
    }
    writeFile('/tmp/port_ast.txt', out.join('\n'));
  });
}

void writeFile(String path, String content) {
  File(path).writeAsStringSync(content);
}
