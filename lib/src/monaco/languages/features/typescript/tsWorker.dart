// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/typescript/tsWorker.ts
// (525 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the external `./lib/typescriptServices` module is injected via
// [TsServicesEnvironment] (createLanguageService + ScriptKind constants +
// console.warn seam). `worker.IWorkerContext` / mirror model are reused from
// cssWorker.dart; `Uri` resolves against the already-ported URI
// (base/common/uri.dart). The `Diagnostic` / `EmitOutput` / `IExtraLibs` wire
// shapes use Map carriers (register.dart is still a carrier stub). TS
// `globalThis.ts = ts.typescript` has no Dart equivalent and is dropped.
// ---------------------------------------------------------------------------

import 'dart:async' show Future;

import '../css/cssWorker.dart' show IWorkerContext, MirrorModel;
import 'lib/lib.dart' show libFileMap;

/// 1:1: `interface IExtraLibs` — `{ [path: string]: { content, version } }`.
typedef IExtraLibs = Map<String, Object?>;

/// 1:1: `interface EmitOutput` — Map carrier.
typedef EmitOutput = Map<String, Object?>;

/// 1:1: `interface Diagnostic` — Map carrier (JSON wire shape).
typedef Diagnostic = Map<String, Object?>;

/// 1:1: `interface DiagnosticRelatedInformation` — Map carrier.
typedef DiagnosticRelatedInformation = Map<String, Object?>;

/// 1:1: `typeof TypeScriptWorker` — the worker class seen as a constructor.
/// The constructor also carries the injected [TsServicesEnvironment] (Dart has
/// no module globals, so the constructor threads it).
typedef TypeScriptWorkerConstructor = TypeScriptWorker Function(
    IWorkerContext ctx, TsServicesEnvironment env, ICreateData createData);

/// 1:1: `interface CustomTSWebWorkerFactory` — receives the worker class, the
/// ts module and the libs map, returns a worker class.
typedef TypeScriptWorkerFactory = TypeScriptWorkerConstructor Function(
    TypeScriptWorkerConstructor tsWorkerClass,
    Object tsc,
    Map<String, String> libs);
typedef CustomTSWebWorkerFactory = TypeScriptWorkerFactory;

/// 1:1: environment seam for the external `./lib/typescriptServices` module
/// plus the worker-global `importScripts` / `customTSWorkerFactory` /
/// `console.warn` surfaces.
class TsServicesEnvironment {
  TsServicesEnvironment({
    required this.createLanguageService,
    required this.scriptKindTS,
    required this.scriptKindTSX,
    required this.scriptKindJS,
    required this.scriptKindJSX,
    required this.warn,
    this.importScripts,
    this.customTSWorkerFactory,
  });

  /// 1:1: `ts.createLanguageService(host)`.
  final Object Function(Object host) createLanguageService;
  /// 1:1: `ts.ScriptKind.TS / TSX / JS / JSX`.
  final Object scriptKindTS;
  final Object scriptKindTSX;
  final Object scriptKindJS;
  final Object scriptKindJSX;
  /// 1:1: `console.warn` (global surface, injected for headless replay).
  final void Function(String message) warn;
  /// 1:1: `self.importScripts`; `null` = `typeof importScripts === 'undefined'`.
  /// A real implementation sets [customTSWorkerFactory] as a side effect.
  final void Function(String path)? importScripts;
  /// 1:1: `self.customTSWorkerFactory`.
  CustomTSWebWorkerFactory? customTSWorkerFactory;
}

/// 1:1: `function fileNameIsLib(resource: Uri | string)`.
///
/// Loading a default lib as a source file will mess up TS completely.
/// So our strategy is to hide such a text model from TS.
/// See https://github.com/microsoft/monaco-editor/issues/2182
bool fileNameIsLib(Object resource) {
  if (resource is String) {
    if (RegExp(r'^file:///').hasMatch(resource)) {
      return libFileMap[resource.substring(8)] != null;
    }
    return false;
  }
  final String path = (resource as dynamic).path as String;
  if (path.indexOf('/lib.') == 0) {
    return libFileMap[path.substring(1)] != null;
  }
  return false;
}

