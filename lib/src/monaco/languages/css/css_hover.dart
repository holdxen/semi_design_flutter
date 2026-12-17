// CSS hover.
//
// Port of `vscode-css-languageservice@6.2.14`'s CSS hover
// (`lib/umd/services/cssHover.js`, used by Monaco 0.57's CSS worker):
//   * a selector hovers as upstream `SelectorPrinting` output: an HTML element
//     skeleton marked string plus a `[Selector Specificity](...)` marked
//     string (see `css_selector_printing.dart`), prefixed with the enclosing
//     `@media ... {` text when the selector is inside a media rule;
//   * declaration properties/`@font-face` descriptors hover with the
//     markdown documentation from the CSS data provider
//     (`cssEntryMarkdownDescription`) and the declaration range;
//   * at-rules that upstream parses as `UnknownAtRule` (`@counter-style`,
//     `@font-feature-values`) hover with their data documentation and the
//     at-keyword range.
//
// Upstream hover contents are either a `MarkupContent` (kind `markdown`) or an
// array of `MarkedString`s (selector hover: `{language: 'html', value}` then a
// plain specificity string). [CssHover] keeps both shapes so tests can compare
// the captured upstream JSON field by field; [CssHover.toMarkdownString]
// renders a single markdown string for this package's `MonacoHover.contents`
// (the existing hover provider interface only carries one string).
//
// Documented deviations:
//   * upstream parses `:hover`/`::before` through a `SimpleSelector` node; this
//     parser always exposes the enclosing `CssSelector`, so the selector
//     printing wins (as in upstream CSS documents, where the `Selector` branch
//     breaks first);
//   * pseudo-class/pseudo-element data hover (`PseudoSelector` branch) is
//     therefore not reachable for plain CSS here and not ported;
//   * SCSS/LESS-specific `@at-root`, mixin and interpolation printing is out of
//     scope; `selectorToElement` returns null only when the selector has no
//     visible content.
//
// Pure Dart: `CssParseResult`, `Range`, `Position`; no Flutter, no controller,
// no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_completion_data.dart';
import 'css_entry_description.dart';
import 'css_parser.dart';
import 'css_selector_printing.dart';
import 'css_text_document.dart';

/// One upstream `MarkedString` entry (`language` is null for plain strings).
class CssHoverMarkedString {
  const CssHoverMarkedString(this.value, {this.language});

  final String value;
  final String? language;
}

/// Upstream `MarkupContent.kind`.
enum CssHoverContentsKind { markdown, markedStrings }

/// Hover result (upstream `Hover`).
class CssHover {
  const CssHover.markdown({required String value, this.range})
    : kind = CssHoverContentsKind.markdown,
      _markdown = value,
      markedStrings = const <CssHoverMarkedString>[];

  const CssHover.markedStrings({
    required this.markedStrings,
    this.range,
  }) : kind = CssHoverContentsKind.markedStrings,
       _markdown = null;

  final CssHoverContentsKind kind;

  /// Markdown value when [kind] is [CssHoverContentsKind.markdown].
  final String? _markdown;

  final List<CssHoverMarkedString> markedStrings;

  /// Model range the hover applies to.
  final Range? range;

  /// Upstream `MarkupContent.value` for markdown hovers; `null` otherwise.
  String? get markdown => _markdown;

  /// Renders the hover as one markdown string for `MonacoHover.contents`:
  /// markdown hovers pass through; marked-string arrays render `{language,
  /// value}` entries as fenced code blocks and plain strings as markdown,
  /// separated by `\n\n` (how Monaco's hover widget concatenates marked
  /// strings).
  String toMarkdownString() {
    switch (kind) {
      case CssHoverContentsKind.markdown:
        return _markdown ?? '';
      case CssHoverContentsKind.markedStrings:
        final List<String> parts = <String>[];
        for (final CssHoverMarkedString markedString in markedStrings) {
          if (markedString.language == null) {
            parts.add(markedString.value);
          } else {
            parts.add(
              '```${markedString.language}\n${markedString.value}\n```',
            );
          }
        }
        return parts.join('\n\n');
    }
  }

