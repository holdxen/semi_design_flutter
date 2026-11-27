// 1:1 replay of editor/editor.api.ts.
// Truth: tool/ts2dart/_batch590_truth.cjs -> batch590_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/editor.api.dart'
    show EditorApiEnvironment, initializeEditorApi;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch590_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('editor api matches real TS truth', () {
    final Map<String, Object?> options = <String, Object?>{};
    final List<Object?> events = <Object?>[];
    Object? Function(List<Object>, Object, Object)? selector;
    final EditorApiEnvironment env = EditorApiEnvironment(
      options: options,
      createMonacoBaseAPI: () => <String, Object>{
        'CancellationTokenSource': 'cts',
        'Emitter': 'emitter',
        'KeyCode': 'keyCode',
        'KeyMod': 'keyMod',
        'Position': 'pos',
        'Range': 'range',
        'Selection': 'sel',
        'SelectionDirection': 'dir',
        'MarkerSeverity': 'sev',
        'MarkerTag': 'tag',
        'Uri': 'uri',
        'Token': 'token',
      },
      createMonacoEditorAPI: () => <String, Object>{'id': 'editorApi'},
      createMonacoLanguagesAPI: () => <String, Object>{'id': 'languagesApi'},
      setFormatterSelector: (Object? Function(List<Object>, Object, Object) fn) {
        selector = fn;
        events.add('formatter');
      },
      globalAPI: true,
      requireConfig: (List<String> ignored) =>
          events.add(<Object?>['amdConfig', ignored.length]),
    );
    final Object api = initializeEditorApi(env);
    expect(<Object?>[
      options['wrappingIndent'],
      options['glyphMargin'],
      options['autoIndent'],
      options['overviewRulerLanes'],
    ], expected['defaults']);
    expect(selector!(<Object>[
      <String, Object>{'id': 'first'},
      <String, Object>{'id': 'second'}
    ], const <String, Object>{}, 'mode'), expected['selector']);
    expect(events, expected['events']);
    final dynamic a = api;
    expect(<Object?>[
      (a.editor as Map<String, Object>)['id'],
      (a.languages as Map<String, Object>)['id'],
      a.Emitter,
      a.Position,
    ], expected['api']);
  });
}
