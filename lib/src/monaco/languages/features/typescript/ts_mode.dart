// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/typescript/tsMode.ts
// (176 lines). Translated 1:1. Do not refactor.
//
// Adaptations: worker manager, adapters and language registry are injected.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;

/// 1:1: language service defaults subset.
abstract class TsLanguageServiceDefaults {
  Map<String, Object?> get modeConfiguration;
  Object Function(Object Function(Object newDefaults) callback)
      get onDidChange;
}

/// 1:1: mode environment.
class TsModeEnvironment {
  TsModeEnvironment({
    required this.createWorkerManager,
    required this.createAdapter,
    required this.register,
  });
  final Object Function(String modeId, TsLanguageServiceDefaults defaults)
      createWorkerManager;
  final Object Function(String name, Object worker, Object defaults)
      createAdapter;
  final Object Function(String method, String modeId, Object adapter) register;
}

Object? _tsWorker;
Object? _jsWorker;

/// 1:1: `setupTypeScript`.
void setupTypeScript(
        TsLanguageServiceDefaults defaults, TsModeEnvironment env) =>
    _tsWorker = _setupMode(defaults, 'typescript', env);

/// 1:1: `setupJavaScript`.
void setupJavaScript(
        TsLanguageServiceDefaults defaults, TsModeEnvironment env) =>
    _jsWorker = _setupMode(defaults, 'javascript', env);

/// 1:1: `getJavaScriptWorker`.
Future<Object> getJavaScriptWorker() => _jsWorker == null
    ? Future<Object>.error('JavaScript not registered!')
    : Future<Object>.value(_jsWorker!);

/// 1:1: `getTypeScriptWorker`.
Future<Object> getTypeScriptWorker() => _tsWorker == null
    ? Future<Object>.error('TypeScript not registered!')
    : Future<Object>.value(_tsWorker!);

Object _setupMode(
    TsLanguageServiceDefaults defaults, String modeId, TsModeEnvironment env) {
  final List<IDisposable> disposables = <IDisposable>[];
  final List<IDisposable> providers = <IDisposable>[];
  final Object client =
      env.createWorkerManager(modeId, defaults) as IDisposable;
  disposables.add(client as IDisposable);
  final Object worker = 'worker';

  void registerProviders() {
    final Map<String, Object?> cfg = defaults.modeConfiguration;
    void add(String feature, String method, String adapter) {
      if (cfg[feature] != true) return;
      providers.add(
          env.register(method, modeId, env.createAdapter(adapter, worker, defaults))
              as IDisposable);
    }

    add('completionItems', 'registerCompletionItemProvider', 'SuggestAdapter');
    add('signatureHelp', 'registerSignatureHelpProvider', 'SignatureHelpAdapter');
    add('hovers', 'registerHoverProvider', 'QuickInfoAdapter');
    add('documentHighlights', 'registerDocumentHighlightProvider',
        'DocumentHighlightAdapter');
    add('definitions', 'registerDefinitionProvider', 'DefinitionAdapter');
    add('references', 'registerReferenceProvider', 'ReferenceAdapter');
    add('documentSymbols', 'registerDocumentSymbolProvider', 'OutlineAdapter');
    add('rename', 'registerRenameProvider', 'RenameAdapter');
    add('documentRangeFormattingEdits',
        'registerDocumentRangeFormattingEditProvider', 'FormatAdapter');
    add('onTypeFormattingEdits', 'registerOnTypeFormattingEditProvider',
        'FormatOnTypeAdapter');
    add('codeActions', 'registerCodeActionProvider', 'CodeActionAdaptor');
    add('inlayHints', 'registerInlayHintsProvider', 'InlayHintsAdapter');
    if (cfg['diagnostics'] == true) {
      env.createAdapter('DiagnosticsAdapter', worker, defaults);
    }
  }

  registerProviders();
  return worker;
}
