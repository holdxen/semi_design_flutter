// The service collection owned (or adopted) by [MonacoLanguageRuntime].
//
// The existing language features are plain service objects
// (`CompletionService`, `HoverService`, ...). Each owns a
// `LanguageFeatureRegistry<T>`; providers are registered into those registries
// by `JsonLanguageMode` (built-in JSON/JSONC) and `LspLanguageFeatureBinding`
// (language servers). This class is the single place where a runtime keeps the
// services it registers into, so the same objects are handed to the editor
// controller (formatting / marker navigation), the JSON modes and the LSP
// bridge.
//
// Controller injection boundary: `MonacoEditorController` only accepts
// `formattingService`, `rangeFormattingService` and `markerService` (plus
// highlight / rename / linked editing). The remaining services
// (document symbols, folding, selection ranges, document colors, completion,
// hover, navigation, ...) are standalone services that take the controller as
// an argument; the UI/host calls them on [MonacoLanguageServiceSet]. The
// runtime therefore exposes this object as `runtime.services` and wires the
// three controller-accepted services in `runtime.createController(...)` (and
// installs the marker service on an existing controller when it has none).

import '../language/code_action.dart';
import '../language/code_lens.dart';
import '../language/color.dart';
import '../language/completion.dart';
import '../language/document_highlight.dart';
import '../language/document_link.dart';
import '../language/document_range_semantic_tokens.dart';
import '../language/document_symbol.dart';
import '../language/folding_range.dart';
import '../language/formatting.dart';
import '../language/hover.dart';
import '../language/inlay_hint.dart';
import '../language/language_features.dart' show MonacoDisposable;
import '../language/linked_editing.dart';
import '../language/marker_service.dart';
import '../language/navigation.dart';
import '../language/on_type_formatting.dart';
import '../language/rename.dart';
import '../language/selection_range.dart';
import '../language/semantic_tokens.dart';
import '../language/signature_help.dart';
import '../language/structural_diff.dart';
import '../language/workspace_symbol.dart';
import '../lsp/features/lsp_language_feature_binding.dart';

/// The complete set of language feature services managed by one
/// `MonacoLanguageRuntime`.
///
/// Every service is created on demand (or adopted from the constructor
/// arguments), so passing a pre-built service lets a host share the registry
/// with code that predates the runtime. [markerService] is the single
/// `MarkerService` that JSON diagnostics (`builtin:json` / `builtin:jsonc`) and
/// LSP diagnostics (`lsp:<clientId>`) write to.
///
/// The set also installs the built-in default document color provider, like
/// upstream `DefaultDocumentColorProviderFeature`
/// (`colorProvider.register('*', new DefaultDocumentColorProvider(...))`, wired
/// by `colorPickerContribution.ts`). The registration is released by
/// [dispose].
///
/// [structuralDiff] is the counterpart of upstream
/// `ILanguageFeaturesService.structuralDiffProvider`
/// (`editor/common/services/languageFeaturesService.ts`), which is where
/// `_executeStructuralDiffProvider` and the extension-host structural diff
/// registrations (`mainThreadLanguageFeatures.ts`) look providers up. It is
/// not part of [toLspServiceSet]: structural diff is not an LSP capability
/// (upstream registers it through the VS Code extension API, not an LSP
/// server), so providers are added by the host or an extension layer.
class MonacoLanguageServiceSet {
  MonacoLanguageServiceSet({
    MarkerService? markerService,
    CompletionService? completion,
    HoverService? hover,
    DefinitionService? definition,
    DeclarationService? declaration,
    ImplementationService? implementation,
    TypeDefinitionService? typeDefinition,
    ReferenceService? references,
    RenameService? rename,
    DocumentSymbolService? documentSymbols,
    String? Function(Object provider)? documentSymbolLabelResolver,
    FoldingRangeService? foldingRanges,
    DocumentFormattingService? formatting,
    DocumentRangeFormattingService? rangeFormatting,
    CodeActionService? codeActions,
    SignatureHelpService? signatureHelp,
    DocumentHighlightService? documentHighlight,
    SelectionRangeService? selectionRange,
    DocumentLinkService? documentLinks,
    OnTypeFormattingService? onTypeFormatting,
    CodeLensService? codeLenses,
    InlayHintService? inlayHints,
    SemanticTokensService? semanticTokens,
    DocumentRangeSemanticTokensService? rangeSemanticTokens,
    DocumentColorService? documentColors,
    LinkedEditingRangeService? linkedEditing,
    WorkspaceSymbolService? workspaceSymbols,
    StructuralDiffService? structuralDiff,
  }) : markerService = markerService ?? MarkerService(),
       completion = completion ?? CompletionService(),
       hover = hover ?? HoverService(),
       definition = definition ?? DefinitionService(),
       declaration = declaration ?? DeclarationService(),
       implementation = implementation ?? ImplementationService(),
       typeDefinition = typeDefinition ?? TypeDefinitionService(),
       references = references ?? ReferenceService(),
       rename = rename ?? RenameService(),
       documentSymbols =
           documentSymbols ??
           DocumentSymbolService(null, null, documentSymbolLabelResolver),
       foldingRanges = foldingRanges ?? FoldingRangeService(),
       formatting = formatting ?? DocumentFormattingService(),
       rangeFormatting = rangeFormatting ?? DocumentRangeFormattingService(),
       codeActions = codeActions ?? CodeActionService(),
       signatureHelp = signatureHelp ?? SignatureHelpService(),
       documentHighlight = documentHighlight ?? DocumentHighlightService(),
       selectionRange = selectionRange ?? SelectionRangeService(),
       documentLinks = documentLinks ?? DocumentLinkService(),
       onTypeFormatting = onTypeFormatting ?? OnTypeFormattingService(),
       codeLenses = codeLenses ?? CodeLensService(),
       inlayHints = inlayHints ?? InlayHintService(),
       semanticTokens = semanticTokens ?? SemanticTokensService(),
       rangeSemanticTokens =
           rangeSemanticTokens ?? DocumentRangeSemanticTokensService(),
       documentColors = documentColors ?? DocumentColorService(),
       linkedEditing = linkedEditing ?? LinkedEditingRangeService(),
       workspaceSymbols = workspaceSymbols ?? WorkspaceSymbolService(),
       structuralDiff = structuralDiff ?? StructuralDiffService() {
    // Host-supplied `_extLabel(extension)` counterpart for document-symbol
    // providers registered without a `DocumentSymbolProviderMetadata.label`.
    // An adopted service keeps its own hook when it already has one; a fresh
    // service was constructed with [documentSymbolLabelResolver] above.
    if (documentSymbolLabelResolver != null &&
        this.documentSymbols.labelResolver == null) {
      this.documentSymbols.labelResolver = documentSymbolLabelResolver;
    }
    _defaultDocumentColorRegistration = this.documentColors
        .registerDefaultDocumentColorProvider();
  }

