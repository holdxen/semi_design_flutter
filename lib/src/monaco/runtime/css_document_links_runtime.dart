// Runtime host wiring for CSS / SCSS / LESS document links (MON-F-56).
//
// Upstream VS Code CSS language server:
//   * `extensions/css-language-features/server/src/cssServer.ts:261-271`:
//     `connection.onDocumentLinks` -> `getLanguageService(document)
//     .findDocumentLinks2(document, stylesheet,
//       getDocumentContext(document.uri, workspaceFolders))`;
//   * `cssServer.ts:55-85`: `workspaceFolders` come from the `initialize`
//     params (with a `rootPath` fallback);
//   * `utils/documentContext.ts`: `getDocumentContext` (literal port:
//     `CssWorkspaceDocumentContext` in `css_document_links.dart`);
//   * `vscode-css-languageservice` `cssLanguageService.js:59-63`: `configure`
//     forwards `settings.importAliases` to `navigation.configure`;
//   * `cssLanguageService.js:93,98,103`: `options.fileSystemProvider` is
//     passed to the CSS/SCSS/LESS navigation instances.
//
// The port has no CSS worker/LSP server for built-in CSS: the pure
// `CssLanguageService` + `CssDocumentLinkProvider` adapter are registered
// directly into the runtime's `DocumentLinkService` registry, once per
// language id (`css`, `scss`, `less`). The provider's `uriOf` resolver maps a
// model to its runtime URI through `MonacoLanguageRuntime.uriForModel`
// (the existing `DocumentLinkProvider` interface receives only the
// `Document`, no URI), workspace folders come from
// `MonacoLanguageRuntimeOptions.cssWorkspaceFolders` (defaulting to the
// normalized `workspaceRoot`), and `cssImportAliases` /
// `cssFileSystemProvider` mirror upstream `configure({ importAliases })` and
// `LanguageServiceOptions.fileSystemProvider`.
//
// `CssLanguageService` stores `importAliases` / `fileSystemProvider` as
// construction-time fields and has no configure mutator, so [configure]
// rebuilds the per-language services and providers and re-registers them in
// the runtime registry (the runtime-level counterpart of upstream
// `LanguageService.configure`). [dispose] removes every registration.
//
// Builtin flag: upstream `css-language-features` is a builtin extension, so the
// extension host stamps `isBuiltin: extension?.isBuiltin` into the document
// selectors of its registered providers (`extHostTypeConverters.ts:190-206`,
// `extHostLanguageFeatures.ts:2243-2245`). The providers below stand in for
// that builtin server and register with `LanguageSelector.isBuiltin` true
// (`LanguageFilter.isBuiltin`, `languageSelector.ts:20-24`), so equal-priority
// non-builtin document-link providers sort ahead of them
// (`languageFeatureRegistry.ts:217-223`). `isBuiltin: false` on the binding
// models a non-builtin extension; upstream derives the flag from extension
// metadata, so there is no per-provider opt-out.

import '../language/document_link.dart';
import '../language/language_features.dart'
    show LanguageSelector, MonacoDisposable;
import '../languages/css/css_document_links.dart' show CssFileSystemProvider;
import '../languages/css/css_language_service.dart';
import '../languages/css/css_provider_bindings.dart';
import '../textbuffer/document.dart';

/// One runtime-owned set of CSS/SCSS/LESS `DocumentLinkProvider`s.
///
/// Created by `MonacoLanguageRuntime` when
/// `MonacoLanguageRuntimeOptions.enableCssDocumentLinks` is `true` (the
/// default) and exposed as `runtime.cssDocumentLinks`. Every language id gets
/// its own `CssLanguageService` and `CssDocumentLinkProvider`, registered in
/// the runtime's `services.documentLinks` registry at [priority] (default `0`,
/// like the built-in JSON providers; LSP document-link providers register at
/// `lspPriority` = `100` and win overlapping links through
/// `DocumentLinkService._union`).
class CssDocumentLinksRuntimeBinding {
  CssDocumentLinksRuntimeBinding({
    required this.documentLinks,
    required this.uriOf,
    List<String> workspaceFolders = const <String>[],
    Map<String, String> importAliases = const <String, String>{},
    CssFileSystemProvider? fileSystemProvider,
    this.priority = 0,
    this.isBuiltin = true,
    List<String> languageIds = const <String>['css', 'scss', 'less'],
  }) : _workspaceFolders = List<String>.unmodifiable(workspaceFolders),
       _importAliases = Map<String, String>.unmodifiable(importAliases),
       languageIds = List<String>.unmodifiable(languageIds) {
    _fileSystemProvider = fileSystemProvider;
    _register();
  }

  /// The runtime registry set these providers register into (the runtime's
  /// `MonacoLanguageServiceSet.documentLinks`).
  final DocumentLinkService documentLinks;

  /// Per-model URI resolver passed to each [CssDocumentLinkProvider] as
  /// `uriOf` (`MonacoLanguageRuntime.uriForModel`). A `null` result makes the
  /// provider fall back to `file:///untitled.<languageId>`.
  final String? Function(Document model) uriOf;

