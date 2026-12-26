// CSS selector printing for hover.
//
// Port of `vscode-css-languageservice@6.2.14`'s `selectorPrinting.js`
// (`SelectorPrinting`, `toElement`, `MarkedStringPrinter`, specificity
// calculation), which the upstream CSS hover uses to describe a selector as an
// HTML element skeleton plus its specificity.
//
// Mapped to this package's AST:
//   * a `CssSelector`'s children are its compounds (tag/class/id/attribute/
//     pseudo/compound nodes) interleaved with `>`/`+`/`~` combinator nodes;
//     descendant combinators are implicit (whitespace between compounds);
//   * nested rules (`& b`, `.b &`, `&.foo`) expand the parent rule's selector
//     element the way upstream `SelectorElementBuilder` clones the parent
//     element; the parent walk crosses declarations and media/support/control
//     at-rules (`a { @media { b {} } }` -> `a` > … > `b`);
//   * SCSS/LESS selector pieces the port parser keeps as separate adjacent
//     nodes are merged the way upstream `toElement` reads them: interpolation
//     identifiers and interpolation suffixes (`.#{$name}-suffix`,
//     `.item-#{$i}`, `#{$name}`), `&__elem`/`&--modifier`/`&-suffix`
//     (appended to the last parent attribute/name), `%placeholder` and
//     `@at-root` tags (zero specificity);
//   * SCSS/LESS attribute selectors have no expression children in the port
//     parser, so their span text is decoded (`[href="x"]`, `[href*="x"]`,
//     `[disabled]`, interpolated names); LESS `:extend(...)` prints no
//     attribute (upstream `LessExtend`) but still counts as a pseudo class;
//   * SCSS `@at-root` prelude selectors and `@extend` targets are printed from
//     synthetic selector parses (`cssAtRootSelectorMarkup`,
//     `cssSelectorTextToMarkup`) because the port keeps them as at-rule /
//     `ExtendsReference` spans. Wave158 drives a single at-root selector's
//     hover from the parser's attached selector wrapper
//     (`cssAtRootWrapperMarkup`), which reproduces upstream's placeholder
//     rules for invalid query recovery: a placeholder that swallowed text
//     prints as `<@at-root>` and the hover range is the recovered `Selector`
//     only;
//   * specificity follows upstream's `calculateScore` for the constructs this
//     parser represents (id/class/attribute/tag/pseudo class/pseudo element and
//     `:where`); the functional-pseudo argument selector list scoring
//     (`:not(...)`, `:is(...)`, `:has(...)`, `:host(...)`,
//     `:nth-child(... of S)`) is simplified to the base pseudo-class count
//     because this parser stores functional-pseudo arguments as terms, not
//     selector lists (documented deviation).
//
// Pure Dart: `CssParseResult` text/offset access only; no Flutter, no
// controller, no `Document`.

import 'css_completion_data.dart';
import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scss_less_parser.dart';

/// HTML code string for [selector] plus upstream's media-rule prefix when the
/// selector is inside `@media`.
class CssSelectorMarkup {
  const CssSelectorMarkup({required this.html, required this.specificity});

  /// Marked-string value (upstream `MarkedStringPrinter.print`).
  final String html;

  /// Upstream `selectorToSpecificityMarkedString` value.
  final String specificity;
}

/// Returns upstream `selectorToMarkedString` / `simpleSelectorToMarkedString`
/// content for [selector], or `null` when the selector cannot be printed.
CssSelectorMarkup? cssSelectorToMarkup(
  CssParseResult parsed,
  CssSelector selector, {
  String? mediaText,
}) {
  final _RootElement root = _RootElement();
  _SelectorElementBuilder builder = _SelectorElementBuilder(root);
  final _Element? element = _buildSelectorElement(parsed, selector, builder);
  if (element == null) return null;
  final List<String> lines = <String>[];
  for (final _Element child in root.children) {
    _printElement(child, 0, lines);
  }
  if (lines.isEmpty) return null;
  final String body = lines.join('\n');
  final String html = mediaText == null ? body : '$mediaText\n … $body';
  return CssSelectorMarkup(
    html: html,
    specificity: _specificityMarkedString(parsed, selector),
  );
}

// ---------------------------------------------------------------------------
// Element model (upstream `Element`/`RootElement`/`LabelElement`).
// ---------------------------------------------------------------------------

class _Element {
  _Element(this.parent);

  _Element? parent;
  String? tagName;
  final List<_Attribute> attributes = <_Attribute>[];
  final List<_Element> children = <_Element>[];

  void addAttribute(String name, String value) {
    for (final _Attribute attribute in attributes) {
      if (attribute.name == name) {
        attribute.value += ' $value';
        return;
      }
    }
    attributes.add(_Attribute(name, value));
  }
}

class _RootElement extends _Element {
  _RootElement() : super(null);
}

class _LabelElement extends _Element {
  _LabelElement(super.parent, this.text) {
    addAttribute('name', '');
  }

  final String text;
}

class _Attribute {
  _Attribute(this.name, this.value);

  final String name;
  String value;
}

// ---------------------------------------------------------------------------
// Selector -> element.
// ---------------------------------------------------------------------------

