// 1:1 replay of editor/standalone/browser/quick_access/standaloneGotoSymbolQuickAccess.ts.
// Truth: tool/ts2dart/_batch569_truth.cjs -> batch569_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart'
    show IDisposable, toDisposable;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;
import '../lib/src/monaco/editor/standalone/browser/quick_access/standalone_goto_symbol_quick_access.dart'
    show
        AbstractGotoSymbolQuickAccessProvider,
        GotoSymbolAction,
        StandaloneGotoSymbolQuickAccessEnvironment,
        StandaloneGotoSymbolQuickAccessProvider,
        registerStandaloneGotoSymbolQuickAccess;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch569_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _EditorService {
  Object getFocusedCodeEditor() => 'editor1';
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.events);
  final List<Object?> events;
  @override
  Object? get(ServiceIdentifier id) => _QuickInput(events, events);
}

class _QuickInput {
  _QuickInput(this.events, this.accessEvents);
  final List<Object?> events;
  final List<Object?> accessEvents;
  Object get quickAccess => _QuickAccess(accessEvents);
}

class _QuickAccess {
  _QuickAccess(this.events);
  final List<Object?> events;
  void show(String prefix, Object options) =>
      events.add('show:$prefix:${(options as Map)['itemActivation']}');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerStandaloneGotoSymbolQuickAccess(
        StandaloneGotoSymbolQuickAccessEnvironment(
      registerAction: (String id) => events.add('action:$id'),
      registerQuickAccessProvider: (Map<String, Object?> provider) => events.add(
          'provider:${provider['prefix']}:${jsonEncode(provider['helpEntries'])}'),
    ));
    expect(events, expected['registrations']);
  });

  test('provider and action match real TS truth', () {
    final StandaloneGotoSymbolQuickAccessProvider provider =
        StandaloneGotoSymbolQuickAccessProvider(
      _EditorService(),
      const <String, Object>{},
      const <String, Object>{},
    );
    expect(provider.activeTextEditorControl, expected['activeEditor']);
    expect(GotoSymbolAction.ID, expected['actionId']);

    final GotoSymbolAction action = GotoSymbolAction();
    expect(<String, Object?>{
      'id': action.options.id,
      'label': action.label,
      'alias': action.alias,
      'primary': (action.options.kbOpts as dynamic).primary,
      'weight': (action.options.kbOpts as dynamic).weight,
      'group': (action.actionOptions.contextMenuOpts as dynamic).group,
      'order': (action.actionOptions.contextMenuOpts as dynamic).order,
    }, expected['actionOpts']);

    final List<Object?> events = <Object?>[];
    action.run(_Accessor(events), const <String, Object>{});
    expect(events, expected['run']);
  });
}
