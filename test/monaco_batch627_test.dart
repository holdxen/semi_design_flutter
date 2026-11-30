// 1:1 replay of monaco-editor/src/languages/features/json/jsonMode.ts.
// Truth: tool/ts2dart/_batch627_truth.cjs -> batch627_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/languages/features/json/json_mode.dart'
    show
      JsonLanguageServiceDefaults,
      JsonModeEnvironment,
      getJsonWorker,
      setupJsonMode;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch627_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Defaults implements JsonLanguageServiceDefaults {
  _Defaults(this.modeConfiguration);
  @override
  final Map<String, Object?> modeConfiguration;
  @override
  String get id => 'json';
  @override
  Object Function(Object Function(Object)) get onDidChange =>
      (Object Function(Object) cb) => Object();
}

class _Disposable implements IDisposable {
  _Disposable(this.events, this.name);
  final List<Object?> events;
  final String name;
  @override
  void dispose() => events.add(name);
}

class _Adapter extends _Disposable {
  _Adapter(List<Object?> events, this.adapterName) : super(events, '');
  final String adapterName;
  @override
  void dispose() => events.add('disposeAdapter:$adapterName');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('jsonMode matches real TS truth', () async {
    final List<Object?> events = <Object?>[];
    final JsonModeEnvironment env = JsonModeEnvironment(
      createWorkerManager: (JsonLanguageServiceDefaults d) {
        events.add(<Object?>['workerManager', d.id]);
        return _Disposable(events, 'disposeWorker');
      },
      createAdapter: (String name, Object worker, Object defaults) =>
          _Adapter(events, name),
      register: (String method, String languageId, Object adapter) {
        events.add(<Object?>[method, null, (adapter as _Adapter).adapterName]);
        return _Disposable(events, 'dispose:$method');
      },
      setTokensProvider: (String languageId, Object provider) {
        events.add(<Object?>['setTokensProvider', null, 'tokens']);
        return _Disposable(events, 'dispose:tokens');
      },
      setLanguageConfiguration: (String languageId, Map<String, Object?> config) {
        events.add(<Object?>[
          'setLanguageConfiguration',
          null,
          config.keys.toList()..sort(),
        ]);
        return _Disposable(events, 'dispose:config');
      },
    );
    final List<String> features = <String>[
      'documentFormattingEdits', 'documentRangeFormattingEdits',
      'completionItems', 'hovers', 'documentSymbols', 'tokens', 'colors',
      'foldingRanges', 'diagnostics', 'selectionRanges',
    ];
    final Map<String, Object?> cfg = <String, Object?>{
      for (final String f in features) f: true,
    };
    final IDisposable d = setupJsonMode(_Defaults(cfg), env);
    expect(events, expected['all']);
    events.clear();
    d.dispose();
    expect(events, expected['dispose']);
    expect(await getJsonWorker(), isNotNull);
  });
}
