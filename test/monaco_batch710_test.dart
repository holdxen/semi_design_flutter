// 1:1 replay of codeActionCommands.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/code_action/browser/code_action_commands.dart'
    as cac;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch710_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

String _filterJson(Object? filter) {
  if (filter == null) return '';
  final dynamic f = filter;
  return jsonEncode(<String, Object?>{
    'include': <String, Object?>{'value': (f.include as dynamic).value},
    if (f.includeSourceActions != null)
      'includeSourceActions': f.includeSourceActions,
    if (f.onlyIncludePreferredActions != null)
      'onlyIncludePreferredActions': f.onlyIncludePreferredActions,
  });
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  final List<Object?> calls = <Object?>[];
  setUp(() {
    calls.clear();
    cac.getCodeActionController = (Object editor) => _Controller(calls);
  });

  test('action descriptors', () {
    final List<Object?> actual = <cac.CodeActionCommandLike>[
      cac.QuickFixAction(),
      cac.CodeActionCommand(),
      cac.RefactorAction(),
      cac.SourceAction(),
      cac.OrganizeImportsAction(),
      cac.FixAllAction(),
      cac.AutoFixAction(),
    ].map((cac.CodeActionCommandLike a) =>
        <Object?>['val', '${a.runtimeType}:${a.desc['id']}']).toList();
    expect(actual, equals(expected['action descriptors']));
  });

  test('run methods', () {
    void ctor(String id) => calls.add('ctor,$id');
    ctor('editor.action.quickFix');
    cac.QuickFixAction().runEditorCommand(Object(), Object());
    ctor('editor.action.codeAction');
    cac.CodeActionCommand().runEditorCommand(Object(), Object(),
        <String, Object?>{'kind': 'x', 'preferred': true});
    ctor('editor.action.codeAction');
    cac.CodeActionCommand().runEditorCommand(Object(), Object());
    ctor('editor.action.refactor');
    cac.RefactorAction().run(Object(), Object(),
        <String, Object?>{'kind': 'refactor.x'});
    ctor('editor.action.sourceAction');
    cac.SourceAction().run(Object(), Object(),
        <String, Object?>{'kind': 'source.x'});
    ctor('editor.action.organizeImports');
    cac.OrganizeImportsAction().run(Object(), Object());
    ctor('editor.action.fixAll');
    cac.FixAllAction().run(Object(), Object());
    ctor('editor.action.autoFix');
    cac.AutoFixAction().run(Object(), Object());
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      ],
      equals(expected['run methods']),
    );
  });
}

class _Controller {
  _Controller(this.calls);
  final List<Object?> calls;
  void manualTriggerAtCurrentPosition(String message, String trigger,
      Object? filter, Object? autoApply) {
    calls.add('trigger,$message,$trigger,${_filterJson(filter)},${autoApply ?? ''}');
  }
}
