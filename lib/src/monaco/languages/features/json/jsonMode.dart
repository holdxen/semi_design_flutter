// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/json/jsonMode.ts
// (185 lines). Translated 1:1. Do not refactor.
//
// Adaptations: worker manager, adapters and language registry are injected.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;

/// 1:1: language service defaults subset.
abstract class JsonLanguageServiceDefaults {
  String get id;
  Map<String, Object?> get modeConfiguration;
  Object Function(Object Function(Object newDefaults) callback)
      get onDidChange;
}

/// 1:1: mode environment.
class JsonModeEnvironment {
  JsonModeEnvironment({
    required this.createWorkerManager,
    required this.createAdapter,
    required this.register,
    required this.setTokensProvider,
    required this.setLanguageConfiguration,
  });
  final Object Function(JsonLanguageServiceDefaults defaults) createWorkerManager;
  final Object Function(String name, Object worker, Object defaults) createAdapter;
  final Object Function(String method, String languageId, Object adapter) register;
  final Object Function(String languageId, Object provider) setTokensProvider;
  final Object Function(String languageId, Map<String, Object?> config)
      setLanguageConfiguration;
}

Object? _worker;

/// 1:1: `getWorker`.
Future<Object> getJsonWorker() => _worker == null
    ? Future<Object>.error('JSON not registered!')
    : Future<Object>.value(_worker!);

class _AggregateDisposable implements IDisposable {
  _AggregateDisposable(this._items);
  final List<IDisposable> _items;
  @override
  void dispose() {
    while (_items.isNotEmpty) {
      _items.removeLast().dispose();
    }
  }
}

/// 1:1: `setupMode`.
IDisposable setupJsonMode(
    JsonLanguageServiceDefaults defaults, JsonModeEnvironment env) {
  final List<IDisposable> disposables = <IDisposable>[];
  final List<IDisposable> providers = <IDisposable>[];
  final Object client = env.createWorkerManager(defaults);
  disposables.add(client as IDisposable);
  _worker = 'worker';
  final Object worker = _worker!;

  void registerProviders() {
    final Map<String, Object?> cfg = defaults.modeConfiguration;
    void add(String feature, String method, String adapter) {
      if (cfg[feature] != true) return;
      providers.add(env.register(method, defaults.id,
              env.createAdapter(adapter, worker, defaults)) as IDisposable);
    }

    add('documentFormattingEdits', 'registerDocumentFormattingEditProvider',
        'DocumentFormattingEditProvider');
    add('documentRangeFormattingEdits',
        'registerDocumentRangeFormattingEditProvider',
        'DocumentRangeFormattingEditProvider');
    add('completionItems', 'registerCompletionItemProvider', 'CompletionAdapter');
    add('hovers', 'registerHoverProvider', 'HoverAdapter');
    add('documentSymbols', 'registerDocumentSymbolProvider',
        'DocumentSymbolAdapter');
    if (cfg['tokens'] == true) {
      providers.add(env.setTokensProvider(defaults.id, 'tokens') as IDisposable);
    }
    add('colors', 'registerColorProvider', 'DocumentColorAdapter');
    add('foldingRanges', 'registerFoldingRangeProvider', 'FoldingRangeAdapter');
    if (cfg['diagnostics'] == true) {
      providers.add(env.createAdapter('DiagnosticsAdapter', worker, defaults)
          as IDisposable);
    }
    add('selectionRanges', 'registerSelectionRangeProvider',
        'SelectionRangeAdapter');
  }

  registerProviders();
  disposables.add(env.setLanguageConfiguration(defaults.id, <String, Object?>{
    'wordPattern': 'wordPattern',
    'comments': <String, Object?>{},
    'brackets': <Object>[],
    'autoClosingPairs': <Object>[],
  }) as IDisposable);
  disposables.add(_AggregateDisposable(providers));
  return _AggregateDisposable(disposables);
}
