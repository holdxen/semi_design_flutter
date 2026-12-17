// CSS document symbols.
//
// Port of `vscode-css-languageservice`'s `collectDocumentSymbols` and the two
// public consumers (Monaco 0.57 `lib/umd/services/cssNavigation.js`):
//
//   * `findDocumentSymbols2` (hierarchical `DocumentSymbol[]`): rules and
//     selectors, `@media` containers (kind module) with their nested rules,
//     `@keyframes <name>` and `@font-face`. Nested rules are parented by
//     offset containment against the enclosing rule/at-rule body.
//   * `findDocumentSymbols` (flat `SymbolInformation[]`, what the upstream CSS
//     worker actually returns to Monaco's outline): the same entries without
//     hierarchy.
//
// Upstream mapping (LSP SymbolKind -> names/values):
//   RuleSet selector -> Class (5)   @keyframes -> Class (5)
//   @media             -> Module (2)  @font-face -> Class (5)
//   SCSS/LESS-only kinds (Method 6, Function 12, Variable 13) are represented
//   in [CssSymbolKind] for completeness but are never emitted for plain CSS.
//
// Symbol names follow upstream:
//   * selector text exactly as written (`a`, `.card > h2`, `:root`, `#c::before`);
//   * `@media ` + the media query list text (e.g. `@media screen and (...)`);
//   * `@keyframes ` + the at-rule identifier (`@keyframes fade`);
//   * `@font-face` (also used for other keyframe-less at-rules only where
//     upstream collects them; `@supports` is not a symbol upstream and rules
//     inside it attach to the surrounding container).
//
// Documented deviation: the upstream CSS worker calls the flat
// `findDocumentSymbols`; the task requires rule/selector/at-rule hierarchy, so
// [CssDocumentSymbols.find] produces the `findDocumentSymbols2` hierarchy and
// the provider binding uses it. [CssDocumentSymbols.findFlat] keeps upstream
// worker parity for tests.
//
// Pure Dart: `CssParseResult`, `Range`; no Flutter, no controller, no
// `Document`.

import '../../textbuffer/range.dart';
import 'css_parser.dart';
import 'css_text_document.dart';

/// Symbol kinds emitted by the CSS service (upstream LSP `SymbolKind`).
enum CssSymbolKind {
  module(2, 'module'),
  classKind(5, 'class'),
  method(6, 'method'),
  function(12, 'function'),
  variable(13, 'variable');

  const CssSymbolKind(this.lspValue, this.kindName);

  final int lspValue;

  /// Lower-case LSP name used by this package's `DocumentSymbol.kind`.
  final String kindName;
}

/// Hierarchical document symbol (`findDocumentSymbols2` upstream).
class CssDocumentSymbol {
  const CssDocumentSymbol({
    required this.name,
    required this.kind,
    required this.range,
    required this.selectionRange,
    this.children = const <CssDocumentSymbol>[],
  });

  final String name;
  final CssSymbolKind kind;
  final Range range;
  final Range selectionRange;
  final List<CssDocumentSymbol> children;

  @override
  String toString() =>
      'CssDocumentSymbol($name, ${kind.kindName}, '
      '${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, '
      '${children.length} children)';
}

/// Flat symbol information (`findDocumentSymbols` upstream worker output).
class CssSymbolInformation {
  const CssSymbolInformation({
    required this.name,
    required this.kind,
    required this.range,
  });

  final String name;
  final CssSymbolKind kind;
  final Range range;

  @override
  String toString() =>
      'CssSymbolInformation($name, ${kind.kindName}, '
      '${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn})';
}

class CssDocumentSymbols {
  const CssDocumentSymbols._();

  /// Hierarchical symbols, in upstream `stylesheet.accept` order.
  static List<CssDocumentSymbol> find(CssParseResult parseResult) {
    final _SymbolCollector collector = _SymbolCollector(parseResult);
    return collector.collectHierarchical();
  }

  /// Flat `SymbolInformation` list in the same order (upstream worker).
  static List<CssSymbolInformation> findFlat(CssParseResult parseResult) {
    final _SymbolCollector collector = _SymbolCollector(parseResult);
    return collector.collectFlat();
  }
}

class _SymbolCollector {
  _SymbolCollector(this.parseResult)
    : document = parseResult.document;

  final CssParseResult parseResult;
  final CssTextDocument document;

  Range _range(int start, int end) {
    final startPosition = document.positionAt(start);
    final endPosition = document.positionAt(end);
    return Range(
      startPosition.lineNumber,
      startPosition.column,
      endPosition.lineNumber,
      endPosition.column,
    );
  }

  bool _rangeContains(Range outer, Range inner) {
    final int startCmp =
        (inner.startLineNumber - outer.startLineNumber) * 1000000 +
        (inner.startColumn - outer.startColumn);
    final int endCmp =
        (inner.endLineNumber - outer.endLineNumber) * 1000000 +
        (inner.endColumn - outer.endColumn);
    return startCmp >= 0 && endCmp <= 0;
  }

