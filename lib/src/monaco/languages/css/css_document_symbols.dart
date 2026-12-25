// CSS / SCSS / LESS document symbols.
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
//   SCSS/LESS: VariableDeclaration ($name / @name) -> Variable (13),
//   MixinDeclaration (@mixin name / LESS .name) -> Method (6),
//   FunctionDeclaration (@function name) -> Function (12), and the SCSS
//   `@at-root` rule (upstream parses it as a RuleSet) -> Class (5). Wave154:
//   each selector of an at-root selector list becomes its own Class symbol
//   (`@at-root .a, .b` -> `@at-root .a` and `.b`, range from the selector's
//   own start to the rule end, nested symbols attached to the last selector),
//   and an invalid multi-condition header yields the single selector text
//   upstream's placeholder/body resyncs leave behind (`@at-root (without:
//   media, supports) { .a { color: red; }` / `@at-root (with: rule) and`).
//
// SCSS/LESS are collected over `css_scss_less_parser.dart`'s AST using the
// same `collectDocumentSymbols` walk rules as upstream:
//   * variable declarations have no body (children never attach to them);
//   * mixin/function symbols push their `Declarations` body; SCSS/LESS
//     variables inside a `@keyframes` body attach to the keyframes symbol,
//     while the keyframe selectors (`from`/`to`/`50%`) are not RuleSets
//     upstream and produce no child symbols;
//   * `@font-face` / `@keyframes` are only symbols where the language parser
//     creates FontFace/Keyframe nodes: CSS/LESS turn them into UnknownAtRule
//     directly inside a ruleset, SCSS accepts both there, and a directly
//     nested `@font-face` in a LESS mixin body is a FontFace;
//   * SCSS/LESS `@media` names come from the Medialist text: outer comments
//     and whitespace are excluded, internal comments are kept, and an empty
//     prelude still yields `@media ` with a zero-width selection at the
//     opening brace (or semicolon when there is no block).
//
// Upstream SCSS/LESS parser quirks that the oracle records: LESS lookup
// variable names stop before the final `]` (`@map[a` for `@map[a]: 1;`), and
// the SCSS/LESS forest of non-symbol at-rules (`@supports`, `@layer`,
// `@container`, `@page`, `@if`, `@for`, `@each`, `@while`, `@use`,
// `@forward`, `@import`) still exposes any nested RuleSet/Variable symbols at
// their enclosing body level.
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
import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scanner.dart';
import 'css_scss_less_parser.dart';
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

