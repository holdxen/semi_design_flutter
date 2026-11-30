// 1:1 replay of monaco-editor/src/languages/features/typescript/tsMode.ts.
// Truth: tool/ts2dart/_batch626_truth.cjs -> batch626_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/languages/features/typescript/ts_mode.dart'
    show
      TsLanguageServiceDefaults,
      TsModeEnvironment,
      getJavaScriptWorker,
      getTypeScriptWorker,
      setupJavaScript,
      setupTypeScript;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch626_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Defaults implements TsLanguageServiceDefaults {
  _Defaults(this.modeConfiguration);
  @override
  final Map<String, Object?> modeConfiguration;
  @override
  Object Function(Object Function(Object)) get onDidChange =>
      (Object Function(Object) cb) => Object();
}

class _Disposable implements IDisposable {
  @override
  void dispose() {}
}

TsModeEnvironment _env(List<Object?> events) => TsModeEnvironment(
      createWorkerManager: (String mode, TsLanguageServiceDefaults d) {
        events.add(<Object?>['workerManager', mode, 'typescript']);
        return _Disposable();
      },
      createAdapter: (String name, Object worker, Object defaults) => name,
      register: (String method, String mode, Object adapter) {
        events.add(<Object?>[method, mode, adapter]);
        return _Disposable();
      },
    );

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final List<String> features = <String>[
    'completionItems', 'signatureHelp', 'hovers', 'documentHighlights',
    'definitions', 'references', 'documentSymbols', 'rename',
    'documentRangeFormattingEdits', 'onTypeFormattingEdits', 'codeActions',
    'inlayHints', 'diagnostics',
  ];
  Map<String, Object?> all() => <String, Object?>{
        for (final String f in features) f: true,
      };

  test('tsMode registrations match real TS truth', () async {
    final List<Object?> events = <Object?>[];
    setupTypeScript(_Defaults(all()), _env(events));
    expect(events, expected['all']);

    events.clear();
    final Map<String, Object?> only = <String, Object?>{'hovers': true};
    setupJavaScript(_Defaults(only), _env(events));
    expect(events, expected['onlyHoversJs']);

    // Both workers are registered, so the getters resolve instead of rejecting.
    expect(await getJavaScriptWorker(), isNotNull);
    expect(await getTypeScriptWorker(), isNotNull);
  });
}
