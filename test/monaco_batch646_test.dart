// 1:1 replay of codeAction.ts pure helpers.
// Truth: tool/ts2dart/_batch646_truth.cjs -> batch646_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/hierarchical_kind.dart'
    show HierarchicalKind;
import 'package:semi_design_flutter/src/monaco/editor/contrib/code_action/browser/code_action.dart'
    show
        ApplyCodeActionReason,
        asMessage,
        autoFixCommandId,
        codeActionCommandId,
        codeActionsComparator,
        codeActionsPreferredComparator,
        fixAllCommandId,
        getDocumentationFromProvider,
        organizeImportsCommandId,
        quickFixCommandId,
        refactorCommandId,
        refactorPreviewCommandId,
        sourceActionCommandId;
import 'package:semi_design_flutter/src/monaco/editor/contrib/code_action/common/types.dart'
    show CodeActionItem, ICodeAction;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch646_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

class _Action implements ICodeAction {
  bool? preferred;
  bool? ai;
  List<Object?>? diags;
  String? kindValue;
  _Action({this.preferred, this.ai, this.diags, this.kindValue});

  @override
  String? get kind => kindValue;
  @override
  bool? get isPreferred => preferred;
  @override
  Object? edit;
  bool? get isAI => ai;
  List<Object?>? get diagnostics => diags;
  bool? get disabled => null;
}

class _Err {
  final String message;
  _Err(this.message);
}

class _Provider {
  final Object? documentation;
  _Provider(this.documentation);
}

class _DocEntry {
  final String kind;
  final Object command;
  _DocEntry(this.kind, this.command);
}

String _s(Object? v) => v == null ? 'undefined' : v.toString();

void main() {
  group('codeAction.ts (1:1 truth replay)', () {
    test('command id constants', () {
      expect(codeActionCommandId, _t['const:codeActionCommandId']);
      expect(quickFixCommandId, _t['const:quickFixCommandId']);
      expect(autoFixCommandId, _t['const:autoFixCommandId']);
      expect(refactorCommandId, _t['const:refactorCommandId']);
      expect(refactorPreviewCommandId, _t['const:refactorPreviewCommandId']);
      expect(sourceActionCommandId, _t['const:sourceActionCommandId']);
      expect(organizeImportsCommandId, _t['const:organizeImportsCommandId']);
      expect(fixAllCommandId, _t['const:fixAllCommandId']);
    });

    test('ApplyCodeActionReason', () {
      expect(ApplyCodeActionReason.OnSave, _t['reason:OnSave']);
      expect(ApplyCodeActionReason.FromProblemsView, _t['reason:FromProblemsView']);
      expect(ApplyCodeActionReason.FromCodeActions, _t['reason:FromCodeActions']);
      expect(ApplyCodeActionReason.FromAILightbulb, _t['reason:FromAILightbulb']);
      expect(ApplyCodeActionReason.FromProblemsHover, _t['reason:FromProblemsHover']);
    });

    test('codeActionsPreferredComparator', () {
      expect(
          codeActionsPreferredComparator(
              _Action(preferred: true), _Action(preferred: false)),
          _t['pref:trueVsFalse']);
      expect(
          codeActionsPreferredComparator(
              _Action(preferred: false), _Action(preferred: true)),
          _t['pref:falseVsTrue']);
      expect(
          codeActionsPreferredComparator(
              _Action(preferred: true), _Action(preferred: true)),
          _t['pref:both']);
      expect(codeActionsPreferredComparator(_Action(), _Action()), _t['pref:none']);
    });

    test('codeActionsComparator (AI / diagnostics / preferred)', () {
      CodeActionItem item(_Action a) => CodeActionItem(a, null);
      expect(codeActionsComparator(item(_Action(ai: true)), item(_Action(ai: false))),
          _t['cmp:aiFirst']);
      expect(codeActionsComparator(item(_Action(ai: false)), item(_Action(ai: true))),
          _t['cmp:aiSecond']);
      expect(codeActionsComparator(item(_Action(diags: <Object?>[1])), item(_Action())),
          _t['cmp:diagVsNone']);
      expect(codeActionsComparator(item(_Action()), item(_Action(diags: <Object?>[1]))),
          _t['cmp:noneVsDiag']);
      expect(
          codeActionsComparator(
              item(_Action(diags: <Object?>[1], preferred: true)),
              item(_Action(diags: <Object?>[2], preferred: false))),
          _t['cmp:diagBothPreferred']);
      expect(
          codeActionsComparator(item(_Action(preferred: true)), item(_Action(preferred: false))),
          _t['cmp:noDiagPreferred']);
    });

    test('asMessage', () {
      expect(asMessage('oops'), _t['msg:string']);
      expect(asMessage(_Err('boom')), _t['msg:error']);
      expect(_s(asMessage(42)), _t['msg:number']);
      expect(_s(asMessage(null)), _t['msg:null']);
    });

    test('getDocumentationFromProvider', () {
      Object provider(List<Object?>? docs) => _Provider(docs);
      final List<Object?> commands = <Object?>[
        _DocEntry('quickfix', <String, Object?>{'id': 'quickfix.cmd'}),
        _DocEntry('quickfix.specific', <String, Object?>{'id': 'specific.cmd'}),
        _DocEntry('refactor', <String, Object?>{'id': 'refactor.cmd'}),
      ];
      final dynamic none = getDocumentationFromProvider(provider(null), <ICodeAction>[], null);
      expect(_s(none), _t['doc:none']);
      expect(
          (getDocumentationFromProvider(provider(commands), <ICodeAction>[], HierarchicalKind('quickfix'))
              as Map<String, Object?>)['id'],
          _t['doc:onlyQuickfix']);
      expect(
          (getDocumentationFromProvider(provider(commands), <ICodeAction>[], HierarchicalKind('quickfix.specific'))
              as Map<String, Object?>)['id'],
          _t['doc:onlySpecific']);
      expect(
          (getDocumentationFromProvider(
                  provider(commands), <ICodeAction>[_Action(kindValue: 'refactor.extract')], null)
              as Map<String, Object?>)['id'],
          _t['doc:byActionKind']);
      expect(
          _s(getDocumentationFromProvider(provider(commands), <ICodeAction>[], HierarchicalKind('source'))),
          _t['doc:noMatch']);
    });
  });
}