/// 1:1: erased `ts.IScriptSnapshot` object literal.
class ScriptSnapshot {
  ScriptSnapshot(this._text);
  final String _text;
  String getText(int start, int end) => _text.substring(start, end);
  int getLength() => _text.length;
  Object? getChangeRange() => null;
}

/// 1:1: `interface ICreateData`.
class ICreateData {
  ICreateData({
    required this.compilerOptions,
    required this.extraLibs,
    this.customWorkerPath,
    this.inlayHintsOptions,
  });
  final Map<String, Object?> compilerOptions;
  final IExtraLibs extraLibs;
  final String? customWorkerPath;
  final Map<String, Object?>? inlayHintsOptions;
}

/// 1:1: `export class TypeScriptWorker implements ts.LanguageServiceHost,
/// ITypeScriptWorker` (structural interfaces erased in Dart).
class TypeScriptWorker {
  // --- model sync -----------------------

  final IWorkerContext _ctx;
  final TsServicesEnvironment _env;
  IExtraLibs _extraLibs = <String, Object?>{};
  late final Object _languageService;
  late final Map<String, Object?> _compilerOptions;
  Map<String, Object?>? _inlayHintsOptions;

  TypeScriptWorker(this._ctx, TsServicesEnvironment env, ICreateData createData)
      : _env = env {
    // 1:1: field initializer `private _languageService = ts.createLanguageService(this)`.
    _languageService = _env.createLanguageService(this);
    _compilerOptions = createData.compilerOptions;
    _extraLibs = createData.extraLibs;
    _inlayHintsOptions = createData.inlayHintsOptions;
  }

  // --- language service host ---------------

  Map<String, Object?> getCompilationSettings() {
    return _compilerOptions;
  }

  Object getLanguageService() {
    return _languageService;
  }

  IExtraLibs getExtraLibs() {
    return _extraLibs;
  }

  List<String> getScriptFileNames() {
    final List<Object> allModels =
        _ctx.getMirrorModels().map((MirrorModel model) => model.uri).toList();
    final List<String> models = <String>[];
    for (final Object uri in allModels) {
      if (!fileNameIsLib(uri)) {
        models.add((uri as dynamic).toString());
      }
    }
    return models..addAll(_extraLibs.keys);
  }

  MirrorModel? _getModel(String fileName) {
    final List<MirrorModel> models = _ctx.getMirrorModels();
    for (int i = 0; i < models.length; i++) {
      final Object uri = models[i].uri;
      if ((uri as dynamic).toString() == fileName ||
          (uri as dynamic).toString(true) == fileName) {
        return models[i];
      }
    }
    return null;
  }

  String getScriptVersion(String fileName) {
    final MirrorModel? model = _getModel(fileName);
    if (model != null) {
      return model.version.toString();
    } else if (isDefaultLibFileName(fileName)) {
      // default lib is static
      return '1';
    } else if (_extraLibs.containsKey(fileName)) {
      // 1:1: JS `String(...)` conversion.
      return '${(_extraLibs[fileName]! as Map)['version']}';
    }
    return '';
  }

  Future<String?> getScriptText(String fileName) async {
    return _getScriptText(fileName);
  }

  String? _getScriptText(String fileName) {
    String? text;
    final MirrorModel? model = _getModel(fileName);
    final String libizedFileName = 'lib.' + fileName + '.d.ts';
    if (model != null) {
      // a true editor model
      text = model.value;
    } else if (libFileMap.containsKey(fileName)) {
      text = libFileMap[fileName];
    } else if (libFileMap.containsKey(libizedFileName)) {
      text = libFileMap[libizedFileName];
    } else if (_extraLibs.containsKey(fileName)) {
      // extra lib
      text = (_extraLibs[fileName]! as Map)['content'] as String?;
    } else {
      return null;
    }

    return text;
  }

  ScriptSnapshot? getScriptSnapshot(String fileName) {
    final String? text = _getScriptText(fileName);
    if (text == null) {
      return null;
    }

    return ScriptSnapshot(text);
  }

