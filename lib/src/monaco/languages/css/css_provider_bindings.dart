// Bindings from the pure CSS language core to the package's existing
// provider/service interfaces.
//
// This is the integration seam for a later worker/UI task: the CSS logic stays
// text-in/value-out in `css_language_service.dart` (zero Flutter / controller
// imports and isolate-safe), while this file adapts its results to
// `CompletionProvider`, `HoverProvider`, `DocumentSymbolProvider`,
// `SymbolInformationProvider`, `FoldingRangeProvider`,
// `DocumentFormattingProvider`, `DocumentRangeFormattingProvider`,
// `SelectionRangeProvider`, `DocumentColorProvider`, `DefinitionProvider`,
// `ReferenceProvider`, `DocumentHighlightProvider`, `RenameProvider` /
// `RenamePrepareProvider` and `MarkerService`.
//
// Provider methods are async because the existing interfaces are async; the
// CSS work runs synchronously in the caller's isolate (a future worker can
// replace the service calls with an executor without changing the contract).
//
// Provider outcomes:
//   * cancellation (`token.isCancelled`) -> `null` (pre-call and post-call);
//   * document changed while a request was in flight ->
//     [CssRequestStaleException] (the feature services catch provider failures
//     and keep no stale result);
//   * provider errors propagate to the feature services, which isolate them.
//
// Known integration gaps (not in this slice):
//   * the existing `language/` interfaces have no color-presentation provider
//     (`DocumentColorProvider` returns colors only); presentations are exposed
//     via [CssLanguageService.colorPresentations] and
//     [CssColorPresentationsProvider] (not a registry provider);
//   * formatting options are fixed when the provider is constructed (the
//     existing provider interfaces do not receive editor options per call);
//   * `CssDiagnosticsPublisher` is the synchronous publish step; the optional
//     [CssDiagnosticsBinding] adds upstream's 500 ms debounce around it;
//   * the upstream CSS worker calls flat `findDocumentSymbols`; the default
//     [CssDocumentSymbolProvider] returns the hierarchical
//     `findDocumentSymbols2` tree (task requirement), and
//     [CssSymbolInformationProvider] preserves the flat worker shape;
//   * the existing `CompletionItem` has no snippet/insert-text-format field,
//     so [CssCompletionProvider] renders upstream snippet text as plain text by
//     default (`$0`/`${1:name}` markers stripped; pass `snippets: true` to keep
//     the upstream `newText` verbatim). It also cannot express upstream's
//     markdown-vs-string documentation distinction, so documentation is passed
//     as its string value;
//   * the existing `MonacoHover` carries a single string, so
//     [CssHoverProvider] renders selector hovers with
//     [CssHover.toMarkdownString] (html marked strings become fenced `html`
//     code blocks, matching Monaco's hover rendering);
//   * the CSS core is single-document, so [CssDefinitionProvider] and
//     [CssReferenceProvider] return document-local `MonacoLocation`s (null
//     `uri`);
//   * upstream `findReferences` is derived from document highlights and
//     therefore always includes the declaring occurrence;
//     [CssReferenceProvider] accepts `includeDeclaration` for the existing
//     interface but the result is unaffected by it (upstream behavior).

import 'dart:async';

import '../../language/color.dart';
import '../../language/completion.dart';
import '../../language/document_highlight.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/hover.dart';
import '../../language/language_features.dart';
import '../../language/marker_service.dart';
import '../../language/navigation.dart';
import '../../language/rename.dart';
import '../../language/selection_range.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_colors.dart';
import 'css_completion.dart';
import 'css_diagnostics.dart';
import 'css_document_symbols.dart';
import 'css_folding.dart';
import 'css_formatter.dart';
import 'css_hover.dart';
import 'css_language_service.dart';
import 'css_navigation.dart';
import 'css_selection_ranges.dart';