String _nodeText(CssParseResult parsed, CssNode node) {
  final int start = node.start < 0 ? 0 : node.start;
  final int end = node.end > parsed.text.length ? parsed.text.length : node.end;
  if (start >= end) return '';
  return parsed.text.substring(start, end);
}

bool _isAmpersandCompound(CssParseResult parsed, CssNode node) {
  return _nodeText(parsed, node).startsWith('&');
}

class _SelectorElementBuilder {
  _SelectorElementBuilder(this.root);

  final _RootElement root;
  _Element? current;
  String? previousCombinator;

  void attach(CssParseResult parsed, _Element element) {
    if (current == null) {
      root.children.add(element);
      element.parent = root;
      current = element;
      previousCombinator = null;
      return;
    }
    switch (previousCombinator) {
      case '>':
        element.parent = current;
        current!.children.add(element);
      case '+':
        final _Element parent = current!.parent!;
        element.parent = parent;
        parent.children.add(element);
      case '~':
        final _Element parent = current!.parent!;
        parent.children.add(_LabelElement(parent, '\u22ee'));
        element.parent = parent;
        parent.children.add(element);
      default:
        // Implicit descendant combinator: an ellipsis label between compounds.
        final _LabelElement label = _LabelElement(current, '\u2026');
        current!.children.add(label);
        label.children.add(element);
        element.parent = label;
    }
    current = element;
    previousCombinator = null;
  }
}

_Element? _buildSelectorElement(
  CssParseResult parsed,
  CssSelector selector,
  _SelectorElementBuilder builder,
) {
  _Element? firstElement;
  final bool hasAmpersand = _selectorContainsAmpersand(parsed, selector);
  if (!hasAmpersand) {
    final _ParentContext? parentContext = _parentContextForSelector(
      parsed,
      selector,
    );
    if (parentContext != null) {
      _adoptContext(parsed, parentContext, builder);
    }
    for (final CssNode part in selector.children) {
      firstElement = _processPart(parsed, part, builder, firstElement);
    }
    return firstElement;
  }
  bool sawAmpersand = false;
  for (final CssNode part in selector.children) {
    if (part.type == CssNodeType.combinator) {
      builder.previousCombinator = _nodeText(parsed, part);
      continue;
    }
    if (_isAmpersandCompound(parsed, part)) {
      if (sawAmpersand) continue;
      sawAmpersand = true;
      final _ParentContext? parentContext = _parentContextForSelector(
        parsed,
        selector,
      );
      if (parentContext == null) return null;
      _adoptContext(parsed, parentContext, builder);
      if (builder.current != null) {
        _applyCompoundParts(
          parsed,
          part,
          builder.current!,
          skipAmpersand: true,
        );
        firstElement ??= builder.current;
      }
      continue;
    }
    firstElement = _processPart(parsed, part, builder, firstElement);
  }
  return firstElement;
}

_Element? _processPart(
  CssParseResult parsed,
  CssNode part,
  _SelectorElementBuilder builder,
  _Element? firstElement,
) {
  // Upstream `SelectorElementBuilder.processSelector` only processes
  // `SimpleSelector` children and combinators; a selector-level `LessGuard`
  // child (`.a when (@mode = dark)`) is skipped entirely by
  // `selectorToMarkedString` (`selector.getChildren()` check
  // `selectorChild instanceof SimpleSelector`). Without this the guard text
  // would leak into the printed element / specificity.
  if (part.type == CssNodeType.lessGuard) return firstElement;
  if (part.type == CssNodeType.combinator) {
    builder.previousCombinator = _nodeText(parsed, part);
    return firstElement;
  }
  final _Element element = _elementForCompound(parsed, part);
  builder.attach(parsed, element);
  return firstElement ?? element;
}

/// Enclosing selector context for a nested selector (wave142): either the
/// parent `CssRuleSet` (upstream `SelectorElementBuilder` processes parent
/// rule sets through declarations and media/support/control at-rules, so a
/// selector nested in `@media`/`@supports` still expands its outer rule's
/// element) or an SCSS `@at-root` at-rule, whose upstream parser models the
/// prelude text as a selector (`SelectorPlaceholder` + optional trailing
/// selectors).
class _ParentContext {
  _ParentContext.ruleSet(CssRuleSet this.ruleSet) : atRoot = null;
  _ParentContext.atRoot(CssAtRule this.atRoot) : ruleSet = null;

  final CssRuleSet? ruleSet;
  final CssAtRule? atRoot;
}

_ParentContext? _parentContextForSelector(
  CssParseResult parsed,
  CssSelector selector,
) {
  CssNode? current = selector.parent;
  while (current != null && current is! CssRuleSet) {
    current = current.parent;
  }
  if (current == null) return null;
  return _enclosingContext(parsed, current.parent);
}

