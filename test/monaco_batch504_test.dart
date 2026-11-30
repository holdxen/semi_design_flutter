// 1:1 replay of standaloneCommandsQuickAccess.ts.
// Truth: tool/ts2dart/_batch504_truth.cjs -> batch504_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/standalone/browser/quick_access/standalone_commands_quick_access.dart'
    show GotoLineAction, StandaloneCommandsQuickAccessProvider, registerStandaloneCommandsQuickAccess;
import '../lib/src/monaco/editor/browser/services/code_editor_service.dart'
    show ICodeEditorServiceType;
import '../lib/src/monaco/platform/commands/common/commands.dart'
    show ICommandServiceType;
import '../lib/src/monaco/platform/configuration/common/configuration.dart'
    show IConfigurationServiceType;
import '../lib/src/monaco/platform/log/common/log.dart' show ILogServiceType;
import '../lib/src/monaco/platform/storage/common/storage.dart'
    show IStorageServiceType;
import '../lib/src/monaco/platform/quickinput/browser/commands_quick_access.dart'
    show CommandsHistory;
import '../lib/src/monaco/platform/dialogs/common/dialogs.dart'
    show IDialogServiceType;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType, ServicesAccessor;
import '../lib/src/monaco/platform/keybinding/common/keybinding.dart'
    show IKeybindingServiceType;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKeyServiceType;
import '../lib/src/monaco/platform/quickinput/common/quick_access.dart'
    show Extensions, IQuickAccessProviderHelp, IQuickAccessRegistry, quickAccessRegistryRegistration;
import '../lib/src/monaco/platform/quickinput/common/quick_input.dart'
    show IQuickInputService;
import '../lib/src/monaco/platform/registry/common/platform.dart' show Registry;
import '../lib/src/monaco/platform/telemetry/common/telemetry.dart'
    show ITelemetryServiceType;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch504_truth.json').readAsStringSync())
        as Map<String, dynamic>);

/// One noSuchMethod carrier for all service interfaces the provider reads.
class _Services
    implements
        IInstantiationServiceType,
        IKeybindingServiceType,
        ICommandServiceType,
        ITelemetryServiceType,
        IDialogServiceType,
        ICodeEditorServiceType,
        IContextKeyServiceType {
  _Services(this.focused);
  final Object? focused;
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #getFocusedCodeEditor) return focused;
    if (inv.memberName == #getActiveCodeEditor) return null;
    if (inv.memberName.toString().contains('serviceBrand')) return null;
    if (inv.memberName == #invokeFunction) {
      return CommandsHistory(_StorageServices(), _ConfigServices(), _LogServices());
    }
    return super.noSuchMethod(inv);
  }
}

class _StorageServices implements IStorageServiceType {
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #get || inv.memberName == #getValue) return null;
    if (inv.memberName == #onWillSaveState) {
      return (dynamic listener, [dynamic a, dynamic b]) => const _NoopDisposable();
    }
    return null;
  }
}

class _ConfigServices implements IConfigurationServiceType {
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #getValue) return null;
    if (inv.memberName == #onDidChangeConfiguration) {
      return (dynamic listener, [dynamic a, dynamic b]) => const _NoopDisposable();
    }
    return null;
  }
}

class _LogServices implements ILogServiceType {
  @override
  dynamic noSuchMethod(Invocation inv) => null;
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _EditorControl {
  _EditorControl(this.id);
  final String id;
  String getId() => id;
}

class _QuickInputService {
  _QuickInputService(this.shown);
  final List<String> shown;
  Object get quickAccess => _QuickAccess(shown);
}

class _QuickAccess {
  _QuickAccess(this.shown);
  final List<String> shown;
  void show(String prefix) => shown.add(prefix);
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.quickInput);
  final Object quickInput;
  @override
  Object? get(Object id) => id == IQuickInputService ? quickInput : null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('StandaloneCommandsQuickAccessProvider matches real TS truth', () {
    final _Services services = _Services(_EditorControl('editor'));
    final StandaloneCommandsQuickAccessProvider provider =
        StandaloneCommandsQuickAccessProvider(
      services,
      services,
      services,
      services,
      services,
      services,
    );
    expect(
      (provider.activeTextEditorControl as dynamic).getId(),
      expected['activeEditor'],
      reason: 'activeEditor',
    );
    expect(provider.hasAdditionalCommandPicks(':', CancellationToken.none),
        expected['additional'],
        reason: 'additional');
    expect(StandaloneCommandsQuickAccessProvider.PREFIX, ':');
    expect(GotoLineAction.ID, 'editor.action.quickCommand');

    final List<String> shown = <String>[];
    GotoLineAction().run(_Accessor(_QuickInputService(shown)), Object(), null);
    expect(shown, expected['show'], reason: 'show');

    quickAccessRegistryRegistration.toString(); // trigger module-level registration
    final IQuickAccessRegistry registry =
        Registry.as(Extensions.Quickaccess) as IQuickAccessRegistry;
    registerStandaloneCommandsQuickAccess();
    final List<IQuickAccessProviderHelp> help = registry
        .getQuickAccessProviders(services)
        .where((Object p) => (p as dynamic).prefix == ':')
        .expand((Object p) => (p as dynamic).helpEntries as List<IQuickAccessProviderHelp>)
        .toList();
    final Map<String, Object?> registrations =
        expected['registrations'] as Map<String, Object?>;
    final List<dynamic> expectedHelp =
        (registrations['providers'] as List<dynamic>)[0]['help'] as List<dynamic>;
    expect(help.length, expectedHelp.length, reason: 'help count');
    expect(help[0].description, expectedHelp[0]['description']);
    expect(help[0].commandId, expectedHelp[0]['commandId']);
  });
}
