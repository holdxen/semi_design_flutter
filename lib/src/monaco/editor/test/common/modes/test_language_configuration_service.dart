// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/testLanguageConfigurationService.ts
// @bfbf12b
// Translated 1:1. Test helper: a minimal LanguageConfigurationService backed
// by a LanguageConfigurationRegistry, forwarding registry changes.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../common/languages/language_configuration.dart'
    show LanguageConfiguration;
import '../../../common/languages/language_configuration_registry.dart'
    show
        LanguageConfigurationChangeEvent,
        LanguageConfigurationRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;

/// 1:1: `export class TestLanguageConfigurationService extends Disposable`
class TestLanguageConfigurationService extends Disposable {
  TestLanguageConfigurationService() {
    register(_registry.onDidChange((LanguageConfigurationChangeEvent e) =>
        _onDidChange.fire(LanguageConfigurationServiceChangeEvent(e.languageId))));
  }

  final LanguageConfigurationRegistry _registry = LanguageConfigurationRegistry();
  final Emitter<LanguageConfigurationServiceChangeEvent> _onDidChange =
      Emitter<LanguageConfigurationServiceChangeEvent>();

  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _onDidChange.event;

  IDisposable registerConfiguration(String languageId, LanguageConfiguration configuration,
      [int? priority]) {
    return _registry.registerConfiguration(
        languageId, configuration, priority ?? 0);
  }

  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _registry.getLanguageConfiguration(languageId) ??
          ResolvedLanguageConfiguration(languageId, LanguageConfiguration());
}