  /// Registration priority in [documentLinks]'s registry.
  final int priority;

  /// Whether these providers carry the builtin selector flag, i.e. the port's
  /// half of upstream `LanguageFilter.isBuiltin`
  /// (`languageSelector.ts:20-24`). Upstream's `css-language-features` is a
  /// builtin extension, so this defaults to `true`
  /// (`extHostTypeConverters.ts:190-206`). Builtin providers sort after
  /// non-builtin providers of the same priority, regardless of registration
  /// time (`languageFeatureRegistry.ts:217-223`). Pass `false` to model a
  /// non-builtin extension; upstream has no per-provider opt-out.
  final bool isBuiltin;

  /// Language ids served, each with its own service/provider pair.
  final List<String> languageIds;

  List<String> _workspaceFolders;
  Map<String, String> _importAliases;
  CssFileSystemProvider? _fileSystemProvider;

  final Map<String, CssLanguageService> _services =
      <String, CssLanguageService>{};
  final Map<String, CssDocumentLinkProvider> _providers =
      <String, CssDocumentLinkProvider>{};
  final Map<String, MonacoDisposable> _registrations =
      <String, MonacoDisposable>{};

  bool _disposed = false;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// Workspace folder URIs used for `/`-rooted references (upstream
  /// `getDocumentContext(documentUri, workspaceFolders)`).
  List<String> get workspaceFolders => _workspaceFolders;

  /// Upstream `configure({ importAliases })` settings.
  Map<String, String> get importAliases => _importAliases;

  /// Optional upstream `fileSystemProvider` (`stat`-only).
  CssFileSystemProvider? get fileSystemProvider => _fileSystemProvider;

  /// Per-language services in registration order.
  Map<String, CssLanguageService> get services =>
      Map<String, CssLanguageService>.unmodifiable(_services);

  /// Per-language providers in registration order.
  Map<String, CssDocumentLinkProvider> get providers =>
      Map<String, CssDocumentLinkProvider>.unmodifiable(_providers);

  /// The `CssLanguageService` for [languageId], or `null` when not served.
  CssLanguageService? serviceFor(String languageId) => _services[languageId];

  /// The `CssDocumentLinkProvider` for [languageId], or `null`.
  CssDocumentLinkProvider? providerFor(String languageId) =>
      _providers[languageId];

  /// Replaces the mutable host settings, mirroring upstream
  /// `LanguageService.configure(settings?)` for `importAliases` plus a
  /// replacement `fileSystemProvider` (which upstream fixes at service
  /// construction). Each language's service/provider pair is rebuilt with the
  /// new settings and re-registered in place of the previous one.
  ///
  /// Passing `null` leaves a setting unchanged; pass
  /// `clearFileSystemProvider: true` to remove the current provider (passing
  /// both `fileSystemProvider` and `clearFileSystemProvider` is an
  /// [ArgumentError]). Throws [StateError] after [dispose].
  void configure({
    Map<String, String>? importAliases,
    CssFileSystemProvider? fileSystemProvider,
    bool clearFileSystemProvider = false,
    List<String>? workspaceFolders,
  }) {
    if (_disposed) {
      throw StateError('CssDocumentLinksRuntimeBinding has been disposed.');
    }
    if (clearFileSystemProvider && fileSystemProvider != null) {
      throw ArgumentError(
        'Pass either fileSystemProvider or clearFileSystemProvider, not both.',
      );
    }
    if (importAliases == null &&
        fileSystemProvider == null &&
        !clearFileSystemProvider &&
        workspaceFolders == null) {
      return;
    }
    if (importAliases != null) {
      _importAliases = Map<String, String>.unmodifiable(importAliases);
    }
    if (fileSystemProvider != null) {
      _fileSystemProvider = fileSystemProvider;
    }
    if (clearFileSystemProvider) {
      _fileSystemProvider = null;
    }
    if (workspaceFolders != null) {
      _workspaceFolders = List<String>.unmodifiable(workspaceFolders);
    }
    _register();
  }

  /// Removes this binding's registrations from [documentLinks]'s registry and
  /// releases its services/providers. Idempotent.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _disposeRegistrations();
    _services.clear();
    _providers.clear();
  }

  void _disposeRegistrations() {
    final List<MonacoDisposable> registrations = _registrations.values.toList(
      growable: false,
    );
    _registrations.clear();
    for (final MonacoDisposable registration in registrations) {
      registration();
    }
  }

  void _register() {
    _disposeRegistrations();
    _services.clear();
    _providers.clear();
    for (final String languageId in languageIds) {
      final CssLanguageService service = CssLanguageService(
        languageId: languageId,
        fileSystemProvider: _fileSystemProvider,
        importAliases: _importAliases,
      );
      final CssDocumentLinkProvider provider = CssDocumentLinkProvider(
        service,
        uriOf: uriOf,
        workspaceFolders: _workspaceFolders,
      );
      _services[languageId] = service;
      _providers[languageId] = provider;
      _registrations[languageId] = documentLinks.registry.register(
        selector: LanguageSelector.language(languageId, isBuiltin: isBuiltin),
        provider: provider,
        priority: priority,
      );
    }
  }
}
