// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/typescript/register.ts
// (797 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `languages.onLanguage` (not in the translated tree) and the
// dynamic `getMode()` import are injected through
// [TypescriptRegistrationEnvironment]. Options / ModeConfiguration /
// IExtraLibs / Diagnostic / EmitOutput use Map carriers (matching tsWorker.dart).
// TS numeric enums become classes with `static const int` members (values are
// API surface for CompilerOptions.target etc.). `window.setTimeout` and
// `Math.random` are injected through top-level seams for headless replay.
// Upgraded from the earlier 4-line placeholder (kept as
// [TypescriptLanguageFeatures]).
// ---------------------------------------------------------------------------

import 'dart:async' show Future, Timer;
import 'dart:math' show Random;

import '../../../base/common/event.dart' show Emitter;
import '../../../base/common/lifecycle.dart' show IDisposable;
import './lib/typescript_services_metadata.dart' as tsversion;

//#region enums copied from typescript to prevent loading the entire typescriptServices ---

/// 1:1: `export enum ModuleKind` — TS numeric enum -> static const ints.
abstract class ModuleKind {
  static const int None = 0;
  static const int CommonJS = 1;
  static const int AMD = 2;
  static const int UMD = 3;
  static const int System = 4;
  static const int ES2015 = 5;
  static const int ESNext = 99;
}

/// 1:1: `export enum JsxEmit`.
abstract class JsxEmit {
  static const int None = 0;
  static const int Preserve = 1;
  static const int React = 2;
  static const int ReactNative = 3;
  static const int ReactJSX = 4;
  static const int ReactJSXDev = 5;
}

/// 1:1: `export enum NewLineKind`.
abstract class NewLineKind {
  static const int CarriageReturnLineFeed = 0;
  static const int LineFeed = 1;
}

/// 1:1: `export enum ScriptTarget`.
abstract class ScriptTarget {
  static const int ES3 = 0;
  static const int ES5 = 1;
  static const int ES2015 = 2;
  static const int ES2016 = 3;
  static const int ES2017 = 4;
  static const int ES2018 = 5;
  static const int ES2019 = 6;
  static const int ES2020 = 7;
  static const int ESNext = 99;
  static const int JSON = 100;
  static const int Latest = ESNext;
}

/// 1:1: `export enum ModuleResolutionKind`.
abstract class ModuleResolutionKind {
  static const int Classic = 1;
  static const int NodeJs = 2;
}
//#endregion

/// 1:1: erased wire types — Map carriers.
typedef CompilerOptions = Map<String, Object?>;
typedef DiagnosticsOptions = Map<String, Object?>;
typedef WorkerOptions = Map<String, Object?>;
typedef InlayHintsOptions = Map<String, Object?>;
typedef IExtraLibs = Map<String, Object?>;
typedef ModeConfiguration = Map<String, Object?>;
typedef DiagnosticMessageChain = Map<String, Object?>;
typedef Diagnostic = Map<String, Object?>;
typedef DiagnosticRelatedInformation = Map<String, Object?>;
typedef EmitOutput = Map<String, Object?>;
typedef OutputFile = Map<String, Object?>;

/// 1:1: `interface LanguageServiceDefaults`.
abstract class LanguageServiceDefaults {
  /// 1:1: `IEvent<void> get onDidChange`.
  Object Function(void Function() callback) get onDidChange;

  /// 1:1: `IEvent<void> get onDidExtraLibsChange`.
  Object Function(void Function() callback) get onDidExtraLibsChange;

  WorkerOptions get workerOptions;

  InlayHintsOptions get inlayHintsOptions;

  ModeConfiguration get modeConfiguration;
  void setModeConfiguration(ModeConfiguration? modeConfiguration);

  /// Get the current extra libs registered with the language service.
  IExtraLibs getExtraLibs();

  /// Add an additional source file to the language service. Use this
  /// for typescript (definition) files that won't be loaded as editor
  /// documents, like `jquery.d.ts`.
  ///
  /// [content] The file content
  /// [filePath] An optional file path
  /// Returns a disposable which will remove the file from the
  /// language service upon disposal.
  IDisposable addExtraLib(String content, [String? filePath]);

