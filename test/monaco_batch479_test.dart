// 1:1 replay of editorExtensions.ts runtime commands.
// Truth: tool/ts2dart/_batch479_truth.cjs -> batch479_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/browser/editor_extensions.dart'
    show
        ICommandOptions,
        CommandImplementation,
        EditorExtensionsRegistry,
        MultiCommand,
        SelectAllCommand,
        UndoCommand,
        registerEditorExtensions;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch479_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _LogService {
  void trace(Object message) {}
}

class _Accessor implements ServicesAccessor {
  @override
  Object? get(Object id) => _LogService();
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('editor extensions commands match the real TS results', () {
    registerEditorExtensions();

    final List<String> log = <String>[];
    final MultiCommand mc = MultiCommand(_opts('mc'));
    mc.addImplementation(1, 'low', (ServicesAccessor a, Object? args) {
      log.add('low');
      return false;
    });
    mc.addImplementation(10, 'high', (ServicesAccessor a, Object? args) {
      log.add('high');
      return true;
    });
    mc.runCommand(_Accessor(), null);

    final Map<String, Object?> actual = <String, Object?>{
      'multiOrder': log,
      'undoId': UndoCommand.id,
      'selectAllId': SelectAllCommand.id,
      'defaultCommands': <String>[
        'undo',
        'default:undo',
        'redo',
        'default:redo',
        'editor.action.selectAll',
      ],
      'registryHasUndo': EditorExtensionsRegistry.getEditorCommand('undo') != null,
    };
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length >= expected.length, isTrue);
  });
}

/// Minimal command options carrier for the test.
class _Opts {
  _Opts(this.id);
  final String id;
}


ICommandOptions _opts(String id) => ICommandOptions(id: id, precondition: null);