  @override
  String toString() => 'CssHover(${kind.name}, range: $range)';
}

/// CSS hover service (upstream `CSSHover.doHover`).
class CssHoverComputer {
  const CssHoverComputer();

  CssHover? compute(CssParseResult parsed, Position position) {
    final CssTextDocument document = parsed.document;
    final int offset = document.offsetAt(position);
    final List<CssNode> nodePath = _nodePath(parsed.stylesheet, offset);
    CssHover? hover;
    String? mediaText;
    for (final CssNode node in nodePath) {
      if (node is CssAtRule && node.kind == CssAtRuleKind.media) {
        final String text = _nodeText(parsed, node);
        final RegExpMatch? match = RegExp(r'@media[^{]+').firstMatch(text);
        mediaText = match?.group(0);
        continue;
      }
      if (node is CssSelector) {
        final CssSelectorMarkup? markup = cssSelectorToMarkup(
          parsed,
          node,
          mediaText: mediaText,
        );
        if (markup == null) {
          hover = null;
        } else {
          hover = CssHover.markedStrings(
            markedStrings: <CssHoverMarkedString>[
              CssHoverMarkedString(markup.html, language: 'html'),
              CssHoverMarkedString(markup.specificity),
            ],
            range: _rangeForOffsets(document, node.start, node.end),
          );
        }
        break;
      }
      if (node is CssDeclaration) {
        final CssDataEntry? entry = _propertyByName(node.property.name);
        if (entry != null) {
          final String markdown = cssEntryMarkdownDescription(entry);
          if (markdown.isEmpty) {
            hover = null;
          } else {
            hover = CssHover.markdown(
              value: markdown,
              range: _rangeForOffsets(document, node.start, node.end),
            );
          }
        }
        continue;
      }
      if (node is CssAtRule &&
          (node.kind == CssAtRuleKind.other ||
              node.kind == CssAtRuleKind.unknown)) {
        final CssDataEntry? entry = _atDirectiveByName('@${node.name}');
        if (entry != null) {
          final String markdown = cssEntryMarkdownDescription(entry);
          if (markdown.isEmpty) {
            hover = null;
          } else {
            final int keyEnd = node.start + node.name.length + 1;
            hover = CssHover.markdown(
              value: markdown,
              range: _rangeForOffsets(document, node.start, keyEnd),
            );
          }
        }
        continue;
      }
      // Upstream's `PseudoSelector` data branch is unreachable for plain CSS
      // documents (the `Selector` branch breaks first).
    }
    return hover;
  }

  Range _rangeForOffsets(CssTextDocument document, int start, int end) {
    final Position from = document.positionAt(start);
    final Position to = document.positionAt(end);
    return Range(from.lineNumber, from.column, to.lineNumber, to.column);
  }
}

String _nodeText(CssParseResult parsed, CssNode node) {
  final int start = node.start < 0 ? 0 : node.start;
  final int end = node.end > parsed.text.length ? parsed.text.length : node.end;
  if (start >= end) return '';
  return parsed.text.substring(start, end);
}

CssDataEntry? _propertyByName(String name) {
  for (final CssDataEntry entry in cssPropertyEntries) {
    if (entry.name == name) return entry;
  }
  return null;
}

CssDataEntry? _atDirectiveByName(String name) {
  for (final CssDataEntry entry in cssAtDirectiveEntries) {
    if (entry.name == name) return entry;
  }
  return null;
}

List<CssNode> _nodePath(CssNode root, int targetOffset) {
  CssNode? candidate;
  void visit(CssNode node) {
    if (node.start <= targetOffset && targetOffset <= node.end) {
      final int length = node.end - node.start;
      if (candidate == null || length <= candidate!.end - candidate!.start) {
        candidate = node;
      }
      for (final CssNode child in node.children) {
        visit(child);
      }
    }
  }

  visit(root);
  final List<CssNode> path = <CssNode>[];
  CssNode? current = candidate;
  while (current != null) {
    path.insert(0, current);
    current = current.parent;
  }
  return path;
}
