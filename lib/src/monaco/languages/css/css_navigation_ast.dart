// Upstream-shaped navigation AST for the CSS language core.
//
// `vscode-css-languageservice`'s navigation features (`findDefinition`,
// `findReferences`, `findDocumentHighlights`, `prepareRename`, `doRename`)
// walk the parser AST with `getNodeAtOffset`, resolve symbols through
// `cssSymbolScope.Symbols`, then compare candidate nodes by *node type + text*
// (`findDocumentHighlights`) or by resolved *symbol identity*
// (`matchesSymbol`). The port's `css_parser.dart` models an upstream-derived
// but deliberately simpler tree (compound selectors instead of
// Selector/SimpleSelector, terms instead of Expression/BinaryExpression/Term
// chains, no `Identifier` leaves under class/id/element selectors), so the
// navigation features cannot read that AST directly.
//
// This file rebuilds the subset of the upstream node tree the navigation
// features observe: an *upstream-shaped* shadow tree with the upstream
// `NodeType` numbers, offsets and parent links. It is derived from
// `CssParseResult` (positions only) plus a small token-based selector parser
// for functional pseudo-class arguments (`:not(...)`, `:is(...)`,
// `:nth-child(...)`) which the port's parser stores as flat argument terms.
//
// The shapes below were derived from dumps of the real
// `vscode-css-languageservice@6.2.14` AST (`cssNodes.js` node types +
// `cssParser.js` structure), so ranges, wrapper nodes (`SimpleSelector`,
// `Nodelist`, `Expression`→`BinaryExpression`→`Term` chains) and leaves
// (`Identifier`, `NumericValue`, `HexColorValue`, `StringLiteral`, ...) match
// upstream for plain CSS. Constructs the port's parser models differently are
// approximated and documented in `css_navigation.dart`.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'css_parser.dart';
import 'css_scanner.dart';

/// Upstream `NodeType` numbers (`vscode-css-languageservice/parser/cssNodes`).
abstract final class CssNavType {
  static const int undefined = 0;
  static const int identifier = 1;
  static const int stylesheet = 2;
  static const int ruleset = 3;
  static const int selector = 4;
  static const int simpleSelector = 5;
  static const int selectorCombinator = 7;
  static const int selectorCombinatorParent = 8;
  static const int selectorCombinatorSibling = 9;
  static const int selectorCombinatorAllSiblings = 10;
  static const int selectorCombinatorShadowPiercingDescendant = 11;
  static const int page = 12;
  static const int classSelector = 14;
  static const int identifierSelector = 15;
  static const int elementNameSelector = 16;
  static const int pseudoSelector = 17;
  static const int attributeSelector = 18;
  static const int declaration = 19;
  static const int declarations = 20;
  static const int property = 21;
  static const int expression = 22;
  static const int binaryExpression = 23;
  static const int term = 24;
  static const int operator = 25;
  static const int value = 26;
  static const int stringLiteral = 27;
  static const int uriLiteral = 28;
  static const int escapedValue = 29;
  static const int function = 30;
  static const int numericValue = 31;
  static const int hexColorValue = 32;
  static const int ratioValue = 33;
  static const int mixinDeclaration = 34;
  static const int variableDeclaration = 37;
  static const int prio = 38;
  static const int interpolation = 39;
  static const int extendsReference = 41;
  static const int functionDeclaration = 57;
  static const int media = 51;
  static const int keyframe = 52;
  static const int fontFace = 53;
  static const int importRule = 54;
  static const int namespace = 55;
  static const int mediaQuery = 59;
  static const int mediaCondition = 60;
  static const int mediaFeature = 61;
  static const int functionParameter = 62;
  static const int functionArgument = 63;
  static const int keyframeSelector = 64;
  static const int viewport = 65;
  static const int document = 66;
  static const int customPropertyDeclaration = 68;
  static const int customPropertySet = 69;
  static const int gridLine = 74;
  static const int unknownAtRule = 76;
  static const int unicodeRange = 82;
  static const int layer = 83;
  static const int layerNameList = 84;
  static const int layerName = 85;
  static const int propertyAtRule = 86;
  static const int container = 87;
  static const int supports = 71;
  static const int supportsCondition = 72;
}

/// Upstream `ReferenceType` values (`cssNodes.ReferenceType`).
abstract final class CssNavReferenceType {
  static const int mixin = 0;
  static const int rule = 1;
  static const int variable = 2;
  static const int function = 3;
  static const int keyframe = 4;
}

/// One node of the upstream-shaped navigation tree.
class CssNavNode {
  CssNavNode(this.type, this.start, this.end);

  /// Upstream `NodeType` number ([CssNavType]).
  final int type;

  /// UTF-16 offset of the node start (inclusive).
  int start;

  /// UTF-16 offset of the node end (exclusive).
  int end;

  CssNavNode? parent;
  final List<CssNavNode> children = <CssNavNode>[];

  /// Upstream `Identifier.isCustomProperty` / name starts with `--`.
  bool isCustomProperty = false;

  /// Upstream `Identifier.referenceTypes`.
  List<int>? referenceTypes;

  /// For `Keyframe` nodes: the `@keyframes <name>` identifier child.
  CssNavNode? keyframeIdentifier;

  /// For `Function` nodes: the function-name identifier child.
  CssNavNode? functionIdentifier;

  /// For declarations: the `Property` child.
  CssNavNode? propertyChild;

  /// For declarations: the value expression child.
  CssNavNode? valueChild;

  int get length => end - start;

  bool get isIdentifier => type == CssNavType.identifier;

  bool get isVariable => type == CssNavType.variableDeclaration;

  /// Upstream `Node.encloses`.
  bool encloses(CssNavNode candidate) =>
      start <= candidate.start && end >= candidate.end;

  /// Upstream `Node.accept` pre-order walk: [visit] returns whether to
  /// descend into the node's children.
  void walkPruned(bool Function(CssNavNode node) visit) {
    if (!visit(this)) return;
    for (final CssNavNode child in children) {
      child.walkPruned(visit);
    }
  }

  void add(CssNavNode child) {
    child.parent = this;
    children.add(child);
  }

  @override
  String toString() => 'CssNavNode($type@$start..$end)';
}

/// Navigation AST plus the text it was built from.
class CssNavigationAst {
  CssNavigationAst(this.text, this.parseResult);

  /// Builds the shadow tree for [parseResult].
  factory CssNavigationAst.fromParseResult(CssParseResult parseResult) {
    return CssNavigationAst(parseResult.text, parseResult);
  }

  final String text;
  final CssParseResult parseResult;

  CssNavNode? _stylesheet;
  late final List<CssToken> _documentTokens =
      CssScanner(text).tokenize();

  /// The upstream-shaped `Stylesheet` node (`0..text.length`).
  CssNavNode get stylesheet {
    CssNavNode? root = _stylesheet;
    if (root != null) return root;
    final CssNavNode node = CssNavNode(CssNavType.stylesheet, 0, text.length);
    for (final CssNode child in parseResult.stylesheet.children) {
      final CssNavNode? mapped = _topLevel(child);
      if (mapped != null) node.add(mapped);
    }
    // Upstream `finish()` sets the Stylesheet range to the parser's first
    // and last consumed token, so leading comments are excluded and recovery
    // consumption (e.g. after an unknown at-rule) is included.
    final List<CssToken> tokens = <CssToken>[
      for (final CssToken token in parseResult.tokens)
        if (token.type != CssTokenType.eof) token,
    ];
    node.start = tokens.isEmpty ? text.length : tokens.first.start;
    node.end = tokens.isEmpty ? text.length : tokens.last.end;
    _stylesheet = node;
    return node;
  }