/// Nearest enclosing selector context above [node], or `null` at a
/// stylesheet/mixin/function boundary. Upstream walks parent `RuleSet`s
/// across declarations and other at-rules; an SCSS `@at-root` rule is a
/// selector context as well, except the bare `@at-root` block whose selector
/// matches `@at-root` and stops the walk (and excludes the outer rules).
_ParentContext? _enclosingContext(CssParseResult parsed, CssNode? node) {
  CssNode? current = node;
  while (current != null) {
    if (current is CssRuleSet) return _ParentContext.ruleSet(current);
    if (current is CssAtRule &&
        parsed.language == CssLanguage.scss &&
        current.lowerName == 'at-root') {
      if (_atRootInfo(parsed, current).bare) return null;
      return _ParentContext.atRoot(current);
    }
    if (current is CssStylesheet ||
        current is CssMixinDeclaration ||
        current is CssFunctionDeclaration) {
      return null;
    }
    current = current.parent;
  }
  return null;
}

/// Builds the enclosing rule's selector element root (recursively, so nested
/// parent chains expand like upstream `SelectorElementBuilder`), together with
/// the element the chain continues from (the last built compound).
class _ParentSelection {
  const _ParentSelection(this.root, this.current);

  final _RootElement root;
  final _Element? current;
}

_ParentSelection _buildParentRoot(
  CssParseResult parsed,
  CssRuleSet parentRuleSet,
) {
  final _RootElement parentRoot = _RootElement();
  final _SelectorElementBuilder parentBuilder = _SelectorElementBuilder(
    parentRoot,
  );
  final List<CssSelector> selectors =
      parentRuleSet.selectorList?.selectors ?? const <CssSelector>[];
  if (selectors.isNotEmpty) {
    _buildSelectorElement(parsed, selectors.first, parentBuilder);
  }
  return _ParentSelection(parentRoot, parentBuilder.current);
}

_ParentSelection _buildContextRoot(
  CssParseResult parsed,
  _ParentContext context,
) {
  if (context.ruleSet != null) {
    return _buildParentRoot(parsed, context.ruleSet!);
  }
  return _buildAtRootRoot(parsed, context.atRoot!);
}

_ParentSelection _buildAtRootRoot(CssParseResult parsed, CssAtRule atRule) {
  final _RootElement root = _RootElement();
  final _SelectorElementBuilder builder = _SelectorElementBuilder(root);
  final _ParentContext? parentContext = _enclosingContext(
    parsed,
    atRule.parent,
  );
  if (parentContext != null) _adoptContext(parsed, parentContext, builder);
  _addAtRootParts(parsed, atRule, _atRootInfo(parsed, atRule), builder);
  return _ParentSelection(root, builder.current);
}

/// Adopts the parent context's selector chain into [builder], attaching it to
/// the current element (descendant/child/sibling depending on the pending
/// combinator) or as a fresh root when nothing has been built yet. The builder
/// continues from the deepest element of the parent chain.
void _adoptContext(
  CssParseResult parsed,
  _ParentContext context,
  _SelectorElementBuilder builder,
) {
  final _ParentSelection parent = _buildContextRoot(parsed, context);
  for (final _Element child in parent.root.children) {
    builder.attach(parsed, child);
  }
  if (parent.current != null) builder.current = parent.current;
}

bool _selectorContainsAmpersand(CssParseResult parsed, CssSelector selector) {
  for (final CssNode part in selector.children) {
    if (_isAmpersandCompound(parsed, part)) return true;
  }
  return false;
}

_Element _elementForCompound(CssParseResult parsed, CssNode compound) {
  final _Element element = _Element(null);
  _applyCompoundParts(parsed, compound, element);
  return element;
}

/// Applies [node] to [element]: a compound selector contributes all of its
/// parts, a standalone selector part contributes itself.
///
/// The SCSS/LESS parser keeps selector interpolations and the suffixes after
/// them as separate adjacent nodes (`.#{$name}-suffix` is a `.` class, an
/// `identifier` `#{$name}` and a tag `-suffix`), while upstream's
/// `ClassSelector`/`ElementNameSelector` spans the whole text. Adjacent
/// `identifier`/`tagSelector` pieces are therefore merged into the last
/// attribute value (or tag name) the way upstream `toElement` sees them.
void _applyCompoundParts(
  CssParseResult parsed,
  CssNode node,
  _Element element, {
  bool skipAmpersand = false,
}) {
  if (node.type != CssNodeType.compoundSelector) {
    if (skipAmpersand &&
        node.type == CssNodeType.tagSelector &&
        _nodeText(parsed, node) == '&') {
      return;
    }
    if (node.type == CssNodeType.identifier) {
      // Standalone selector-level interpolation (`#{$name} {`): upstream's
      // `ElementNameSelector` with the raw text as the element name.
      element.tagName = _nodeText(parsed, node);
      return;
    }
    _applyPart(parsed, node, element);
    return;
  }
  bool lastWasAttribute = false;
  int previousEnd = -1;
  for (final CssNode part in node.children) {
    final String text = _nodeText(parsed, part);
    final bool adjacent = previousEnd >= 0 && part.start == previousEnd;
    if (skipAmpersand && part.type == CssNodeType.tagSelector && text == '&') {
      // The parent's last attribute (or name) is the append target for a
      // nesting suffix (`&__elem`, `&--modifier`, `&-suffix`).
      lastWasAttribute = true;
      previousEnd = part.end;
      continue;
    }
    if (part.type == CssNodeType.identifier) {
      if (adjacent && lastWasAttribute) {
        _appendToLastAttribute(element, text);
      } else if (element.tagName == null && element.attributes.isEmpty) {
        element.tagName = text;
      } else {
        _appendToLastAttribute(element, text);
      }
      lastWasAttribute = true;
      previousEnd = part.end;
      continue;
    }
    if (part.type == CssNodeType.tagSelector && adjacent && lastWasAttribute) {
      _appendToLastAttribute(element, text);
      previousEnd = part.end;
      continue;
    }
    _applyPart(parsed, part, element);
    lastWasAttribute =
        part.type == CssNodeType.classSelector ||
        part.type == CssNodeType.idSelector;
    previousEnd = part.end;
  }
}