  /// 1:1: optional `getScriptKind?` — declared plain in Dart.
  Object? getScriptKind(String fileName) {
    final String suffix = fileName.substring(fileName.lastIndexOf('.') + 1);
    switch (suffix) {
      case 'ts':
        return _env.scriptKindTS;
      case 'tsx':
        return _env.scriptKindTSX;
      case 'js':
        return _env.scriptKindJS;
      case 'jsx':
        return _env.scriptKindJSX;
      default:
        return _compilerOptions['allowJs'] == true
            ? _env.scriptKindJS
            : _env.scriptKindTS;
    }
  }

  String getCurrentDirectory() {
    return '';
  }

  String getDefaultLibFileName(Map<String, Object?> options) {
    final Object? target = options['target'];
    if (target == 99 /* ESNext */) {
      const String esnext = 'lib.esnext.full.d.ts';
      if (libFileMap.containsKey(esnext) || _extraLibs.containsKey(esnext)) {
        return esnext;
      }
      // 1:1: no `break` — falls through to the shared ES20XX lookup below.
    }
    if (target == 1 || target == 0) {
      return 'lib.d.ts';
    }
    // Support a dynamic lookup for the ES20XX version based on the target
    // which is safe unless TC39 changes their numbering system
    final int targetNum =
        (target is num && target != 0) ? target.toInt() : 99;
    final String eslib = 'lib.es${2013 + targetNum}.full.d.ts';
    // Note: This also looks in _extraLibs, If you want
    // to add support for additional target options, you will need to
    // add the extra dts files to _extraLibs via the API.
    if (libFileMap.containsKey(eslib) || _extraLibs.containsKey(eslib)) {
      return eslib;
    }

    return 'lib.es6.d.ts'; // We don't use lib.es2015.full.d.ts due to breaking change.
  }

  bool isDefaultLibFileName(String fileName) {
    return fileName == getDefaultLibFileName(_compilerOptions);
  }

  String? readFile(String path) {
    return _getScriptText(path);
  }

  bool fileExists(String path) {
    return _getScriptText(path) != null;
  }

  Future<Map<String, String>> getLibFiles() async {
    return libFileMap;
  }

  // --- language features

  /// 1:1: `private static clearFiles(tsDiagnostics: ts.Diagnostic[])`.
  ///
  /// Clear the `file` field, which cannot be JSON'yfied because it
  /// contains cyclic data structures, except for the `fileName`
  /// property.
  /// Do a deep clone so we don't mutate the ts.Diagnostic object (see
  /// https://github.com/microsoft/monaco-editor/issues/2392)
  static List<Diagnostic> clearFiles(List<Diagnostic> tsDiagnostics) {
    final List<Diagnostic> diagnostics = <Diagnostic>[];
    for (final Diagnostic tsDiagnostic in tsDiagnostics) {
      final Diagnostic diagnostic = <String, Object?>{...tsDiagnostic};
      diagnostic['file'] = diagnostic['file'] != null
          ? <String, Object?>{
              'fileName': (diagnostic['file']! as Map)['fileName'],
            }
          : null;
      final Object? relatedInformation = tsDiagnostic['relatedInformation'];
      if (relatedInformation != null) {
        final List<DiagnosticRelatedInformation> related =
            <DiagnosticRelatedInformation>[];
        for (final DiagnosticRelatedInformation tsRelatedDiagnostic
            in (relatedInformation as List).cast<DiagnosticRelatedInformation>()) {
          final DiagnosticRelatedInformation relatedDiagnostic =
              <String, Object?>{...tsRelatedDiagnostic};
          relatedDiagnostic['file'] = relatedDiagnostic['file'] != null
              ? <String, Object?>{
                  'fileName': (relatedDiagnostic['file']! as Map)['fileName'],
                }
              : null;
          related.add(relatedDiagnostic);
        }
        diagnostic['relatedInformation'] = related;
      }
      diagnostics.add(diagnostic);
    }
    return diagnostics;
  }

