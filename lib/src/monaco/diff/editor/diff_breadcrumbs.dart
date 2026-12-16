// Breadcrumbs for collapsed unchanged regions in the diff editor.
//
// Port of VS Code
// `src/vs/editor/contrib/diffEditorBreadcrumbs/browser/contribution.ts` and the
// `IDiffEditorBreadcrumbsSource` interface from
// `src/vs/editor/browser/widget/diffEditor/features/hideUnchangedRegionsFeature.ts`.
//
// Upstream wires the source into `HideUnchangedRegionsFeature`: a collapsed
// unchanged region asks its (modified) outline for the symbols that *start*
// inside the hidden range but continue past it. Those symbols are what a reader
// loses sight of when the region collapses, so they are shown as breadcrumb
// items on the "N unchanged lines" band.
//
// The computation is synchronous and deterministic: callers load the document
// symbols (through [DocumentSymbolProvider] / [DocumentSymbolService]) and
// build a [DocumentSymbolBreadcrumbsSource]. Until the symbols are available,
// or when no provider is configured, the source reports no items and the UI
// simply omits the breadcrumb trail.

import '../../controller/monaco_editor_controller.dart';
import '../../language/document_symbol.dart';
import '../../language/language_features.dart';
import '../../textbuffer/document.dart';
import '../line_range.dart';

export '../line_range.dart' show LineRange;

/// One breadcrumb entry, mirroring upstream's
/// `{ name: string; kind: SymbolKind; startLineNumber: number }`.
class DiffBreadcrumbItem {
  const DiffBreadcrumbItem({
    required this.name,
    required this.startLineNumber,
    this.kind,
  });

  final String name;

  /// Symbol kind as carried by [DocumentSymbol.kind] (`function`, `class`, …).
  /// The diff UI maps it to the upstream symbol codicon (see
  /// `diff_breadcrumb_icons.dart`); an absent or unknown kind degrades to a
  /// plain label.
  final String? kind;

  /// 1-based line on which the symbol starts.
  final int startLineNumber;

  @override
  bool operator ==(Object other) =>
      other is DiffBreadcrumbItem &&
      other.name == name &&
      other.kind == kind &&
      other.startLineNumber == startLineNumber;

  @override
  int get hashCode => Object.hash(name, kind, startLineNumber);

  @override
  String toString() => 'DiffBreadcrumbItem($name@$startLineNumber, $kind)';
}

/// 1:1: `IDiffEditorBreadcrumbsSource` in `hideUnchangedRegionsFeature.ts`.
///
/// Implementations are synchronous reads; the diff editor calls them while
/// building a frame. The coordinates are always in the **modified** model, as
/// in upstream: every collapsed overlay — including the one on the original
/// pane — queries the modified outline with the region's **modified** hidden
/// range (`hideUnchangedRegionsFeature.ts` reads
/// `_unchangedRegion.getHiddenModifiedRange(reader)` for both overlays and
/// passes the same `_modifiedOutlineSource`).
abstract interface class DiffEditorBreadcrumbsSource {
  /// Symbols whose start line lies inside [startRange] but whose end line does
  /// not, sorted by range length descending.
  List<DiffBreadcrumbItem> getBreadcrumbItems(LineRange startRange);

  /// Symbols whose range contains [lineNumber], sorted by range length
  /// descending. Mirrors upstream's exclusive-end `LineRange` check.
  List<DiffBreadcrumbItem> getAt(int lineNumber);

  void dispose();
}

/// Source used when no symbol provider/service is configured.
///
/// 1:1 with the default factory in `HideUnchangedRegionsFeature`:
/// `getBreadcrumbItems` / `getAt` return an empty list.
class EmptyDiffEditorBreadcrumbsSource implements DiffEditorBreadcrumbsSource {
  const EmptyDiffEditorBreadcrumbsSource();

  @override
  List<DiffBreadcrumbItem> getBreadcrumbItems(LineRange startRange) =>
      const <DiffBreadcrumbItem>[];