/// Upstream `Element.append`: append to the last attribute value, or to the
/// element name when the element carries no attributes (`div` + `&-suffix`).
void _appendToLastAttribute(_Element element, String text) {
  if (element.attributes.isNotEmpty) {
    element.attributes.last.value += text;
  } else if (element.tagName != null) {
    element.tagName = '${element.tagName}$text';
  }
}

void _applyPart(CssParseResult parsed, CssNode part, _Element element) {
  switch (part.type) {
    case CssNodeType.compoundSelector:
      _applyCompoundParts(parsed, part, element);
    case CssNodeType.tagSelector:
      final String text = _nodeText(parsed, part);
      element.tagName = text == '*' ? 'element' : text;
    case CssNodeType.classSelector:
      final String text = _nodeText(parsed, part);
      element.addAttribute('class', _unescape(text.substring(1)));
    case CssNodeType.idSelector:
      final String text = _nodeText(parsed, part);
      element.addAttribute('id', _unescape(text.substring(1)));
    case CssNodeType.pseudoSelector:
      final String pseudoText = _nodeText(parsed, part);
      // LESS `:extend(.x)` is upstream `LessExtend` (not a `PseudoSelector`
      // for `toElement`), so it prints no HTML attribute; its specificity is
      // still counted as a pseudo class by `calculateScore`.
      if (parsed.language == CssLanguage.less &&
          pseudoText.startsWith(':extend(')) {
        break;
      }
      element.addAttribute(_unescape(pseudoText), '');
    case CssNodeType.attributeSelector:
      _applyAttributeSelector(parsed, part, element);
    default:
      break;
  }
}

void _applyAttributeSelector(
  CssParseResult parsed,
  CssNode attribute,
  _Element element,
) {
  final List<CssNode> children = attribute.children;
  if (children.isEmpty) {
    // The SCSS/LESS parser keeps the attribute selector as one span without
    // expression children; decode its text the way the CSS parser's
    // `AttributeSelector` children print (`[name]`, `[name=value]`,
    // `[name op value]`, with interpolated names kept raw).
    _applyAttributeSelectorText(parsed, attribute, element);
    return;
  }
  final String name = _unescape(_nodeText(parsed, children.first));
  if (children.length == 1) {
    element.addAttribute(name, '');
    return;
  }
  final CssNode valueNode = children.last;
  final int operatorStart = children.first.end;
  final int operatorEnd = valueNode.start;
  final String operatorText = operatorStart < operatorEnd
      ? parsed.text.substring(operatorStart, operatorEnd).trim()
      : '';
  final String rawValue = _nodeText(parsed, valueNode);
  final String unquoted = _removeQuotes(_unescape(rawValue));
  final String value = _attributeValueForOperator(operatorText, unquoted);
  element.addAttribute(name, value);
}

void _applyAttributeSelectorText(
  CssParseResult parsed,
  CssNode attribute,
  _Element element,
) {
  final String raw = _nodeText(parsed, attribute);
  if (raw.length < 2 || !raw.startsWith('[') || !raw.endsWith(']')) return;
  final String inner = raw.substring(1, raw.length - 1).trim();
  if (inner.isEmpty) return;
  const List<String> operators = <String>['~=', '|=', '^=', r'$=', '*=', '='];
  for (final String operator in operators) {
    final int index = inner.indexOf(operator);
    if (index < 0) continue;
    final String name = inner.substring(0, index).trim();
    final String rawValue = inner.substring(index + operator.length).trim();
    final String unquoted = _removeQuotes(_unescape(rawValue));
    element.addAttribute(
      _unescape(name),
      _attributeValueForOperator(operator, unquoted),
    );
    return;
  }
  element.addAttribute(_unescape(inner), '');
}

String _attributeValueForOperator(String operator, String unquoted) {
  switch (_unescape(operator)) {
    case '|=':
      return '$unquoted-\u2026';
    case '^=':
      return '$unquoted\u2026';
    case r'$=':
      return '\u2026$unquoted';
    case '~=':
      return ' \u2026 $unquoted \u2026 ';
    case '*=':
      return '\u2026$unquoted\u2026';
    default:
      return unquoted;
  }
}

String _removeQuotes(String value) {
  // Upstream `quotes.remove`: strip one pair of matching single/double quotes.
  final String first = value.isEmpty ? '' : value.substring(0, 1);
  final String last = value.length < 2 ? '' : value.substring(value.length - 1);
  if (value.length >= 2 && (first == '"' || first == "'") && first == last) {
    return value.substring(1, value.length - 1);
  }
  return value;
}

