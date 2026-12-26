// CSS / SCSS / LESS hover.
//
// Port of `vscode-css-languageservice@6.2.14`'s shared hover
// (`lib/umd/services/cssHover.js`, used by Monaco 0.57's CSS worker for all
// three language ids; SCSS/LESS differ only by their parser AST):
//   * a selector hovers as upstream `SelectorPrinting` output: an HTML element
//     skeleton marked string plus a `[Selector Specificity](...)` marked
//     string (see `css_selector_printing.dart`), prefixed with the enclosing
//     `@media ... {` text when the selector is inside a media rule; parent
//     rule sets expand through declarations and media/support/control
//     at-rules (`a { @media { b {} } }` -> `a` > … > `b`);
//   * declaration properties/`@font-face` descriptors hover with the
//     markdown documentation from the CSS data provider
//     (`cssEntryMarkdownDescription`) and the declaration range. SCSS/LESS
//     nested properties use upstream `getFullPropertyName()` (the enclosing
//     declaration name concatenated with the nested name), so
//     `font: { family: ... }` keeps the outer `font` hover and never resolves
//     the nested name on its own;
//   * at-rules that upstream parses as `UnknownAtRule` (`@counter-style`,
//     `@font-feature-values`) hover with their data documentation and the
//     at-keyword range;
//   * SCSS `@at-root` rules hover as upstream's synthetic selector
//     (`@at-root .bar`, `@at-root (without: media)`, bare `@at-root` -> empty
//     contents + selector range) with the enclosing rule chain;
//   * SCSS `@extend` targets hover as upstream `SimpleSelector` children of
//     `ExtendsReference` (`<%ph>`, `<element class="b c" :hover>`, `<div>`,
//     range = the target only, `!optional` excluded);
//   * `@supports (...)` condition declarations hover through upstream
//     `SupportsCondition > Declaration` (including the `not (...)` single
//     operand and same-operator `and`/`or` chains);
//   * keyframe selectors (`from`, `to`, `50%`) hover as `null` for SCSS/LESS
//     (upstream `KeyframeSelector` has no hover branch).
//
// Upstream hover contents are either a `MarkupContent` (kind `markdown`) or an
// array of `MarkedString`s (selector hover: `{language: 'html', value}` then a
// plain specificity string). [CssHover] keeps both shapes so tests can compare
// the captured upstream JSON field by field; [CssHover.toMarkdownString]
// renders a single markdown string for this package's `MonacoHover.contents`
// (the existing hover provider interface only carries one string).
//
// Wave142 oracle: `reference/upstream_scss_less_hover_reference.json` (835
// cases, all covered parity: 16 CSS sanity + 724 SCSS + 95 LESS; captured by
// `tools/capture_scss_less_hover.mjs` and asserted in
// `css_scss_less_hover_upstream_test.dart`). Wave147 closed the last four
// parser-shape deviations, so there are no `covered:false` hover cases.
// Wave153 added 19 `@at-root` selector / LESS guard probes; wave158 added 532
// full-position probes for the invalid multi-condition `@at-root` headers and
// malformed query shapes (selector-wrapper-driven hover, see
// `cssAtRootWrapperMarkup`).
//
// Upstream dead code (not a port gap): the `NodeType.PseudoSelector` data
// branch in CSSHover.doHover is unreachable for CSS/SCSS/LESS in
// vscode-css-languageservice 6.2.14. `_tryParsePseudoIdentifier()` (the only
// creator of `PseudoSelector` nodes) is called only from `_parsePseudo()`,
// which is reached only through `_parseSimpleSelectorBody()` ->
// `_parseSimpleSelector()`; SCSS `@extend` attaches that `SimpleSelector`
// directly to `ExtendsReference`, every other parse path wraps it in a
// `Selector`. `getNodePath` is top-down and CSSHover handles and `break`s on
// `Selector` / `SimpleSelector` before reaching the pseudo branch, so a
// cursor on `:hover` / `::before` always hovers as selector printing
// (HTML skeleton + specificity, selector range), never as pseudo-class data
// with the pseudo node range. All 835 reference cases (including
// `scss_ampersand_forms__pseudo`, `scss_extend_targets__compound_pseudo`,
// `less_nested_selectors__hover`) and a full position sweep of CSS/SCSS/LESS
// pseudo-selector probes place a Selector or SimpleSelector before every
// PseudoSelector node in the path. The branch is therefore intentionally not
// ported; wave151 records this proof in `css_scss_less_hover_upstream_test.dart`.
//
// Pure Dart: `CssParseResult`, `Range`, `Position`; no Flutter, no controller,
// no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_completion_data.dart';
import 'css_entry_description.dart';
import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scanner.dart';
import 'css_scss_less_parser.dart';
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

  const CssHover.markedStrings({required this.markedStrings, this.range})
    : kind = CssHoverContentsKind.markedStrings,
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
        if (_isKeyframeSelector(parsed, node)) {
          // Upstream's SCSS/LESS parser models keyframe selectors as
          // `KeyframeSelector` nodes, which do not hit the hover `Selector`
          // or `SimpleSelector` branches; the port's SCSS/LESS parser keeps
          // them as `RuleSet` selectors, so hover maps them to `null`.
          hover = null;
          break;
        }
        final CssSelectorMarkup? markup = cssSelectorToMarkup(
          parsed,
          node,
          mediaText: mediaText,
        );
        if (markup == null) {
          hover = null;
        } else {
          hover = _markedStringsHover(markup, document, node.start, node.end);
        }
        break;
      }
      if (node is CssDeclaration) {
        final CssDataEntry? entry = _propertyByName(_fullPropertyName(node));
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
          parsed.language == CssLanguage.scss &&
          node.lowerName == 'at-root') {
        // Upstream models `@at-root` as a RuleSet whose selector is a
        // `Selector` node (placeholder + trailing selectors). Its hover range
        // is that Selector, and offsets after it (the body braces, spaces
        // between the selector and `{`, closing braces) never hit a `Selector`
        // / `SimpleSelector` node, so no hover is produced there. The port's
        // tolerant at-rule branch would otherwise run for every offset inside
        // the at-rule span. Wave158 drives the single-selector hover from the
        // attached selector wrapper, whose range is the upstream Selector
        // range even when a failed query swallowed trailing text or the body
        // resync shortened the recovered selector (`and` form).
        final List<CssNode> atRootSelectors = _atRootSelectorWrappers(node);
        if (atRootSelectors.length > 1) {
          // Comma-separated at-root selectors (`@at-root .a, .b`): upstream
          // models each trailing selector as its own `Selector` node, so the
          // hover range/markup is per selector (offset inside the first ->
          // `@at-root .a`; inside a later selector -> that selector alone;
          // whitespace between selectors -> no hover).
          CssNode? target;
          for (final CssNode wrapper in atRootSelectors) {
            if (wrapper.start <= offset && offset <= wrapper.end) {
              target = wrapper;
              break;
            }
          }
          if (target == null) continue;
          final bool first = identical(target, atRootSelectors.first);
          final CssSelectorMarkup? markup = first
              ? cssAtRootSelectorMarkup(
                  parsed,
                  node,
                  mediaText: mediaText,
                  selectorEnd: target.end,
                )
              : cssSelectorTextToMarkup(
                  parsed,
                  parsed.text.substring(target.start, target.end),
                  target.start,
                );
          if (markup == null) {
            hover = CssHover.markedStrings(
              markedStrings: const <CssHoverMarkedString>[],
              range: _rangeForOffsets(document, target.start, target.end),
            );
          } else {
            hover = _markedStringsHover(
              markup,
              document,
              target.start,
              target.end,
            );
          }
          continue;
        }
        if (atRootSelectors.length == 1) {
          final CssNode wrapper = atRootSelectors.single;
          if (offset > wrapper.end) continue;
          final CssSelectorMarkup? markup = cssAtRootWrapperMarkup(
            parsed,
            node,
            wrapper,
            mediaText: mediaText,
          );
          if (markup == null) {
            // Upstream `selectorToMarkedString` returns `[]` for the bare
            // `@at-root` selector; hover still returns an object with that
            // empty contents list and the selector range.
            hover = CssHover.markedStrings(
              markedStrings: const <CssHoverMarkedString>[],
              range: _rangeForOffsets(document, wrapper.start, wrapper.end),
            );
          } else {
            hover = _markedStringsHover(
              markup,
              document,
              wrapper.start,
              wrapper.end,
            );
          }
          continue;
        }
        // No selector wrapper was attached (defensive fallback): reconstruct
        // the selector from the at-rule prelude text.
        if (offset > cssAtRootRangeEnd(parsed, node)) continue;
        final CssSelectorMarkup? markup = cssAtRootSelectorMarkup(
          parsed,
          node,
          mediaText: mediaText,
        );
        final int end = cssAtRootRangeEnd(parsed, node);
        if (markup == null) {
          // Upstream `selectorToMarkedString` returns `[]` for the bare
          // `@at-root` selector; hover still returns an object with that
          // empty contents list and the selector range.
          hover = CssHover.markedStrings(
            markedStrings: const <CssHoverMarkedString>[],
            range: _rangeForOffsets(document, node.start, end),
          );
        } else {
          hover = _markedStringsHover(markup, document, node.start, end);
        }
        continue;
      }
      if (node is CssExtendsReference) {
        final ({int start, int end, String text})? target = _extendsTargetAt(
          parsed,
          node,
          offset,
        );
        if (target != null) {
          final CssSelectorMarkup? markup = cssSelectorTextToMarkup(
            parsed,
            target.text,
            target.start,
          );
          if (markup == null) {
            hover = null;
          } else {
            hover = _markedStringsHover(
              markup,
              document,
              target.start,
              target.end,
            );
          }
        }
        continue;
      }
      if (node is CssAtRule &&
          node.kind == CssAtRuleKind.supports &&
          parsed.language != CssLanguage.css) {
        // The SCSS/LESS parser keeps the `@supports` prelude unstructured
        // (`colorOnlyChildren` values only), so the declaration-in-condition
        // hover upstream reaches through `SupportsCondition > Declaration` is
        // resolved from the prelude token spans here.
        final _SupportsDeclaration? declaration =
            _supportsConditionDeclarationAt(parsed, node, offset);
        if (declaration != null) {
          final CssDataEntry? entry = _propertyByName(declaration.property);
          if (entry != null) {
            final String markdown = cssEntryMarkdownDescription(entry);
            if (markdown.isEmpty) {
              hover = null;
            } else {
              hover = CssHover.markdown(
                value: markdown,
                range: _rangeForOffsets(
                  document,
                  declaration.start,
                  declaration.end,
                ),
              );
            }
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
      // Upstream's `PseudoSelector` data branch is dead code in 6.2.14:
      // `PseudoSelector` nodes only exist below a `SimpleSelector` (and
      // normally a `Selector` too), and CSSHover handles / breaks on those
      // ancestors first (selector printing wins). The port's parser stores
      // pseudo selectors inside the enclosing `CssSelector`, which takes the
      // same branch. No reachable hover behavior differs.
    }
    return hover;
  }

  /// The synthetic at-root selector wrappers attached by the SCSS/LESS parser
  /// (a `Nodelist` of `compoundSelector` wrappers when the trailing selector
  /// parsed cleanly, or direct fallback wrappers for malformed headers).
  List<CssNode> _atRootSelectorWrappers(CssAtRule atRule) {
    for (final CssNode child in atRule.children) {
      if (child.type == CssNodeType.nodelist) {
        final List<CssNode> wrappers = child.children
            .where((CssNode c) => c.type == CssNodeType.compoundSelector)
            .toList();
        if (wrappers.isNotEmpty) return wrappers;
      }
    }
    return atRule.children
        .where((CssNode c) => c.type == CssNodeType.compoundSelector)
        .toList();
  }

  CssHover _markedStringsHover(
    CssSelectorMarkup markup,
    CssTextDocument document,
    int start,
    int end,
  ) {
    return CssHover.markedStrings(
      markedStrings: <CssHoverMarkedString>[
        CssHoverMarkedString(markup.html, language: 'html'),
        CssHoverMarkedString(markup.specificity),
      ],
      range: _rangeForOffsets(document, start, end),
    );
  }

  Range _rangeForOffsets(CssTextDocument document, int start, int end) {
    final Position from = document.positionAt(start);
    final Position to = document.positionAt(end);
    return Range(from.lineNumber, from.column, to.lineNumber, to.column);
  }
}

