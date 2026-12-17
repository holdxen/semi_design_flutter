// HTML document symbols.
//
// Port of `vscode-html-languageservice@5.2.0`'s
// `services/htmlSymbolsProvider.js`:
//
//   * `findDocumentSymbols2` (hierarchical `DocumentSymbol[]`): one symbol per
//     element node, name built by `nodeToName` (raw tag + `#id` + `.class`
//     list), kind `SymbolKind.Field` (LSP value 8, `field` here), range = the
//     whole node range and selectionRange = the same range. Children follow
//     `node.children` in document order.
//   * `findDocumentSymbols` (flat `SymbolInformation[]`, what Monaco's HTML
//     worker actually returns): depth-first walk of the hierarchical tree,
//     parent before each child, `containerName` = the parent symbol's name
//     (`''` for roots, upstream's `containerName ??= ''`).
//
// Names follow upstream exactly: attribute lookup is case-sensitive (`id` /
// `class` keys), quotes are stripped from the values (`"a b"` -> `a b`), classes
// are split on whitespace and prefixed with `.` (so `class=""` yields `div.`
// and `<DIV CLASS="a">` yields `DIV` because the attribute is `CLASS`).
// Nodes without a tag name fall back to `?`.
//
// Pure Dart: `HtmlDocument`/`Range`; no Flutter, no controller, no `Document`.

import '../../textbuffer/range.dart';
import 'html_parser.dart';
import 'html_text_document.dart';

/// Symbol kinds emitted by the HTML service (upstream LSP `SymbolKind`).
enum HtmlSymbolKind {
  /// Upstream `SymbolKind.Field` (`8`); the only kind HTML uses.
  field(8, 'field');

  const HtmlSymbolKind(this.lspValue, this.kindName);

  final int lspValue;

  /// Lower-case LSP name used by this package's `DocumentSymbol.kind`.
  final String kindName;
}

/// Hierarchical document symbol (`findDocumentSymbols2` upstream).
class HtmlDocumentSymbol {
  const HtmlDocumentSymbol({
    required this.name,
    required this.kind,
    required this.range,
    required this.selectionRange,
    this.children = const <HtmlDocumentSymbol>[],
  });

  final String name;
  final HtmlSymbolKind kind;
  final Range range;
  final Range selectionRange;
  final List<HtmlDocumentSymbol> children;

  @override
  String toString() =>
      'HtmlDocumentSymbol($name, ${kind.kindName}, '
      '${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, '
      '${children.length} children)';
}

/// Flat symbol information (`findDocumentSymbols` upstream worker output).
class HtmlSymbolInformation {
  const HtmlSymbolInformation({
    required this.name,
    required this.kind,
    required this.range,
    this.containerName = '',
  });

  final String name;
  final HtmlSymbolKind kind;
  final Range range;

  /// Upstream `SymbolInformation.containerName`: the parent symbol's name,
  /// `''` at the root.
  final String containerName;

  @override
  String toString() =>
      'HtmlSymbolInformation($name, ${kind.kindName}, '
      '${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}'
      '${containerName.isEmpty ? '' : ', in $containerName'})';
}

final RegExp _quotesPattern = RegExp(r'["\']');
final RegExp _whitespacePattern = RegExp(r'\s+');

/// Upstream `nodeToName(node)`.
String htmlNodeToName(HtmlNode node) {
  String? name = node.tag;
  final Map<String, String?>? attributes = node.attributes;
  if (attributes != null) {
    final String? id = attributes['id'];
    final String? classes = attributes['class'];
    if (id != null && id.isNotEmpty) {
      name = '${name ?? 'undefined'}#${id.replaceAll(_quotesPattern, '')}';
    }
    if (classes != null && classes.isNotEmpty) {
      final String joined = classes
          .replaceAll(_quotesPattern, '')
          .split(_whitespacePattern)
          .map((String className) => '.$className')
          .join();
      name = '${name ?? 'undefined'}$joined';
    }
  }
  if (name == null || name.isEmpty) return '?';
  return name;
}

class HtmlDocumentSymbols {
  const HtmlDocumentSymbols._();

  /// Hierarchical symbols (`findDocumentSymbols2` upstream).
  static List<HtmlDocumentSymbol> find(
    HtmlDocument htmlDocument,
    HtmlTextDocument document,
  ) {
    final List<HtmlDocumentSymbol> symbols = <HtmlDocumentSymbol>[];
    for (final HtmlNode node in htmlDocument.roots) {
      provideFileSymbolsInternal(document, node, symbols);
    }
    return symbols;
  }

  /// Flat `SymbolInformation` list (`findDocumentSymbols` upstream).
  static List<HtmlSymbolInformation> findFlat(
    HtmlDocument htmlDocument,
    HtmlTextDocument document,
  ) {
    final List<HtmlSymbolInformation> symbols = <HtmlSymbolInformation>[];
    final List<HtmlDocumentSymbol> roots = find(htmlDocument, document);
    void walk(HtmlDocumentSymbol node, String? parentName) {
      final String containerName = parentName ?? '';
      symbols.add(
        HtmlSymbolInformation(
          name: node.name,
          kind: node.kind,
          range: node.range,
          containerName: containerName,
        ),
      );
      for (final HtmlDocumentSymbol child in node.children) {
        walk(child, node.name);
      }
    }

    for (final HtmlDocumentSymbol root in roots) {
      walk(root, null);
    }
    return symbols;
  }

  /// Upstream `provideFileSymbolsInternal`.
  static HtmlDocumentSymbol buildSymbol(
    HtmlTextDocument document,
    HtmlNode node,
  ) {
    final String name = htmlNodeToName(node);
    final Range range = Range(
      document.positionAt(node.start).lineNumber,
      document.positionAt(node.start).column,
      document.positionAt(node.end).lineNumber,
      document.positionAt(node.end).column,
    );
    return HtmlDocumentSymbol(
      name: name,
      kind: HtmlSymbolKind.field,
      range: range,
      selectionRange: range,
      children: <HtmlDocumentSymbol>[
        for (final HtmlNode child in node.children)
          buildSymbol(document, child),
      ],
    );
  }

  static void provideFileSymbolsInternal(
    HtmlTextDocument document,
    HtmlNode node,
    List<HtmlDocumentSymbol> symbols,
  ) {
    symbols.add(buildSymbol(document, node));
  }
}