/// Thrown when a `Document` changes between the start and end of a CSS request.
class CssRequestStaleException implements Exception {
  const CssRequestStaleException({
    required this.requestedVersion,
    required this.currentVersion,
  });

  final int requestedVersion;
  final int currentVersion;

  @override
  String toString() =>
      'CssRequestStaleException(requested $requestedVersion, current '
      '$currentVersion)';
}

// ---------------------------------------------------------------------------
// Conversions.
// ---------------------------------------------------------------------------

/// Adapts `CssDocumentSymbol` to the existing [DocumentSymbol] type.
DocumentSymbol cssToDocumentSymbol(CssDocumentSymbol symbol) {
  return DocumentSymbol(
    name: symbol.name,
    kind: symbol.kind.kindName,
    range: symbol.range,
    selectionRange: symbol.selectionRange,
    children: <DocumentSymbol>[
      for (final CssDocumentSymbol child in symbol.children)
        cssToDocumentSymbol(child),
    ],
  );
}

/// Adapts `CssSymbolInformation` to the existing [SymbolInformation] type.
SymbolInformation cssToSymbolInformation(CssSymbolInformation symbol) {
  return SymbolInformation(
    name: symbol.name,
    kind: symbol.kind.kindName,
    range: symbol.range,
  );
}

/// Adapts `CssFoldingRange` to the existing [MonacoFoldingRange].
MonacoFoldingRange cssToMonacoFoldingRange(CssFoldingRange range) {
  FoldingRangeKind? kind;
  switch (range.kind) {
    case CssFoldingRangeKind.comment:
      kind = FoldingRangeKind.comment;
    case CssFoldingRangeKind.region:
      kind = FoldingRangeKind.region;
    case null:
      kind = null;
  }
  return MonacoFoldingRange(
    startLine: range.startLine,
    endLine: range.endLine,
    kind: kind,
  );
}

/// Adapts `CssTextEdit` to the existing [MonacoTextEdit].
MonacoTextEdit cssToMonacoTextEdit(CssTextEdit edit) {
  return MonacoTextEdit(range: edit.range, newText: edit.newText);
}

/// Adapts a `CssSelectionRange` chain (innermost first) to [SelectionRange]
/// entries, preserving innermost-to-outermost order.
List<SelectionRange> cssToSelectionRanges(CssSelectionRange range) {
  return <SelectionRange>[
    for (final Range r in range.chain) SelectionRange(range: r),
  ];
}

/// Adapts [CssCompletionItemKind] to this package's [CompletionItemKind].
///
/// The existing enum has no `unit` (LSP 11) or `color` (LSP 16) member, so
/// those map to [CompletionItemKind.value] (a documented adapter limitation).
CompletionItemKind cssToCompletionItemKind(CssCompletionItemKind kind) {
  switch (kind) {
    case CssCompletionItemKind.text:
      return CompletionItemKind.text;
    case CssCompletionItemKind.method:
      return CompletionItemKind.method;
    case CssCompletionItemKind.function:
      return CompletionItemKind.function;
    case CssCompletionItemKind.constructor:
      return CompletionItemKind.constructor;
    case CssCompletionItemKind.field:
      return CompletionItemKind.field;
    case CssCompletionItemKind.variable:
      return CompletionItemKind.variable;
    case CssCompletionItemKind.classDefinition:
      return CompletionItemKind.class_;
    case CssCompletionItemKind.interface:
      return CompletionItemKind.interface;
    case CssCompletionItemKind.module:
      return CompletionItemKind.module;
    case CssCompletionItemKind.property:
      return CompletionItemKind.property;
    case CssCompletionItemKind.unit:
    case CssCompletionItemKind.color:
    case CssCompletionItemKind.value:
      return CompletionItemKind.value;
    case CssCompletionItemKind.enumValue:
      return CompletionItemKind.enum_;
    case CssCompletionItemKind.keyword:
      return CompletionItemKind.keyword;
    case CssCompletionItemKind.snippet:
      return CompletionItemKind.snippet;
    case CssCompletionItemKind.file:
      return CompletionItemKind.file;
    case CssCompletionItemKind.reference:
      return CompletionItemKind.reference;
    case CssCompletionItemKind.folder:
      return CompletionItemKind.folder;
    case CssCompletionItemKind.enumMember:
      return CompletionItemKind.enumMember;
    case CssCompletionItemKind.constant:
      return CompletionItemKind.constant;
    case CssCompletionItemKind.struct:
      return CompletionItemKind.struct;
    case CssCompletionItemKind.event:
      return CompletionItemKind.event;
    case CssCompletionItemKind.operator:
      return CompletionItemKind.operator;
    case CssCompletionItemKind.typeParameter:
      return CompletionItemKind.typeParameter;
  }
}

