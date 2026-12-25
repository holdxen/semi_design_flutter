// CSS selection (smart select) ranges.
//
// Port of `vscode-css-languageservice`'s `getSelectionRanges`
// (`services/cssSelectionRange.js`), which the Monaco CSS worker calls.
//
// For each queried position the chain starts at the innermost AST node that
// contains the offset (upstream `findChildAtOffset(offset, true)` with an
// inclusive right bound) and walks to the root, adding:
//   * for `Declarations` nodes (`{ ... }` bodies), the "inside the braces"
//     range (after `{` .. before `}`) before the node itself — the upstream
//     "The `{ }` part of `.a { }`" smart-select step;
//   * every node's own range, skipping a node whose range equals its parent's
//     (upstream skips such wrapper nodes);
//   * the outer rule/at-rule/stylesheet chain.
//
// Positions outside any node (comments, whitespace between rules, empty
// documents, EOF) yield a single collapsed range at the position, exactly like
// upstream's fallback.
//
// AST granularity follows the parser: selectors are split into compound and
// component nodes, values into terms / function / arguments nodes, media and
// supports preludes into query / feature / declaration nodes. This matches
// upstream selection chains for the captured fixtures in
// `test/monaco/languages/css/reference/upstream_css_reference.json` (rules,
// selectors, declarations, multi-term values, functions/arguments, media and
// supports preludes, keyframes, CRLF and emoji offsets), and was spot-checked
// against upstream for `calc()`, `@supports ... or ...`, `@page :first`,
// `:not(...)` and `:nth-child(...)`.
//
// Wave141 adds SCSS/LESS coverage over `css_scss_less_parser.dart`'s AST:
//   * the SCSS/LESS parser now adds the upstream parameter-list `Nodelist`
//     wrapper for mixin/function declarations and `@include ... using (...)`
//     (`@mixin foo($a, $b: 2px)` -> `$a, $b: 2px`), and the LESS `.mixin`
//     `Identifier` carries its nested name `Identifier`;
//   * covered fixtures (rules, selectors, declarations, values, variables,
//     mixin/function parameter lists, `@include` arguments incl. named
//     arguments and `using (...)`, nested rules, comments, `@content` blocks)
//     match upstream for *all* queried positions;
//   * wave148 closed the contained SCSS/LESS parser-shape gaps: value
//     operators (declarations, `@return`, `calc(...)` arguments), stylesheet
//     and `@import` statement ends, `@extend` target children, the keyframes
//     keyword and percentage selectors, ID-selector name nodes, the SCSS
//     `ClassSelector > Identifier > Interpolation` selector chain,
//     attribute-selector value expressions, `@at-root` selection nodes,
//     nested-property / detached-ruleset body-range skipping (mirroring
//     upstream's equal-range `NestedProperties` / `BodyDeclaration` wrapper),
//     and LESS plugin literal / media variable prelude nodes.
//   * wave150 closes the remaining ten selection parser-shape deviations:
//     SCSS `@if`/`@else` control-statement nodes (the `@else` body skips the
//     "inside the braces" step via `CssDeclarations.isElseStatementBody`, like
//     upstream's equal-range `ElseStatement`), SCSS map/list entries
//     (`ListEntry` / `BinaryExpression` wrappers), SCSS function named-argument
//     wrappers and parameter defaults, SCSS/LESS `@media` preludes
//     (`MediaQueryList`/`MediaQuery`/`MediaCondition`/`MediaFeature`), LESS
//     namespace chains, detached-ruleset `@d()` mixin references, guards
//     (`LessGuard`/`GuardCondition`/`Expression`), and lookups (`@map[a]`
//     `Variable` + bracket `Node`). Empty parameter/argument lists keep the
//     upstream -1/-1 `Nodelist` placeholder so `findChildAtOffset` shadows the
//     preceding children exactly like upstream. The reference now records all
//     64 selection and 219 color fixtures as covered parity (wave153 adds
//     SCSS `@at-root` interpolation / selector lists, LESS selector-level
//     guards, SCSS module preludes and `@include module.mixin`; wave154 adds
//     the two invalid multi-condition `@at-root` recovery cascades — the
//     placeholder `[CurlyR]` resync swallows the body through the first `}`
//     and the `and` form's body `[CurlyR, SemiColon]` resync leaves the two
//     `}` tokens to Stylesheet recovery, whose consumed range extends the
//     Stylesheet end).
//
// Shared limits: operator nodes inside pseudo arguments (`:nth-child(2n + 1)`)
// are not modeled; `@supports` uses equal-range prelude/feature nodes in place
// of upstream's `SupportsCondition` wrappers (completion keeps its separate
// `CssAtRule.supportsCondition` tree); CSS media preludes skip the
// `and`/`or`/`not`/`only` keyword nodes upstream does not create.
//
// Pure Dart: `CssParseResult`, `Position`, `Range`; no Flutter/controller.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_parser.dart';
import 'css_scss_less_parser.dart' show CssVariableDeclaration;
import 'css_text_document.dart';