  /// Remove all existing extra libs and set the additional source
  /// files to the language service. Use this for typescript definition
  /// files that won't be loaded as editor documents, like `jquery.d.ts`.
  void setExtraLibs(List<Map<String, Object?>> libs);

  /// Get current TypeScript compiler options for the language service.
  CompilerOptions getCompilerOptions();

  /// Set TypeScript compiler options.
  void setCompilerOptions(CompilerOptions? options);

  /// Get the current diagnostics options for the language service.
  DiagnosticsOptions getDiagnosticsOptions();

  /// Configure whether syntactic and/or semantic validation should
  /// be performed
  void setDiagnosticsOptions(DiagnosticsOptions? options);

  /// Configure webworker options
  void setWorkerOptions(WorkerOptions? options);

  /// No-op.
  void setMaximumWorkerIdleTime(num value);

  /// Configure if all existing models should be eagerly sync'd
  /// to the worker on start or restart.
  void setEagerModelSync(bool value);

  /// Get the current setting for whether all existing models should be eagerly
  /// sync'd to the worker on start or restart.
  bool getEagerModelSync();

  /// Configure inlay hints options.
  void setInlayHintsOptions(InlayHintsOptions? options);
}

/// 1:1: `export interface TypeScriptWorker` — the worker contract consumed by
/// languageFeatures.ts; implemented by tsWorker.dart's [TypeScriptWorker].
abstract class TypeScriptWorker {
  /// Get diagnostic messages for any syntax issues in the given file.
  Future<List<Diagnostic>> getSyntacticDiagnostics(String fileName);

  /// Get diagnostic messages for any semantic issues in the given file.
  Future<List<Diagnostic>> getSemanticDiagnostics(String fileName);

  /// Get diagnostic messages for any suggestions related to the given file.
  Future<List<Diagnostic>> getSuggestionDiagnostics(String fileName);

  /// Get the content of a given file.
  Future<String?> getScriptText(String fileName);

  /// Get diagnostic messages related to the current compiler options.
  Future<List<Diagnostic>> getCompilerOptionsDiagnostics(String fileName);

  /// Get code completions for the given file and position.
  Future<Object?> getCompletionsAtPosition(String fileName, int position);

  /// Get code completion details for the given file, position, and entry.
  Future<Object?> getCompletionEntryDetails(
      String fileName, int position, String entry);

  /// Get signature help items for the item at the given file and position.
  Future<Object?> getSignatureHelpItems(
      String fileName, int position, Object? options);

  /// Get quick info for the item at the given position in the file.
  Future<Object?> getQuickInfoAtPosition(String fileName, int position);

  Future<Object?> getDocumentHighlights(
      String fileName, int position, List<String> filesToSearch);

  /// Get the definition of the item at the given position in the file.
  Future<Object?> getDefinitionAtPosition(String fileName, int position);

  /// Get references to the item at the given position in the file.
  Future<Object?> getReferencesAtPosition(String fileName, int position);

  /// Get outline entries for the item at the given position in the file.
  Future<Object?> getNavigationTree(String fileName);

  /// Get changes which should be applied to format the given file.
  Future<List<Object>> getFormattingEditsForDocument(
      String fileName, Object? options);

  /// Get changes which should be applied to format the given range in the
  /// file.
  Future<List<Object>> getFormattingEditsForRange(
      String fileName, int start, int end, Object? options);

  /// Get formatting changes which should be applied after the given keystroke.
  Future<List<Object>> getFormattingEditsAfterKeystroke(
      String fileName, int postion, String ch, Object? options);

  /// Get other occurrences which should be updated when renaming the item at
  /// the given file and position.
  Future<Object?> findRenameLocations(
      String fileName,
      int positon,
      bool findInStrings,
      bool findInComments,
      bool providePrefixAndSuffixTextForRename);