  List<CssDocumentSymbol> collectHierarchical() {
    final List<CssDocumentSymbol> result = <CssDocumentSymbol>[];
    // parent symbol + body range (`declarations` of rule/at-rule/keyframe).
    final List<({CssDocumentSymbol symbol, Range body})> parents =
        <({CssDocumentSymbol symbol, Range body})>[];

    void add(
      String name,
      CssSymbolKind kind,
      int rangeStart,
      int rangeEnd,
      int? selectionStart,
      int? selectionEnd,
      CssDeclarations? body,
    ) {
      final Range range = _range(rangeStart, rangeEnd);
      Range selectionRange = selectionStart != null && selectionEnd != null
          ? _range(selectionStart, selectionEnd)
          : Range(
              range.startLineNumber,
              range.startColumn,
              range.startLineNumber,
              range.startColumn,
            );
      if (selectionStart != null &&
          selectionEnd != null &&
          !_rangeContains(range, selectionRange)) {
        selectionRange = Range(
          range.startLineNumber,
          range.startColumn,
          range.startLineNumber,
          range.startColumn,
        );
      }
      final CssDocumentSymbol symbol = CssDocumentSymbol(
        name: name.isEmpty ? '<undefined>' : name,
        kind: kind,
        range: range,
        selectionRange: selectionRange,
        children: <CssDocumentSymbol>[],
      );
      while (parents.isNotEmpty &&
          !_rangeContains(parents.last.body, range)) {
        parents.removeLast();
      }
      if (parents.isNotEmpty) {
        parents.last.symbol.children.add(symbol);
      } else {
        result.add(symbol);
      }
      if (body != null) {
        parents.add((symbol: symbol, body: _range(body.start, body.end)));
      }
    }

    void visitRuleSet(CssRuleSet rule) {
      final CssSelectorList? list = rule.selectorList;
      final CssDeclarations? body = rule.declarations;
      if (list == null) return;
      for (final CssSelector selector in list.selectors) {
        final String name = parseResult.text.substring(
          selector.start,
          selector.end,
        );
        add(
          name,
          CssSymbolKind.classKind,
          selector.start,
          rule.end,
          selector.start,
          selector.end,
          body,
        );
      }
    }

    parseResult.stylesheet.walk((CssNode node) {
      if (node is CssRuleSet) {
        visitRuleSet(node);
      } else if (node is CssAtRule) {
        switch (node.kind) {
          case CssAtRuleKind.media:
            final CssNode? prelude = node.prelude;
            final String name =
                '@media ${prelude == null ? '' : parseResult.text.substring(prelude.start, prelude.end)}';
            add(
              name,
              CssSymbolKind.module,
              node.start,
              node.end,
              prelude?.start,
              prelude?.end,
              node.block,
            );
          case CssAtRuleKind.keyframes:
            final CssNode? identifier = node.keyframeIdentifier;
            final String identifierText = identifier == null
                ? ''
                : parseResult.text.substring(identifier.start, identifier.end);
            add(
              '@keyframes $identifierText',
              CssSymbolKind.classKind,
              node.start,
              node.end,
              identifier?.start,
              identifier?.end,
              node.block,
            );
          case CssAtRuleKind.fontFace:
            add(
              '@font-face',
              CssSymbolKind.classKind,
              node.start,
              node.end,
              null,
              null,
              node.block,
            );
          default:
            // Supports/layer/container/import/... are not symbols upstream;
            // their nested rules are still visited by the walk and attach to
            // the enclosing parent body (or top level).
            break;
        }
      }
    });
    return result;
  }

  List<CssSymbolInformation> collectFlat() {
    final List<CssSymbolInformation> result = <CssSymbolInformation>[];

    void add(
      String name,
      CssSymbolKind kind,
      int rangeStart,
      int rangeEnd,
    ) {
      result.add(
        CssSymbolInformation(
          name: name.isEmpty ? '<undefined>' : name,
          kind: kind,
          range: _range(rangeStart, rangeEnd),
        ),
      );
    }

    parseResult.stylesheet.walk((CssNode node) {
      if (node is CssRuleSet) {
        final CssSelectorList? list = node.selectorList;
        if (list == null) return;
        for (final CssSelector selector in list.selectors) {
          add(
            parseResult.text.substring(selector.start, selector.end),
            CssSymbolKind.classKind,
            selector.start,
            node.end,
          );
        }
      } else if (node is CssAtRule) {
        switch (node.kind) {
          case CssAtRuleKind.media:
            final CssNode? prelude = node.prelude;
            add(
              '@media ${prelude == null ? '' : parseResult.text.substring(prelude.start, prelude.end)}',
              CssSymbolKind.module,
              node.start,
              node.end,
            );
          case CssAtRuleKind.keyframes:
            final CssNode? identifier = node.keyframeIdentifier;
            final String identifierText = identifier == null
                ? ''
                : parseResult.text.substring(identifier.start, identifier.end);
            add(
              '@keyframes $identifierText',
              CssSymbolKind.classKind,
              node.start,
              node.end,
            );
          case CssAtRuleKind.fontFace:
            add(
              '@font-face',
              CssSymbolKind.classKind,
              node.start,
              node.end,
            );
          default:
            break;
        }
      }
    });
    return result;
  }
}
