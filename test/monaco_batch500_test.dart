// 1:1 replay of unusualLineTerminators.ts.
// Truth: tool/ts2dart/_batch500_truth.cjs -> batch500_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/config/editor_options.dart' show EditorOption;
import '../lib/src/monaco/editor/contrib/unusual_line_terminators/browser/unusual_line_terminators.dart'
    show UnusualLineTerminatorsDetector;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch500_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Disposable implements IDisposable {
  const _Disposable();
  @override
  void dispose() {}
}

class _ConfirmResult {
  _ConfirmResult(this.confirmed);
  final bool confirmed;
}

class _Editor {
  _Editor(this.calls, this.config, this.readOnly, this.noModel);

  final List<Object?> calls;
  String config;
  final bool readOnly;
  final bool noModel;
  final Map<String, Object> listeners = <String, Object>{};

  Object Function() getModel = () => Object();

  Object? getOption(int option) =>
      option == EditorOption.readOnly ? readOnly : config;
  bool hasModel() => !noModel;
  List<String> getSelections() => <String>['sel'];

  IDisposable onDidChangeConfiguration(void Function(Object) cb) {
    listeners['config'] = cb;
    return const _Disposable();
  }

  IDisposable onDidChangeModel(void Function() cb) {
    listeners['model'] = cb;
    return const _Disposable();
  }

  IDisposable onDidChangeModelContent(void Function(Object) cb) {
    listeners['content'] = cb;
    return const _Disposable();
  }
}

class _CodeEditorService {
  _CodeEditorService(this.calls, this.preIgnore);

  final List<Object?> calls;
  final bool preIgnore;
  final Map<String, Object> props = <String, Object>{};

  Object? getModelProperty(URI uri, String key) =>
      preIgnore && key == 'ignoreUnusualLineTerminators' ? true : props[key];

  void setModelProperty(URI uri, String key, Object value) {
    props[key] = value;
    calls.add('prop:$key:$value');
  }
}

class _DialogService {
  _DialogService(this.calls, this.confirmed);

  final List<Object?> calls;
  final bool confirmed;

  Future<_ConfirmResult> confirm(Map<String, Object?> options) async {
    calls.add('confirm:${options['title']}');
    return _ConfirmResult(confirmed);
  }
}

Future<List<Object?>> _scenario(Map<String, dynamic> opts) async {
  final List<Object?> calls = <Object?>[];
  final _Editor editor = _Editor(
    calls,
    opts['config'] as String,
    opts['readOnly'] as bool? ?? false,
    opts['noModel'] as bool? ?? false,
  );
  // The model is recreated on every getModel call in the TS fake; mirror by
  // installing a capturing model on the editor itself.
  final _CapturingModel model =
      _CapturingModel(calls, opts['unusual'] as bool? ?? true);
  editor.getModel = () => model;
  final _CodeEditorService codeEditorService =
      _CodeEditorService(calls, opts['preIgnore'] as bool? ?? false);
  final _DialogService dialogService =
      _DialogService(calls, opts['confirm'] as bool? ?? false);
  final UnusualLineTerminatorsDetector detector =
      UnusualLineTerminatorsDetector(editor, dialogService, codeEditorService);

  final String? fire = opts['fire'] as String?;
  if (fire == 'config') {
    editor.config = 'auto';
    (editor.listeners['config']! as void Function(Object))(_HasChanged(true));
  } else if (fire == 'content') {
    (editor.listeners['content']! as void Function(Object))(_HasChanged(false));
  } else if (fire == 'undo') {
    (editor.listeners['content']! as void Function(Object))(_IsUndoing());
  }
  await Future<void>.delayed(Duration.zero);
  detector.dispose();
  return calls;
}

class _HasChanged {
  _HasChanged(this.value);
  final bool value;
  bool hasChanged(int option) => value;
}

class _IsUndoing {
  final bool isUndoing = true;
}

class _CapturingModel {
  _CapturingModel(this.calls, this.unusual);
  final List<Object?> calls;
  final bool unusual;
  final URI uri = URI.parse('file:///a.ts');
  bool mightContainUnusualLineTerminators() => unusual;
  void removeUnusualLineTerminators(Object selections) =>
      calls.add('remove:${(selections as List).length}');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  Future<void> check(String name, Map<String, dynamic> opts) async {
    expect(await _scenario(opts), expected[name], reason: name);
  }

  test('UnusualLineTerminatorsDetector matches real TS truth', () async {
    await check('off', <String, dynamic>{'config': 'off', 'unusual': true});
    await check('auto', <String, dynamic>{'config': 'auto', 'unusual': true});
    await check('outputScheme', <String, dynamic>{
      'config': 'auto',
      'unusual': true,
      'uri': 'output:///x',
    });
    await check('noUnusual', <String, dynamic>{
      'config': 'auto',
      'unusual': false,
    });
    await check('promptNo', <String, dynamic>{
      'config': 'prompt',
      'unusual': true,
      'confirm': false,
    });
    await check('promptYes', <String, dynamic>{
      'config': 'prompt',
      'unusual': true,
      'confirm': true,
    });
    await check('ignored', <String, dynamic>{
      'config': 'auto',
      'unusual': true,
      'preIgnore': true,
    });
    await check('readOnly', <String, dynamic>{
      'config': 'auto',
      'unusual': true,
      'readOnly': true,
    });
    await check('configChange', <String, dynamic>{
      'config': 'off',
      'unusual': true,
      'fire': 'config',
    });
    await check('contentUndo', <String, dynamic>{
      'config': 'off',
      'unusual': true,
      'fire': 'undo',
    });
  });
}