  /// Get edits which should be applied to rename the item at the given file
  /// and position (or a failure reason).
  Future<Object> getRenameInfo(String fileName, int positon, Object? options);

  /// Get transpiled output for the given file.
  Future<EmitOutput> getEmitOutput(String fileName,
      [bool? emitOnlyDtsFiles, bool? forceDtsEmit]);

  /// Get possible code fixes at the given position in the file.
  Future<List<Object>> getCodeFixesAtPosition(String fileName, int start,
      int end, List<int> errorCodes, Object? formatOptions);

  /// Get inlay hints in the range of the file.
  Future<List<Object>> provideInlayHints(String fileName, int start, int end);
}

// --- TypeScript configuration and defaults ---------

/// 1:1: `window.setTimeout(cb, 0)` seam — returns a handle; only the `-1`
/// sentinel matters. Headless replay swaps this for a synchronous queue.
int Function(void Function() callback) scheduleOnDidExtraLibsFire =
    _defaultScheduleOnDidExtraLibsFire;

int _defaultScheduleOnDidExtraLibsFire(void Function() callback) {
  Timer(const Duration(), callback);
  return 0;
}

/// 1:1: `Math.random()` seam — headless replay pins it for reproducibility.
double Function() mathRandom = _defaultMathRandom;

final Random _random = Random();
double _defaultMathRandom() => _random.nextDouble();

String _newExtraLibPath() {
  // 1:1: `ts:extralib-${Math.random().toString(36).substring(2, 15)}` — a
  // 13-character base-36 token with the same shape.
  const String digits = '0123456789abcdefghijklmnopqrstuvwxyz';
  final StringBuffer sb = StringBuffer();
  for (int i = 0; i < 13; i++) {
    sb.write(digits[(mathRandom() * 36).floor()]);
  }
  return 'ts:extralib-${sb.toString()}';
}

/// 1:1: `class LanguageServiceDefaultsImpl implements LanguageServiceDefaults`.
class LanguageServiceDefaultsImpl implements LanguageServiceDefaults {
  final Emitter<void> _onDidChange = Emitter<void>();
  final Emitter<void> _onDidExtraLibsChange = Emitter<void>();

  IExtraLibs _extraLibs = <String, Object?>{};
  Map<String, int> _removedExtraLibs = <String, int>{};
  bool _eagerModelSync = false;
  late CompilerOptions _compilerOptions;
  late DiagnosticsOptions _diagnosticsOptions;
  late WorkerOptions _workerOptions;
  int _onDidExtraLibsChangeTimeout = -1;
  late InlayHintsOptions _inlayHintsOptions;
  late ModeConfiguration _modeConfiguration;

  LanguageServiceDefaultsImpl(
    CompilerOptions compilerOptions,
    DiagnosticsOptions diagnosticsOptions,
    WorkerOptions workerOptions,
    InlayHintsOptions inlayHintsOptions,
    ModeConfiguration modeConfiguration,
  ) {
    _extraLibs = <String, Object?>{};
    _removedExtraLibs = <String, int>{};
    _eagerModelSync = false;
    setCompilerOptions(compilerOptions);
    setDiagnosticsOptions(diagnosticsOptions);
    setWorkerOptions(workerOptions);
    setInlayHintsOptions(inlayHintsOptions);
    setModeConfiguration(modeConfiguration);
    _onDidExtraLibsChangeTimeout = -1;
  }

  @override
  Object Function(void Function() callback) get onDidChange =>
      (void Function() callback) {
        return _onDidChange.event((_) => callback());
      };

  @override
  Object Function(void Function() callback) get onDidExtraLibsChange =>
      (void Function() callback) {
        return _onDidExtraLibsChange.event((_) => callback());
      };

  @override
  ModeConfiguration get modeConfiguration {
    return _modeConfiguration;
  }

  @override
  WorkerOptions get workerOptions {
    return _workerOptions;
  }

  @override
  InlayHintsOptions get inlayHintsOptions {
    return _inlayHintsOptions;
  }

  @override
  IExtraLibs getExtraLibs() {
    return _extraLibs;
  }

