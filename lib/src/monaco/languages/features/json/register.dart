// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/json/register.ts (361 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: `languages.register` / `languages.onLanguage` / dynamic `getMode()`
// are injected through [JsonRegistrationEnvironment]. Options use Map carriers,
// bridging jsonMode.dart's JsonLanguageServiceDefaults.
// Upgraded from the earlier 4-line placeholder (kept as [JsonLanguageFeatures]).
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart' show IDisposable;
import './json_mode.dart' show JsonLanguageServiceDefaults;

// ---- JSON service types (AST interface family) ----

abstract class BaseASTNode {
  String get type;
  Object? get parent;
  int get offset;
  int get length;
  List<Object>? get children;
  Object? get value;
}

abstract class ObjectASTNode implements BaseASTNode {
  List<PropertyASTNode> get properties;
}

abstract class PropertyASTNode implements BaseASTNode {
  StringASTNode get keyNode;
  Object? get valueNode;
  int? get colonOffset;
}

abstract class ArrayASTNode implements BaseASTNode {
  List<Object> get items;
}

abstract class StringASTNode implements BaseASTNode {
  String get value;
}

abstract class NumberASTNode implements BaseASTNode {
  num get value;
  bool get isInteger;
}

abstract class BooleanASTNode implements BaseASTNode {
  bool get value;
}

abstract class NullASTNode implements BaseASTNode {
  Object? get value;
}

/// 1:1: `interface LanguageServiceDefaults`.
abstract class LanguageServiceDefaults implements JsonLanguageServiceDefaults {
  String get languageId;
  Map<String, Object?> get diagnosticsOptions;
  Map<String, Object?> get modeConfiguration;
  Event<LanguageServiceDefaults> get onDidChangeEvent;
  void setDiagnosticsOptions(Map<String, Object?> options);
  void setModeConfiguration(Map<String, Object?> modeConfiguration);
}

/// 1:1: `class LanguageServiceDefaultsImpl`.
class LanguageServiceDefaultsImpl implements LanguageServiceDefaults {
  final Emitter<LanguageServiceDefaults> _onDidChange =
      Emitter<LanguageServiceDefaults>();
  Map<String, Object?> _diagnosticsOptions = <String, Object?>{};
  Map<String, Object?> _modeConfiguration = <String, Object?>{};
  final String _languageId;

  LanguageServiceDefaultsImpl(
    this._languageId,
    Map<String, Object?> diagnosticsOptions,
    Map<String, Object?> modeConfiguration,
  ) {
    setDiagnosticsOptions(diagnosticsOptions);
    setModeConfiguration(modeConfiguration);
  }

  @override
  String get languageId => _languageId;

  /// 1:1: bridge to jsonMode.dart's `id`.
  @override
  String get id => _languageId;

  @override
  Map<String, Object?> get diagnosticsOptions => _diagnosticsOptions;

  @override
  Map<String, Object?> get modeConfiguration => _modeConfiguration;

  @override
  Event<LanguageServiceDefaults> get onDidChangeEvent => _onDidChange.event;

  @override
  Object Function(Object Function(Object newDefaults) callback)
      get onDidChange => (cb) => _onDidChange.event((d) => cb(d));

  @override
  void setDiagnosticsOptions(Map<String, Object?> options) {
    _diagnosticsOptions = options.isEmpty ? <String, Object?>{} : options;
    _onDidChange.fire(this);
  }

  @override
  void setModeConfiguration(Map<String, Object?> modeConfiguration) {
    _modeConfiguration =
        modeConfiguration.isEmpty ? <String, Object?>{} : modeConfiguration;
    _onDidChange.fire(this);
  }
}

/// 1:1: `const diagnosticDefault: Required<DiagnosticsOptions>`.
final Map<String, Object?> diagnosticDefault = <String, Object?>{
  'validate': true,
  'allowComments': true,
  'schemas': <Object?>[],
  'enableSchemaRequest': false,
  'schemaRequest': 'warning',
  'schemaValidation': 'warning',
  'comments': 'error',
  'trailingCommas': 'error',
};

/// 1:1: `const modeConfigurationDefault: Required<ModeConfiguration>`.
final Map<String, Object?> modeConfigurationDefault = <String, Object?>{
  'documentFormattingEdits': true,
  'documentRangeFormattingEdits': true,
  'completionItems': true,
  'hovers': true,
  'documentSymbols': true,
  'tokens': true,
  'colors': true,
  'foldingRanges': true,
  'diagnostics': true,
  'selectionRanges': true,
};

/// 1:1: `export const jsonDefaults: LanguageServiceDefaults`.
final LanguageServiceDefaults jsonDefaults = LanguageServiceDefaultsImpl(
  'json',
  diagnosticDefault,
  modeConfigurationDefault,
);

/// 1:1: `export interface IJSONWorker`.
abstract class IJSONWorker {
  Future<Object?> parseJSONDocument(String uri);
  Future<List<Object>> getMatchingSchemas(String uri);
}

/// 1:1: environment seam for `languages.register/onLanguage` and `getMode()`.
class JsonRegistrationEnvironment {
  JsonRegistrationEnvironment({
    required this.registerLanguage,
    required this.onLanguage,
    required this.getWorkerFactory,
    required this.setupMode,
  });

  final void Function(Map<String, Object?> registration) registerLanguage;
  final IDisposable Function(String languageId, void Function() callback)
      onLanguage;
  final Future<Object> Function() getWorkerFactory;
  final void Function(LanguageServiceDefaults defaults) setupMode;
}

/// 1:1: `export const getWorker = ...`.
Future<Object> getWorker(JsonRegistrationEnvironment env) =>
    env.getWorkerFactory();

/// 1:1: side-effect registration block (`languages.register` / `onLanguage`).
/// Kept explicit so the registration data and wiring are preserved 1:1.
void registerJsonLanguageService(JsonRegistrationEnvironment env) {
  env.registerLanguage(<String, Object?>{
    'id': 'json',
    'extensions': <String>[
      '.json', '.bowerrc', '.jshintrc', '.jscsrc', '.eslintrc', '.babelrc', '.har'
    ],
    'aliases': <String>['JSON', 'json'],
    'mimetypes': <String>['application/json'],
  });
  env.onLanguage('json', () => env.setupMode(jsonDefaults));
}

/// Back-compat alias for the earlier placeholder carrier.
class JsonLanguageFeatures {
  final String languageId = 'json';
}