String _unescape(String content) {
  // Upstream `unescape` runs the CSS scanner's unquoted-string scan; selector
  // identifiers in this parser are already token text, so only CSS escapes of
  // the `\x` form are normalized here.
  return content;
}

void _printElement(_Element element, int indent, List<String> lines) {
  final String padding = '  ' * indent;
  if (element is _LabelElement) {
    lines.add('$padding${element.text}');
  } else {
    final StringBuffer buffer = StringBuffer('<');
    buffer.write(element.tagName ?? 'element');
    for (final _Attribute attribute in element.attributes) {
      buffer.write(' ${attribute.name}');
      if (attribute.value.isNotEmpty) {
        buffer.write('="${attribute.value}"');
      }
    }
    buffer.write('>');
    lines.add('$padding$buffer');
  }
  for (final _Element child in element.children) {
    _printElement(child, indent + 1, lines);
  }
}

// ---------------------------------------------------------------------------
// Specificity (upstream `selectorToSpecificityMarkedString`).
// ---------------------------------------------------------------------------

class _Specificity {
  int id = 0;
  int attr = 0;
  int tag = 0;
}

bool _isPseudoElementIdentifier(CssParseResult parsed, String text) {
  final RegExpMatch? match = RegExp(r'^::?([\w-]+)').firstMatch(text);
  if (match == null) return false;
  final String name = '::${match.group(1)}';
  for (final CssDataEntry entry in cssPseudoElementEntries) {
    if (entry.name == name) return true;
  }
  return false;
}

String _specificityMarkedString(CssParseResult parsed, CssSelector selector) {
  final _Specificity specificity = _scoreNode(parsed, selector);
  return '[Selector Specificity](https://developer.mozilla.org/docs/Web/CSS/'
      'Specificity): (${specificity.id}, ${specificity.attr}, '
      '${specificity.tag})';
}

_Specificity _scoreNode(CssParseResult parsed, CssNode node) {
  final _Specificity specificity = _Specificity();
  if (node.type == CssNodeType.compoundSelector ||
      node.type == CssNodeType.selector) {
    CssNode? previous;
    for (final CssNode part in node.children) {
      // A suffix glued to the preceding interpolation/nesting part is part of
      // that selector upstream (`&__elem`, `&--modifier`, `.#{$name}-suffix`,
      // `.foo-#{$x}-bar`), so the adjacent tag node does not add a tag count.
      final bool continuation =
          previous != null &&
          part.start == previous.end &&
          part.type == CssNodeType.tagSelector &&
          (previous.type == CssNodeType.identifier ||
              (previous.type == CssNodeType.tagSelector &&
                  _nodeText(parsed, previous) == '&'));
      if (continuation) {
        previous = part;
        continue;
      }
      if (node.type == CssNodeType.compoundSelector &&
          part.type == CssNodeType.identifier &&
          previous == null) {
        // A compound that starts with interpolation (`#{$name}-suffix`) is
        // an upstream `ElementNameSelector`: it counts as a tag.
        specificity.tag++;
        previous = part;
        continue;
      }
      _addSpecificity(specificity, _scoreNode(parsed, part));
      previous = part;
    }
    return specificity;
  }
  switch (node.type) {
    case CssNodeType.idSelector:
      specificity.id++;
      break;
    case CssNodeType.classSelector:
    case CssNodeType.attributeSelector:
      specificity.attr++;
      break;
    case CssNodeType.tagSelector:
      final String text = _nodeText(parsed, node);
      // `%placeholder` / `@at-root` placeholder parts are upstream
      // `SelectorPlaceholder`/`PseudoSelector`-independent nodes: they never
      // contribute specificity. A standalone SCSS tag interpolation
      // (`#{$name}`) is an `ElementNameSelector` upstream and counts as a tag.
      if (text != '*' &&
          text != '&' &&
          !text.startsWith('%') &&
          !text.startsWith('@')) {
        specificity.tag++;
      }
      break;
    case CssNodeType.identifier:
      // Only selector-level interpolation is an element name; identifiers
      // inside a compound (`.#{$name}`, `.item-#{$i}`) belong to the class/id.
      if (node.parent?.type == CssNodeType.selector) specificity.tag++;
      break;
    case CssNodeType.pseudoSelector:
      final String text = _nodeText(parsed, node);
      if (_isPseudoElementIdentifier(parsed, text)) {
        specificity.tag++;
      } else if (text.startsWith(':where')) {
        // `:where` and its children have zero specificity.
      } else if (text.startsWith(':not') ||
          text.startsWith(':has') ||
          text.startsWith(':is') ||
          text.startsWith(':host') ||
          text.startsWith(':host-context') ||
          text.startsWith(':nth-child') ||
          text.startsWith(':nth-last-child')) {
        // Upstream adds the most specific argument selector list; this parser
        // stores arguments as terms, so only the base pseudo-class counts.
        specificity.attr++;
      } else {
        specificity.attr++;
      }
      break;
    case CssNodeType.compoundSelector:
      break;
    default:
      break;
  }
  return specificity;
}

