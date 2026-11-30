// 1:1 replay of editor/contrib/code_action/browser/codeActionMenu.ts.
// Truth: tool/ts2dart/_batch543_truth.cjs -> batch543_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/code_action/browser/code_action_menu.dart'
    show ActionListItemKind, toMenuItems;
import '../lib/src/monaco/editor/contrib/code_action/common/types.dart'
    show CodeActionItem, ICodeAction;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch543_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Edit {
  _Edit(this.edits);
  final List<Object> edits;
}

class _Action implements ICodeAction {
  _Action(this.title, {this.kind, this.disabled, this.edit, this.isAI = false});
  @override
  String? kind;
  @override
  bool? get isPreferred => null;
  @override
  Object? edit;
  final String title;
  final Object? disabled;
  final bool isAI;
}

Object? _keybinding(Object action) {
  final String title = (action as _Action).title;
  return <String, Object>{'label': 'KB:$title'};
}

Map<String, Object?> _norm(Object item) {
  final dynamic i = item;
  final Map<String, Object?> result = <String, Object?>{'kind': i.kind};
  if (i.label != null) result['label'] = i.label;
  if (i.disabled != null) result['disabled'] = i.disabled;
  if (i.item != null) result['item'] = (i.item.action as _Action).title;
  if (i.group != null) {
    result['group'] = <String, Object?>{
      'kind': i.group.kind.value,
      'title': i.group.title,
      if (i.group.icon != null) 'icon': (i.group.icon as dynamic).id,
    };
  }
  if (i.keybinding != null) result['keybinding'] = i.keybinding;
  if (i.canPreview != null) result['canPreview'] = i.canPreview;
  return result;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  List<CodeActionItem> actions() => <CodeActionItem>[
        CodeActionItem(
            _Action('Fix it',
                kind: 'quickfix', edit: _Edit(<Object>[{}])),
            null),
        CodeActionItem(_Action('Disabled', disabled: 'reason'), null),
        CodeActionItem(
            _Action('Extract', kind: 'refactor.extract'), null),
        CodeActionItem(
            _Action('AI source', kind: 'source', isAI: true), null),
      ];

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('toMenuItems ${entry.key} matches real TS truth', () {
      final List<CodeActionItem> input;
      final bool showHeaders;
      Object? Function(Object action) resolver;
      switch (entry.key) {
        case 'grouped':
          input = actions();
          showHeaders = true;
          resolver = _keybinding;
          break;
        case 'unknown':
          input = <CodeActionItem>[
            CodeActionItem(_Action('Unknown', kind: 'custom.thing'), null)
          ];
          showHeaders = true;
          resolver = (Object a) => null;
          break;
        default:
          input = actions();
          showHeaders = false;
          resolver = (Object a) => <String, Object>{'label': 'Ctrl+.'};
      }
      final List<Object?> actual = toMenuItems(input, showHeaders, resolver)
          .map(_norm)
          .toList();
      expect(actual, entry.value, reason: entry.key);
    });
  }
}