  Future<List<Diagnostic>> getSyntacticDiagnostics(String fileName) async {
    if (fileNameIsLib(fileName)) {
      return <Diagnostic>[];
    }
    final List<Diagnostic> diagnostics =
        (_languageService as dynamic).getSyntacticDiagnostics(fileName)
            as List<Diagnostic>;
    return TypeScriptWorker.clearFiles(diagnostics);
  }

  Future<List<Diagnostic>> getSemanticDiagnostics(String fileName) async {
    if (fileNameIsLib(fileName)) {
      return <Diagnostic>[];
    }
    final List<Diagnostic> diagnostics =
        (_languageService as dynamic).getSemanticDiagnostics(fileName)
            as List<Diagnostic>;
    return TypeScriptWorker.clearFiles(diagnostics);
  }

  Future<List<Diagnostic>> getSuggestionDiagnostics(String fileName) async {
    if (fileNameIsLib(fileName)) {
      return <Diagnostic>[];
    }
    final List<Diagnostic> diagnostics =
        (_languageService as dynamic).getSuggestionDiagnostics(fileName)
            as List<Diagnostic>;
    return TypeScriptWorker.clearFiles(diagnostics);
  }

  Future<List<Diagnostic>> getCompilerOptionsDiagnostics(
      String fileName) async {
    if (fileNameIsLib(fileName)) {
      return <Diagnostic>[];
    }
    final List<Diagnostic> diagnostics =
        (_languageService as dynamic).getCompilerOptionsDiagnostics()
            as List<Diagnostic>;
    return TypeScriptWorker.clearFiles(diagnostics);
  }