/// Strips upstream snippet placeholders (`$0`, `$1`, `${1:name}`) into plain
/// text for the existing [CompletionItem] interface (which has no
/// insert-text-format field).
String cssPlainInsertText(String snippet) {
  String text = snippet.replaceAllMapped(
    RegExp(r'\$\{\d+:([^}]*)\}'),
    (Match match) => match.group(1)!,
  );
  text = text.replaceAll(RegExp(r'\$\d+'), '');
  text = text.replaceAll(r'$0', '');
  return text;
}

/// Adapts a `CssCompletionItem` to the existing [CompletionItem] shape.
CompletionItem cssToCompletionItem(
  CssCompletionItem item, {
  bool snippets = false,
}) {
  return CompletionItem(
    label: item.label,
    insertText: snippets ? item.textEdit.newText : cssPlainInsertText(item.textEdit.newText),
    detail: item.detail,
    documentation: item.documentation?.value,
    kind: cssToCompletionItemKind(item.kind),
    sortText: item.sortText,
    range: item.textEdit.range,
  );
}

/// Adapts `CssColor` (0..1 channels) to [MonacoColor] (8-bit ARGB).
MonacoColor cssToMonacoColor(CssColor color) {
  return MonacoColor.fromRgba(
    red: color.red256,
    green: color.green256,
    blue: color.blue256,
    alpha: color.alpha,
  );
}

/// Adapts `CssColorInformation` to the existing [MonacoColorInformation].
MonacoColorInformation cssToMonacoColorInformation(
  CssColorInformation information,
) {
  return MonacoColorInformation(
    range: information.range,
    color: cssToMonacoColor(information.color),
  );
}

/// Converts CSS [diagnostics] to markers (string codes kept as-is, 1-based
/// ranges, source preserved).
List<MarkerData> cssDiagnosticsToMarkers(List<CssDiagnostic> diagnostics) {
  return <MarkerData>[
    for (final CssDiagnostic diagnostic in diagnostics)
      diagnostic.toMarkerData(),
  ];
}

// ---------------------------------------------------------------------------
// Providers.
// ---------------------------------------------------------------------------

/// [CompletionProvider] backed by [CssLanguageService].
///
/// Upstream `CSSWorker.doComplete` semantics (property/value/at-rule/pseudo
/// proposals, item defaults, `isIncomplete`); every adapter call is
/// version-guarded like the other CSS providers.
class CssCompletionProvider implements CompletionProvider {
  CssCompletionProvider(this.service, {this.options, this.snippets = false});

  final CssLanguageService service;

  /// Completion document settings; defaults to `service.completionOptions`.
  final CssCompletionOptions? options;

  /// Keep upstream snippet `newText` verbatim instead of stripping markers.
  final bool snippets;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final CssCompletionList list = service.completion(
      model.getValue(),
      position,
      options: options,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return CompletionList(
      items: <CompletionItem>[
        for (final CssCompletionItem item in list.items)
          cssToCompletionItem(item, snippets: snippets),
      ],
      isIncomplete: list.isIncomplete,
    );
  }
}

/// [HoverProvider] backed by [CssLanguageService].
class CssHoverProvider implements HoverProvider {
  CssHoverProvider(this.service);