/// Upstream `Declaration.getFullPropertyName()` for nested properties:
/// `font: { family: ... }` looks up the enclosing declaration's full name
/// concatenated with the nested name (`fontfamily`; not in the data provider,
/// so the outer `font` hover set earlier in the node path stays).
String _fullPropertyName(CssDeclaration declaration) {
  final CssNode? parent = declaration.parent;
  if (parent is CssDeclarations) {
    final CssNode? grandParent = parent.parent;
    if (grandParent is CssDeclaration) {
      return _fullPropertyName(grandParent) + declaration.name;
    }
  }
  return declaration.name;
}

/// Whether [selector] is a SCSS/LESS keyframe selector kept as a `RuleSet`
/// (upstream parses `from`/`to`/`50%` as `KeyframeSelector` nodes, which have
/// no hover branch).
bool _isKeyframeSelector(CssParseResult parsed, CssSelector selector) {
  if (parsed.language == CssLanguage.css) return false;
  CssNode? current = selector.parent;
  while (current != null && current is! CssRuleSet) {
    current = current.parent;
  }
  current = current?.parent;
  while (current != null) {
    if (current is CssAtRule && current.kind == CssAtRuleKind.keyframes) {
      return true;
    }
    if (current is CssRuleSet ||
        current is CssMixinDeclaration ||
        current is CssFunctionDeclaration) {
      return false;
    }
    current = current.parent;
  }
  return false;
}

