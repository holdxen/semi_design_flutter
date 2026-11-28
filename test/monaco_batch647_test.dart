// 1:1 replay of html/register.ts defaults & configuration.
// Truth: tool/ts2dart/_batch647_truth.cjs -> batch647_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/features/html/register.dart'
    show
        LanguageServiceDefaultsImpl,
        formatDefaults,
        getConfigurationDefault,
        htmlLanguageId,
        optionsDefault;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch647_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

void main() {
  group('html/register.ts (1:1 truth replay)', () {
    test('formatDefaults', () {
      for (final String key in <String>[
        'tabSize', 'insertSpaces', 'wrapLineLength', 'unformatted',
        'contentUnformatted', 'indentInnerHtml', 'preserveNewLines',
        'maxPreserveNewLines', 'indentHandlebars', 'endWithNewline',
        'extraLiners', 'wrapAttributes',
      ]) {
        final Object? v = formatDefaults[key];
        expect(v is String ? v : v, _t['format:$key'], reason: key);
      }
    });

    test('optionsDefault', () {
      final List<String> keys = optionsDefault.keys.toList()..sort();
      expect(jsonEncode(keys), jsonEncode(_t['options:keys']));
      expect(jsonEncode(optionsDefault['suggest']), jsonEncode(_t['options:suggest']));
      expect(jsonEncode(optionsDefault['data']), jsonEncode(_t['options:data']));
      expect(jsonEncode(optionsDefault['format']) == jsonEncode(formatDefaults),
          _t['options:formatIsFormatDefaults']);
    });

    test('getConfigurationDefault per language id', () {
      for (final String id in <String>['html', 'handlebars', 'razor', 'custom']) {
        expect(jsonEncode(getConfigurationDefault(id)), jsonEncode(_t['cfg:$id']),
            reason: id);
      }
    });

    test('LanguageServiceDefaultsImpl state & fire counts', () {
      final LanguageServiceDefaultsImpl d = LanguageServiceDefaultsImpl(
          htmlLanguageId, optionsDefault, getConfigurationDefault(htmlLanguageId));
      expect(d.languageId, _t['defaults:languageId']);
      expect(jsonEncode(d.options) == jsonEncode(optionsDefault),
          _t['defaults:optionsRef']);

      int fires = 0;
      d.onDidChangeEvent((_) => fires++);
      d.setOptions(optionsDefault);
      expect(fires, (_t['defaults:fireAfterSetOptions'] as int) - (_t['defaults:fireAfterCtor'] as int));
      d.setModeConfiguration(getConfigurationDefault(htmlLanguageId));
      expect(fires, (_t['defaults:fireAfterSetMode'] as int) - (_t['defaults:fireAfterCtor'] as int));
    });
  });
}
