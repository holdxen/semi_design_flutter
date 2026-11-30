// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/css/register.ts (351 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: `languages.onLanguage` / dynamic `getMode()` are injected via
// [CssRegistrationEnvironment]. Options use Map carriers, bridging
// cssMode.dart's CssLanguageServiceDefaults.
// Upgraded from the earlier 4-line placeholder (kept as [CssLanguageFeatures]).
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart' show IDisposable;
import './css_mode.dart' show CssLanguageServiceDefaults;

/// 1:1: `interface LanguageServiceDefaults`.
abstract class LanguageServiceDefaults implements CssLanguageServiceDefaults {
  String get languageId;
  Map<String, Object?> get options;
  Map<String, Object?> get diagnosticsOptions;
  Map<String, Object?> get modeConfiguration;
  Event<LanguageServiceDefaults> get onDidChangeEvent;
  void setOptions(Map<String, Object?> options);
  void setDiagnosticsOptions(Map<String, Object?> options);
  void setModeConfiguration(Map<String, Object?> modeConfiguration);
}

/// 1:1: `class LanguageServiceDefaultsImpl`.
class LanguageServiceDefaultsImpl implements LanguageServiceDefaults {
  final Emitter<LanguageServiceDefaults> _onDidChange =
      Emitter<LanguageServiceDefaults>();
  Map<String, Object?> _options = <String, Object?>{};
  Map<String, Object?> _modeConfiguration = <String, Object?>{};
  final String _languageId;

  LanguageServiceDefaultsImpl(
    this._languageId,
    Map<String, Object?> options,
    Map<String, Object?> modeConfiguration,
  ) {
    setOptions(options);
    setModeConfiguration(modeConfiguration);
  }

  @override
  String get languageId => _languageId;

  @override
  Map<String, Object?> get options => _options;

  @override
  Map<String, Object?> get diagnosticsOptions => _options;

  @override
  Map<String, Object?> get modeConfiguration => _modeConfiguration;

  @override
  Event<LanguageServiceDefaults> get onDidChangeEvent => _onDidChange.event;

  @override
  Object Function(void Function() callback) get onDidChange => (callback) {
        return _onDidChange.event((_) => callback());
      };

  @override
  void setOptions(Map<String, Object?> options) {
    _options = options.isEmpty ? <String, Object?>{} : options;
    _onDidChange.fire(this);
  }

  @override
  void setDiagnosticsOptions(Map<String, Object?> options) {
    setOptions(options);
  }

  @override
  void setModeConfiguration(Map<String, Object?> modeConfiguration) {
    _modeConfiguration =
        modeConfiguration.isEmpty ? <String, Object?>{} : modeConfiguration;
    _onDidChange.fire(this);
  }
}

/// 1:1: `const optionsDefault: Required<Options>`.
final Map<String, Object?> optionsDefault = <String, Object?>{
  'validate': true,
  'lint': <String, Object?>{
    'compatibleVendorPrefixes': 'ignore',
    'vendorPrefix': 'warning',
    'duplicateProperties': 'warning',
    'emptyRules': 'warning',
    'importStatement': 'ignore',
    'boxModel': 'ignore',
    'universalSelector': 'ignore',
    'zeroUnits': 'ignore',
    'fontFaceProperties': 'warning',
    'hexColorLength': 'error',
    'argumentsInColorFunction': 'error',
    'unknownProperties': 'warning',
    'ieHack': 'ignore',
    'unknownVendorSpecificProperties': 'ignore',
    'propertyIgnoredDueToDisplay': 'warning',
    'important': 'ignore',
    'float': 'ignore',
    'idSelector': 'ignore',
  },
  'data': <String, Object?>{'useDefaultDataProvider': true},
  'format': <String, Object?>{
    'newlineBetweenSelectors': true,
    'newlineBetweenRules': true,
    'spaceAroundSelectorSeparator': false,
    'braceStyle': 'collapse',
    'maxPreserveNewLines': null,
    'preserveNewLines': true,
  },
};

/// 1:1: `const modeConfigurationDefault: Required<ModeConfiguration>`.
final Map<String, Object?> modeConfigurationDefault = <String, Object?>{
  'completionItems': true,
  'hovers': true,
  'documentSymbols': true,
  'definitions': true,
  'references': true,
  'documentHighlights': true,
  'rename': true,
  'colors': true,
  'foldingRanges': true,
  'diagnostics': true,
  'selectionRanges': true,
  'documentFormattingEdits': true,
  'documentRangeFormattingEdits': true,
};

final LanguageServiceDefaults cssDefaults = LanguageServiceDefaultsImpl(
    'css', optionsDefault, modeConfigurationDefault);
final LanguageServiceDefaults scssDefaults = LanguageServiceDefaultsImpl(
    'scss', optionsDefault, modeConfigurationDefault);
final LanguageServiceDefaults lessDefaults = LanguageServiceDefaultsImpl(
    'less', optionsDefault, modeConfigurationDefault);

/// 1:1: environment seam for `languages.onLanguage` and `getMode()`.
class CssRegistrationEnvironment {
  CssRegistrationEnvironment({
    required this.onLanguagePrefix,
    required this.setupMode,
  });

  /// 1:1: `languages.onLanguage(languageId, callback)` -> IDisposable.
  final IDisposable Function(String languageId, void Function() callback)
      onLanguagePrefix;

  /// 1:1: `getMode().setupMode(defaults)`.
  final void Function(LanguageServiceDefaults defaults) setupMode;
}

/// 1:1: `languages.onLanguage('less'|'scss'|'css', ...)` registration block.
void registerCssLanguageServices(CssRegistrationEnvironment env) {
  env.onLanguagePrefix('less', () => env.setupMode(lessDefaults));
  env.onLanguagePrefix('scss', () => env.setupMode(scssDefaults));
  env.onLanguagePrefix('css', () => env.setupMode(cssDefaults));
}

/// 1:1: CSS data interface family.
class CSSDataConfiguration {
  CSSDataConfiguration({this.useDefaultDataProvider, this.dataProviders});
  final bool? useDefaultDataProvider;
  final Map<String, Object?>? dataProviders;
}

class CSSDataV1 {
  CSSDataV1({this.version, this.settings});
  final num? version;
  final List<CSSProperty>? settings;
}

class CSSProperty {
  CSSProperty({required this.name, this.children, this.values});
  final String name;
  final List<CSSProperty>? children;
  final List<String>? values;
}

/// Back-compat alias for the earlier placeholder carrier.
class CssLanguageFeatures {
  final String languageId = 'css';
}