  Future<Object?> getCompletionsAtPosition(
      String fileName, int position) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic)
        .getCompletionsAtPosition(fileName, position, null);
  }

  Future<Object?> getCompletionEntryDetails(
      String fileName, int position, String entry) async {
    return (_languageService as dynamic).getCompletionEntryDetails(
        fileName, position, entry, null, null, null, null);
  }

  Future<Object?> getSignatureHelpItems(String fileName, int position,
      Map<String, Object?>? options) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic)
        .getSignatureHelpItems(fileName, position, options);
  }

  Future<Object?> getQuickInfoAtPosition(
      String fileName, int position) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic)
        .getQuickInfoAtPosition(fileName, position);
  }

  Future<Object?> getDocumentHighlights(
      String fileName, int position, List<String> filesToSearch) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic)
        .getDocumentHighlights(fileName, position, filesToSearch);
  }

  Future<Object?> getDefinitionAtPosition(
      String fileName, int position) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic)
        .getDefinitionAtPosition(fileName, position);
  }

  Future<Object?> getReferencesAtPosition(
      String fileName, int position) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic)
        .getReferencesAtPosition(fileName, position);
  }

  Future<Object?> getNavigationTree(String fileName) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic).getNavigationTree(fileName);
  }

  Future<List<Object>> getFormattingEditsForDocument(
      String fileName, Map<String, Object?> options) async {
    if (fileNameIsLib(fileName)) {
      return <Object>[];
    }
    return (_languageService as dynamic)
        .getFormattingEditsForDocument(fileName, options) as List<Object>;
  }

  Future<List<Object>> getFormattingEditsForRange(String fileName,
      int start, int end, Map<String, Object?> options) async {
    if (fileNameIsLib(fileName)) {
      return <Object>[];
    }
    return (_languageService as dynamic)
        .getFormattingEditsForRange(fileName, start, end, options) as List<Object>;
  }

  Future<List<Object>> getFormattingEditsAfterKeystroke(String fileName,
      int postion, String ch, Map<String, Object?> options) async {
    if (fileNameIsLib(fileName)) {
      return <Object>[];
    }
    return (_languageService as dynamic)
        .getFormattingEditsAfterKeystroke(fileName, postion, ch, options)
            as List<Object>;
  }

  Future<Object?> findRenameLocations(
      String fileName,
      int position,
      bool findInStrings,
      bool findInComments,
      bool providePrefixAndSuffixTextForRename) async {
    if (fileNameIsLib(fileName)) {
      return null;
    }
    return (_languageService as dynamic).findRenameLocations(fileName, position,
        findInStrings, findInComments, providePrefixAndSuffixTextForRename);
  }

  Future<Object> getRenameInfo(
      String fileName, int position, Map<String, Object?> options) async {
    if (fileNameIsLib(fileName)) {
      return <String, Object?>{
        'canRename': false,
        'localizedErrorMessage': 'Cannot rename in lib file',
      };
    }
    return (_languageService as dynamic)
        .getRenameInfo(fileName, position, options);
  }

  Future<EmitOutput> getEmitOutput(String fileName,
      [bool? emitOnlyDtsFiles, bool? forceDtsEmit]) async {
    if (fileNameIsLib(fileName)) {
      return <String, Object?>{'outputFiles': <Object>[], 'emitSkipped': true};
    }
    // The diagnostics property is internal, returning it without clearing breaks
    // message serialization.
    final Map<String, Object?> emitOutput =
        (_languageService as dynamic).getEmitOutput(
              fileName,
              emitOnlyDtsFiles,
              forceDtsEmit,
            ) as Map<String, Object?>;
    final Object? rawDiagnostics = emitOutput['diagnostics'];
    final List<Diagnostic>? diagnostics = rawDiagnostics == null
        ? null
        : TypeScriptWorker
            .clearFiles((rawDiagnostics as List).cast<Diagnostic>());
    return <String, Object?>{...emitOutput, 'diagnostics': diagnostics};
  }

  Future<List<Object>> getCodeFixesAtPosition(
      String fileName,
      int start,
      int end,
      List<int> errorCodes,
      Map<String, Object?> formatOptions) async {
    if (fileNameIsLib(fileName)) {
      return <Object>[];
    }
    final Map<String, Object?> preferences = <String, Object?>{};
    try {
      return (_languageService as dynamic).getCodeFixesAtPosition(
          fileName, start, end, errorCodes, formatOptions, preferences)
          as List<Object>;
    } catch (_) {
      return <Object>[];
    }
  }

  Future<void> updateExtraLibs(IExtraLibs extraLibs) async {
    _extraLibs = extraLibs;
  }

  Future<List<Object>> provideInlayHints(
      String fileName, int start, int end) async {
    if (fileNameIsLib(fileName)) {
      return <Object>[];
    }
    final Map<String, Object?> preferences =
        _inlayHintsOptions ?? <String, Object?>{};
    final Map<String, Object?> span = <String, Object?>{
      'start': start,
      'length': end - start,
    };

    try {
      return (_languageService as dynamic)
          .provideInlayHints(fileName, span, preferences) as List<Object>;
    } catch (_) {
      return <Object>[];
    }
  }
}

/// 1:1: `export function create(ctx, createData)`.
TypeScriptWorker createTsWorker(IWorkerContext ctx,
    TsServicesEnvironment env, ICreateData createData) {
  TypeScriptWorkerConstructor tsWorkerClass = TypeScriptWorker.new;
  if (createData.customWorkerPath != null) {
    if (env.importScripts == null) {
      env.warn(
          'Monaco is not using webworkers for background tasks, and that is needed to support the customWorkerPath flag');
    } else {
      env.importScripts!(createData.customWorkerPath!);

      final CustomTSWebWorkerFactory? workerFactoryFunc =
          env.customTSWorkerFactory;
      if (workerFactoryFunc == null) {
        throw StateError(
            'The script at ${createData.customWorkerPath} does not add customTSWorkerFactory to self');
      }

      // 1:1: the factory runs once and returns the worker class to instantiate.
      tsWorkerClass = workerFactoryFunc(
          // 1:1: `tsc` — the injected environment stands in for the ts module.
          TypeScriptWorker.new, env, libFileMap);
    }
  }

  return tsWorkerClass(ctx, env, createData);
}

// 1:1: TS `globalThis.ts = ts.typescript` — no Dart equivalent, dropped.