void _addSpecificity(_Specificity target, _Specificity delta) {
  target.id += delta.id;
  target.attr += delta.attr;
  target.tag += delta.tag;
}

// ---------------------------------------------------------------------------
// SCSS `@at-root` selectors (hover) and `@extend` targets.
// ---------------------------------------------------------------------------
//
// Upstream's SCSS parser models `@at-root ... { ... }` as a `RuleSet` whose
// selector is a `SelectorPlaceholder` (`@at-root`, optionally with a
// `(without: ...)` query) followed by simple selectors (`@at-root .bar`), all
// covered by one `Selector` node. The port keeps a tolerant `CssAtRule`
// (`css_scss_less_parser.dart`), so hover reconstructs the selector printing
// from the at-rule's prelude text without changing the shared parser AST
// (wave150 closed the selection-range parser-shape deviations; all 62 captured
// selection cases are covered parity after wave153; selector-level
// `LessGuard` children are skipped by selector printing exactly like
// upstream's `SimpleSelector`-only traversal).

class _AtRootInfo {
  const _AtRootInfo({
    required this.start,
    required this.keywordEnd,
    required this.preludeEnd,
    this.queryEnd,
    this.trailingStart,
  });

  final int start;
  final int keywordEnd;
  final int preludeEnd;
  final int? queryEnd;
  final int? trailingStart;

  bool get hasQuery => queryEnd != null;
  bool get hasTrailing => trailingStart != null;

  /// Upstream `selectors.matches('@at-root')`: a bare `@at-root` block's
  /// selector stops the parent-rule walk and prints no selector hover.
  bool get bare => !hasQuery && !hasTrailing;
}