  final CssLanguageService service;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final CssHover? hover = service.hover(model.getValue(), position);
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    if (hover == null) return null;
    return MonacoHover(
      contents: hover.toMarkdownString(),
      range: hover.range,
    );
  }
}

/// [DocumentSymbolProvider] backed by [CssLanguageService] (hierarchical
/// `findDocumentSymbols2` shape).
class CssDocumentSymbolProvider implements DocumentSymbolProvider {
  CssDocumentSymbolProvider(this.service);

  final CssLanguageService service;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssDocumentSymbol> symbols = service.documentSymbols(
      model.getValue(),
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <DocumentSymbol>[
      for (final CssDocumentSymbol symbol in symbols)
        cssToDocumentSymbol(symbol),
    ];
  }
}

/// Legacy flat [SymbolInformationProvider] matching the upstream CSS worker's
/// `findDocumentSymbols` output.
class CssSymbolInformationProvider implements SymbolInformationProvider {
  CssSymbolInformationProvider(this.service);

  final CssLanguageService service;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssSymbolInformation> symbols = service.symbolInformations(
      model.getValue(),
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <SymbolInformation>[
      for (final CssSymbolInformation symbol in symbols)
        cssToSymbolInformation(symbol),
    ];
  }
}

/// [FoldingRangeProvider] backed by [CssLanguageService].
class CssFoldingRangeProvider implements FoldingRangeProvider {
  CssFoldingRangeProvider(this.service, {this.rangeLimit});

  final CssLanguageService service;
  final int? rangeLimit;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssFoldingRange> ranges = service.foldingRanges(
      model.getValue(),
      rangeLimit: rangeLimit,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoFoldingRange>[
      for (final CssFoldingRange range in ranges) cssToMonacoFoldingRange(range),
    ];
  }
}

/// [DocumentFormattingProvider] backed by [CssLanguageService].
class CssFormattingProvider implements DocumentFormattingProvider {
  CssFormattingProvider(this.service, {this.options});

  final CssLanguageService service;

  /// Formatting options; defaults to `service.formattingOptions`.
  final CssFormattingOptions? options;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssTextEdit> edits = service.format(
      model.getValue(),
      options: options,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoTextEdit>[
      for (final CssTextEdit edit in edits) cssToMonacoTextEdit(edit),
    ];
  }
}

/// [DocumentRangeFormattingProvider] backed by [CssLanguageService].
class CssRangeFormattingProvider implements DocumentRangeFormattingProvider {
  CssRangeFormattingProvider(this.service, {this.options});

  final CssLanguageService service;
  final CssFormattingOptions? options;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssTextEdit> edits = service.formatRange(
      model.getValue(),
      range,
      options: options,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoTextEdit>[
      for (final CssTextEdit edit in edits) cssToMonacoTextEdit(edit),
    ];
  }
}

/// [SelectionRangeProvider] backed by [CssLanguageService].
class CssSelectionRangeProvider implements SelectionRangeProvider {
  CssSelectionRangeProvider(this.service);

  final CssLanguageService service;

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssSelectionRange> ranges = service.selectionRanges(
      model.getValue(),
      positions,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <List<SelectionRange>>[
      for (final CssSelectionRange range in ranges) cssToSelectionRanges(range),
    ];
  }
}

/// [DocumentColorProvider] backed by [CssLanguageService].
class CssDocumentColorProvider implements DocumentColorProvider {
  CssDocumentColorProvider(this.service);

  final CssLanguageService service;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssColorInformation> colors = service.documentColors(
      model.getValue(),
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoColorInformation>[
      for (final CssColorInformation color in colors)
        cssToMonacoColorInformation(color),
    ];
  }
}

/// Adapts a `CssLocation` to the existing [MonacoLocation] shape.
///
/// The CSS core is single-document, so [CssLocation.uri] stays null (a host
/// resolves the location against the request's model).
MonacoLocation cssToMonacoLocation(CssLocation location) {
  return MonacoLocation(range: location.range, uri: location.uri);
}

