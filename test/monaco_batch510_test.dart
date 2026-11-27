// 1:1 replay of standaloneGotoLineQuickAccess.ts.
// Truth: tool/ts2dart/_batch510_truth.cjs -> batch510_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/standalone/browser/quickAccess/standaloneGotoLineQuickAccess.dart'
    show
        GotoLineAction,
        GotoOffsetAction,
        StandaloneGotoLineQuickAccessProvider,
        registerStandaloneGotoLineQuickAccess;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart' show IContextKeyServiceType;
import '../lib/src/monaco/editor/browser/services/codeEditorService.dart'
    show ICodeEditorServiceType;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../lib/src/monaco/platform/quickinput/common/quickAccess.dart'
    show Extensions, IQuickAccessProviderHelp, IQuickAccessRegistry, quickAccessRegistryRegistration;
import '../lib/src/monaco/platform/quickinput/common/quickInput.dart'
    show IQuickInputService;
import '../lib/src/monaco/platform/registry/common/platform.dart' show Registry;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch510_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _EditorService
    implements ICodeEditorServiceType, IContextKeyServiceType {
  @override
  Object? getContribution(Object id) => null;
  @override
  Object? getFocusedCodeEditor() => <String, Object>{'tag': 'editor'};
  @override
  Object? getActiveCodeEditor() => null;
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName.toString().contains('Brand')) return null;
    return super.noSuchMethod(inv);
  }
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.shown);
  final List<String> shown;
  @override
  Object? get(Object id) => id == IQuickInputService ? _QuickInput(shown) : null;
}

class _QuickInput {
  _QuickInput(this.shown);
  final List<String> shown;
  Object get quickAccess => _QuickAccessController(shown);
}

class _QuickAccessController {
  _QuickAccessController(this.shown);
  final List<String> shown;
  void show(String prefix) => shown.add(prefix);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('StandaloneGotoLineQuickAccess matches real TS truth', () {
    final StandaloneGotoLineQuickAccessProvider provider =
        StandaloneGotoLineQuickAccessProvider(_EditorService(), Object());
    expect((provider.activeTextEditorControl as dynamic)['tag'],
        expected['active'], reason: 'active');

    final List<String> shownLine = <String>[];
    GotoLineAction().run(_Accessor(shownLine), Object(), null);
    expect(shownLine, expected['show0'], reason: 'show0');
    final List<String> shownOffset = <String>[];
    GotoOffsetAction().run(_Accessor(shownOffset), Object(), null);
    expect(shownOffset, expected['show1'], reason: 'show1');

    quickAccessRegistryRegistration.toString();
    registerStandaloneGotoLineQuickAccess();
    final IQuickAccessRegistry registry =
        Registry.as(Extensions.Quickaccess) as IQuickAccessRegistry;
    final List<Object> providers = registry.getQuickAccessProviders(_EditorService());
    final List<dynamic> expectedProviders =
        (expected['registrations'] as Map<String, dynamic>)['providers'] as List<dynamic>;
    expect(providers.length >= expectedProviders.length, true, reason: 'count');
    for (final dynamic exp in expectedProviders) {
      final Object? match = providers.cast<dynamic>().cast<Object?>().firstWhere(
          (Object? p) => (p as dynamic).prefix == exp['prefix']);
      final List<IQuickAccessProviderHelp> help =
          (match as dynamic).helpEntries as List<IQuickAccessProviderHelp>;
      expect(help[0].description, exp['help'][0]['description']);
      expect(help[0].commandId, exp['help'][0]['commandId']);
    }
  });
}