  @override
  IDisposable addExtraLib(String content, [String? _filePath]) {
    String filePath;
    if (_filePath == null) {
      filePath = _newExtraLibPath();
    } else {
      filePath = _filePath;
    }

    if (_extraLibs[filePath] != null &&
        (_extraLibs[filePath]! as Map)['content'] == content) {
      // no-op, there already exists an extra lib with this content
      return _NoopDisposable();
    }

    int myVersion = 1;
    if (_removedExtraLibs[filePath] != null) {
      myVersion = _removedExtraLibs[filePath]! + 1;
    }
    if (_extraLibs[filePath] != null) {
      myVersion = ((_extraLibs[filePath]! as Map)['version'] as int) + 1;
    }

    _extraLibs[filePath] = <String, Object?>{
      'content': content,
      'version': myVersion,
    };
    _fireOnDidExtraLibsChangeSoon();

    return _Disposable(() {
      final Map<String, Object?>? extraLib =
          _extraLibs[filePath] as Map<String, Object?>?;
      if (extraLib == null) {
        return;
      }
      if (extraLib['version'] != myVersion) {
        return;
      }

      _extraLibs.remove(filePath);
      _removedExtraLibs[filePath] = myVersion;
      _fireOnDidExtraLibsChangeSoon();
    });
  }

  @override
  void setExtraLibs(List<Map<String, Object?>> libs) {
    for (final String filePath in _extraLibs.keys.toList()) {
      _removedExtraLibs[filePath] = (_extraLibs[filePath]! as Map)['version'] as int;
    }
    // clear out everything
    _extraLibs = <String, Object?>{};

    if (libs.length > 0) {
      for (final Map<String, Object?> lib in libs) {
        // 1:1: `lib.filePath || rand` — an empty string also falls through.
        final Object? candidate = lib['filePath'];
        final String filePath =
            (candidate is String && candidate.isNotEmpty) ? candidate : _newExtraLibPath();
        final String content = lib['content'] as String;
        int myVersion = 1;
        if (_removedExtraLibs[filePath] != null) {
          myVersion = _removedExtraLibs[filePath]! + 1;
        }
        _extraLibs[filePath] = <String, Object?>{
          'content': content,
          'version': myVersion,
        };
      }
    }

    _fireOnDidExtraLibsChangeSoon();
  }

  void _fireOnDidExtraLibsChangeSoon() {
    if (_onDidExtraLibsChangeTimeout != -1) {
      // already scheduled
      return;
    }
    _onDidExtraLibsChangeTimeout = scheduleOnDidExtraLibsFire(() {
      _onDidExtraLibsChangeTimeout = -1;
      _onDidExtraLibsChange.fire(null);
    });
  }

  @override
  CompilerOptions getCompilerOptions() {
    return _compilerOptions;
  }

  @override
  void setCompilerOptions(CompilerOptions? options) {
    // 1:1: `options || Object.create(null)`.
    _compilerOptions = options ?? <String, Object?>{};
    _onDidChange.fire(null);
  }

  @override
  DiagnosticsOptions getDiagnosticsOptions() {
    return _diagnosticsOptions;
  }

  @override
  void setDiagnosticsOptions(DiagnosticsOptions? options) {
    _diagnosticsOptions = options ?? <String, Object?>{};
    _onDidChange.fire(null);
  }

  @override
  void setWorkerOptions(WorkerOptions? options) {
    _workerOptions = options ?? <String, Object?>{};
    _onDidChange.fire(null);
  }

  @override
  void setInlayHintsOptions(InlayHintsOptions? options) {
    _inlayHintsOptions = options ?? <String, Object?>{};
    _onDidChange.fire(null);
  }

  @override
  void setMaximumWorkerIdleTime(num value) {}

  @override
  void setEagerModelSync(bool value) {
    // doesn't fire an event since no
    // worker restart is required here
    _eagerModelSync = value;
  }

  @override
  bool getEagerModelSync() {
    return _eagerModelSync;
  }

