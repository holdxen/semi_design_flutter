// Registration/lifecycle glue between [LspLanguageFeatures] and the existing
// language feature services.
//
// Existing services own a `LanguageFeatureRegistry<T>`; the bridge's provider
// objects implement the matching `language/` provider interfaces. This file
// connects the two:
//
//  * providers are registered only while the client is `running` — i.e. after
//    `initialize` succeeded (and after every successful reconnect);
//  * leaving `running` (shutdown, failure, restart) unregisters them, so a
//    stopped/failed client leaves no provider behind;
//  * by default only features whose capability the server advertised are
//    registered;
//  * by default the binding follows the client's tracked documents and
//    registers for their language ids (so the LSP provider only participates
//    for languages a language server is actually tracking). Pass [selector] to
//    pin an explicit language selector instead.
//
// The LSP providers are registered at priority [priority] (default `100`,
// design §4.4: LSP 100, built-in 0), so they are consulted before built-in
// providers of the same language.
//
// Builtin de-prioritisation (`languageFeatureRegistry.ts:217-223`) applies
// when a language server extension is itself builtin (upstream's builtin
// `json-language-features` / `css-language-features` / `html-language-features`
// servers). Hosts opt in with [LspLanguageFeatureBinding.isBuiltin]; the
// default is `false` because an explicitly attached LSP server is not a
// builtin extension. The flag is folded into every selector and registration
// the same way the extension host folds `extension.isBuiltin` into each
// document selector (`extHostTypeConverters.ts:190-206`).

import 'dart:async';

import '../../language/code_action.dart';
import '../../language/code_lens.dart';
import '../../language/color.dart';
import '../../language/completion.dart';
import '../../language/document_highlight.dart';
import '../../language/document_link.dart';
import '../../language/document_range_semantic_tokens.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/hover.dart';
import '../../language/inlay_hint.dart';
import '../../language/language_features.dart';
import '../../language/linked_editing.dart';
import '../../language/navigation.dart';
import '../../language/on_type_formatting.dart';
import '../../language/rename.dart';
import '../../language/selection_range.dart';
import '../../language/semantic_tokens.dart';
import '../../language/signature_help.dart';
import '../../language/workspace_symbol.dart';
import '../lsp_disposable.dart';
import '../lsp_client.dart';
import '../text_document_registry.dart';
import 'lsp_language_features.dart';
import 'lsp_language_types.dart';

/// The existing feature services the bridge can register providers with.
///
/// Every field is optional; only the supplied services receive registrations.
class LspLanguageServiceSet {
  const LspLanguageServiceSet({
    this.completion,
    this.hover,
    this.definition,
    this.declaration,
    this.implementation,
    this.typeDefinition,
    this.references,
    this.rename,
    this.documentSymbols,
    this.foldingRanges,
    this.formatting,
    this.rangeFormatting,
    this.codeActions,
    this.signatureHelp,
    this.documentHighlight,
    this.selectionRange,
    this.documentLinks,
    this.onTypeFormatting,
    this.codeLenses,
    this.inlayHints,
    this.semanticTokens,
    this.rangeSemanticTokens,
    this.documentColors,
    this.linkedEditing,
    this.workspaceSymbols,
  });

  final CompletionService? completion;
  final HoverService? hover;
  final DefinitionService? definition;
  final DeclarationService? declaration;
  final ImplementationService? implementation;
  final TypeDefinitionService? typeDefinition;
  final ReferenceService? references;
  final RenameService? rename;
  final DocumentSymbolService? documentSymbols;
  final FoldingRangeService? foldingRanges;
  final DocumentFormattingService? formatting;
  final DocumentRangeFormattingService? rangeFormatting;
  final CodeActionService? codeActions;
  final SignatureHelpService? signatureHelp;
  final DocumentHighlightService? documentHighlight;
  final SelectionRangeService? selectionRange;
  final DocumentLinkService? documentLinks;
  final OnTypeFormattingService? onTypeFormatting;
  final CodeLensService? codeLenses;
  final InlayHintService? inlayHints;
  final SemanticTokensService? semanticTokens;
  final DocumentRangeSemanticTokensService? rangeSemanticTokens;
  final DocumentColorService? documentColors;
  final LinkedEditingRangeService? linkedEditing;
  final WorkspaceSymbolService? workspaceSymbols;
}

/// Registers [LspLanguageFeatures] providers into existing service registries
/// for the duration of a running LSP session.
///
/// Usage:
/// ```dart
/// final binding = LspLanguageFeatureBinding(
///   features: LspLanguageFeatures(client: client),
///   services: LspLanguageServiceSet(hover: hoverService, ...),
/// );
/// binding.attach();      // follows client state + tracked documents
/// await client.start();  // providers appear once initialize succeeds
/// ...
/// binding.detach();      // unregisters
/// ```
class LspLanguageFeatureBinding {
  LspLanguageFeatureBinding({
    required this.features,
    required this.services,
    this.selector,
    this.priority = 100,
    this.isBuiltin = false,
    this.requireServerCapability = true,
    String? documentSymbolLabel,
  }) : documentSymbolLabel =
           documentSymbolLabel ?? features.documentSymbolDisplayName;