/// One SCSS `@at-root` Class symbol: the selector wrapper name plus the
/// selection range and the range start (the selector's own start; the range
/// end is the enclosing at-rule's end).
typedef _AtRootSymbol = ({
  String name,
  int start,
  int selectionStart,
  int selectionEnd,
});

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

  // -------------------------------------------------------------------------
  // SCSS/LESS + CSS context helpers.
  // -------------------------------------------------------------------------

  /// The nearest enclosing node that owns a declaration body, used to mirror
  /// which language parser path created a `@font-face` / `@keyframes` node.
  CssNode? _enclosingBodyOwner(CssNode node) {
    for (CssNode? current = node.parent;
        current != null;
        current = current.parent) {
      if (current is CssRuleSet ||
          current is CssAtRule ||
          current is CssMixinDeclaration ||
          current is CssFunctionDeclaration ||
          current is CssKeyframeRule) {
        return current;
      }
    }
    return null;
  }

  /// True for the RuleSet the SCSS/LESS parser creates for a keyframe
  /// selector (`from { ... }`, `50% { ... }`). Upstream creates a
  /// KeyframeSelector (not a RuleSet) and emits no symbol for it; a RuleSet
  /// nested inside the selector body is still a regular symbol.
  bool _isKeyframeSelectorRuleSet(CssRuleSet rule) {
    final CssNode? parent = rule.parent;
    if (parent is! CssDeclarations) return false;
    final CssNode? owner = parent.parent;
    return owner is CssAtRule && owner.kind == CssAtRuleKind.keyframes;
  }

  /// Only the at-rules upstream's `collectDocumentSymbols` recognises as
  /// symbols, and only in the parser contexts that create their node types.
  bool _atRuleIsSymbol(CssAtRule node) {
    switch (node.kind) {
      case CssAtRuleKind.media:
        return true;
      case CssAtRuleKind.fontFace:
        if (parseResult.language == CssLanguage.scss) return true;
        // CSS and LESS parse `@font-face` directly inside a ruleset as
        // UnknownAtRule; top-level, media/supports/layer/container bodies and
        // a directly nested LESS mixin body create FontFace.
        return _enclosingBodyOwner(node) is! CssRuleSet;
      case CssAtRuleKind.keyframes:
        if (parseResult.language != CssLanguage.css) return true;
        // CSS parses `@keyframes` directly inside a ruleset as UnknownAtRule;
        // SCSS/LESS `_parseRuleSetDeclaration` accept it.
        return _enclosingBodyOwner(node) is! CssRuleSet;
      default:
        return false;
    }
  }

  /// All non-comment tokens between the at-keyword and the body `{` (or `;`).
  Iterable<CssToken> _atRulePreludeTokens(CssAtRule node) sync* {
    if (node.kind == CssAtRuleKind.keyframes &&
        node.keyframeIdentifier == null &&
        node.block == null) {
      // Missing keyframes identifier (`@keyframes;` / `@keyframes {`):
      // upstream has no identifier node and no prelude, and its `[CurlyR]`
      // resync spans following rulesets inside the at-rule's range. Those
      // resynced tokens are not prelude tokens.
      return;
    }
    final int atEnd = node.start + 1 + node.name.length;
    final int boundary = node.block?.start ?? node.semicolonOffset ?? node.end;
    for (final CssToken token in parseResult.allTokens) {
      if (token.type == CssTokenType.comment ||
          token.type == CssTokenType.eof) {
        continue;
      }
      if (token.start >= atEnd && token.end <= boundary) {
        yield token;
      }
    }
  }

  /// `@media <medialist>` name + selection range.
  ///
  /// The CSS parser attaches the Medialist node (`node.prelude`). The
  /// SCSS/LESS generic at-rule parser does not, so derive the same range from
  /// the tokens: comments before/after the list are excluded, internal text is
  /// kept verbatim. An empty list still yields `@media ` with a zero-width
  /// selection at the opening `{` (or at the `;` when there is no block),
  /// matching upstream's empty Medialist node.
  ({String name, int selectionStart, int selectionEnd}) _mediaSymbol(
    CssAtRule node,
  ) {
    final CssNode? prelude = node.prelude;
    if (prelude != null) {
      return (
        name:
            '@media ${parseResult.text.substring(prelude.start, prelude.end)}',
        selectionStart: prelude.start,
        selectionEnd: prelude.end,
      );
    }
    CssToken? first;
    CssToken? last;
    for (final CssToken token in _atRulePreludeTokens(node)) {
      first ??= token;
      last = token;
    }
    if (first == null || last == null) {
      final int boundary =
          node.block?.start ?? node.semicolonOffset ?? node.end;
      return (
        name: '@media ',
        selectionStart: boundary,
        selectionEnd: boundary,
      );
    }
    return (
      name: '@media ${parseResult.text.substring(first.start, last.end)}',
      selectionStart: first.start,
      selectionEnd: last.end,
    );
  }

  /// `@keyframes <identifier>` name + selection range.
  ///
  /// All three parsers attach `keyframeIdentifier` as the whole identifier
  /// span: CSS `Ident`; SCSS contiguous Ident / `#{...}` interpolation pieces
  /// (`#{$name}`, `spin-#{$name}`, `#{$a}-#{$b}`); LESS Ident / `@name` /
  /// `$name`. A missing identifier (the at-rule recovers to the first `}`)
  /// has no identifier and no prelude, which yields `@keyframes ` with a
  /// zero-width selection at the at-keyword. The token fallback remains for a
  /// parser shape that does not attach the field.
  ({String name, int selectionStart, int selectionEnd}) _keyframesSymbol(
    CssAtRule node,
  ) {
    final CssNode? identifier = node.keyframeIdentifier;
    if (identifier != null) {
      return (
        name:
            '@keyframes ${parseResult.text.substring(identifier.start, identifier.end)}',
        selectionStart: identifier.start,
        selectionEnd: identifier.end,
      );
    }
    for (final CssToken token in _atRulePreludeTokens(node)) {
      return (
        name:
            '@keyframes ${parseResult.text.substring(token.start, token.end)}',
        selectionStart: token.start,
        selectionEnd: token.end,
      );
    }
    return (
      name: '@keyframes ',
      selectionStart: node.start,
      selectionEnd: node.start,
    );
  }

  /// The selector wrappers the parser attaches to an SCSS `@at-root`
  /// (`nodelist > compoundSelector` for a trailing selector list, or a
  /// single `compoundSelector` for a bare / query-only header).
  List<CssNode> _atRootSelectorWrappers(CssAtRule atRule) {
    for (final CssNode child in atRule.children) {
      if (child.type != CssNodeType.nodelist) continue;
      final List<CssNode> wrappers = child.children
          .where((CssNode c) => c.type == CssNodeType.compoundSelector)
          .toList();
      if (wrappers.isNotEmpty) return wrappers;
    }
    return atRule.children
        .where((CssNode c) => c.type == CssNodeType.compoundSelector)
        .toList();
  }

  /// SCSS `@at-root [query] [selectors]` is parsed as a RuleSet upstream:
  /// every `Selector` in the selector list becomes a Class symbol, so a
  /// comma-separated at-root (`@at-root .a, .b`) emits one symbol per
  /// selector with its own name/selection (`@at-root .a`, `.b`) and range
  /// from the selector start to the rule set end — exactly upstream
  /// `collectDocumentSymbols`'s per-selector `collect(selector.getText(),
  /// Class, [selector.offset, node.end], selector, declarations)`.
  ///
  /// Malformed multi-condition headers attach a single selector wrapper that
  /// swallows the resynced text (`@at-root (without: media, supports) { .a {
  /// color: red; }`), so the symbol name is the upstream selector text.
  List<_AtRootSymbol> _atRootSymbols(CssAtRule node) {
    if (parseResult.language != CssLanguage.scss ||
        node.lowerName != 'at-root') {
      return const <_AtRootSymbol>[];
    }
    final List<CssNode> wrappers = _atRootSelectorWrappers(node);
    if (wrappers.isNotEmpty) {
      return <_AtRootSymbol>[
        for (final CssNode wrapper in wrappers)
          (
            name: parseResult.text.substring(wrapper.start, wrapper.end),
            start: wrapper.start,
            selectionStart: wrapper.start,
            selectionEnd: wrapper.end,
          ),
      ];
    }
    // Fallback for a parser shape without synthetic selector wrappers.
    final int boundary = node.block?.start ?? node.semicolonOffset ?? node.end;
    final String raw = parseResult.text
        .substring(node.start, boundary)
        .trimRight();
    return <_AtRootSymbol>[
      (
        name: raw,
        start: node.start,
        selectionStart: node.start,
        selectionEnd: node.start + raw.length,
      ),
    ];
  }

  /// Variable symbol name + selection range.
  ///
  /// Upstream's LESS lookup variable `Variable` node exposes `getText()`
  /// (used for `getName()` and the selection range) ending one character
  /// before the final `]`: `@map[a]: 1;` -> name/selection `@map[a`. The port
  /// AST keeps the full `@map[a]` variable token, so reproduce the upstream
  /// truncation here.
  ({String name, int selectionStart, int selectionEnd}) _variableSymbol(
    CssVariableDeclaration node,
  ) {
    final int selectionStart = node.variable.start;
    String name = node.name;
    if (name.startsWith('@') && name.contains('[') && name.endsWith(']')) {
      name = name.substring(0, name.length - 1);
    }
    return (
      name: name,
      selectionStart: selectionStart,
      selectionEnd: selectionStart + name.length,
    );
  }

  // -------------------------------------------------------------------------
  // Hierarchical (`findDocumentSymbols2`).
  // -------------------------------------------------------------------------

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
      if (_isKeyframeSelectorRuleSet(rule)) return;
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
      } else if (node is CssVariableDeclaration) {
        final ({String name, int selectionStart, int selectionEnd}) variable =
            _variableSymbol(node);
        add(
          variable.name,
          CssSymbolKind.variable,
          node.start,
          node.end,
          variable.selectionStart,
          variable.selectionEnd,
          null,
        );
      } else if (node is CssMixinDeclaration) {
        add(
          node.name,
          CssSymbolKind.method,
          node.start,
          node.end,
          node.identifier?.start,
          node.identifier?.end,
          node.declarations,
        );
      } else if (node is CssFunctionDeclaration) {
        add(
          node.name,
          CssSymbolKind.function,
          node.start,
          node.end,
          node.identifier?.start,
          node.identifier?.end,
          node.declarations,
        );
      } else if (node is CssAtRule) {
        final List<_AtRootSymbol> atRootSymbols = _atRootSymbols(node);
        if (atRootSymbols.isNotEmpty) {
          for (final _AtRootSymbol atRoot in atRootSymbols) {
            add(
              atRoot.name,
              CssSymbolKind.classKind,
              atRoot.start,
              node.end,
              atRoot.selectionStart,
              atRoot.selectionEnd,
              node.block,
            );
          }
          return;
        }
        if (!_atRuleIsSymbol(node)) return;
        switch (node.kind) {
          case CssAtRuleKind.media:
            final ({String name, int selectionStart, int selectionEnd}) media =
                _mediaSymbol(node);
            add(
              media.name,
              CssSymbolKind.module,
              node.start,
              node.end,
              media.selectionStart,
              media.selectionEnd,
              node.block,
            );
          case CssAtRuleKind.keyframes:
            final ({String name, int selectionStart, int selectionEnd}) keyframes =
                _keyframesSymbol(node);
            add(
              keyframes.name,
              CssSymbolKind.classKind,
              node.start,
              node.end,
              keyframes.selectionStart,
              keyframes.selectionEnd,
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

  // -------------------------------------------------------------------------
  // Flat (`findDocumentSymbols`).
  // -------------------------------------------------------------------------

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
        if (_isKeyframeSelectorRuleSet(node)) return;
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
      } else if (node is CssVariableDeclaration) {
        final ({String name, int selectionStart, int selectionEnd}) variable =
            _variableSymbol(node);
        add(variable.name, CssSymbolKind.variable, node.start, node.end);
      } else if (node is CssMixinDeclaration) {
        add(node.name, CssSymbolKind.method, node.start, node.end);
      } else if (node is CssFunctionDeclaration) {
        add(node.name, CssSymbolKind.function, node.start, node.end);
      } else if (node is CssAtRule) {
        final List<_AtRootSymbol> atRootSymbols = _atRootSymbols(node);
        if (atRootSymbols.isNotEmpty) {
          for (final _AtRootSymbol atRoot in atRootSymbols) {
            add(atRoot.name, CssSymbolKind.classKind, atRoot.start, node.end);
          }
          return;
        }
        if (!_atRuleIsSymbol(node)) return;
        switch (node.kind) {
          case CssAtRuleKind.media:
            add(
              _mediaSymbol(node).name,
              CssSymbolKind.module,
              node.start,
              node.end,
            );
          case CssAtRuleKind.keyframes:
            add(
              _keyframesSymbol(node).name,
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
