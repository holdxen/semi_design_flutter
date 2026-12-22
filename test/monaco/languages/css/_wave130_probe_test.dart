import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

void main() {
  final CssLanguageService scss = CssLanguageService(languageId: 'scss');
  test('probe', () {
    const cases = <String>[
      r'@use "sass:math"; a { width: math.| }',
      r'@use "sass:math"; a { color: math.| }',
      r'@use "sass:math"; a { width: math.|; }',
      r'a { width: 10.| }',
      r'a { width: foo.| }',
      r'@use "sass:math"; a { width: math.div(1, 2).| }',
      r'@use "sass:math"; a { width: math.div(1, 2)| }',
      r'@use "sass:math"; a { width: math.div(10px, 2)| }',
    ];
    for (final String marked in cases) {
      final int idx = marked.indexOf('|');
      final String text = marked.substring(0, idx) + marked.substring(idx + 1);
      final String before = marked.substring(0, idx);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = idx - before.lastIndexOf('\n');
      final CssCompletionList list = scss.completion(text, Position(line, column));
      final labels = list.items.map((i) => i.label).take(5).toList();
      final vars = list.items.where((i) => i.label.startsWith(r'$')).map((i) => '${i.label}:${i.kind}:${i.documentation?.value}').toList();
      print('CASE $marked total=${list.items.length} labels=$labels vars=$vars');
    }
  });
}
