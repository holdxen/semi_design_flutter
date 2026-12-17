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
// component nodes, values into terms / function / arguments nodes, media
// preludes into query / feature / declaration nodes. This matches upstream
// selection chains for the common constructs asserted in
// `test/monaco/languages/css/css_selection_ranges_test.dart`; expression-level
// details upstream models differently (binary expressions, SCSS/LESS nodes,
// `SupportsCondition` wrappers) are documented deviations.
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