  final LspLanguageFeatures features;
  final LspLanguageServiceSet services;

  /// Language selector to register for. When `null`, the binding registers one
  /// `LanguageSelector.language(languageId)` per language id currently tracked
  /// by the client's document registry and updates as documents are tracked /
  /// untracked / change language.
  final LanguageSelector? selector;

  /// Registration priority (higher wins). Design default for LSP: `100`.
  final int priority;

  /// Whether this LSP server's extension is builtin, i.e. the port's half of
  /// upstream `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) as the
  /// extension host stamps it from `IExtensionDescription.isBuiltin`
  /// (`extHostTypeConverters.ts:190-206`, `extHostLanguageFeatures.ts:2243-2245`).
  ///
  /// Upstream's builtin `json-language-features`, `css-language-features` and
  /// `html-language-features` servers are builtin extensions, so a host that
  /// embeds one of those servers through this bridge passes `true`; a
  /// user-installed language server extension is not builtin and keeps the
  /// default `false`. The flag is applied to every registration this binding
  /// makes (selector and registration-level), so builtin providers sort after
  /// non-builtin providers of the same priority even when registered later
  /// (`languageFeatureRegistry.ts:217-223`).
  final bool isBuiltin;

  /// When `true` (default), a feature is only registered when the server
  /// advertised the corresponding capability in `initialize`.
  final bool requireServerCapability;

  /// Outline label registered for the document-symbol feature, i.e. the
  /// port's `DocumentSymbolProviderMetadata.label` counterpart
  /// (`vscode.d.ts:3654-3660`).
  ///
  /// Upstream's document-symbol label is assigned by the extension host
  /// (`extHostLanguageFeatures.ts:2314-2319`,
  /// `(metadata && metadata.label) || _extLabel(extension)`) and stored on the
  /// registered provider by `mainThreadLanguageFeatures.ts:179-185`; neither
  /// `textDocument/documentSymbol` nor the `initialize` capability carries a
  /// label. This constructor parameter therefore defaults to
  /// [LspLanguageFeatures.documentSymbolDisplayName] (itself null unless the
  /// host configured one), so the LSP registration keeps reporting no label
  /// and outline groups use the `'Unknown Outline Provider'` fallback until a
  /// host opts in.
  final String? documentSymbolLabel;

  final List<MonacoDisposable> _registrations = <MonacoDisposable>[];
  final List<LspDisposable> _documentListeners = <LspDisposable>[];
  StreamSubscription<LspClientState>? _stateSubscription;
  List<String> _registeredKeys = const <String>[];
  bool _attached = false;

  /// Whether [attach] has been called and [detach] has not.
  bool get isAttached => _attached;

  /// Whether any provider is currently registered.
  bool get isRegistered => _registrations.isNotEmpty;

  /// Number of active provider registrations (one per service/feature/language).
  int get registrationCount => _registrations.length;

  /// Language ids currently registered for (empty when nothing is registered).
  List<String> get registeredLanguages => List<String>.unmodifiable(
    _registeredKeys.where((String key) => key != '*'),
  );

  /// Starts following the client lifecycle and the tracked-document registry.
  /// Registers immediately when the client is already running. Idempotent.
  void attach() {
    if (_attached) return;
    _attached = true;
    _stateSubscription = features.client.onStateChanged.listen(
      (LspClientState _) => sync(),
    );
    _documentListeners.addAll(<LspDisposable>[
      features.client.documents.addOpenListener(
        (TextDocumentEntry _) => sync(),
      ),
      features.client.documents.addCloseListener(
        (TextDocumentEntry _) => sync(),
      ),
      features.client.documents.addLanguageChangeListener(
        (TextDocumentEntry _, String _, String _) => sync(),
      ),
    ]);
    sync();
  }

  /// Reconciles registrations with the current client state, server
  /// capabilities and tracked languages. Safe to call at any time; no-op
  /// before [attach] or after [detach].
  void sync() {
    if (!_attached) return;
    if (!features.client.isRunning) {
      _unregister();
      return;
    }
    final List<String> desired = _desiredKeys();
    if (_sameKeys(desired, _registeredKeys)) return;
    _unregister();
    _registeredKeys = desired;
    for (final String key in desired) {
      _registerFor(key);
    }
  }

  /// Stops following the client and unregisters every provider. Idempotent.
  void detach() {
    if (!_attached) return;
    _attached = false;
    _unregister();
    _stateSubscription?.cancel();
    _stateSubscription = null;
    for (final LspDisposable dispose in _documentListeners) {
      dispose();
    }
    _documentListeners.clear();
  }

  /// Alias for [detach].
  void dispose() => detach();

