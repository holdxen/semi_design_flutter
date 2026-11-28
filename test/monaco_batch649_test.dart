// 1:1 replay of css/register.ts defaults & configuration.
// Truth: tool/ts2dart/_batch649_truth.cjs -> batch649_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/languages/features/css/register.dart'
    show
        CssRegistrationEnvironment,
        LanguageServiceDefaultsImpl,
        cssDefaults,
        lessDefaults,
        modeConfigurationDefault,
        optionsDefault,
        registerCssLanguageServices,
        scssDefaults;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch649_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

class _Disposable implements IDisposable {
  @override
  void dispose() {}
}

void main() {
  group('css/register.ts (1:1 truth replay)', () {
    test('optionsDefault top-level', () {
      final List<String> keys = optionsDefault.keys.toList()..sort();
      expect(jsonEncode(keys), jsonEncode(_t['options:keys']));
      expect(optionsDefault['validate'], _t['options:validate']);
      expect(jsonEncode(optionsDefault['data']), jsonEncode(_t['options:data']));
    });

    test('optionsDefault.lint (18 rules)', () {
      final Map<String, Object?> lint =
          (optionsDefault['lint'] as Map).cast<String, Object?>();
      for (final String key in lint.keys) {
        expect(lint[key], _t['lint:$key'], reason: key);
      }
    });

    test('optionsDefault.format', () {
      final Map<String, Object?> fmt =
          (optionsDefault['format'] as Map).cast<String, Object?>();
      for (final String key in fmt.keys) {
        final Object? v = fmt[key];
        expect(v is String ? v : v, _t['format:$key'], reason: key);
      }
    });

    test('modeConfigurationDefault', () {
      for (final String key in modeConfigurationDefault.keys) {
        expect(modeConfigurationDefault[key], _t['mode:$key'], reason: key);
      }
    });

    test('three defaults (css/scss/less) state', () {
      for (final String id in <String>['css', 'scss', 'less']) {
        final LanguageServiceDefaultsImpl d = id == 'css'
            ? cssDefaults as LanguageServiceDefaultsImpl
            : id == 'scss'
                ? scssDefaults as LanguageServiceDefaultsImpl
                : lessDefaults as LanguageServiceDefaultsImpl;
        expect(d.languageId, _t['$id:languageId']);
        expect(jsonEncode(d.diagnosticsOptions) == jsonEncode(d.options),
            _t['$id:diagIsOptions']);
      }
    });

    test('defaults fire counts (setDiagnosticsOptions delegates to setOptions)', () {
      final LanguageServiceDefaultsImpl d = LanguageServiceDefaultsImpl(
          'css', optionsDefault, modeConfigurationDefault);
      int fires = 0;
      d.onDidChangeEvent((_) => fires++);
      d.setOptions(optionsDefault);
      expect(fires,
          (_t['defaults:fireAfterSetOptions'] as int) - (_t['defaults:fireAfterCtor'] as int));
      d.setDiagnosticsOptions(optionsDefault);
      expect(fires,
          (_t['defaults:fireAfterSetDiag'] as int) - (_t['defaults:fireAfterCtor'] as int));
      d.setModeConfiguration(modeConfigurationDefault);
      expect(fires,
          (_t['defaults:fireAfterSetMode'] as int) - (_t['defaults:fireAfterCtor'] as int));
    });

    test('three onLanguage registrations (less/scss/css)', () {
      final List<String> languages = <String>[];
      final CssRegistrationEnvironment env = CssRegistrationEnvironment(
        onLanguagePrefix: (String id, void Function() cb) {
          languages.add(id);
          return _Disposable();
        },
        setupMode: (_) {},
      );
      registerCssLanguageServices(env);
      expect(languages, <String>['less', 'scss', 'css']);
    });
  });
}