/// Adapts [CssDocumentHighlightKind] to the existing [DocumentHighlightKind].
DocumentHighlightKind cssToDocumentHighlightKind(
  CssDocumentHighlightKind kind,
) {
  switch (kind) {
    case CssDocumentHighlightKind.text:
      return DocumentHighlightKind.text;
    case CssDocumentHighlightKind.read:
      return DocumentHighlightKind.read;
    case CssDocumentHighlightKind.write:
      return DocumentHighlightKind.write;
  }
}

/// Adapts a `CssDocumentHighlight` to the existing [DocumentHighlight].
DocumentHighlight cssToDocumentHighlight(CssDocumentHighlight highlight) {
  return DocumentHighlight(
    range: highlight.range,
    kind: cssToDocumentHighlightKind(highlight.kind),
  );
}

// ---------------------------------------------------------------------------
// Navigation providers (definition / references / highlights / rename).
// ---------------------------------------------------------------------------

/// [DefinitionProvider] backed by [CssLanguageService].
///
/// Upstream CSS worker `findDefinition` semantics; every adapter call is
/// version-guarded like the other CSS providers.
class CssDefinitionProvider implements DefinitionProvider {
  CssDefinitionProvider(this.service);

  final CssLanguageService service;

  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final CssLocation? location = service.definition(
      model.getValue(),
      position,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    if (location == null) return null;
    return <MonacoLocation>[cssToMonacoLocation(location)];
  }
}

/// [ReferenceProvider] backed by [CssLanguageService].
///
/// Upstream `findReferences` returns the document highlights as locations, so
/// the declaring occurrence is always included and [includeDeclaration] does
/// not change the result (the parameter is part of the existing interface).
class CssReferenceProvider implements ReferenceProvider {
  CssReferenceProvider(this.service);

  final CssLanguageService service;

  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssLocation> locations = service.references(
      model.getValue(),
      position,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <MonacoLocation>[
      for (final CssLocation location in locations)
        cssToMonacoLocation(location),
    ];
  }
}

/// [DocumentHighlightProvider] backed by [CssLanguageService].
class CssDocumentHighlightProvider implements DocumentHighlightProvider {
  CssDocumentHighlightProvider(this.service);

  final CssLanguageService service;

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssDocumentHighlight> highlights = service.documentHighlights(
      model.getValue(),
      position,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    return <DocumentHighlight>[
      for (final CssDocumentHighlight highlight in highlights)
        cssToDocumentHighlight(highlight),
    ];
  }
}

/// [RenameProvider] + [RenamePrepareProvider] backed by [CssLanguageService].
///
/// Upstream `prepareRename` returns the highlight node range (no placeholder
/// or rejection text), and `doRename` replaces every highlighted range with
/// the new name.
class CssRenameProvider implements RenameProvider, RenamePrepareProvider {
  CssRenameProvider(this.service);

  final CssLanguageService service;

  @override
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final Range? range = service.prepareRename(model.getValue(), position);
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    if (range == null) return null;
    return RenamePrepareResult(range: range);
  }

  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async {
    if (token.isCancelled) return null;
    final int version = model.getVersionId();
    final List<CssTextEdit> edits = service.rename(
      model.getValue(),
      position,
      newName,
    );
    if (token.isCancelled) return null;
    if (model.getVersionId() != version) {
      throw CssRequestStaleException(
        requestedVersion: version,
        currentVersion: model.getVersionId(),
      );
    }
    if (edits.isEmpty) return null;
    return <MonacoTextEdit>[
      for (final CssTextEdit edit in edits) cssToMonacoTextEdit(edit),
    ];
  }
}