  List<String> _desiredKeys() {
    if (selector != null) return const <String>['*'];
    final List<String> languages = <String>[];
    for (final TextDocumentEntry entry in features.client.documents.entries) {
      if (!languages.contains(entry.languageId)) {
        languages.add(entry.languageId);
      }
    }
    return languages;
  }

  void _registerFor(String key) {
    final LanguageSelector languageSelector = key == '*'
        ? selector ?? LanguageSelector.pattern(_matchAll, isBuiltin: isBuiltin)
        : LanguageSelector.language(key, isBuiltin: isBuiltin);
    final LspLanguageFeatures f = features;
    final LspLanguageServiceSet s = services;

    _registerFeature(
      registry: s.completion?.registry,
      provider: f.completion,
      feature: LspLanguageFeature.completion,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.hover?.registry,
      provider: f.hover,
      feature: LspLanguageFeature.hover,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.definition?.registry,
      provider: f.definition,
      feature: LspLanguageFeature.definition,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.declaration?.registry,
      provider: f.declaration,
      feature: LspLanguageFeature.declaration,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.implementation?.registry,
      provider: f.implementation,
      feature: LspLanguageFeature.implementation,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.typeDefinition?.registry,
      provider: f.typeDefinition,
      feature: LspLanguageFeature.typeDefinition,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.references?.registry,
      provider: f.references,
      feature: LspLanguageFeature.references,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.rename?.registry,
      provider: f.rename,
      feature: LspLanguageFeature.rename,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.documentSymbols?.registry,
      provider: f.documentSymbols,
      feature: LspLanguageFeature.documentSymbol,
      selector: languageSelector,
      registrationLabel: documentSymbolLabel,
    );
    _registerFeature(
      registry: s.foldingRanges?.registry,
      provider: f.foldingRanges,
      feature: LspLanguageFeature.foldingRange,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.formatting?.registry,
      provider: f.formatting,
      feature: LspLanguageFeature.formatting,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.rangeFormatting?.registry,
      provider: f.rangeFormatting,
      feature: LspLanguageFeature.rangeFormatting,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.codeActions?.registry,
      provider: f.codeActions,
      feature: LspLanguageFeature.codeAction,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.signatureHelp?.registry,
      provider: f.signatureHelp,
      feature: LspLanguageFeature.signatureHelp,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.documentHighlight?.registry,
      provider: f.documentHighlight,
      feature: LspLanguageFeature.documentHighlight,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.selectionRange?.registry,
      provider: f.selectionRange,
      feature: LspLanguageFeature.selectionRange,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.documentLinks?.registry,
      provider: f.documentLinks,
      feature: LspLanguageFeature.documentLink,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.onTypeFormatting?.registry,
      provider: f.onTypeFormatting,
      feature: LspLanguageFeature.onTypeFormatting,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.codeLenses?.registry,
      provider: f.codeLenses,
      feature: LspLanguageFeature.codeLens,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.inlayHints?.registry,
      provider: f.inlayHints,
      feature: LspLanguageFeature.inlayHint,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.semanticTokens?.registry,
      provider: f.semanticTokens,
      feature: LspLanguageFeature.semanticTokens,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.rangeSemanticTokens?.registry,
      provider: f.semanticTokens,
      feature: LspLanguageFeature.semanticTokens,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.documentColors?.registry,
      provider: f.documentColors,
      feature: LspLanguageFeature.documentColor,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.linkedEditing?.registry,
      provider: f.linkedEditing,
      feature: LspLanguageFeature.linkedEditing,
      selector: languageSelector,
    );
    _registerFeature(
      registry: s.workspaceSymbols?.registry,
      provider: f.workspaceSymbols,
      feature: LspLanguageFeature.workspaceSymbol,
      selector: languageSelector,
    );
  }

  /// Registers [provider] into [registry] when both exist and the server
  /// advertised [feature].
  ///
  /// [registrationLabel] is stored as the registration's label
  /// (`LanguageFeatureRegistry.register(label:)`): the port counterpart of the
  /// label upstream stores on a registered provider object
  /// (`mainThreadLanguageFeatures.ts:179-185` passes `displayName` into the
  /// provider literal it registers). Only the document-symbol registration
  /// passes one; the other features upstream carry no per-registration label.
  void _registerFeature<T>({
    required LanguageFeatureRegistry<T>? registry,
    required T? provider,
    required LspLanguageFeature feature,
    required LanguageSelector selector,
    String? registrationLabel,
  }) {
    if (registry == null || provider == null) return;
    if (requireServerCapability && !features.supports(feature)) return;
    _registrations.add(
      registry.register(
        selector: selector,
        provider: provider,
        priority: priority,
        label: registrationLabel,
        isBuiltin: isBuiltin,
      ),
    );
  }

  void _unregister() {
    for (final MonacoDisposable dispose in _registrations) {
      dispose();
    }
    _registrations.clear();
    _registeredKeys = const <String>[];
  }

  static bool _sameKeys(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

final RegExp _matchAll = RegExp('.*');
