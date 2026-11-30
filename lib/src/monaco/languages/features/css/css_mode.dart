// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/css/cssMode.ts
// (145 lines). Translated 1:1. Do not refactor.
//
// Adaptations: worker manager, language registries and adapters are injected.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;

/// 1:1: language service defaults subset.
abstract class CssLanguageServiceDefaults {
  String get languageId;
  Map<String, Object?> get options;
  Map<String, Object?> get modeConfiguration;
  Object Function(void Function() callback) get onDidChange;
}

/// 1:1: mode environment.
class CssModeEnvironment {
  CssModeEnvironment({
    required this.createWorkerManager,
    required this.createAdapter,
    required this.register,
  });
  final Object Function(CssLanguageServiceDefaults defaults) createWorkerManager;
  final Object Function(String name, Object worker, Object defaults) createAdapter;
  final Object Function(String method, String languageId, Object adapter) register;
}

/// 1:1: aggregate disposable.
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
IDisposable setupCssMode(
    CssLanguageServiceDefaults defaults, CssModeEnvironment env) {
  final List<IDisposable> disposables = <IDisposable>[];
  final List<IDisposable> providers = <IDisposable>[];

  final Object client = env.createWorkerManager(defaults);
  disposables.add(client as IDisposable);
  final Object worker = 'worker';
  final String languageId = defaults.languageId;

  void registerProviders() {
    final Map<String, Object?> cfg = defaults.modeConfiguration;
    void add(String feature, String method, [String? adapterName]) {
      if (cfg[feature] != true) return;
      final Object adapter =
          env.createAdapter(adapterName ?? feature, worker, defaults);
      final Object registration = env.register(method, languageId, adapter);
      providers.add(registration as IDisposable);
    }

    add('completionItems', 'registerCompletionItemProvider', 'CompletionAdapter');
    add('hovers', 'registerHoverProvider', 'HoverAdapter');
    add('documentHighlights', 'registerDocumentHighlightProvider',
        'DocumentHighlightAdapter');
    add('definitions', 'registerDefinitionProvider', 'DefinitionAdapter');
    add('references', 'registerReferenceProvider', 'ReferenceAdapter');
    add('documentSymbols', 'registerDocumentSymbolProvider',
        'DocumentSymbolAdapter');
    add('rename', 'registerRenameProvider', 'RenameAdapter');
    add('colors', 'registerColorProvider', 'DocumentColorAdapter');
    add('foldingRanges', 'registerFoldingRangeProvider', 'FoldingRangeAdapter');
    if (cfg['diagnostics'] == true) {
      providers.add(env.createAdapter('DiagnosticsAdapter', worker, defaults)
          as IDisposable);
    }
    add('selectionRanges', 'registerSelectionRangeProvider',
        'SelectionRangeAdapter');
    add('documentFormattingEdits', 'registerDocumentFormattingEditProvider',
        'DocumentFormattingEditProvider');
    add('documentRangeFormattingEdits',
        'registerDocumentRangeFormattingEditProvider',
        'DocumentRangeFormattingEditProvider');
  }

  registerProviders();
  disposables.add(_AggregateDisposable(providers));
  return _AggregateDisposable(disposables);
}
