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
//   * the remaining SCSS/LESS parser-shape gaps are captured as
//     `covered:false` deviations in
//     `test/monaco/languages/css/reference/
//     upstream_scss_less_selection_colors_reference.json` (operators,
//     `@import`/`@use` ends, control statements, map/list entries, `@extend`
//     targets, keyframes, nested properties, interpolation, `@at-root`,
//     media preludes, `@debug`/`@warn`/`@error`, LESS namespaces/guards/
//     detached rulesets/lookups/plugins/escapes, attribute-selector values,
//     ID selector inner nodes).
//
// Documented deviations (shared CSS + SCSS/LESS):
//   * operator/expression nodes inside function and pseudo arguments are not
//     modeled (e.g. the `-` in `calc(100% - 10px)` or the `+`/`1` in
//     `:nth-child(2n + 1)`); the arguments node and its identifier/number
//     terms are exposed instead;
//   * upstream `SupportsCondition` wrapper nodes are not in the shared CSS
//     selection tree (completion uses a separate completion-only condition
//     tree stored on `CssAtRule.supportsCondition`);
//   * CSS parser media preludes expose `and` as a `preludeTerm` while upstream
//     has no node for it.
//
// Pure Dart: `CssParseResult`, `Position`, `Range`; no Flutter/controller.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_parser.dart';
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
          if (offset > current.start && offset < current.end) {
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