  @override
  List<DiffBreadcrumbItem> getAt(int lineNumber) =>
      const <DiffBreadcrumbItem>[];

  @override
  void dispose() {}
}

/// Flattens hierarchical document symbols and orders them like upstream's
/// `OutlineModel.asListOfDocumentSymbols()`: parent before children, sorted by
/// range start ascending and, for equal starts, range end descending.
List<DocumentSymbol> flattenAndSortDocumentSymbols(
  Iterable<DocumentSymbol> symbols,
) {
  final List<DocumentSymbol> flat = <DocumentSymbol>[];
  void visit(DocumentSymbol symbol) {
    flat.add(symbol);
    for (final DocumentSymbol child in symbol.children) {
      visit(child);
    }
  }

  for (final DocumentSymbol symbol in symbols) {
    visit(symbol);
  }

  return _stableSort(flat, (DocumentSymbol a, DocumentSymbol b) {
    final int start = _comparePosition(
      a.range.startLineNumber,
      a.range.startColumn,
      b.range.startLineNumber,
      b.range.startColumn,
    );
    if (start != 0) return start;
    return _comparePosition(
      b.range.endLineNumber,
      b.range.endColumn,
      a.range.endLineNumber,
      a.range.endColumn,
    );
  });
}

/// Pure form of upstream `DiffEditorBreadcrumbsSource.getBreadcrumbItems`.
///
/// A symbol is included when its start line is inside [hiddenRange] and its
/// (inclusive) end line is outside it. Results are sorted by
/// `endLine - startLine` descending; ties keep the document-symbol order.
List<DiffBreadcrumbItem> computeBreadcrumbItems(
  Iterable<DocumentSymbol> symbols,
  LineRange hiddenRange,
) {
  final List<DocumentSymbol> ordered = flattenAndSortDocumentSymbols(symbols);
  return _breadcrumbItemsForRange(ordered, hiddenRange);
}

/// Pure form of upstream `DiffEditorBreadcrumbsSource.getAt`.
///
/// Upstream checks `new LineRange(startLineNumber, endLineNumber).contains(line)`;
/// that range is end-exclusive, so a symbol ending on `line` does not match.
/// The same convention is kept here for parity (and documented in the tests).
List<DiffBreadcrumbItem> computeBreadcrumbItemsAtLine(
  Iterable<DocumentSymbol> symbols,
  int lineNumber,
) {
  final List<DocumentSymbol> ordered = flattenAndSortDocumentSymbols(symbols);
  return _breadcrumbItemsAtLine(ordered, lineNumber);
}

/// Symbol-backed [DiffEditorBreadcrumbsSource].
///
/// Build it once the current document symbols are known; it pre-flattens and
/// sorts them like upstream's outline model so per-frame queries stay cheap.
class DocumentSymbolBreadcrumbsSource implements DiffEditorBreadcrumbsSource {
  DocumentSymbolBreadcrumbsSource(Iterable<DocumentSymbol> symbols)
    : _symbols = List<DocumentSymbol>.unmodifiable(
        flattenAndSortDocumentSymbols(symbols),
      );

  final List<DocumentSymbol> _symbols;

  /// Flattened symbols in upstream outline order; exposed for tests/hosts.
  List<DocumentSymbol> get symbols => _symbols;

  @override
  List<DiffBreadcrumbItem> getBreadcrumbItems(LineRange startRange) =>
      _breadcrumbItemsForRange(_symbols, startRange);

  @override
  List<DiffBreadcrumbItem> getAt(int lineNumber) =>
      _breadcrumbItemsAtLine(_symbols, lineNumber);

  @override
  void dispose() {}
}