  /// Source text of [node] (upstream `Node.getText()`).
  String textOf(CssNavNode node) => slice(node.start, node.end);

  /// Source substring, clamped to the document bounds.
  String slice(int start, int end) {
    final int begin = start.clamp(0, text.length);
    final int finish = end.clamp(begin, text.length);
    return text.substring(begin, finish);
  }

  bool _isWhitespace(int code) =>
      code == 0x20 ||
      code == 0x09 ||
      code == 0x0A ||
      code == 0x0D ||
      code == 0x0C;

  bool _isNameChar(int code) =>
      (code >= 0x61 && code <= 0x7A) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x30 && code <= 0x39) ||
      code == 0x5F ||
      code == 0x2D ||
      code >= 0x80;

  // -------------------------------------------------------------------------
  // Stylesheet / rules.
  // -------------------------------------------------------------------------

  CssNavNode? _topLevel(CssNode node) {
    if (node is CssRuleSet) return _ruleset(node);
    if (node is CssAtRule) return _atRule(node);
    return null;
  }

  CssNavNode _ruleset(CssRuleSet rule) {
    final CssNavNode node = CssNavNode(CssNavType.ruleset, rule.start, rule.end);
    final CssSelectorList? selectors = rule.selectorList;
    if (selectors != null) node.add(_selectorList(selectors));
    final CssDeclarations? declarations = rule.declarations;
    if (declarations != null) node.add(_declarations(declarations));
    return node;
  }

  /// Upstream stores the selector list as a `Nodelist` (type `Undefined`).
  CssNavNode _selectorList(CssSelectorList list) {
    final CssNavNode node = CssNavNode(
      CssNavType.undefined,
      list.start,
      list.end,
    );
    for (final CssSelector selector in list.children.whereType<CssSelector>()) {
      node.add(_selector(selector));
    }
    return node;
  }

  CssNavNode _selector(CssSelector selector) {
    final CssNavNode node = CssNavNode(
      CssNavType.selector,
      selector.start,
      selector.end,
    );
    CssNavNode? segment;
    for (final CssNode child in selector.children) {
      if (child.type == CssNodeType.combinator) {
        node.add(_combinator(child));
        segment = null;
        continue;
      }
      if (child.type == CssNodeType.compoundSelector) {
        final CssNavNode target = CssNavNode(
          CssNavType.simpleSelector,
          child.start,
          child.end,
        );
        node.add(target);
        for (final CssNode part in child.children) {
          _addSelectorPart(target, part);
        }
        segment = target;
        continue;
      }
      if (segment != null && child.start > segment.end) {
        segment = null; // descendant combinator (whitespace only upstream)
      }
      segment ??= _newSegment(node, child);
      _addSelectorPart(segment, child);
    }
    return node;
  }

  CssNavNode _newSegment(CssNavNode parent, CssNode first) {
    final CssNavNode segment = CssNavNode(
      CssNavType.simpleSelector,
      first.start,
      first.end,
    );
    parent.add(segment);
    return segment;
  }

  CssNavNode _combinator(CssNode combinator) {
    final int type = switch (slice(combinator.start, combinator.end)) {
      '>' => CssNavType.selectorCombinatorParent,
      '+' => CssNavType.selectorCombinatorSibling,
      '~' => CssNavType.selectorCombinatorAllSiblings,
      '/' => CssNavType.selectorCombinatorShadowPiercingDescendant,
      _ => CssNavType.selectorCombinator,
    };
    return CssNavNode(type, combinator.start, combinator.end);
  }

  void _addSelectorPart(CssNavNode segment, CssNode part) {
    switch (part.type) {
      case CssNodeType.classSelector:
        final CssNavNode node = CssNavNode(
          CssNavType.classSelector,
          part.start,
          part.end,
        );
        for (final CssNode child in part.children) {
          if (child.type == CssNodeType.tagSelector) {
            node.add(_identifierNode(child.start, child.end));
          }
        }
        segment.add(node);
      case CssNodeType.idSelector:
        // Upstream scans `#name` as one Hash token (no `Identifier` child).
        segment.add(
          CssNavNode(CssNavType.identifierSelector, part.start, part.end),
        );
      case CssNodeType.tagSelector:
        _addTagSelectorPart(segment, part);
      case CssNodeType.pseudoSelector:
        _addPseudoSelector(segment, part);
      case CssNodeType.attributeSelector:
        _addAttributeSelector(segment, part);
      case CssNodeType.preludeTerm:
        segment.add(_identifierNode(part.start, part.end));
      default:
        segment.add(CssNavNode(CssNavType.undefined, part.start, part.end));
    }
  }

  void _addTagSelectorPart(CssNavNode segment, CssNode part) {
    final String partText = slice(part.start, part.end);
    if (partText == '&') {
      // Upstream parses the nesting selector as a `SelectorCombinator`.
      segment.add(
        CssNavNode(CssNavType.selectorCombinator, part.start, part.end),
      );
      return;
    }
    final CssNavNode node = CssNavNode(
      CssNavType.elementNameSelector,
      part.start,
      part.end,
    );
    if (partText != '*') {
      node.add(_identifierNode(part.start, part.end));
    }
    segment.add(node);
  }

  void _addPseudoSelector(CssNavNode segment, CssNode part) {
    final CssNavNode node = CssNavNode(
      CssNavType.pseudoSelector,
      part.start,
      part.end,
    );
    segment.add(node);
    for (final CssNode child in part.children) {
      if (child.type == CssNodeType.tagSelector) {
        node.add(_identifierNode(child.start, child.end));
      } else if (child.type == CssNodeType.arguments) {
        _addPseudoArguments(node, child.start, child.end);
      } else if (child.type == CssNodeType.term) {
        node.add(CssNavNode(CssNavType.undefined, child.start, child.end));
      }
    }
  }

  /// Functional pseudo arguments: upstream first tries a selector list
  /// (`:not(.a, .b)`), then falls back to a binary expression
  /// (`:nth-child(2n + 1)`).
  void _addPseudoArguments(CssNavNode pseudo, int start, int end) {
    final List<CssToken> tokens = _tokensIn(start, end);
    if (tokens.isEmpty) return;
    final CssNavNode? selectors = _selectorsFromTokens(tokens);
    if (selectors != null) {
      pseudo.add(selectors);
      return;
    }
    pseudo.add(_expressionFromTokens(tokens));
  }

  void _addAttributeSelector(CssNavNode segment, CssNode part) {
    final CssNavNode node = CssNavNode(
      CssNavType.attributeSelector,
      part.start,
      part.end,
    );
    segment.add(node);
    final List<CssNode> children = part.children;
    if (children.isEmpty) return;
    final CssNode name = children.first;
    node.add(_identifierNode(name.start, name.end));
    int index = 1;
    int? operatorStart;
    int? operatorEnd;
    while (index < children.length) {
      final CssNode candidate = children[index];
      if (!_isAttributeOperatorPart(slice(candidate.start, candidate.end))) {
        break;
      }
      operatorStart ??= candidate.start;
      operatorEnd = candidate.end;
      index++;
    }
    if (operatorStart != null && operatorEnd != null) {
      // The port's parser drops the `=` of `~=`, `|=`, `^=`, `$=`, `*=`.
      if (index < children.length) {
        final String gap = slice(operatorEnd, children[index].start);
        final int equalsIndex = gap.indexOf('=');
        if (equalsIndex >= 0) {
          operatorEnd = operatorEnd + equalsIndex + 1;
        }
      }
      node.add(
        CssNavNode(CssNavType.operator, operatorStart, operatorEnd),
      );
    }
    if (index < children.length) {
      final CssNode value = children[index];
      final CssNavNode binary = CssNavNode(
        CssNavType.binaryExpression,
        value.start,
        value.end,
      );
      node.add(binary);
      final CssNavNode term = CssNavNode(CssNavType.term, value.start, value.end);
      binary.add(term);
      final String valueText = slice(value.start, value.end);
      if (valueText.startsWith('"') || valueText.startsWith("'")) {
        term.add(CssNavNode(CssNavType.stringLiteral, value.start, value.end));
      } else if (RegExp(r'^[-+]?[\d.]').hasMatch(valueText)) {
        term.add(CssNavNode(CssNavType.numericValue, value.start, value.end));
      } else {
        term.add(_identifierNode(value.start, value.end));
      }
    }
  }

  // -------------------------------------------------------------------------
  // Declarations and values.
  // -------------------------------------------------------------------------

  CssNavNode _declarations(CssDeclarations declarations) {
    final CssNavNode node = CssNavNode(
      CssNavType.declarations,
      declarations.start,
      declarations.end,
    );
    for (final CssNode child in declarations.children) {
      if (child is CssDeclaration) {
        node.add(_declaration(child));
      } else if (child is CssRuleSet) {
        node.add(_ruleset(child));
      } else if (child is CssKeyframeRule) {
        node.add(_keyframeRule(child));
      } else if (child is CssAtRule) {
        node.add(_atRule(child));
      }
    }
    return node;
  }

  CssNavNode _declaration(CssDeclaration declaration) {
    final String propertyName = _propertyName(declaration);
    final bool isCustom = propertyName.startsWith('--');
    final CssNavNode node = CssNavNode(
      isCustom
          ? CssNavType.customPropertyDeclaration
          : CssNavType.declaration,
      declaration.start,
      declaration.end,
    );
    final CssNavNode property = CssNavNode(
      CssNavType.property,
      declaration.property.start,
      declaration.property.end,
    );
    property.add(
      _identifierNode(
        declaration.property.start,
        declaration.property.end,
        customProperty: isCustom,
      ),
    );
    node.add(property);
    node.propertyChild = property;
    final CssValueExpression? value = declaration.value;
    if (value != null) {
      final CssNavNode expression = _expression(value);
      node.add(expression);
      node.valueChild = expression;
    }
    final CssPriority? priority = declaration.priority;
    if (priority != null) {
      node.add(CssNavNode(CssNavType.prio, priority.start, priority.end));
    }
    return node;
  }

  String _propertyName(CssDeclaration declaration) {
    // Upstream `Property.getName()` trims trailing `_`/`+` (SCSS hack).
    return declaration.property.name.replaceFirst(RegExp(r'[_\+]+$'), '');
  }

  CssNavNode _identifierNode(
    int start,
    int end, {
    bool? customProperty,
  }) {
    final CssNavNode node = CssNavNode(CssNavType.identifier, start, end);
    node.isCustomProperty =
        customProperty ?? slice(start, end).startsWith('--');
    return node;
  }

  CssNavNode _expression(CssValueExpression value) {
    final CssNavNode node = CssNavNode(
      CssNavType.expression,
      value.start,
      value.end,
    );
    for (final List<CssNode> group in _operatorGroups(
      _commaSegments(<CssNode>[...value.children], includeValueSeparators: true),
    )) {
      node.add(_binaryExpression(group));
    }
    return node;
  }

  CssNavNode _termForNode(CssNode node) {
    final CssNavNode term = CssNavNode(CssNavType.term, node.start, node.end);
    if (node is CssTerm) {
      _addTermLeaf(term, node);
    } else if (node is CssFunction) {
      term.add(_function(node));
    } else {
      term.add(CssNavNode(CssNavType.undefined, node.start, node.end));
    }
    return term;
  }

  void _addTermLeaf(CssNavNode term, CssTerm cssTerm) {
    final String leafText = slice(cssTerm.start, cssTerm.end);
    switch (cssTerm.kind) {
      case CssTermKind.identifier:
        term.add(_identifierNode(cssTerm.start, cssTerm.end));
      case CssTermKind.string:
        term.add(
          CssNavNode(CssNavType.stringLiteral, cssTerm.start, cssTerm.end),
        );
      case CssTermKind.hash:
        term.add(
          CssNavNode(CssNavType.hexColorValue, cssTerm.start, cssTerm.end),
        );
      case CssTermKind.number:
        // Upstream scans a sign as a unary operator node, the number without.
        if (leafText.startsWith('-') || leafText.startsWith('+')) {
          term.add(
            CssNavNode(
              CssNavType.undefined,
              cssTerm.start,
              cssTerm.start + 1,
            ),
          );
          term.add(
            CssNavNode(
              CssNavType.numericValue,
              cssTerm.start + 1,
              cssTerm.end,
            ),
          );
        } else {
          term.add(
            CssNavNode(CssNavType.numericValue, cssTerm.start, cssTerm.end),
          );
        }
      case CssTermKind.other:
        if (_isOperatorText(leafText)) {
          term.add(
            CssNavNode(CssNavType.operator, cssTerm.start, cssTerm.end),
          );
        } else {
          term.add(CssNavNode(CssNavType.undefined, cssTerm.start, cssTerm.end));
        }
    }
  }

  /// Function nodes (`Function` / `URILiteral`) with upstream argument shape.
  CssNavNode _function(CssFunction function) {
    final String name = slice(function.start, function.nameEnd);
    if (function.name.isEmpty) {
      // A bare parenthesized group: upstream `_parseOperation` wraps it in an
      // `Undefined` node whose child is an `Expression`.
      final CssNavNode node = CssNavNode(
        CssNavType.undefined,
        function.start,
        function.end,
      );
      final int innerStart = _trimStart(function.start + 1, function.end - 1);
      final int innerEnd = _trimEnd(function.start + 1, function.end - 1);
      if (innerStart < innerEnd) {
        final CssNavNode expression = CssNavNode(
          CssNavType.expression,
          innerStart,
          innerEnd,
        );
        node.add(expression);
        final List<CssNode> items = _itemsFromRange(innerStart, innerEnd);
        for (final List<CssNode> group in _operatorGroups(
          _commaSegments(items, includeValueSeparators: true),
        )) {
          expression.add(_binaryExpression(group));
        }
      }
      return node;
    }
    final bool isUrl = RegExp(
      r'^url(-prefix)?$',
      caseSensitive: false,
    ).hasMatch(name);
    if (isUrl) {
      final CssNavNode node = CssNavNode(
        CssNavType.uriLiteral,
        function.start,
        function.end,
      );
      final CssArguments? arguments = function.arguments;
      if (arguments != null && arguments.start < arguments.end) {
        final int innerStart = _trimStart(arguments.start, arguments.end);
        final int innerEnd = _trimEnd(arguments.start, arguments.end);
        if (innerStart < innerEnd) {
          node.add(CssNavNode(CssNavType.undefined, innerStart, innerEnd));
        }
      }
      return node;
    }
    final CssNavNode node = CssNavNode(
      CssNavType.function,
      function.start,
      function.end,
    );
    final CssNavNode identifier = _identifierNode(
      function.start,
      function.nameEnd,
    );
    identifier.referenceTypes = <int>[CssNavReferenceType.function];
    node.add(identifier);
    node.functionIdentifier = identifier;
    final CssArguments? arguments = function.arguments;
    if (arguments != null && arguments.children.isNotEmpty) {
      final List<List<CssNode>> segments = _commaSegments(
        <CssNode>[...arguments.children],
        includeValueSeparators: false,
      );
      if (segments.isNotEmpty) {
        final CssNavNode argsNode = CssNavNode(
          CssNavType.undefined,
          segments.first.first.start,
          segments.last.last.end,
        );
        node.add(argsNode);
        for (final List<CssNode> segment in segments) {
          final CssNavNode argument = CssNavNode(
            CssNavType.functionArgument,
            segment.first.start,
            segment.last.end,
          );
          argsNode.add(argument);
          final CssNavNode expression = CssNavNode(
            CssNavType.expression,
            segment.first.start,
            segment.last.end,
          );
          argument.add(expression);
          for (final List<CssNode> group in _operatorGroups(<List<CssNode>>[
            segment,
          ])) {
            expression.add(_binaryExpression(group));
          }
        }
      }
    }
    return node;
  }

  int _trimStart(int start, int end) {
    int index = start;
    while (index < end && _isWhitespace(text.codeUnitAt(index))) {
      index++;
    }
    return index;
  }

  int _trimEnd(int start, int end) {
    int index = end;
    while (index > start && _isWhitespace(text.codeUnitAt(index - 1))) {
      index--;
    }
    return index;
  }

  // -------------------------------------------------------------------------
  // Value grouping (comma segments, operator chains).
  // -------------------------------------------------------------------------

  bool _isCommaTerm(CssNode node, String nodeText) =>
      node is CssTerm && node.kind == CssTermKind.other && nodeText == ',';

  bool _isOperatorNode(CssNode node) =>
      node is CssTerm &&
      node.kind == CssTermKind.other &&
      _isOperatorText(slice(node.start, node.end));

  /// Single selector-attribute operator pieces (`~=`, `|=`, `^=`, `$=`, `*=`).
  bool _isAttributeOperatorPart(String value) {
    switch (value) {
      case r'~':
      case r'|':
      case r'^':
      case r'$':
      case r'*':
      case r'=':
        return true;
    }
    return false;
  }

  bool _isOperatorText(String value) {
    switch (value) {
      case '/':
      case '*':
      case '+':
      case '-':
      case '=':
      case '~=':
      case '|=':
      case '^=':
      case '*=':
      case '\$=':
        return true;
    }
    return false;
  }

  /// Splits [items] into comma separated segments.
  ///
  /// [includeValueSeparators]: value-level items contain explicit comma terms;
  /// function arguments instead drop the commas, so their separation is
  /// detected from the source gap between items.
  List<List<CssNode>> _commaSegments(
    List<CssNode> items, {
    required bool includeValueSeparators,
  }) {
    final List<List<CssNode>> segments = <List<CssNode>>[];
    List<CssNode>? current;
    int previousEnd = -1;
    for (final CssNode item in items) {
      bool separator = false;
      if (includeValueSeparators && _isCommaTerm(item, slice(item.start, item.end))) {
        separator = true;
      } else if (previousEnd >= 0 && slice(previousEnd, item.start).contains(',')) {
        separator = true;
      }
      if (separator) {
        current = null;
        previousEnd = -1;
        if (includeValueSeparators && _isCommaTerm(item, slice(item.start, item.end))) {
          previousEnd = item.end;
          continue;
        }
      }
      if (current == null) {
        current = <CssNode>[item];
        segments.add(current);
      } else {
        current.add(item);
      }
      previousEnd = item.end;
    }
    return segments;
  }

  /// Splits comma segments into operator-connected term groups.
  ///
  /// Operators dropped by the port parser (e.g. inside `calc(100% - 10px)`)
  /// are recovered from the source gap, so the resulting `BinaryExpression`
  /// children match upstream (`Term`, `Operator`, `Term`).
  List<List<CssNode>> _operatorGroups(List<List<CssNode>> segments) {
    final List<List<CssNode>> groups = <List<CssNode>>[];
    for (final List<CssNode> segment in segments) {
      List<CssNode>? current;
      int previousEnd = -1;
      bool previousWasOperator = false;
      for (final CssNode item in segment) {
        if (_isOperatorNode(item)) {
          current ??= _newGroup(groups);
          current.add(item);
          previousEnd = item.end;
          previousWasOperator = true;
          continue;
        }
        bool split = false;
        if (previousEnd >= 0) {
          final String gap = slice(previousEnd, item.start);
          final String trimmed = gap.trim();
          if (trimmed.isNotEmpty && _isOperatorText(trimmed)) {
            final int operatorStart = previousEnd + gap.indexOf(trimmed);
            final CssTerm operator = CssTerm(
              start: operatorStart,
              end: operatorStart + trimmed.length,
              value: trimmed,
              kind: CssTermKind.other,
            );
            current ??= _newGroup(groups);
            current.add(operator);
            previousWasOperator = true;
          } else if (trimmed.isNotEmpty) {
            split = true;
          } else if (!previousWasOperator) {
            split = true;
          }
        }
        // A signed number after an expression is an operator plus a term
        // upstream (`calc(1-2)` scans `-` as a delimiter).
        final String itemText = slice(item.start, item.end);
        final bool signedNumber =
            item is CssTerm &&
            item.kind == CssTermKind.number &&
            (itemText.startsWith('-') || itemText.startsWith('+'));
        if (signedNumber && current != null && !previousWasOperator) {
          final CssTerm operator = CssTerm(
            start: item.start,
            end: item.start + 1,
            value: itemText.substring(0, 1),
            kind: CssTermKind.other,
          );
          current.add(operator);
          current.add(
            CssTerm(
              start: item.start + 1,
              end: item.end,
              value: itemText.substring(1),
              kind: CssTermKind.number,
            ),
          );
          previousEnd = item.end;
          previousWasOperator = false;
          continue;
        }
        if (split) current = null;
        current ??= _newGroup(groups);
        current.add(item);
        previousEnd = item.end;
        previousWasOperator = false;
      }
    }
    return groups;
  }

  List<CssNode> _newGroup(List<List<CssNode>> groups) {
    final List<CssNode> group = <CssNode>[];
    groups.add(group);
    return group;
  }

  CssNavNode _binaryExpression(List<CssNode> group) {
    if (group.length == 1) {
      final CssNavNode binary = CssNavNode(
        CssNavType.binaryExpression,
        group.first.start,
        group.first.end,
      );
      binary.add(_termForNode(group.first));
      return binary;
    }
    final List<CssNode> terms = <CssNode>[];
    final List<CssNode> operators = <CssNode>[];
    for (final CssNode item in group) {
      if (_isOperatorNode(item)) {
        operators.add(item);
      } else {
        terms.add(item);
      }
    }
    if (operators.length <= 1) {
      final CssNavNode binary = CssNavNode(
        CssNavType.binaryExpression,
        group.first.start,
        group.last.end,
      );
      for (final CssNode item in group) {
        if (_isOperatorNode(item)) {
          binary.add(CssNavNode(CssNavType.operator, item.start, item.end));
        } else {
          binary.add(_termForNode(item));
        }
      }
      return binary;
    }
    // Upstream chains left-associatively: B2(left=B1, op2, term3).
    CssNavNode? chain;
    int leftStart = group.first.start;
    for (int i = 0; i < operators.length; i++) {
      final CssNavNode binary = CssNavNode(
        CssNavType.binaryExpression,
        leftStart,
        terms[i + 1].end,
      );
      if (chain != null) {
        binary.add(chain);
      } else {
        binary.add(_termForNode(terms[i]));
      }
      binary.add(
        CssNavNode(CssNavType.operator, operators[i].start, operators[i].end),
      );
      binary.add(_termForNode(terms[i + 1]));
      chain = binary;
    }
    return chain!;
  }

  // -------------------------------------------------------------------------
  // Keyframes.
  // -------------------------------------------------------------------------

  CssNavNode _keyframeRule(CssKeyframeRule rule) {
    final CssNavNode node = CssNavNode(
      CssNavType.keyframeSelector,
      rule.start,
      rule.end,
    );
    for (final CssNode child in rule.children) {
      if (child.type != CssNodeType.term) continue;
      final String childText = slice(child.start, child.end);
      if (RegExp(r'^(from|to)$', caseSensitive: false).hasMatch(childText)) {
        node.add(_identifierNode(child.start, child.end));
      }
    }
    final CssDeclarations? declarations = rule.declarations;
    if (declarations != null) node.add(_declarations(declarations));
    return node;
  }

  // -------------------------------------------------------------------------
  // At-rules.
  // -------------------------------------------------------------------------

  CssNavNode _atRule(CssAtRule atRule) {
    switch (atRule.kind) {
      case CssAtRuleKind.media:
        return _media(atRule);
      case CssAtRuleKind.supports:
        return _supports(atRule);
      case CssAtRuleKind.keyframes:
        return _keyframes(atRule);
      case CssAtRuleKind.fontFace:
        return _bodyAtRule(atRule, CssNavType.fontFace);
      case CssAtRuleKind.importRule:
        return _import(atRule);
      case CssAtRuleKind.page:
        return _page(atRule);
      case CssAtRuleKind.layer:
        return _layer(atRule);
      case CssAtRuleKind.container:
        return _container(atRule);
      case CssAtRuleKind.viewport:
        return _bodyAtRule(atRule, CssNavType.viewport);
      case CssAtRuleKind.document:
        // Upstream only recognizes `@-moz-document`; plain `@document`
        // becomes an `UnknownAtRule` keyword node.
        return _unknownAtRule(atRule);
      case CssAtRuleKind.property:
        return _propertyAtRule(atRule);
      case CssAtRuleKind.namespace:
        return _namespace(atRule);
      case CssAtRuleKind.charset:
        // Upstream `_parseCharset` creates a plain `Node` (type `Undefined`).
        return CssNavNode(CssNavType.undefined, atRule.start, atRule.end);
      case CssAtRuleKind.unknown:
        return _unknownAtRule(atRule);
      default:
        return _bodyAtRule(atRule, CssNavType.namespace);
    }
  }

  CssNavNode _propertyAtRule(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.propertyAtRule,
      atRule.start,
      atRule.end,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null) {
      for (final CssNode child in prelude.children) {
        if (child is CssTerm && child.kind == CssTermKind.identifier) {
          node.add(_identifierNode(child.start, child.end));
          break;
        }
      }
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _namespace(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.namespace,
      atRule.start,
      atRule.end,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null) {
      final List<CssNode> terms = prelude.children;
      if (terms.isNotEmpty && terms.first is CssTerm) {
        final CssTerm first = terms.first as CssTerm;
        final String firstText = slice(first.start, first.end);
        if (first.kind == CssTermKind.identifier) {
          node.add(_identifierNode(first.start, first.end));
        }
        if (firstText.toLowerCase() == 'url' || terms.length > 1) {
          final _UrlLiteral? url = _urlLiteralIn(prelude.start, prelude.end);
          if (url != null) node.add(url.node);
        }
      }
    }
    return node;
  }

  CssNavNode _bodyAtRule(CssAtRule atRule, int type) {
    final CssNavNode node = CssNavNode(type, atRule.start, atRule.end);
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _keyframes(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.keyframe,
      atRule.start,
      atRule.end,
    );
    final CssNode? identifier = atRule.keyframeIdentifier;
    if (identifier != null) {
      final CssNavNode nameNode = _identifierNode(
        identifier.start,
        identifier.end,
      );
      nameNode.referenceTypes = <int>[CssNavReferenceType.keyframe];
      node.add(nameNode);
      node.keyframeIdentifier = nameNode;
    }
    // The at-keyword is a child node too (upstream keeps it after the
    // identifier).
    node.add(
      CssNavNode(CssNavType.undefined, atRule.start, _atKeywordEnd(atRule.start)),
    );
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  int _atKeywordEnd(int start) {
    int index = start + 1;
    while (index < text.length && _isNameChar(text.codeUnitAt(index))) {
      index++;
    }
    return index;
  }

  CssNavNode _media(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.media,
      atRule.start,
      atRule.end,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null &&
        prelude.type == CssNodeType.mediaQueryList &&
        prelude.children.isNotEmpty) {
      final CssNavNode medialist = CssNavNode(
        CssNavType.undefined,
        prelude.start,
        prelude.end,
      );
      node.add(medialist);
      for (final CssNode query in prelude.children) {
        if (query.type == CssNodeType.mediaQuery) {
          medialist.add(_mediaQuery(query));
        }
      }
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _mediaQuery(CssNode query) {
    final CssNavNode node = CssNavNode(
      CssNavType.mediaQuery,
      query.start,
      query.end,
    );
    final List<CssNode> features = <CssNode>[];
    for (final CssNode child in query.children) {
      if (child.type == CssNodeType.mediaFeature) {
        features.add(child);
        continue;
      }
      if (child is CssTerm && child.kind == CssTermKind.identifier) {
        if (_isMediaKeyword(slice(child.start, child.end))) continue;
        node.add(_identifierNode(child.start, child.end));
        continue;
      }
      if (child.type == CssNodeType.term) {
        node.add(_termForNode(child));
      }
    }
    if (features.isNotEmpty) {
      final CssNavNode condition = CssNavNode(
        CssNavType.mediaCondition,
        features.first.start,
        features.last.end,
      );
      node.add(condition);
      for (final CssNode feature in features) {
        condition.add(_mediaFeature(feature));
      }
    }
    return node;
  }

  bool _isMediaKeyword(String value) {
    final String lower = value.toLowerCase();
    return lower == 'and' || lower == 'or' || lower == 'not' || lower == 'only';
  }

  CssNavNode _mediaFeature(CssNode feature) {
    final CssDeclaration? declaration = _firstDeclaration(feature);
    final CssNavNode node = CssNavNode(
      CssNavType.mediaFeature,
      declaration?.start ?? feature.start + 1,
      declaration?.end ?? (feature.end - 1),
    );
    if (declaration != null) {
      node.add(
        _identifierNode(
          declaration.property.start,
          declaration.property.end,
        ),
      );
      final CssValueExpression? value = declaration.value;
      if (value != null) _addPreludeValueLeaves(node, value.children);
      return node;
    }
    _addPreludeValueLeaves(node, feature.children);
    return node;
  }

  void _addPreludeValueLeaves(CssNavNode parent, List<CssNode> children) {
    for (final CssNode child in children) {
      if (child is CssTerm) {
        switch (child.kind) {
          case CssTermKind.identifier:
            parent.add(_identifierNode(child.start, child.end));
          case CssTermKind.number:
            parent.add(
              CssNavNode(CssNavType.numericValue, child.start, child.end),
            );
          default:
            parent.add(CssNavNode(CssNavType.undefined, child.start, child.end));
        }
      }
    }
  }

  CssDeclaration? _firstDeclaration(CssNode node) {
    for (final CssNode child in node.children) {
      if (child is CssDeclaration) return child;
    }
    return null;
  }

  CssNavNode _supports(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.supports,
      atRule.start,
      atRule.end,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null && prelude.children.isNotEmpty) {
      final CssNavNode condition = CssNavNode(
        CssNavType.supportsCondition,
        prelude.start,
        prelude.end,
      );
      node.add(condition);
      for (final CssNode child in prelude.children) {
        if (child.type != CssNodeType.mediaFeature) continue;
        final CssNavNode group = CssNavNode(
          CssNavType.supportsCondition,
          child.start,
          child.end,
        );
        condition.add(group);
        final String inner = slice(child.start + 1, child.end - 1).trimLeft();
        if (inner.startsWith('not') || inner.startsWith('(')) {
          // Upstream does not attach children to nested `not (...)` groups.
          continue;
        }
        final CssDeclaration? declaration = _firstDeclaration(child);
        if (declaration != null) group.add(_declaration(declaration));
      }
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _page(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.page,
      atRule.start,
      atRule.end,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null && prelude.children.isNotEmpty) {
      final CssNavNode preludeNode = CssNavNode(
        CssNavType.undefined,
        prelude.start,
        prelude.end,
      );
      node.add(preludeNode);
      for (final CssNode child in prelude.children) {
        if (child is CssTerm && child.kind == CssTermKind.identifier) {
          preludeNode.add(_identifierNode(child.start, child.end));
        }
      }
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _layer(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.layer,
      atRule.start,
      atRule.end,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null && prelude.children.isNotEmpty) {
      final CssNavNode list = CssNavNode(
        CssNavType.layerNameList,
        prelude.start,
        prelude.end,
      );
      node.add(list);
      for (final CssNode child in prelude.children) {
        if (child is CssTerm && child.kind == CssTermKind.identifier) {
          final CssNavNode name = CssNavNode(
            CssNavType.layerName,
            child.start,
            child.end,
          );
          name.add(_identifierNode(child.start, child.end));
          list.add(name);
        }
      }
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _container(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.container,
      atRule.start,
      atRule.end,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null) {
      final int parenStart = prelude.start;
      final int parenOpen = text.indexOf('(', parenStart);
      int parenClose = -1;
      if (parenOpen >= 0 && parenOpen < prelude.end) {
        int depth = 0;
        for (int i = parenOpen; i < prelude.end; i++) {
          final int code = text.codeUnitAt(i);
          if (code == 0x28) depth++;
          if (code == 0x29) {
            depth--;
            if (depth == 0) {
              parenClose = i + 1;
              break;
            }
          }
        }
      }
      if (parenClose > 0) {
        final CssNavNode group = CssNavNode(
          CssNavType.undefined,
          parenOpen,
          parenClose,
        );
        node.add(group);
        final CssNavNode inner = CssNavNode(
          CssNavType.undefined,
          parenOpen,
          parenClose,
        );
        group.add(inner);
        inner.add(_mediaFeatureFromTokens(parenOpen + 1, parenClose - 1));
      }
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _import(CssAtRule atRule) {
    final int semicolon = atRule.semicolonOffset ?? atRule.end;
    final CssNavNode node = CssNavNode(
      CssNavType.importRule,
      atRule.start,
      semicolon,
    );
    final CssNode? prelude = atRule.prelude;
    if (prelude != null && prelude.children.isNotEmpty) {
      final CssNode first = prelude.children.first;
      if (first is CssFunction) {
        node.add(_function(first));
      } else if (first is CssTerm &&
          first.kind == CssTermKind.identifier &&
          slice(first.start, first.end).toLowerCase() == 'url') {
        final _UrlLiteral? url = _urlLiteralIn(prelude.start, prelude.end);
        if (url != null) {
          node.add(url.node);
          if (url.end < prelude.end) {
            final List<CssNode> terms = _termsIn(url.end, prelude.end);
            if (terms.isNotEmpty) {
              final CssNavNode medialist = CssNavNode(
                CssNavType.undefined,
                terms.first.start,
                terms.last.end,
              );
              node.add(medialist);
              medialist.add(_mediaQueryFromTerms(terms));
            }
          }
          return node;
        }
        node.add(
          CssNavNode(CssNavType.stringLiteral, first.start, first.end),
        );
      } else if (first is CssTerm && first.kind == CssTermKind.string) {
        node.add(
          CssNavNode(CssNavType.stringLiteral, first.start, first.end),
        );
      }
      final List<CssNode> rest = prelude.children.skip(1).toList();
      if (rest.isNotEmpty) {
        final CssNavNode medialist = CssNavNode(
          CssNavType.undefined,
          rest.first.start,
          rest.last.end,
        );
        node.add(medialist);
        medialist.add(_mediaQueryFromTerms(rest));
      }
    }
    return node;
  }

  /// Builds a `MediaFeature` from a parenthesized feature range
  /// (`(min-width: 10px)` inside `@container`/`@media` preludes).
  CssNavNode _mediaFeatureFromTokens(int start, int end) {
    final List<CssToken> tokens = _tokensIn(start, end);
    final int colonIndex = tokens.indexWhere(
      (CssToken token) => token.type == CssTokenType.colon,
    );
    if (colonIndex > 0) {
      final CssToken name = tokens.first;
      final List<CssToken> valueTokens = tokens.sublist(colonIndex + 1);
      if (name.type == CssTokenType.ident && valueTokens.isNotEmpty) {
        final CssNavNode feature = CssNavNode(
          CssNavType.mediaFeature,
          name.start,
          valueTokens.last.end,
        );
        feature.add(_identifierNode(name.start, name.end));
        for (final CssToken token in valueTokens) {
          if (token.type == CssTokenType.ident) {
            feature.add(_identifierNode(token.start, token.end));
          } else if (token.type == CssTokenType.number) {
            feature.add(
              CssNavNode(CssNavType.numericValue, token.start, token.end),
            );
          }
        }
        return feature;
      }
    }
    // Range/boolean syntax: only the leaf tokens.
    final CssNavNode feature = CssNavNode(CssNavType.mediaFeature, start, end);
    for (final CssToken token in tokens) {
      if (token.type == CssTokenType.ident) {
        feature.add(_identifierNode(token.start, token.end));
      } else if (token.type == CssTokenType.number) {
        feature.add(
          CssNavNode(CssNavType.numericValue, token.start, token.end),
        );
      }
    }
    return feature;
  }

  /// Rebuilds value items from a raw source range (bare paren groups).
  List<CssNode> _itemsFromRange(int start, int end) {
    final List<CssNode> items = <CssNode>[];
    final List<CssToken> tokens = _tokensIn(start, end);
    int index = 0;
    while (index < tokens.length) {
      final CssToken token = tokens[index];
      if (token.type == CssTokenType.ident &&
          index + 1 < tokens.length &&
          tokens[index + 1].type == CssTokenType.parenL) {
        // Nested function: extend to the matching `)`.
        int depth = 0;
        int close = -1;
        for (int i = index + 1; i < tokens.length; i++) {
          if (tokens[i].type == CssTokenType.parenL) depth++;
          if (tokens[i].type == CssTokenType.parenR) {
            depth--;
            if (depth == 0) {
              close = i;
              break;
            }
          }
        }
        if (close > 0) {
          final CssFunction function = CssFunction(
            start: tokens[index].start,
            end: tokens[close].end,
            name: token.text,
            nameEnd: token.end,
          );
          items.add(function);
          index = close + 1;
          continue;
        }
      }
      switch (token.type) {
        case CssTokenType.ident:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.identifier,
            ),
          );
        case CssTokenType.number:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.number,
            ),
          );
        case CssTokenType.string:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.string,
            ),
          );
        case CssTokenType.hash:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.hash,
            ),
          );
        case CssTokenType.percent:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.other,
            ),
          );
        default:
          if (token.type == CssTokenType.slash ||
              token.type == CssTokenType.combinator ||
              token.type == CssTokenType.equals ||
              token.type == CssTokenType.comma) {
            items.add(
              CssTerm(
                start: token.start,
                end: token.end,
                value: token.text,
                kind: CssTermKind.other,
              ),
            );
          }
      }
      index++;
    }
    return items;
  }

  CssNavNode _mediaQueryFromTerms(List<CssNode> terms) {
    final CssNavNode query = CssNavNode(
      CssNavType.mediaQuery,
      terms.first.start,
      terms.last.end,
    );
    for (final CssNode term in terms) {
      if (term is CssTerm &&
          term.kind == CssTermKind.identifier &&
          !_isMediaKeyword(slice(term.start, term.end))) {
        query.add(_identifierNode(term.start, term.end));
      }
    }
    return query;
  }

  /// `url(...)` inside a generic at-rule prelude (upstream `URILiteral`).
  _UrlLiteral? _urlLiteralIn(int start, int end) {
    final String preludeText = slice(start, end);
    final int urlIndex = preludeText.toLowerCase().indexOf('url(');
    if (urlIndex < 0) return null;
    final int parenIndex = start + urlIndex + 3;
    int depth = 0;
    int close = -1;
    for (int i = parenIndex; i < end; i++) {
      if (text.codeUnitAt(i) == 0x28) depth++;
      if (text.codeUnitAt(i) == 0x29) {
        depth--;
        if (depth == 0) {
          close = i;
          break;
        }
      }
    }
    if (close < 0) return null;
    final CssNavNode node = CssNavNode(
      CssNavType.uriLiteral,
      start + urlIndex,
      close + 1,
    );
    final int innerStart = _trimStart(parenIndex + 1, close);
    final int innerEnd = _trimEnd(parenIndex + 1, close);
    if (innerStart < innerEnd) {
      node.add(CssNavNode(CssNavType.undefined, innerStart, innerEnd));
    }
    return _UrlLiteral(node, close + 1);
  }

  List<CssNode> _termsIn(int start, int end) {
    final List<CssNode> terms = <CssNode>[];
    for (final CssToken token in _tokensIn(start, end)) {
      if (token.type == CssTokenType.ident) {
        terms.add(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.identifier,
          ),
        );
      }
    }
    return terms;
  }

  CssNavNode _unknownAtRule(CssAtRule atRule) {
    final int keywordEnd = _atKeywordEnd(atRule.start);
    final CssNavNode node = CssNavNode(
      CssNavType.unknownAtRule,
      atRule.start,
      keywordEnd,
    );
    node.add(CssNavNode(CssNavType.undefined, atRule.start, keywordEnd));
    return node;
  }

  // -------------------------------------------------------------------------
  // Token helpers (functional pseudo-class arguments).
  // -------------------------------------------------------------------------

  List<CssToken> _tokensIn(int start, int end) {
    final List<CssToken> tokens = <CssToken>[];
    for (final CssToken token in _documentTokens) {
      if (token.start >= end) break;
      if (token.end <= start) continue;
      tokens.add(
        CssToken(
          type: token.type,
          start: token.start,
          end: token.end,
          text: token.text,
          leadingWhitespace: token.leadingWhitespace,
        ),
      );
    }
    return tokens;
  }

  List<CssToken> _tokensBetween(List<CssToken> tokens, int start, int end) {
    final List<CssToken> result = <CssToken>[];
    for (int i = start; i < end; i++) {
      result.add(tokens[i]);
    }
    return result;
  }

  /// Tries to parse [tokens] as an upstream nested selector list.
  CssNavNode? _selectorsFromTokens(List<CssToken> tokens) {
    final List<CssNavNode> selectors = <CssNavNode>[];
    int index = 0;
    while (true) {
      final _SelectorParse? parsed = _selectorFromTokens(tokens, index);
      if (parsed == null) return null;
      selectors.add(parsed.selector);
      index = parsed.next;
      if (index >= tokens.length) break;
      if (tokens[index].type != CssTokenType.comma) return null;
      index++;
    }
    final CssNavNode wrapper = CssNavNode(
      CssNavType.undefined,
      selectors.first.start,
      selectors.last.end,
    );
    for (final CssNavNode selector in selectors) {
      wrapper.add(selector);
    }
    return wrapper;
  }

  _SelectorParse? _selectorFromTokens(List<CssToken> tokens, int index) {
    final CssNavNode selector = CssNavNode(CssNavType.selector, -1, -1);
    CssNavNode? segment;
    int i = index;
    if (i < tokens.length && tokens[i].type == CssTokenType.combinator) {
      selector.add(_tokenCombinator(tokens[i]));
      i++;
    }
    bool hasContent = false;
    while (i < tokens.length) {
      final CssToken token = tokens[i];
      if (token.type == CssTokenType.comma ||
          token.type == CssTokenType.parenR) {
        break;
      }
      if (token.type == CssTokenType.combinator) {
        selector.add(_tokenCombinator(token));
        segment = null;
        i++;
        continue;
      }
      final _PartParse? part = _selectorPartFromTokens(tokens, i);
      if (part == null) return null;
      i = part.next;
      hasContent = true;
      if (segment == null || token.leadingWhitespace) {
        segment = CssNavNode(CssNavType.simpleSelector, part.node.start, part.node.end);
        selector.add(segment);
      }
      segment.end = part.node.end;
      segment.add(part.node);
    }
    if (!hasContent) return null;
    selector.start = selector.children.first.start;
    selector.end = selector.children.last.end;
    return _SelectorParse(selector, i);
  }

  CssNavNode _tokenCombinator(CssToken token) {
    final int type = switch (token.text) {
      '>' => CssNavType.selectorCombinatorParent,
      '+' => CssNavType.selectorCombinatorSibling,
      '~' => CssNavType.selectorCombinatorAllSiblings,
      _ => CssNavType.selectorCombinator,
    };
    return CssNavNode(type, token.start, token.end);
  }

  _PartParse? _selectorPartFromTokens(List<CssToken> tokens, int index) {
    final CssToken token = tokens[index];
    switch (token.type) {
      case CssTokenType.dot:
        if (index + 1 < tokens.length &&
            tokens[index + 1].type == CssTokenType.ident) {
          final CssToken name = tokens[index + 1];
          final CssNavNode node = CssNavNode(
            CssNavType.classSelector,
            token.start,
            name.end,
          );
          node.add(_identifierNode(name.start, name.end));
          return _PartParse(node, index + 2);
        }
        return _PartParse(
          CssNavNode(CssNavType.classSelector, token.start, token.end),
          index + 1,
        );
      case CssTokenType.hash:
        return _PartParse(
          CssNavNode(CssNavType.identifierSelector, token.start, token.end),
          index + 1,
        );
      case CssTokenType.ident:
        final CssNavNode node = CssNavNode(
          CssNavType.elementNameSelector,
          token.start,
          token.end,
        );
        node.add(_identifierNode(token.start, token.end));
        return _PartParse(node, index + 1);
      case CssTokenType.star:
        return _PartParse(
          CssNavNode(CssNavType.elementNameSelector, token.start, token.end),
          index + 1,
        );
      case CssTokenType.ampersand:
        return _PartParse(
          CssNavNode(CssNavType.selectorCombinator, token.start, token.end),
          index + 1,
        );
      case CssTokenType.colon:
        return _pseudoFromTokens(tokens, index);
      case CssTokenType.bracketL:
        return _attributeFromTokens(tokens, index);
      default:
        return null;
    }
  }

  _PartParse? _pseudoFromTokens(List<CssToken> tokens, int index) {
    int i = index + 1;
    if (i < tokens.length && tokens[i].type == CssTokenType.colon) i++;
    if (i >= tokens.length || tokens[i].type != CssTokenType.ident) return null;
    final CssToken name = tokens[i];
    final CssNavNode node = CssNavNode(
      CssNavType.pseudoSelector,
      tokens[index].start,
      name.end,
    );
    node.add(_identifierNode(name.start, name.end));
    i++;
    if (i < tokens.length && tokens[i].type == CssTokenType.parenL) {
      int depth = 0;
      int close = -1;
      for (int j = i; j < tokens.length; j++) {
        if (tokens[j].type == CssTokenType.parenL) depth++;
        if (tokens[j].type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) {
            close = j;
            break;
          }
        }
      }
      if (close < 0) return null;
      final List<CssToken> inner = _tokensBetween(tokens, i + 1, close);
      if (inner.isNotEmpty) {
        final CssNavNode? selectors = _selectorsFromTokens(inner);
        if (selectors != null) {
          node.add(selectors);
        } else {
          node.add(_expressionFromTokens(inner));
        }
      }
      node.end = tokens[close].end;
      return _PartParse(node, close + 1);
    }
    return _PartParse(node, i);
  }

  _PartParse? _attributeFromTokens(List<CssToken> tokens, int index) {
    final CssNavNode node = CssNavNode(
      CssNavType.attributeSelector,
      tokens[index].start,
      tokens[index].end,
    );
    int i = index + 1;
    bool sawName = false;
    CssToken? operatorToken;
    CssToken? valueToken;
    while (i < tokens.length) {
      final CssToken token = tokens[i];
      if (token.type == CssTokenType.bracketR) {
        node.end = token.end;
        i++;
        break;
      }
      if (!sawName && token.type == CssTokenType.ident) {
        sawName = true;
        node.add(_identifierNode(token.start, token.end));
        i++;
        continue;
      }
      if (_isAttributeOperatorToken(token)) {
        int operatorEnd = token.end;
        if (i + 1 < tokens.length &&
            tokens[i + 1].type == CssTokenType.equals) {
          operatorEnd = tokens[i + 1].end;
          i++;
        }
        final CssToken combined = CssToken(
          type: token.type,
          start: token.start,
          end: operatorEnd,
          text: slice(token.start, operatorEnd),
        );
        operatorToken = combined;
        i++;
        continue;
      }
      if (token.type == CssTokenType.ident ||
          token.type == CssTokenType.string ||
          token.type == CssTokenType.number) {
        valueToken ??= token;
      }
      i++;
    }
    if (operatorToken != null) {
      node.add(
        CssNavNode(CssNavType.operator, operatorToken.start, operatorToken.end),
      );
    }
    if (valueToken != null) {
      final CssNavNode binary = CssNavNode(
        CssNavType.binaryExpression,
        valueToken.start,
        valueToken.end,
      );
      node.add(binary);
      final CssNavNode term = CssNavNode(
        CssNavType.term,
        valueToken.start,
        valueToken.end,
      );
      binary.add(term);
      if (valueToken.type == CssTokenType.string) {
        term.add(
          CssNavNode(CssNavType.stringLiteral, valueToken.start, valueToken.end),
        );
      } else if (valueToken.type == CssTokenType.number) {
        term.add(
          CssNavNode(CssNavType.numericValue, valueToken.start, valueToken.end),
        );
      } else {
        term.add(_identifierNode(valueToken.start, valueToken.end));
      }
    }
    return _PartParse(node, i);
  }

  bool _isAttributeOperatorToken(CssToken token) {
    switch (token.type) {
      case CssTokenType.equals:
      case CssTokenType.caret:
      case CssTokenType.dollar:
      case CssTokenType.star:
      case CssTokenType.pipe:
      case CssTokenType.combinator:
        return true;
      default:
        return false;
    }
  }

  /// Builds a binary-expression chain from raw tokens (`:nth-child(2n + 1)`).
  CssNavNode _expressionFromTokens(List<CssToken> tokens) {
    final List<CssNode> items = <CssNode>[];
    for (final CssToken token in tokens) {
      switch (token.type) {
        case CssTokenType.number:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.number,
            ),
          );
        case CssTokenType.ident:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.identifier,
            ),
          );
        case CssTokenType.string:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.string,
            ),
          );
        case CssTokenType.combinator:
        case CssTokenType.slash:
        case CssTokenType.equals:
          items.add(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.other,
            ),
          );
        default:
          break;
      }
    }
    if (items.isEmpty) {
      return CssNavNode(CssNavType.undefined, tokens.first.start, tokens.last.end);
    }
    final List<List<CssNode>> groups =
        _operatorGroups(<List<CssNode>>[items]);
    return _binaryExpression(groups.first);
  }
}

class _SelectorParse {
  const _SelectorParse(this.selector, this.next);

  final CssNavNode selector;
  final int next;
}

class _PartParse {
  const _PartParse(this.node, this.next);

  final CssNavNode node;
  final int next;
}

class _UrlLiteral {
  const _UrlLiteral(this.node, this.end);

  final CssNavNode node;

  /// Offset just after the closing `)`.
  final int end;
}