/// One selection range with a link to the next outer range (upstream
/// `SelectionRange`).
class CssSelectionRange {
  const CssSelectionRange(this.range, [this.parent]);

  final Range range;
  final CssSelectionRange? parent;

  /// The chain from this (innermost) range outward.
  List<Range> get chain {
    final List<Range> result = <Range>[];
    CssSelectionRange? current = this;
    while (current != null) {
      result.add(current.range);
      current = current.parent;
    }
    return result;
  }

  @override
  String toString() => 'CssSelectionRange($range)';
}

class CssSelectionRanges {
  const CssSelectionRanges._();

  /// Returns one chain per position in [positions], in the same order.
  ///
  /// `parseResult.language` selects the AST (CSS parser for `css`, the
  /// SCSS/LESS completion parser for `scss`/`less`); the algorithm itself is
  /// upstream's language-independent `cssSelectionRange.js` walk.
  static List<CssSelectionRange> find(
    CssParseResult parseResult,
    List<Position> positions,
  ) {
    final CssTextDocument document = parseResult.document;

    Range rangeOf(int start, int end) {
      final Position startPosition = document.positionAt(start);
      final Position endPosition = document.positionAt(end);
      return Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      );
    }

    CssSelectionRange chainFor(Position position) {
      final int offset = document.offsetAt(position);
      CssNode? current = parseResult.stylesheet.findChildAtOffset(offset);
      final List<({int start, int end})> applicable =
          <({int start, int end})>[];
      while (current != null) {
        final CssNode? parent = current.parent;
        if (parent != null &&
            current.start == parent.start &&
            current.end == parent.end) {
          current = parent;
          continue;
        }
        if (current.type == CssNodeType.declarations) {
          // Upstream wraps a SCSS nested-property body in a `NestedProperties`
          // node and a LESS detached ruleset body in an `Undefined`
          // (`BodyDeclaration`) node with the *same* range as the
          // `Declarations`. That equal-range parent is skipped before the
          // "inside the braces" step, so the upstream chain has no separate
          // inner range for these two bodies. The port attaches the
          // `Declarations` directly to the declaration; mirror the upstream
          // skip here.
          final CssNode? parent = current.parent;
          final bool wrappedByDeclaration =
              (current is CssDeclarations &&
                  current.isElseStatementBody) ||
              (parent is CssDeclaration &&
                  parent.nestedProperties == current) ||
              (parent is CssVariableDeclaration &&
                  parent.detachedRuleSet == current);
          if (!wrappedByDeclaration &&
              offset > current.start &&
              offset < current.end) {
            applicable.add((start: current.start + 1, end: current.end - 1));
          }
        }
        applicable.add((start: current.start, end: current.end));
        current = current.parent;
      }
      CssSelectionRange? chain;
      for (int i = applicable.length - 1; i >= 0; i--) {
        chain = CssSelectionRange(
          rangeOf(applicable[i].start, applicable[i].end),
          chain,
        );
      }
      chain ??= CssSelectionRange(
        Range(
          position.lineNumber,
          position.column,
          position.lineNumber,
          position.column,
        ),
      );
      return chain;
    }

    return <CssSelectionRange>[
      for (final Position position in positions) chainFor(position),
    ];
  }
}