class _SupportsDeclaration {
  const _SupportsDeclaration(this.start, this.end, this.property);

  final int start;
  final int end;
  final String property;
}

/// The `property: value` declaration inside an SCSS/LESS `@supports` prelude
/// that contains [offset] (upstream `SupportsCondition > Declaration`).
/// Only top-level parenthesized conditions are `Declaration` children
/// upstream; nested parenthesized conditions are parsed and discarded.
_SupportsDeclaration? _supportsConditionDeclarationAt(
  CssParseResult parsed,
  CssAtRule atRule,
  int offset,
) {
  final int blockStart = atRule.block?.start ?? atRule.end;
  final List<CssToken> tokens = parsed.tokens;
  int i = 0;
  while (i < tokens.length && tokens[i].start < atRule.start) {
    i++;
  }
  while (i < tokens.length && tokens[i].type == CssTokenType.atKeyword) {
    i++;
  }
  if (i >= tokens.length || tokens[i].start >= blockStart) return null;
  // Upstream `_parseSupportsCondition`: a `not (...)` negation attaches only
  // its single parenthesized operand (a following `and`/`or` chain is left
  // unparsed), while conjunctions/disjunctions attach operands for the same
  // operator only.
  final bool negation =
      tokens[i].type == CssTokenType.ident &&
      tokens[i].text.toLowerCase() == 'not';
  if (negation) i++;
  String? operator;
  while (i < tokens.length && tokens[i].start < blockStart) {
    final CssToken token = tokens[i];
    if (token.type == CssTokenType.ident) {
      final String lower = token.text.toLowerCase();
      if (lower == 'and' || lower == 'or') {
        if (negation) break;
        operator ??= lower;
        if (lower != operator) break;
        i++;
        continue;
      }
      break;
    }
    if (token.type != CssTokenType.parenL) break;
    int depth = 0;
    int close = -1;
    for (int k = i; k < tokens.length && tokens[k].start < blockStart; k++) {
      final CssToken t = tokens[k];
      if (t.type == CssTokenType.parenL) {
        depth++;
      } else if (t.type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) {
          close = k;
          break;
        }
      }
    }
    if (close < 0) break;
    int innerDepth = 0;
    int propIndex = -1;
    for (int k = i + 1; k < close; k++) {
      final CssToken t = tokens[k];
      if (t.type == CssTokenType.parenL) {
        innerDepth++;
        continue;
      }
      if (t.type == CssTokenType.parenR) {
        innerDepth--;
        continue;
      }
      if (innerDepth == 0 &&
          t.type == CssTokenType.ident &&
          k + 1 < close &&
          tokens[k + 1].type == CssTokenType.colon) {
        propIndex = k;
        break;
      }
    }
    if (propIndex >= 0) {
      final int start = tokens[propIndex].start;
      int end = tokens[close].start;
      while (end > start &&
          _isWhitespaceUnit(parsed.text.codeUnitAt(end - 1))) {
        end--;
      }
      if (offset >= start && offset <= end) {
        return _SupportsDeclaration(start, end, tokens[propIndex].text);
      }
    }
    i = close + 1;
    if (negation) break;
  }
  return null;
}

