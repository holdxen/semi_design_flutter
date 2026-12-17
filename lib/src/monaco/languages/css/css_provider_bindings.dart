// Bindings from the pure CSS language core to the package's existing
// provider/service interfaces.
//
// This is the integration seam for a later worker/UI task: the CSS logic stays
// text-in/value-out in `css_language_service.dart` (zero Flutter / controller
// imports and isolate-safe), while this file adapts its results to
// `DocumentSymbolProvider`, `SymbolInformationProvider`, `FoldingRangeProvider`,
// `DocumentFormattingProvider`, `DocumentRangeFormattingProvider`,
// `SelectionRangeProvider`, `DocumentColorProvider` and `MarkerService`.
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
//     [CssSymbolInformationProvider] preserves the flat worker shape.

import 'dart:async';

import '../../language/color.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/language_features.dart';
import '../../language/marker_service.dart';
import '../../language/selection_range.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_colors.dart';
import 'css_diagnostics.dart';
import 'css_document_symbols.dart';
import 'css_folding.dart';
import 'css_formatter.dart';
import 'css_language_service.dart';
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