bool _isSpaceUnit(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0a ||
    codeUnit == 0x0d ||
    codeUnit == 0x0c;

_AtRootInfo _atRootInfo(
  CssParseResult parsed,
  CssAtRule atRule, {
  int? rangeEnd,
}) {
  final String text = parsed.text;
  int blockStart = rangeEnd ?? atRule.block?.start ?? atRule.end;
  if (blockStart > text.length) blockStart = text.length;
  if (blockStart < atRule.start) blockStart = atRule.start;
  int preludeEnd = blockStart;
  if (rangeEnd == null) {
    while (preludeEnd > atRule.start &&
        _isSpaceUnit(text.codeUnitAt(preludeEnd - 1))) {
      preludeEnd--;
    }
  }
  final int keywordEnd = atRule.start + 8; // '@at-root'
  int p = keywordEnd;
  if (p > preludeEnd) p = preludeEnd;
  while (p < preludeEnd && _isSpaceUnit(text.codeUnitAt(p))) {
    p++;
  }
  int? queryEnd;
  if (p < preludeEnd && text.codeUnitAt(p) == 0x28 /* ( */ ) {
    int depth = 0;
    int i = p;
    while (i < preludeEnd) {
      final int c = text.codeUnitAt(i);
      if (c == 0x28) {
        depth++;
      } else if (c == 0x29) {
        depth--;
        if (depth == 0) {
          queryEnd = i + 1;
          break;
        }
      }
      i++;
    }
    queryEnd ??= preludeEnd; // unbalanced query: consume rest
  }
  int? trailingStart;
  int q = queryEnd ?? p;
  while (q < preludeEnd && _isSpaceUnit(text.codeUnitAt(q))) {
    q++;
  }
  trailingStart = q < preludeEnd ? q : null;
  return _AtRootInfo(
    start: atRule.start,
    keywordEnd: keywordEnd,
    preludeEnd: preludeEnd,
    queryEnd: queryEnd,
    trailingStart: trailingStart,
  );
}

/// End offset of the selector an SCSS `@at-root` at-rule stands for: the
/// at-rule prelude with trailing whitespace excluded (`@at-root .bar` /
/// `@at-root (without: media)` / `@at-root`).
int cssAtRootRangeEnd(CssParseResult parsed, CssAtRule atRule) =>
    _atRootInfo(parsed, atRule).preludeEnd;

CssParseResult _syntheticSelectorParse(
  CssParseResult original,
  int start,
  int end,
) {
  final String selectorText = original.text.substring(start, end);
  final String synthetic = '${' ' * start}$selectorText {}';
  return CssScssLessParser(synthetic, CssLanguage.scss).parse();
}

CssSelector? _firstSelectorOf(CssParseResult parsed) {
  for (final CssRuleSet rule
      in parsed.stylesheet.children.whereType<CssRuleSet>()) {
    final CssSelectorList? list = rule.selectorList;
    if (list != null && list.selectors.isNotEmpty) return list.selectors.first;
  }
  return null;
}

void _addAtRootParts(
  CssParseResult parsed,
  CssAtRule atRule,
  _AtRootInfo info,
  _SelectorElementBuilder builder,
) {
  if (info.bare) return;
  _Element? firstElement;
  if (info.hasQuery) {
    // `@at-root (without: media)`: upstream `toElement` falls through to the
    // element-name case for the placeholder (and `unescape` stops at the
    // space, so the element is named `@at-root`).
    final CssNode placeholder = CssNode(
      CssNodeType.tagSelector,
      atRule.start,
      info.keywordEnd,
    );
    firstElement = _processPart(parsed, placeholder, builder, firstElement);
  } else {
    // `@at-root .bar`: the placeholder matches `@at-root` exactly, so
    // upstream `toElement` yields an empty element (printed `<element>`).
    final CssNode placeholder = CssNode(
      CssNodeType.prelude,
      atRule.start,
      info.keywordEnd,
    );
    firstElement = _processPart(parsed, placeholder, builder, firstElement);
  }
  if (info.trailingStart == null) return;
  final CssParseResult trailing = _syntheticSelectorParse(
    parsed,
    info.trailingStart!,
    info.preludeEnd,
  );
  final CssSelector? selector = _firstSelectorOf(trailing);
  if (selector == null) return;
  for (final CssNode part in selector.children) {
    firstElement = _processPart(trailing, part, builder, firstElement);
  }
}

/// Upstream `selectorToMarkedString` for an SCSS `@at-root` rule's synthetic
/// selector. Returns `null` when upstream would yield an empty marked-string
/// list (the bare `@at-root` selector, which `selectorToElement` rejects).
CssSelectorMarkup? cssAtRootSelectorMarkup(
  CssParseResult parsed,
  CssAtRule atRule, {
  String? mediaText,
  int? selectorEnd,
}) {
  final _AtRootInfo info = _atRootInfo(
    parsed,
    atRule,
    rangeEnd: selectorEnd,
  );
  if (info.bare) return null;
  final _RootElement root = _RootElement();
  final _SelectorElementBuilder builder = _SelectorElementBuilder(root);
  final _ParentContext? parentContext = _enclosingContext(
    parsed,
    atRule.parent,
  );
  if (parentContext != null) _adoptContext(parsed, parentContext, builder);
  _addAtRootParts(parsed, atRule, info, builder);
  final List<String> lines = <String>[];
  for (final _Element child in root.children) {
    _printElement(child, 0, lines);
  }
  if (lines.isEmpty) return null;
  final String body = lines.join('\n');
  final String html = mediaText == null ? body : '$mediaText\n … $body';
  // Specificity: upstream scores the whole synthetic selector: the
  // placeholder contributes nothing, the trailing selector parts score as a
  // normal selector. `_scoreNode` needs the original parsed text for
  // `_nodeText`; trailing nodes carry absolute offsets already.
  final CssSelector scoring = CssSelector(atRule.start, info.preludeEnd);
  scoring.addChild(
    info.hasQuery
        ? CssNode(CssNodeType.tagSelector, atRule.start, info.keywordEnd)
        : CssNode(CssNodeType.prelude, atRule.start, info.keywordEnd),
  );
  if (info.trailingStart != null) {
    final CssParseResult trailing = _syntheticSelectorParse(
      parsed,
      info.trailingStart!,
      info.preludeEnd,
    );
    final CssSelector? selector = _firstSelectorOf(trailing);
    if (selector != null) {
      for (final CssNode part in selector.children) {
        scoring.addChild(part);
      }
    }
  }
  return CssSelectorMarkup(
    html: html,
    specificity: _specificityMarkedString(parsed, scoring),
  );
}

/// Upstream `selectorToMarkedString` for an SCSS `@at-root` rule driven by the
/// selector wrapper the parser attached (`_attachAtRootSelectorNodes`).
///
/// The wrapper's children mirror upstream's `Selector > SimpleSelector`
/// children: a `preludeTerm` placeholder (the `@at-root` keyword, a valid
/// `(with|without: ...)` query, or the recovery run a failed query swallowed)
/// followed by the trailing selector parts. Printing the placeholder with the
/// upstream rules matters for the invalid multi-condition headers:
///
///   * placeholder text exactly `@at-root` matches `SelectorPlaceholder`
///     (`child.matches('@at-root')` in `toElement`), so it prints as an empty
///     `<element>` (and a bare `@at-root` block yields no marked strings);
///   * any other placeholder text (a query, or a swallowed recovery run) does
///     not match and falls through to the `ElementNameSelector` case:
///     `toElement` names the element from `unescape(child.getText())`, which
///     scans an unquoted string and therefore stops at whitespace, `(` or
///     `)`. `@at-root (without: media, supports) { .a { color: red; }` and
///     `@at-root (without: media { ... }` both print `<@at-root>` with zero
///     specificity, never the swallowed `.a` markup;
///   * the specificity is scored over the placeholder (an upstream
///     `SelectorPlaceholder`, zero) plus the trailing selector parts only
///     (e.g. the trailing `and` ElementNameSelector of the `and` form gives
///     `(0, 0, 1)`).
///
/// Returns `null` for the bare `@at-root` selector, whose marked-string list
/// upstream leaves empty.
CssSelectorMarkup? cssAtRootWrapperMarkup(
  CssParseResult parsed,
  CssAtRule atRule,
  CssNode wrapper, {
  String? mediaText,
}) {
  final List<CssNode> parts = wrapper.children;
  if (parts.isEmpty) return null;
  final CssNode placeholder = parts.first;
  final String placeholderText = _nodeText(parsed, placeholder);
  // Upstream `SelectorPlaceholder.matches('@at-root')` compares the printed
  // node text exactly; a query or swallowed recovery run never matches.
  if (placeholderText == '@at-root' && parts.length == 1) return null;
  final _RootElement root = _RootElement();
  final _SelectorElementBuilder builder = _SelectorElementBuilder(root);
  final _ParentContext? parentContext = _enclosingContext(
    parsed,
    atRule.parent,
  );
  if (parentContext != null) _adoptContext(parsed, parentContext, builder);
  _Element? firstElement;
  if (placeholderText == '@at-root') {
    firstElement = _processPart(
      parsed,
      CssNode(CssNodeType.prelude, placeholder.start, placeholder.end),
      builder,
      firstElement,
    );
  } else {
    // Upstream `unescape(child.getText())` scans an unquoted CSS string;
    // `_unquotedString` stops at whitespace, quotes, `(` and `)` (and scans a
    // backslash escape). A placeholder starting with `@at-root` therefore
    // names the element `@at-root`, not the swallowed text.
    final String name = _unquotedStringPrefix(placeholderText);
    firstElement = _processPart(
      parsed,
      CssNode(
        CssNodeType.tagSelector,
        placeholder.start,
        placeholder.start + name.length,
      ),
      builder,
      firstElement,
    );
  }
  for (int i = 1; i < parts.length; i++) {
    firstElement = _processPart(parsed, parts[i], builder, firstElement);
  }
  final List<String> lines = <String>[];
  for (final _Element child in root.children) {
    _printElement(child, 0, lines);
  }
  if (lines.isEmpty) return null;
  final String body = lines.join('\n');
  final String html = mediaText == null ? body : '$mediaText\n … $body';
  // Upstream scores the selector: the placeholder (a SelectorPlaceholder
  // node, or an ElementNameSelector for a non-matching placeholder — both
  // score zero in `calculateScore` because the type stays SelectorPlaceholder
  // in the AST) plus the trailing selector parts.
  final CssSelector scoring = CssSelector(wrapper.start, wrapper.end);
  scoring.addChild(
    CssNode(CssNodeType.prelude, placeholder.start, placeholder.end),
  );
  for (int i = 1; i < parts.length; i++) {
    // Score copies: `CssNode.addChild` re-parents its argument, and the
    // wrapper parts are live AST nodes other hover calls walk via `parent`.
    scoring.addChild(_cloneNodeForScoring(parts[i]));
  }
  return CssSelectorMarkup(
    html: html,
    specificity: _specificityMarkedString(parsed, scoring),
  );
}

CssNode _cloneNodeForScoring(CssNode node) {
  final CssNode copy = CssNode(node.type, node.start, node.end);
  for (final CssNode child in node.children) {
    copy.addChild(_cloneNodeForScoring(child));
  }
  return copy;
}

/// Upstream `unescape`'s `Scanner.scanUnquotedString` prefix: stops at
/// whitespace, quotes, parentheses, backslash and line breaks (`_unquotedChar`
/// in `cssScanner.js`). The single escape is not decoded for the at-root
/// placeholder names (`@at-root ...`), where the scan always stops at
/// whitespace, a parenthesis or the end of the swallowed text.
String _unquotedStringPrefix(String content) {
  for (int i = 0; i < content.length; i++) {
    final int c = content.codeUnitAt(i);
    if (c == 0x20 ||
        c == 0x09 ||
        c == 0x0a ||
        c == 0x0d ||
        c == 0x0c ||
        c == 0x28 || // (
        c == 0x29 || // )
        c == 0x22 || // "
        c == 0x27 || // '
        c == 0x5c) {
      // backslash
      final String prefix = content.substring(0, i);
      return prefix.isEmpty ? content : prefix;
    }
  }
  return content;
}

/// Prints a standalone simple-selector text at [absoluteStart] in [parsed]
/// the way upstream's `simpleSelectorToMarkedString` does (HTML skeleton +
/// specificity). Used for SCSS `@extend` targets, whose upstream
/// `SimpleSelector` children are not modelled by the port's
/// `ExtendsReference`; the target text is parsed in a padded synthetic
/// document so the offsets (and therefore `_nodeText`) stay absolute.
CssSelectorMarkup? cssSelectorTextToMarkup(
  CssParseResult parsed,
  String selectorText,
  int absoluteStart, {
  CssLanguage language = CssLanguage.scss,
}) {
  final String synthetic = '${' ' * absoluteStart}$selectorText {}';
  final CssParseResult synth = language == CssLanguage.css
      ? CssParser(synthetic).parse()
      : CssScssLessParser(synthetic, language).parse();
  final CssSelector? selector = _firstSelectorOf(synth);
  if (selector == null) return null;
  final _RootElement root = _RootElement();
  final _SelectorElementBuilder builder = _SelectorElementBuilder(root);
  final _Element? element = _buildSelectorElement(synth, selector, builder);
  if (element == null) return null;
  final List<String> lines = <String>[];
  for (final _Element child in root.children) {
    _printElement(child, 0, lines);
  }
  if (lines.isEmpty) return null;
  return CssSelectorMarkup(
    html: lines.join('\n'),
    specificity: _specificityMarkedString(synth, selector),
  );
}
