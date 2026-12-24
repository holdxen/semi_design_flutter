# Monaco language runtime (`lib/src/monaco/runtime/`)

Wires the existing language feature services to built-in JSON/JSONC modes and
LSP clients, and attaches them to one or more `MonacoEditorController`s.
Nothing in `controller/`, `editor_view/`, `language/`, `languages/`, `lsp/` was
modified; the runtime is additive.

## Public API

| Symbol | Purpose |
| --- | --- |
| `MonacoLanguageRuntime` | Owns `MonacoLanguageServiceSet`, JSON/JSONC modes, LSP clients, URI/doc tracking and diagnostics bindings. |
| `MonacoLanguageRuntimeOptions` | `workspaceRoot`, `schemas`, `enableJson`, `enableJsonc`, `bindJsonDiagnostics`, `jsonDiagnosticsDebounce`, `jsonDiagnostics`/`jsoncDiagnostics`, `jsonFormatting`/`jsoncFormatting`, marker owners, priorities, `jsonBuiltin`/`jsoncBuiltin`/`cssBuiltin` (builtin selector flags, default `true`), optional `uriResolver`, optional `onMarkerControllerOpened`, and CSS document-link options (`enableCssDocumentLinks`, `cssPriority`, `cssImportAliases`, `cssFileSystemProvider`, `cssWorkspaceFolders`). |
| `MonacoLspServerConfig` | Declarative LSP server: `id`, `createTransport`, optional `languageIds`, `rootUri`, `initializationOptions`, `isBuiltin` (builtin extension flag, default `false`), `restartPolicy`, `featureOptions`, callbacks/logger. |
| `MonacoLanguageServiceSet` | All existing feature services + shared `MarkerService` + `StructuralDiffService`; `toLspServiceSet()` feeds `LspLanguageFeatureBinding`. |
| `MonacoLspClientHandle` | One attached server: `client`, `features`, `binding`, `track/untrack/setLanguageId`, `start/restart/shutdown/dispose`, `trackedUris`. |
| `MonacoLanguageRuntimeBinding` | Per-controller handle: `uri`, `jsonMode`, `jsonDiagnostics`, `initialJsonValidation`, `validateJsonNow()`, `isLspTracked`, `detach()`. |
| `registerModel` / `unregisterModel` / `registeredModels` | Controller-less documents (model-service style): a resource URI + language, no attached controller. They join runtime multi-file marker lists under that URI and the default marker opener creates + attaches a controller for them on demand. |
| `uriForModel` / `registerModelUri` / `setModelUri` / `unregisterModelUri` | Per-model URI registry resolver: attached binding → `registerModel` registration → explicit model→URI mapping → `options.uriResolver`. Used as `uriOf` by the built-in CSS document-link providers. `registerModelUri` maps a detached/untracked `Document` (with attach/registration/duplicate/empty/disposed guards); `setModelUri(model, null)` clears. |
| `cssDocumentLinks` / `configureCssDocumentLinks` | Built-in CSS/SCSS/LESS document-link binding (when `enableCssDocumentLinks`, default `true`): registers one `CssDocumentLinkProvider` per language in `services.documentLinks` with `uriOf: uriForModel`, workspace folders, `importAliases`, optional `fileSystemProvider`. `configureCssDocumentLinks(importAliases:, fileSystemProvider:, clearFileSystemProvider:, workspaceFolders:)` rebuilds/re-registers the providers (runtime-level mutator, because `CssLanguageService` settings are construction-time only). |
| `attachTo(controller, ...)` | Top-level one-liner: creates a runtime (adopting the controller's existing `MarkerService`, or installing the runtime's), attaches the controller, optionally registers `lspServers`. Call `binding.startLsp()` to start them. |

## Wiring a controller

Preferred (formatting commands wired):

```dart
final runtime = MonacoLanguageRuntime(
  options: const MonacoLanguageRuntimeOptions(
    workspaceRoot: '/repo',
    schemas: [...],
  ),
  lspServers: [MonacoLspServerConfig(id: 'dart', createTransport: ...)],
);
final controller = runtime.createController(
  text: '{"a": 1}',
  languageId: 'json',
  documentName: 'settings.json',
);
await runtime.startLsp();
```

