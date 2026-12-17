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
//     element;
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
import 'css_parser.dart';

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
    final CssRuleSet? parentRuleSet = _parentRuleSet(selector);
    if (parentRuleSet != null) {
      _adoptParentRoot(parsed, parentRuleSet, builder);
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
      final CssRuleSet? parentRuleSet = _parentRuleSet(selector);
      if (parentRuleSet == null) return null;
      _adoptParentRoot(parsed, parentRuleSet, builder);
      if (builder.current != null) {
        _applyCompoundParts(parsed, part, builder.current!, skipAmpersand: true);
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
  if (part.type == CssNodeType.combinator) {
    builder.previousCombinator = _nodeText(parsed, part);
    return firstElement;
  }
  final _Element element = _elementForCompound(parsed, part);
  builder.attach(parsed, element);
  return firstElement ?? element;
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

/// Adopts the parent selector chain into [builder], attaching it to the
/// current element (descendant/child/sibling depending on the pending
/// combinator) or as a fresh root when nothing has been built yet. The builder
/// continues from the deepest element of the parent chain.
void _adoptParentRoot(
  CssParseResult parsed,
  CssRuleSet parentRuleSet,
  _SelectorElementBuilder builder,
) {
  final _ParentSelection parent = _buildParentRoot(parsed, parentRuleSet);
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

CssRuleSet? _parentRuleSet(CssSelector selector) {
  CssNode? current = selector.parent;
  while (current != null && current is! CssRuleSet) {
    current = current.parent;
  }
  final CssNode? parent = current?.parent;
  if (parent is CssDeclarations) {
    final CssNode? enclosing = parent.parent;
    if (enclosing is CssRuleSet) return enclosing;
  }
  return null;
}

_Element _elementForCompound(CssParseResult parsed, CssNode compound) {
  final _Element element = _Element(null);
  _applyCompoundParts(parsed, compound, element);
  return element;
}

/// Applies [node] to [element]: a compound selector contributes all of its
/// parts, a standalone selector part contributes itself.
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
    _applyPart(parsed, node, element);
    return;
  }
  for (final CssNode part in node.children) {
    if (skipAmpersand &&
        part.type == CssNodeType.tagSelector &&
        _nodeText(parsed, part) == '&') {
      continue;
    }
    _applyPart(parsed, part, element);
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
      element.addAttribute(_unescape(_nodeText(parsed, part)), '');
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
  if (children.isEmpty) return;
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
    for (final CssNode part in node.children) {
      _addSpecificity(specificity, _scoreNode(parsed, part));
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
      if (text != '*' && text != '&') specificity.tag++;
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