/// Color presentations helper bound to the core service.
///
/// The existing `language/color.dart` has no presentation provider interface,
/// so this thin wrapper exposes `getColorPresentations` semantics for callers
/// (e.g. a future color-picker integration): label + text edit replacing the
/// supplied range.
class CssColorPresentationsProvider {
  CssColorPresentationsProvider(this.service);

  final CssLanguageService service;

  List<CssColorPresentation> provideColorPresentations(
    CssColor color,
    Range range,
  ) {
    return service.colorPresentations(color, range);
  }
}

// ---------------------------------------------------------------------------
// Diagnostics publication.
// ---------------------------------------------------------------------------

/// Publishes CSS validation results to an existing [MarkerService] under
/// `builtin:css` (or an explicit owner).
///
/// This is the synchronous publish step. Passing empty results removes the
/// owner's markers (upstream clears markers when a document becomes valid).
class CssDiagnosticsPublisher {
  CssDiagnosticsPublisher({
    required this.service,
    required this.markers,
    String? owner,
    this.options,
  }) : owner = owner ?? 'builtin:${service.languageId}';

  final CssLanguageService service;
  final MarkerService markers;
  final String owner;
  final CssDiagnosticsOptions? options;

  /// Validates [model]'s current text and replaces this owner's markers.
  List<MarkerData> validate(Document model) {
    final List<MarkerData> data = service.validateMarkers(
      model.getValue(),
      options: options,
    );
    markers.setMarkers(model, owner, data);
    return data;
  }

  /// Removes this owner's markers for [model].
  void clear(Document model) {
    markers.removeAll(model, owner: owner);
  }
}

/// Debounced diagnostics binding modelled on upstream `DiagnosticsAdapter`:
/// validates on attach and after content changes with a 500 ms debounce,
/// ignores results for stale versions, and clears markers when disposed.
///
/// The binding is version-guarded: a timer that fires after the document
/// changed again is rescheduled; validation always uses the latest text.
class CssDiagnosticsBinding {
  CssDiagnosticsBinding({
    required this.publisher,
    this.debounce = const Duration(milliseconds: 500),
    this.validateOnAttach = true,
  });

  final CssDiagnosticsPublisher publisher;
  final Duration debounce;
  final bool validateOnAttach;

  final Map<Document, _CssDocumentBinding> _bindings =
      <Document, _CssDocumentBinding>{};

  /// Starts tracking [model]; validating immediately when [validateOnAttach].
  void attach(Document model) {
    if (_bindings.containsKey(model)) return;
    final _CssDocumentBinding binding = _CssDocumentBinding(model);
    _bindings[model] = binding;
    binding.listener = (DocumentContentChangedEvent event) => _schedule(model);
    model.addContentListener(binding.listener!);
    if (validateOnAttach) {
      publisher.validate(model);
    }
  }

  /// Stops tracking [model] and clears this publisher's markers for it.
  void detach(Document model) {
    final _CssDocumentBinding? binding = _bindings.remove(model);
    if (binding == null) return;
    binding.timer?.cancel();
    if (binding.listener != null) {
      model.removeContentListener(binding.listener!);
    }
    publisher.clear(model);
  }

  /// Validates [model] immediately, cancelling any pending debounce.
  List<MarkerData> validateNow(Document model) {
    _bindings[model]?.timer?.cancel();
    _bindings[model]?.timer = null;
    return publisher.validate(model);
  }

  void _schedule(Document model) {
    final _CssDocumentBinding? binding = _bindings[model];
    if (binding == null) return;
    binding.timer?.cancel();
    binding.timer = Timer(debounce, () {
      binding.timer = null;
      if (!_bindings.containsKey(model)) return;
      publisher.validate(model);
    });
  }

  /// Detaches every tracked model and clears their markers.
  void dispose() {
    for (final Document model in _bindings.keys.toList(growable: false)) {
      detach(model);
    }
  }
}

class _CssDocumentBinding {
  _CssDocumentBinding(this.model);

  final Document model;
  Timer? timer;
  void Function(DocumentContentChangedEvent event)? listener;
}