/// The SCSS `@extend` target that contains [offset] (upstream
/// `ExtendsReference > SimpleSelector`; the port's `ExtendsReference` has no
/// children). Multiple comma-separated targets are split at paren depth 0;
/// a trailing `!optional` is not part of the target.
({int start, int end, String text})? _extendsTargetAt(
  CssParseResult parsed,
  CssExtendsReference node,
  int offset,
) {
  final String text = parsed.text;
  final int keywordEnd;
  if (text.startsWith('@extend', node.start)) {
    keywordEnd = node.start + '@extend'.length;
  } else if (text.startsWith('&:extend(', node.start)) {
    // LESS block-level `&:extend(.foo)` (`ExtendsReference`); the target
    // starts after the opening parenthesis.
    keywordEnd = node.start + '&:extend('.length;
  } else if (text.startsWith(':extend(', node.start)) {
    keywordEnd = node.start + ':extend('.length;
  } else {
    keywordEnd = node.start;
  }
  int regionEnd = node.end > text.length ? text.length : node.end;
  if ((text.startsWith('&:extend(', node.start) ||
          text.startsWith(':extend(', node.start)) &&
      regionEnd > keywordEnd &&
      text.codeUnitAt(regionEnd - 1) == 0x29 /* ) */) {
    // Upstream's `SimpleSelector` target ends before the closing `)`.
    regionEnd--;
  }
  while (regionEnd > keywordEnd &&
      _isWhitespaceUnit(text.codeUnitAt(regionEnd - 1))) {
    regionEnd--;
  }
  const String optional = '!optional';
  if (regionEnd >= keywordEnd + optional.length &&
      text.substring(regionEnd - optional.length, regionEnd) == optional) {
    regionEnd -= optional.length;
    while (regionEnd > keywordEnd &&
        _isWhitespaceUnit(text.codeUnitAt(regionEnd - 1))) {
      regionEnd--;
    }
  }
  int segmentStart = keywordEnd;
  while (segmentStart < regionEnd &&
      _isWhitespaceUnit(text.codeUnitAt(segmentStart))) {
    segmentStart++;
  }
  int depth = 0;
  int i = segmentStart;
  while (i <= regionEnd) {
    final bool atEnd = i == regionEnd;
    final int c = atEnd ? -1 : text.codeUnitAt(i);
    if (!atEnd) {
      if (c == 0x28) depth++; // (
      if (c == 0x29 && depth > 0) depth--; // )
    }
    if (atEnd || (c == 0x2c && depth == 0)) {
      int s = segmentStart;
      int e = i;
      while (s < e && _isWhitespaceUnit(text.codeUnitAt(s))) {
        s++;
      }
      while (e > s && _isWhitespaceUnit(text.codeUnitAt(e - 1))) {
        e--;
      }
      if (e > s && offset >= s && offset <= e) {
        return (start: s, end: e, text: text.substring(s, e));
      }
      if (atEnd) break;
      segmentStart = i + 1;
    }
    i++;
  }
  return null;
}

bool _isWhitespaceUnit(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0a ||
    codeUnit == 0x0d ||
    codeUnit == 0x0c;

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