  @override
  void setModeConfiguration(ModeConfiguration? modeConfiguration) {
    _modeConfiguration = modeConfiguration ?? <String, Object?>{};
    _onDidChange.fire(null);
  }
}

/// 1:1: `export const typescriptVersion: string = tsversion`.
const String typescriptVersion = tsversion.typescriptVersion;

/// 1:1: `const modeConfigurationDefault: Required<ModeConfiguration>`.
final Map<String, Object?> modeConfigurationDefault = <String, Object?>{
  'completionItems': true,
  'hovers': true,
  'documentSymbols': true,
  'definitions': true,
  'references': true,
  'documentHighlights': true,
  'rename': true,
  'diagnostics': true,
  'documentRangeFormattingEdits': true,
  'signatureHelp': true,
  'onTypeFormattingEdits': true,
  'codeActions': true,
  'inlayHints': true,
};

/// 1:1: `export const typescriptDefaults`.
final LanguageServiceDefaultsImpl typescriptDefaults = LanguageServiceDefaultsImpl(
  <String, Object?>{'allowNonTsExtensions': true, 'target': ScriptTarget.Latest},
  <String, Object?>{
    'noSemanticValidation': false,
    'noSyntaxValidation': false,
    'onlyVisible': false,
  },
  <String, Object?>{},
  <String, Object?>{},
  modeConfigurationDefault,
);

/// 1:1: `export const javascriptDefaults`.
final LanguageServiceDefaultsImpl javascriptDefaults = LanguageServiceDefaultsImpl(
  <String, Object?>{
    'allowNonTsExtensions': true,
    'allowJs': true,
    'target': ScriptTarget.Latest,
  },
  <String, Object?>{
    'noSemanticValidation': true,
    'noSyntaxValidation': false,
    'onlyVisible': false,
  },
  <String, Object?>{},
  <String, Object?>{},
  modeConfigurationDefault,
);

// --- Registration to monaco editor ---

/// 1:1: environment seam for the dynamic `getMode()` import and
/// `languages.onLanguage` (not in the translated tree).
class TypescriptRegistrationEnvironment {
  TypescriptRegistrationEnvironment({
    required this.getMode,
    required this.onLanguage,
  });

  /// 1:1: `import('./tsMode')` -> the mode module.
  final Future<Object> Function() getMode;

  /// 1:1: `languages.onLanguage(languageId, callback)` -> IDisposable.
  final IDisposable Function(String languageId, void Function() callback)
      onLanguage;
}

/// 1:1: `function getMode(): Promise<typeof mode>`.
Future<Object> getMode(TypescriptRegistrationEnvironment env) {
  return env.getMode();
}

/// 1:1: `export const getTypeScriptWorker`.
Future<Object> getTypeScriptWorker(TypescriptRegistrationEnvironment env) {
  return getMode(env).then((Object mode) =>
      (mode as dynamic).getTypeScriptWorker() as Object);
}

/// 1:1: `export const getJavaScriptWorker`.
Future<Object> getJavaScriptWorker(TypescriptRegistrationEnvironment env) {
  return getMode(env).then((Object mode) =>
      (mode as dynamic).getJavaScriptWorker() as Object);
}

/// 1:1: the two module-level `languages.onLanguage` registrations.
void registerTypescriptDefaults(TypescriptRegistrationEnvironment env) {
  env.onLanguage('typescript', () {
    getMode(env).then((Object mode) {
      (mode as dynamic).setupTypeScript(typescriptDefaults);
    });
  });
  env.onLanguage('javascript', () {
    getMode(env).then((Object mode) {
      (mode as dynamic).setupJavaScript(javascriptDefaults);
    });
  });
}

class _Disposable implements IDisposable {
  _Disposable(this._dispose);
  final void Function() _dispose;
  @override
  void dispose() => _dispose();
}

class _NoopDisposable implements IDisposable {
  @override
  void dispose() {}
}

/// Back-compat alias for the earlier placeholder carrier.
class TypescriptLanguageFeatures {
  final String languageId = 'typescript';
}
