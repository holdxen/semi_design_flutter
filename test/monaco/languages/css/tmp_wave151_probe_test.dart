// Temporary probe for wave151 CSS residual work (deleted before completion).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'css_test_support.dart';

void main() {
  test('probe symbols/folding deviations', () {
    for (final Map<String, dynamic> c in <Map<String, dynamic>>[
      <String, dynamic>{
        'language': 'scss',
        'name': 'scss_keyframes_interpolation_name',
        'text': '\$name: fade;\n@keyframes #{\$name} {\n  from { opacity: 0; }\n}\n',
      },
      <String, dynamic>{
        'language': 'scss',
        'name': 'scss_keyframes_without_identifier_recovery',
        'text': '@keyframes;\n.b { color: red; }\n',
      },
      <String, dynamic>{
        'language': 'less',
        'name': 'less_keyframes_without_identifier_recovery',
        'text': '@keyframes;\n.b { color: red; }\n',
      },
      <String, dynamic>{
        'language': 'css',
        'name': 'css_keyframes_without_identifier_recovery',
        'text': '@keyframes {\n  from { opacity: 0; }\n}\n',
      },
    ]) {
      final CssLanguageService service = CssLanguageService(languageId: c['language'] as String);
      final CssParseResult parsed = service.parse(c['text'] as String);
      // ignore: avoid_print
      print('=== ${c['name']}\n'
          'symbols=${jsonEncode(service.documentSymbols(c['text'] as String).map(symbolToJson).toList())}\n'
          'flat=${jsonEncode(service.symbolInformations(c['text'] as String).map(flatSymbolToJson).toList())}\n'
          'errors=${jsonEncode(parsed.parseErrors.map((e) => <String, Object?>{'code': e.code, 'start': e.start, 'end': e.end}).toList())}');
    }
  });

  test('probe @content completion', () {
    final CssLanguageService scss = CssLanguageService(languageId: 'scss');
    for (final String text in <String>[
      '@mixin foo(\$x: 1) { @content(\$x|); }',
      '@mixin foo { @content(1|); }',
      '@mixin foo { @content(|); }',
      '@mixin foo { @content(\$|); }',
      '@mixin foo { @content(#{\$|}); }',
      '@mixin foo { @content()|; }',
    ]) {
      final int index = text.indexOf('|');
      final String clean = text.substring(0, index) + text.substring(index + 1);
      final String before = text.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      try {
        final CssCompletionList list = scss.completion(clean, Position(line, column));
        // ignore: avoid_print
        print('@content ${text.replaceAll('|', '|')} -> items=${list.items.length}');
      } catch (e) {
        // ignore: avoid_print
        print('@content $text -> THREW ${e.runtimeType}: $e');
      }
    }
  });

  test('probe pseudo data hover', () {
    final CssLanguageService scss = CssLanguageService(languageId: 'scss');
    for (final String text in <String>[
      'a[data-x="1"] { color: red; }',
      'a[data-x] { color: red; }',
      'a::after { content: "x"; }',
      'a:hover { color: red; }',
    ]) {
      for (int col = 1; col <= text.length; col++) {
        final CssHover? h = scss.hover(text, Position(1, col));
        if (h != null) {
          // ignore: avoid_print
          print('hover $text col=$col -> ${jsonEncode(hoverToJson(h))}');
        }
      }
    }
  });
}