  MonacoDisposable? _defaultDocumentColorRegistration;
  bool _disposed = false;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// The document-symbol extension-label hook installed on [documentSymbols],
  /// i.e. the host's `_extLabel(extension)` counterpart
  /// (`extHostLanguageFeatures.ts:2316`). `null` when no host label source is
  /// configured, so label-less providers fall back to
  /// `'Unknown Outline Provider'`.
  String? Function(Object provider)? get documentSymbolLabelResolver =>
      documentSymbols.labelResolver;

  /// Releases the registrations this set installed itself.
  ///
  /// Only the built-in default document color provider is owned by the set
  /// (upstream `DefaultDocumentColorProviderFeature` is registered by the
  /// colorPicker contribution, once per editor, not by a language mode); every
  /// other provider is registered by a language mode or an LSP binding that
  /// disposes its own registrations. Calling it twice is harmless.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _defaultDocumentColorRegistration?.call();
    _defaultDocumentColorRegistration = null;
  }

  /// Diagnostics sink shared by built-in JSON and every attached LSP client.
  final MarkerService markerService;

  final CompletionService completion;
  final HoverService hover;
  final DefinitionService definition;
  final DeclarationService declaration;
  final ImplementationService implementation;
  final TypeDefinitionService typeDefinition;
  final ReferenceService references;
  final RenameService rename;
  final DocumentSymbolService documentSymbols;
  final FoldingRangeService foldingRanges;
  final DocumentFormattingService formatting;
  final DocumentRangeFormattingService rangeFormatting;
  final CodeActionService codeActions;
  final SignatureHelpService signatureHelp;
  final DocumentHighlightService documentHighlight;
  final SelectionRangeService selectionRange;
  final DocumentLinkService documentLinks;
  final OnTypeFormattingService onTypeFormatting;
  final CodeLensService codeLenses;
  final InlayHintService inlayHints;
  final SemanticTokensService semanticTokens;
  final DocumentRangeSemanticTokensService rangeSemanticTokens;
  final DocumentColorService documentColors;
  final LinkedEditingRangeService linkedEditing;
  final WorkspaceSymbolService workspaceSymbols;

  /// Structural-diff provider registry plus its `compute` entry point
  /// (upstream `ILanguageFeaturesService.structuralDiffProvider` and
  /// `StructuralDiffs.compute`). Pass a pre-built service to share the
  /// registry with a host. Its providers are registered by the host, so
  /// [dispose] does not unregister them (dispose the registration returned by
  /// `StructuralDiffService.registerProvider`).
  final StructuralDiffService structuralDiff;

  /// Projects this collection into the shape `LspLanguageFeatureBinding`
  /// expects, so LSP providers register into exactly the same service
  /// registries as the built-in JSON providers.
  ///
  /// [structuralDiff] is intentionally absent: LSP has no structural-diff
  /// capability (see the class comment).
  LspLanguageServiceSet toLspServiceSet() => LspLanguageServiceSet(
    completion: completion,
    hover: hover,
    definition: definition,
    declaration: declaration,
    implementation: implementation,
    typeDefinition: typeDefinition,
    references: references,
    rename: rename,
    documentSymbols: documentSymbols,
    foldingRanges: foldingRanges,
    formatting: formatting,
    rangeFormatting: rangeFormatting,
    codeActions: codeActions,
    signatureHelp: signatureHelp,
    documentHighlight: documentHighlight,
    selectionRange: selectionRange,
    documentLinks: documentLinks,
    onTypeFormatting: onTypeFormatting,
    codeLenses: codeLenses,
    inlayHints: inlayHints,
    semanticTokens: semanticTokens,
    rangeSemanticTokens: rangeSemanticTokens,
    documentColors: documentColors,
    linkedEditing: linkedEditing,
    workspaceSymbols: workspaceSymbols,
  );
}
