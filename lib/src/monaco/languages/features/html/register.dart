// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/html/register.ts (310 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: `languages.onLanguage` (not in the translated tree) and the
// dynamic `getMode()` import are injected through [HtmlRegistrationEnvironment].
// Options/ModeConfiguration use Map carriers, matching htmlMode.dart.
// Upgraded from the earlier 4-line placeholder (kept as [HtmlLanguageFeatures]).
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart' show IDisposable;
import './html_mode.dart' show HtmlLanguageServiceDefaults;

/// 1:1: `interface LanguageServiceDefaults` (bridges htmlMode defaults).
abstract class LanguageServiceDefaults implements HtmlLanguageServiceDefaults {
  /// 1:1: `IEvent<LanguageServiceDefaults> get onDidChange`.
  Event<LanguageServiceDefaults> get onDidChangeEvent;

  void setOptions(Map<String, Object?> options);
  void setModeConfiguration(Map<String, Object?> modeConfiguration);
}

/// 1:1: `interface LanguageServiceRegistration extends IDisposable`.
abstract class LanguageServiceRegistration implements IDisposable {
  LanguageServiceDefaults get defaults;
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
  void setModeConfiguration(Map<String, Object?> modeConfiguration) {
    _modeConfiguration =
        modeConfiguration.isEmpty ? <String, Object?>{} : modeConfiguration;
    _onDidChange.fire(this);
  }
}

/// 1:1: `const formatDefaults: Required<HTMLFormatConfiguration>`.
final Map<String, Object?> formatDefaults = <String, Object?>{
  'tabSize': 4,
  'insertSpaces': false,
  'wrapLineLength': 120,
  'unformatted':
      'default": "a, abbr, acronym, b, bdo, big, br, button, cite, code, dfn, em, i, img, input, kbd, label, map, object, q, samp, select, small, span, strong, sub, sup, textarea, tt, var',
  'contentUnformatted': 'pre',
  'indentInnerHtml': false,
  'preserveNewLines': true,
  'maxPreserveNewLines': null,
  'indentHandlebars': false,
  'endWithNewline': false,
  'extraLiners': 'head, body, /html',
  'wrapAttributes': 'auto',
};

/// 1:1: `const optionsDefault: Required<Options>`.
final Map<String, Object?> optionsDefault = <String, Object?>{
  'format': formatDefaults,
  'suggest': <String, Object?>{},
  'data': <String, Object?>{'useDefaultDataProvider': true},
};

const String htmlLanguageId = 'html';
const String handlebarsLanguageId = 'handlebars';
const String razorLanguageId = 'razor';

/// 1:1: `function getConfigurationDefault(languageId)`.
Map<String, Object?> getConfigurationDefault(String languageId) =>
    <String, Object?>{
      'completionItems': true,
      'hovers': true,
      'documentSymbols': true,
      'links': true,
      'documentHighlights': true,
      'rename': true,
      'colors': true,
      'foldingRanges': true,
      'selectionRanges': true,
      'diagnostics': languageId == htmlLanguageId,
      'documentFormattingEdits': languageId == htmlLanguageId,
      'documentRangeFormattingEdits': languageId == htmlLanguageId,
    };

/// 1:1: environment seam for `languages.onLanguage` and dynamic `getMode()`.
class HtmlRegistrationEnvironment {
  HtmlRegistrationEnvironment({
    required this.onLanguage,
    required this.setupMode,
  });

  /// 1:1: `languages.onLanguage(languageId, callback)` -> IDisposable.
  final IDisposable Function(String languageId, void Function() callback)
      onLanguage;

  /// 1:1: `getMode().setupMode(defaults)` -> IDisposable.
  final IDisposable Function(HtmlLanguageServiceDefaults defaults) setupMode;
}

/// 1:1: `function registerHTMLLanguageService(languageId, options?, modeConfiguration?)`.
LanguageServiceRegistration registerHTMLLanguageService(
  String languageId,
  HtmlRegistrationEnvironment env, [
  Map<String, Object?>? options,
  Map<String, Object?>? modeConfiguration,
]) {
  final Map<String, Object?> opt = options ?? optionsDefault;
  final Map<String, Object?> cfg =
      modeConfiguration ?? getConfigurationDefault(languageId);
  final LanguageServiceDefaultsImpl defaults = LanguageServiceDefaultsImpl(
      languageId, opt, cfg);

  IDisposable? mode;
  final IDisposable onLanguageListener = env.onLanguage(languageId, () {
    mode = env.setupMode(defaults);
  });
  return _Registration(defaults, onLanguageListener, () {
    mode?.dispose();
    mode = null;
  });
}

class _Registration implements LanguageServiceRegistration {
  _Registration(this.defaults, this._onLanguageListener, this._onModeDispose);
  @override
  final LanguageServiceDefaults defaults;
  final IDisposable _onLanguageListener;
  final void Function() _onModeDispose;

  @override
  void dispose() {
    _onLanguageListener.dispose();
    _onModeDispose();
  }
}

/// 1:1: `interface HTMLDataV1` and related data-provider types.
class HTMLDataV1 {
  HTMLDataV1({required this.version, this.tags, this.globalAttributes, this.valueSets});
  final num version;
  final List<ITagData>? tags;
  final List<IAttributeData>? globalAttributes;
  final List<IValueSet>? valueSets;
}

class IReference {
  IReference({required this.name, required this.url});
  final String name;
  final String url;
}

class ITagData {
  ITagData({required this.name, this.description, required this.attributes, this.references});
  final String name;
  final Object? description;
  final List<IAttributeData> attributes;
  final List<IReference>? references;
}

class IAttributeData {
  IAttributeData({required this.name, this.description, this.valueSet, this.values, this.references});
  final String name;
  final Object? description;
  final String? valueSet;
  final List<IValueData>? values;
  final List<IReference>? references;
}

class IValueData {
  IValueData({required this.name, this.description, this.references});
  final String name;
  final Object? description;
  final List<IReference>? references;
}

class IValueSet {
  IValueSet({required this.name, required this.values});
  final String name;
  final List<IValueData> values;
}

class MarkupContent {
  MarkupContent({required this.kind, required this.value});
  final String kind;
  final String value;
}

/// Back-compat alias for the earlier placeholder carrier.
class HtmlLanguageFeatures {
  final String languageId = htmlLanguageId;
}
