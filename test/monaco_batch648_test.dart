// 1:1 replay of json/register.ts defaults & registration.
// Truth: tool/ts2dart/_batch648_truth.cjs -> batch648_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/languages/features/json/register.dart'
    show
        JsonRegistrationEnvironment,
        LanguageServiceDefaultsImpl,
        diagnosticDefault,
        modeConfigurationDefault,
        registerJsonLanguageService;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch648_truth.json').readAsStringSync())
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
  group('json/register.ts (1:1 truth replay)', () {
    test('diagnosticDefault', () {
      for (final String key in diagnosticDefault.keys) {
        final Object? v = diagnosticDefault[key];
        expect(v is List ? jsonEncode(v) : v,
            _t['diag:$key'] is List ? jsonEncode(_t['diag:$key']) : _t['diag:$key'],
            reason: key);
      }
    });

    test('modeConfigurationDefault', () {
      for (final String key in modeConfigurationDefault.keys) {
        expect(modeConfigurationDefault[key], _t['mode:$key'], reason: key);
      }
    });

    test('LanguageServiceDefaultsImpl state & fire counts', () {
      final LanguageServiceDefaultsImpl d = LanguageServiceDefaultsImpl(
          'json', diagnosticDefault, modeConfigurationDefault);
      expect(d.languageId, _t['defaults:languageId']);
      expect(d.id, d.languageId, reason: 'id bridge to jsonMode');
      expect(jsonEncode(d.diagnosticsOptions) == jsonEncode(diagnosticDefault),
          _t['defaults:diagRef']);
      expect(jsonEncode(d.modeConfiguration) == jsonEncode(modeConfigurationDefault),
          _t['defaults:modeRef']);

      int fires = 0;
      d.onDidChangeEvent((_) => fires++);
      d.setDiagnosticsOptions(diagnosticDefault);
      expect(fires, (_t['defaults:fireAfterSetDiag'] as int) - (_t['defaults:fireAfterCtor'] as int));
      d.setModeConfiguration(modeConfigurationDefault);
      expect(fires, (_t['defaults:fireAfterSetMode'] as int) - (_t['defaults:fireAfterCtor'] as int));
    });

    test('languages.register data & onLanguage wiring', () {
      Map<String, Object?>? captured;
      String? language;
      void Function()? callback;
      final JsonRegistrationEnvironment env = JsonRegistrationEnvironment(
        registerLanguage: (Map<String, Object?> r) => captured = r,
        onLanguage: (String id, void Function() cb) {
          language = id;
          callback = cb;
          return _Disposable();
        },
        getWorkerFactory: () => Future<Object>.value('worker'),
        setupMode: (_) {},
      );
      registerJsonLanguageService(env);
      expect(captured, isNotNull);
      expect(captured!['id'], _t['registration:id']);
      expect(jsonEncode(captured!['extensions']), jsonEncode(_t['registration:extensions']));
      expect(jsonEncode(captured!['aliases']), jsonEncode(_t['registration:aliases']));
      expect(jsonEncode(captured!['mimetypes']), jsonEncode(_t['registration:mimetypes']));
      expect(language, 'json');
      expect(callback, isNotNull);
    });
  });
}