Existing controller (formatting needs the runtime services at construction):

```dart
final services = MonacoLanguageServiceSet();
final controller = MonacoEditorController(
  text: '{"a": 1}',
  languageId: 'json',
  formattingService: services.formatting,
  rangeFormattingService: services.rangeFormatting,
  markerService: services.markerService,
);
final runtime = MonacoLanguageRuntime(
  options: const MonacoLanguageRuntimeOptions(workspaceRoot: '/repo'),
  services: services,
);
final binding = runtime.attachTo(controller, documentName: 'settings.json');
```

One line for an existing controller when only diagnostics/tracking/provider
services are needed (no `formatDocument`/`formatSelection` wiring):

```dart
final binding = attachTo(
  controller,
  options: const MonacoLanguageRuntimeOptions(workspaceRoot: '/repo'),
  lspServers: [MonacoLspServerConfig(id: 'dart', createTransport: ...)],
);
await binding.startLsp();
```

UI/SemiCodeEditor integration would either accept a `MonacoLanguageRuntime`,
pass `runtime.services.formatting` / `rangeFormatting` / `markerService` into
the controller it creates and call `runtime.attachTo(controller)`, or construct
the controller through `runtime.createController(...)`. The root barrel
(`lib/monaco_editor.dart`) does not yet export `runtime/runtime.dart` (outside
this layer's write scope); add `export 'src/monaco/runtime/runtime.dart';` there
when wiring the widget layer.

## Behaviour

* JSON/JSONC providers (`documentSymbols`, `foldingRanges`, `formatting`,
  `rangeFormatting`, `selectionRange`, `documentColors`, `completion`, `hover`)
  register at priority 0 (LSP at 100). They are enabled by default
  (`enableJson`/`enableJsonc`). They stand in for the builtin
  `json-language-features` extension, so they register with the builtin
  selector flag (`jsonBuiltin`/`jsoncBuiltin`, default `true`; opt out to
  model a non-builtin extension). Equal-priority non-builtin providers sort
  ahead of builtin ones (`languageFeatureRegistry.ts:217-223`).
* CSS/SCSS/LESS document links (`MON-F-56`): enabled by default
  (`enableCssDocumentLinks`, opt-out) as three `CssDocumentLinkProvider`s in
  `services.documentLinks` at `cssPriority` (`0`; LSP providers at `100` win
  overlaps through `DocumentLinkService._union`). The provider's `uriOf` is
  `runtime.uriForModel`, so attached controllers, `registerModel`
  registrations, explicit `registerModelUri`/`setModelUri` mappings and
  `options.uriResolver` all feed link target resolution; a model with no URI
  falls back to the provider's `file:///untitled.<languageId>`. Workspace
  folders for `/`-rooted references come from `cssWorkspaceFolders`
  (normalized directory URIs) or the runtime `workspaceRoot`;
  `cssImportAliases` / `cssFileSystemProvider` map to upstream
  `configure({ importAliases })` / `LanguageServiceOptions.fileSystemProvider`.
  Because the pure CSS core keeps those settings at construction time,
  `runtime.configureCssDocumentLinks(...)` rebuilds and re-registers the
  providers for each language (no duplicate registrations; old ones removed).
  `runtime.dispose()` drops the CSS registrations, the model URI registry and
  the binding. These providers stand in for the builtin
  `css-language-features` extension and register with the builtin selector
  flag (`cssBuiltin`, default `true`; opt out to model a non-builtin
  extension).
* Attached documents get JSON diagnostics under `builtin:json` /
  `builtin:jsonc`: immediate validation on attach, debounced validation on
  content changes, old owner cleared on language switch/detach/dispose.
  Markers go to the runtime `MarkerService`; `createController` and
  `attachTo` (when the controller has none) wire it into marker navigation.
* LSP servers track attached documents automatically (`didOpen`/`didChange`/
  `didClose`), optionally filtered by `languageIds`; language changes call
  `setLanguageId` (close + reopen) or untrack/track across the filter. LSP
  diagnostics land under `lsp:<id>` for runtime-created clients
  (`addLspServer`); external clients passed to `attachLspClient` must be
  constructed with `markerService: runtime.markerService`.
* LSP providers register non-builtin by default (an explicitly attached server
  is not a builtin extension). Set `MonacoLspServerConfig.isBuiltin: true` /
  `attachLspClient(..., isBuiltin: true)` for a builtin language server
  extension; its providers are then de-prioritised against equal-priority
  non-builtin providers (`languageFeatureRegistry.ts:217-223`).
* `runtime.dispose()` detaches controllers (sending `didClose` and clearing
  markers), unregisters JSON/LSP providers, shuts down runtime-owned LSP
  clients, and disposes the JSON modes. Host controllers are not disposed;
  controllers the runtime created itself in the default marker opener for a
  registered model are runtime-owned and disposed by `detach` / `dispose`.
* Structural diff (`MON-CORE-19`): `runtime.services.structuralDiff` (also
  `runtime.structuralDiff`) is the counterpart of upstream
  `ILanguageFeaturesService.structuralDiffProvider`. A host registers providers
  with `registerProvider(...)` and computes with
  `compute(structuralDiffTextDiffComputer(...), maxComputationTimeSetting,
  originalModel, modifiedModel, token)`. The runtime registers no
  structural-diff provider itself. It is not in `toLspServiceSet()`
  (structural diff is not an LSP capability; upstream also exposes it only
  through the extension host, not through standalone `monaco.languages`).
  Providers are host-owned: service-set / runtime `dispose()` does not
  unregister them; dispose the registration returned by `registerProvider`.
* Multi-file marker navigation (`gotoError.ts:155-166`): a marker of another
  attached controller activates that controller (selection collapsed on the
  marker start) and continues navigation there. A marker of a document
  registered with `registerModel` and still without a controller is "opened":
  the runtime creates and attaches a `MonacoEditorController` for it (with the
  registration's URI/language and the source controller's marker sort
  order/models provider), collapses the selection, calls
  `options.onMarkerControllerOpened(controller, marker)` (the host hook to
  build a view / reveal NearTop) and returns its marker controller. No Flutter
  view is created by this layer. Models that are neither attached nor
  registered stay host-driven (the default opener returns null); a legacy
  `onOpenMarkerDocument` callback alone also stays host-driven.

## Tests

`test/monaco/runtime/runtime_json_test.dart` (JSON/JSONC end-to-end) and
`test/monaco/runtime/runtime_lsp_test.dart` (fake in-memory LSP server:
tracking, providers, commands, diagnostics, language switch, detach/dispose,
reconnect, priority/fallback, external client), plus
`runtime_test_support.dart` fixtures. Marker navigation runtime wiring:
`marker_navigation_runtime_cross_resource_test.dart` (attached controllers),
`marker_navigation_resource_order_runtime_test.dart` (URI ordering) and
`marker_navigation_runtime_opened_controller_test.dart` (`registerModel` +
on-demand controller creation). `structural_diff_runtime_test.dart` covers the
structural-diff service in the service set/runtime: default and adopted
identity, provider registration and compute through the real
`DocumentDiffProvider`, modified-model language selection, priority,
registration disposal and service-set/runtime dispose ownership.
`css_document_links_runtime_test.dart` covers the CSS document-link host
wiring: provider registration per `css`/`scss`/`less` (priority, opt-out,
dispose, higher-priority override), `uriForModel` resolution through attached
models / `registerModel` / `registerModelUri` / `setModelUri` /
`options.uriResolver` / no-URI fallback, workspace folders, import aliases
(exact + prefix), SCSS path variations + `sass:` drop with the injected
`CssFileSystemProvider`, the `configureCssDocumentLinks` mutator and model
dispose/unregister/guard cleanup.