/// Loads document symbols from a [DocumentSymbolProvider] and builds a
/// breadcrumb source. Returns `null` when the provider fails or returns `null`.
Future<DiffEditorBreadcrumbsSource?> loadDiffBreadcrumbsFromProvider({
  required DocumentSymbolProvider provider,
  required Document document,
  CancellationToken? token,
}) async {
  final CancellationToken effectiveToken =
      token ?? (CancellationTokenSource()..token).token;
  try {
    final List<DocumentSymbol>? symbols = await provider.provideDocumentSymbols(
      document,
      effectiveToken,
    );
    if (effectiveToken.isCancelled || symbols == null) return null;
    return DocumentSymbolBreadcrumbsSource(symbols);
  } catch (_) {
    return null;
  }
}

/// Loads document symbols through a [DocumentSymbolService] and builds a
/// breadcrumb source. Returns `null` when the provider fails.
Future<DiffEditorBreadcrumbsSource?> loadDiffBreadcrumbsFromService({
  required DocumentSymbolService service,
  required MonacoEditorController controller,
  CancellationToken? token,
}) async {
  try {
    final List<DocumentSymbol> symbols = await service.provideSymbols(
      controller: controller,
      token: token,
    );
    return DocumentSymbolBreadcrumbsSource(symbols);
  } catch (_) {
    return null;
  }
}

List<DiffBreadcrumbItem> _breadcrumbItemsForRange(
  List<DocumentSymbol> orderedSymbols,
  LineRange startRange,
) {
  final List<DocumentSymbol> matches = <DocumentSymbol>[
    for (final DocumentSymbol symbol in orderedSymbols)
      if (startRange.contains(symbol.range.startLineNumber) &&
          !startRange.contains(symbol.range.endLineNumber))
        symbol,
  ];
  return _itemsByLengthDesc(matches);
}

List<DiffBreadcrumbItem> _breadcrumbItemsAtLine(
  List<DocumentSymbol> orderedSymbols,
  int lineNumber,
) {
  final List<DocumentSymbol> matches = <DocumentSymbol>[
    for (final DocumentSymbol symbol in orderedSymbols)
      if (_lineRangeContainsLine(
        symbol.range.startLineNumber,
        symbol.range.endLineNumber,
        lineNumber,
      ))
        symbol,
  ];
  return _itemsByLengthDesc(matches);
}

bool _lineRangeContainsLine(int startLine, int endLine, int lineNumber) {
  // Upstream constructs `new LineRange(startLineNumber, endLineNumber)`, which
  // throws if start > end. Stay defensive so malformed provider output cannot
  // break a diff frame.
  if (startLine > endLine) return false;
  return LineRange(startLine, endLine).contains(lineNumber);
}

List<DiffBreadcrumbItem> _itemsByLengthDesc(List<DocumentSymbol> symbols) {
  final List<DocumentSymbol> sorted = _stableSort(
    symbols,
    (DocumentSymbol a, DocumentSymbol b) =>
        (b.range.endLineNumber - b.range.startLineNumber).compareTo(
          a.range.endLineNumber - a.range.startLineNumber,
        ),
  );
  return <DiffBreadcrumbItem>[
    for (final DocumentSymbol symbol in sorted)
      DiffBreadcrumbItem(
        name: symbol.name,
        kind: symbol.kind,
        startLineNumber: symbol.range.startLineNumber,
      ),
  ];
}

int _comparePosition(int aLine, int aColumn, int bLine, int bColumn) {
  if (aLine != bLine) return aLine.compareTo(bLine);
  return aColumn.compareTo(bColumn);
}

/// `List.sort` is not stable; upstream relies on `Array.prototype.sort` being
/// stable for ties. Decorate with the input index to preserve order on ties.
List<T> _stableSort<T>(List<T> input, int Function(T a, T b) compare) {
  final List<({int index, T value})> indexed = <({int index, T value})>[
    for (int i = 0; i < input.length; i++) (index: i, value: input[i]),
  ];
  indexed.sort((({int index, T value}) a, ({int index, T value}) b) {
    final int result = compare(a.value, b.value);
    return result != 0 ? result : a.index.compareTo(b.index);
  });
  return <T>[for (final ({int index, T value}) entry in indexed) entry.value];
}
