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
// Wave143 adds the SCSS / LESS builder over `css_scss_less_parser.dart`:
// the same upstream-shaped node tree is assembled from the completion
// parser's AST (`CssVariableDeclaration`, `CssMixinDeclaration`,
// `CssFunctionDeclaration`, `CssFunctionParameter`, `CssFunctionArgument`,
// `CssMixinReference`, `CssExtendsReference`, `CssMixinContentDeclaration`,
// `CssAtRule` control / import / module statements, `CssFunction` calls,
// `CssVariable`, `CssInterpolation`, ...) plus token-derived pieces for the
// shapes the completion parser keeps only partially: function-call arguments
// (`FunctionArgument` wrappers, named arguments), `@extend` target selectors
// (incl. `!optional` exclusion), `@at-root` selectors, `@media` /
// `@supports` preludes, `@use`/`@forward` `as` identifiers and `with (...)`
// `ModuleConfiguration`s, module members (`t.$primary`, `m.div(...)`), LESS
// guards (`LessGuard > Nodelist > GuardCondition > Expression`), namespace
// chains (`#ns > .m(...)`), lookups (`@map[key` `Variable` + plain `Node`),
// selector-level `:extend(...)` and nested properties
// (`NestedProperties > Declarations`). Initial selector parts follow the
// language: SCSS keeps Identifier leaves / interpolation merging and `%`
// placeholders, LESS maps class/tag name parts to `SelectorInterpolation`.
// Wave147 closed the last oracle deviation (LESS block-level `&:extend(...)`
// in a declarations block); all 37 navigation fixtures / 3,446 positions are
// covered parity. Wave151 made SCSS/LESS keyframes use the parser's
// `keyframeIdentifier` (whole `#{...}` identifier span, absent on the
// missing-identifier recovery shapes) like CSS.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scanner.dart';
import 'css_scss_less_parser.dart';

/// Upstream `NodeType` numbers (`vscode-css-languageservice/parser/cssNodes`).
abstract final class CssNavType {
  static const int undefined = 0;
  static const int identifier = 1;
  static const int stylesheet = 2;
  static const int ruleset = 3;
  static const int selector = 4;
  static const int simpleSelector = 5;
  static const int selectorInterpolation = 6;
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
  static const int mixinReference = 35;
  static const int variableName = 36;
  static const int variableDeclaration = 37;
  static const int prio = 38;
  static const int interpolation = 39;
  static const int nestedProperties = 40;
  static const int extendsReference = 41;
  static const int selectorPlaceholder = 42;
  static const int debug = 43;
  static const int ifStatement = 44;
  static const int elseStatement = 45;
  static const int forStatement = 46;
  static const int eachStatement = 47;
  static const int whileStatement = 48;
  static const int mixinContentReference = 49;
  static const int mixinContentDeclaration = 50;
  static const int functionDeclaration = 57;
  static const int media = 51;
  static const int keyframe = 52;
  static const int fontFace = 53;
  static const int importRule = 54;
  static const int namespace = 55;
  static const int invocation = 56;
  static const int returnStatement = 58;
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
  static const int listEntry = 70;
  static const int namespacePrefix = 73;
  static const int gridLine = 74;
  static const int plugin = 75;
  static const int unknownAtRule = 76;
  static const int use = 77;
  static const int moduleConfiguration = 78;
  static const int forward = 79;
  static const int forwardVisibility = 80;
  static const int module = 81;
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
  static const int unknown = 5;
  static const int module = 6;
  static const int forward = 7;
  static const int forwardVisibility = 8;
  static const int property = 9;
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

  /// For SCSS/LESS variable declarations: the `Variable` name child.
  CssNavNode? variableChild;

  /// `@for` / `@each` loop bindings (registered in the body `Declarations`
  /// scope by the symbol scope builder).
  List<CssNavNode> loopVariables = <CssNavNode>[];

  /// Upstream `Nodelist` wrappers (`node instanceof Nodelist`):
  /// `getParent()` skips them, while `findAParent`/`accept` do not.
  bool isNodelist = false;

  int get length => end - start;

  bool get isIdentifier => type == CssNavType.identifier;

  bool get isVariable => type == CssNavType.variableName;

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

  /// `true` for the SCSS / LESS parser trees (`css_scss_less_parser.dart`).
  bool get _scssLess => parseResult.language != CssLanguage.css;

  CssNavNode? _topLevel(CssNode node) {
    if (node is CssRuleSet) return _ruleset(node);
    if (node is CssAtRule) return _atRule(node);
    if (node is CssVariableDeclaration) return _variableDeclaration(node);
    if (node is CssMixinDeclaration) return _mixinDeclaration(node);
    if (node is CssFunctionDeclaration) return _functionDeclarationNode(node);
    if (node is CssMixinReference) return _mixinReference(node);
    if (node is CssExtendsReference) return _extendsReference(node);
    if (node is CssMixinContentDeclaration) {
      return _mixinContentDeclarationNode(node);
    }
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
    )..isNodelist = true;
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
      if (child.type == CssNodeType.lessGuard) {
        // Upstream `Selector > LessGuard` (selector-level CSS guard). It is
        // a direct selector child, not a selector compound, so it must not be
        // wrapped in a synthetic SimpleSelector segment.
        final CssNavNode? guard = _lessGuardNode(child);
        if (guard != null) node.add(guard);
        continue;
      }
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
        _addCompoundParts(target, child);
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
    final bool less = parseResult.language == CssLanguage.less;
    switch (part.type) {
      case CssNodeType.classSelector:
        if (less) {
          _addLessClassSelector(segment, part);
          return;
        }
        final CssNavNode node = CssNavNode(
          CssNavType.classSelector,
          part.start,
          part.end,
        );
        for (final CssNode child in part.children) {
          if (child.type == CssNodeType.tagSelector) {
            node.add(_identifierNode(child.start, child.end));
          } else if (child.type == CssNodeType.identifier) {
            // SCSS class name with embedded interpolation
            // (`ClassSelector > Identifier > Interpolation`).
            node.add(_scssIdentifierPart(child));
          }
        }
        segment.add(node);
      case CssNodeType.idSelector:
        // Upstream scans `#name` as one Hash token (no `Identifier` child);
        // the LESS parser keeps a name part on the port node (`#id` ->
        // `tagSelector`), which upstream's `IdentifierSelector` does not
        // have.
        segment.add(
          CssNavNode(CssNavType.identifierSelector, part.start, part.end),
        );
      case CssNodeType.tagSelector:
        if (less) {
          _addLessTagSelectorPart(segment, part);
          return;
        }
        _addTagSelectorPart(segment, part);
      case CssNodeType.pseudoSelector:
        if (less && slice(part.start, part.end).startsWith(':extend(')) {
          segment.add(_lessExtendReference(part));
          return;
        }
        _addPseudoSelector(segment, part);
      case CssNodeType.attributeSelector:
        _addAttributeSelector(segment, part);
      case CssNodeType.preludeTerm:
        segment.add(_identifierNode(part.start, part.end));
      case CssNodeType.identifier:
        if (parseResult.language == CssLanguage.scss) {
          segment.add(_scssIdentifierPart(part));
          return;
        }
        segment.add(
          CssNavNode(CssNavType.undefined, part.start, part.end),
        );
      default:
        segment.add(CssNavNode(CssNavType.undefined, part.start, part.end));
    }
  }

  /// SCSS/LESS `CompoundSelector` parts: plain CSS keeps the one-part-at-a-
  /// time mapping; SCSS merges interpolated identifiers into their class
  /// selector, `%` placeholder suffixes, and `&` nesting suffixes; LESS maps
  /// the name parts to `SelectorInterpolation` nodes (no `Identifier` leaf).
  void _addCompoundParts(CssNavNode segment, CssNode compound) {
    if (!_scssLess) {
      for (final CssNode part in compound.children) {
        _addSelectorPart(segment, part);
      }
      return;
    }
    final List<CssNode> parts = compound.children;
    int i = 0;
    while (i < parts.length) {
      final CssNode part = parts[i];
      final String partText = slice(part.start, part.end);
      if (parseResult.language == CssLanguage.scss &&
          part.type == CssNodeType.tagSelector &&
          partText.startsWith('%')) {
        // `%ph` / `%#{$name}-ph`: upstream SelectorPlaceholder spans the
        // placeholder and its interpolated/suffix segments with no children.
        int end = part.end;
        int j = i + 1;
        while (j < parts.length &&
            parts[j].start == end &&
            (parts[j].type == CssNodeType.identifier ||
                parts[j].type == CssNodeType.tagSelector)) {
          end = parts[j].end;
          j++;
        }
        segment.add(
          CssNavNode(CssNavType.selectorPlaceholder, part.start, end),
        );
        i = j;
        continue;
      }
      if (parseResult.language == CssLanguage.scss &&
          part.type == CssNodeType.tagSelector &&
          partText == '&') {
        int end = part.end;
        CssNode? suffix;
        if (i + 1 < parts.length &&
            parts[i + 1].start == end &&
            (parts[i + 1].type == CssNodeType.tagSelector ||
                parts[i + 1].type == CssNodeType.identifier)) {
          suffix = parts[i + 1];
          end = suffix.end;
        }
        final CssNavNode combin = CssNavNode(
          CssNavType.selectorCombinator,
          part.start,
          end,
        );
        if (suffix != null) {
          combin.add(
            suffix.type == CssNodeType.identifier
                ? _scssIdentifierPart(suffix)
                : _identifierNode(suffix.start, suffix.end),
          );
        }
        segment.add(combin);
        i += suffix == null ? 1 : 2;
        continue;
      }
      if (part.type == CssNodeType.classSelector && !_isLess && i + 1 < parts.length &&
          parts[i + 1].type == CssNodeType.identifier &&
          parts[i + 1].start == part.end) {
        // `.a-#{$name}` / `.#{$name}`: upstream ClassSelector > Identifier
        // (the identifier covers the class-name part up to the interpolation).
        final CssNode ident = parts[i + 1];
        final CssNavNode cls = CssNavNode(
          CssNavType.classSelector,
          part.start,
          ident.end,
        );
        final CssNavNode idNode = CssNavNode(
          CssNavType.identifier,
          part.start + 1,
          ident.end,
        );
        for (final CssNode child in ident.children) {
          if (child is CssInterpolation) idNode.add(_interpolationNode(child));
        }
        cls.add(idNode);
        segment.add(cls);
        i += 2;
        continue;
      }
      _addSelectorPart(segment, part);
      i++;
    }
  }

  bool get _isLess => parseResult.language == CssLanguage.less;

  /// SCSS `Identifier` part (usually inside an interpolation): upstream
  /// `Identifier > Interpolation`.
  CssNavNode _scssIdentifierPart(CssNode part) {
    final CssNavNode node = CssNavNode(
      CssNavType.identifier,
      part.start,
      part.end,
    );
    for (final CssNode child in part.children) {
      if (child is CssInterpolation) node.add(_interpolationNode(child));
    }
    return node;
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
    if (parseResult.language == CssLanguage.scss && partText == '%') {
      segment.add(
        CssNavNode(CssNavType.selectorPlaceholder, part.start, part.end),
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

  /// LESS `ClassSelector > SelectorInterpolation` (no `Identifier` leaf).
  void _addLessClassSelector(CssNavNode segment, CssNode part) {
    final CssNavNode node = CssNavNode(
      CssNavType.classSelector,
      part.start,
      part.end,
    );
    segment.add(node);
    final List<CssNode> children = part.children;
    if (children.isEmpty) return;
    final CssNode first = children.first;
    if (first.type == CssNodeType.tagSelector) {
      node.add(
        CssNavNode(
          CssNavType.selectorInterpolation,
          first.start,
          first.end,
        ),
      );
      return;
    }
    // LESS interpolated class (`.@{name}`): SelectorInterpolation >
    // Interpolation > Identifier (the innermost plain identifier).
    final CssNode wrapper = first;
    final CssNavNode interp = CssNavNode(
      CssNavType.selectorInterpolation,
      wrapper.start,
      wrapper.end,
    );
    node.add(interp);
    final CssIdentifier? deepest = _deepestIdentifier(wrapper);
    if (deepest != null) {
      interp.add(
        CssNavNode(
          CssNavType.interpolation,
          wrapper.start,
          wrapper.end,
        ),
      );
      interp.children.last.add(
        _identifierNode(deepest.start, deepest.end),
      );
    }
  }

  void _addLessTagSelectorPart(CssNavNode segment, CssNode part) {
    final String partText = slice(part.start, part.end);
    if (partText == '&') {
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
    node.add(
      CssNavNode(
        CssNavType.selectorInterpolation,
        part.start,
        part.end,
      ),
    );
    segment.add(node);
  }

  /// LESS `:extend(<selectors>)` inside a selector: upstream replaces the
  /// pseudo selector with an `ExtendsReference > Nodelist > Selector >
  /// SimpleSelector` tree (LESS class selectors keep the
  /// `SelectorInterpolation` name child instead of an `Identifier`).
  CssNavNode _lessExtendReference(CssNode part) {
    return _lessExtendTargets(
      CssNavNode(CssNavType.extendsReference, part.start, part.end),
      part.start + ':extend('.length,
      part.end,
    );
  }

  /// LESS block-level `&:extend(...)` (`ExtendsReference` under
  /// `Declarations`): the target list starts after `&:extend(` and ends
  /// before the closing `)`.
  CssNavNode _lessExtendBlockReference(CssExtendsReference reference) {
    return _lessExtendTargets(
      CssNavNode(
        CssNavType.extendsReference,
        reference.start,
        reference.end,
      ),
      reference.start + '&:extend('.length,
      reference.end,
    );
  }

  CssNavNode _lessExtendTargets(
    CssNavNode reference,
    int innerStart,
    int nodeEnd,
  ) {
    final int innerEnd =
        nodeEnd > innerStart && slice(nodeEnd - 1, nodeEnd) == ')'
            ? nodeEnd - 1
            : nodeEnd;
    if (innerEnd <= innerStart) return reference;
    final List<CssToken> tokens = _tokensIn(innerStart, innerEnd);
    if (tokens.isEmpty) return reference;
    final CssNavNode list = CssNavNode(
      CssNavType.undefined,
      innerStart,
      innerEnd,
    )..isNodelist = true;
    reference.add(list);
    final List<List<CssToken>> segments = <List<CssToken>>[];
    List<CssToken> current = <CssToken>[];
    for (final CssToken token in tokens) {
      if (token.type == CssTokenType.comma) {
        if (current.isNotEmpty) segments.add(current);
        current = <CssToken>[];
        continue;
      }
      current.add(token);
    }
    if (current.isNotEmpty) segments.add(current);
    for (final List<CssToken> segment in segments) {
      final CssNavNode selector = CssNavNode(
        CssNavType.selector,
        segment.first.start,
        segment.last.end,
      );
      list.add(selector);
      final CssNavNode simple = CssNavNode(
        CssNavType.simpleSelector,
        segment.first.start,
        segment.last.end,
      );
      selector.add(simple);
      int i = 0;
      while (i < segment.length) {
        final CssToken token = segment[i];
        if (token.type == CssTokenType.dot &&
            i + 1 < segment.length &&
            segment[i + 1].type == CssTokenType.ident) {
          final CssToken name = segment[i + 1];
          final CssNavNode cls = CssNavNode(
            CssNavType.classSelector,
            token.start,
            name.end,
          );
          cls.add(
            CssNavNode(CssNavType.selectorInterpolation, name.start, name.end),
          );
          simple.add(cls);
          i += 2;
          continue;
        }
        if (token.type == CssTokenType.hash) {
          simple.add(
            CssNavNode(CssNavType.identifierSelector, token.start, token.end),
          );
        } else if (token.type == CssTokenType.ident) {
          final CssNavNode tag = CssNavNode(
            CssNavType.elementNameSelector,
            token.start,
            token.end,
          );
          tag.add(
            CssNavNode(CssNavType.selectorInterpolation, token.start, token.end),
          );
          simple.add(tag);
        }
        i++;
      }
    }
    return reference;
  }

  CssIdentifier? _deepestIdentifier(CssNode node) {
    CssNode? current = node;
    while (current != null) {
      CssNode? next;
      for (final CssNode child in current.children) {
        if (child is CssIdentifier) {
          next = child;
          break;
        }
      }
      if (next == null) {
        return current is CssIdentifier && current != node ? current : null;
      }
      current = next;
      if (current.children.whereType<CssIdentifier>().isEmpty &&
          current is CssIdentifier) {
        return current;
      }
    }
    return null;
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
      } else if (child is CssVariableDeclaration) {
        node.add(_variableDeclaration(child));
      } else if (child is CssMixinDeclaration) {
        node.add(_mixinDeclaration(child));
      } else if (child is CssFunctionDeclaration) {
        node.add(_functionDeclarationNode(child));
      } else if (child is CssMixinReference) {
        node.add(_mixinReference(child));
      } else if (child is CssMixinContentDeclaration) {
        node.add(_mixinContentDeclarationNode(child));
      } else if (child is CssExtendsReference) {
        node.add(_extendsReference(child));
      }
    }
    return node;
  }

  // -------------------------------------------------------------------------
  // SCSS / LESS nodes (`css_scss_less_parser.dart` AST).
  // -------------------------------------------------------------------------

  CssNavNode _variableNode(CssVariable variable) =>
      CssNavNode(CssNavType.variableName, variable.start, variable.end);

  CssNavNode _variableDeclaration(CssVariableDeclaration declaration) {
    final CssNavNode node = CssNavNode(
      CssNavType.variableDeclaration,
      declaration.start,
      declaration.end,
    );
    final CssNavNode variable = _variableNode(declaration.variable);
    node.add(variable);
    node.variableChild = variable;
    final CssValueExpression? value = declaration.value;
    if (value != null) {
      final CssNavNode expression = _expression(value);
      node.add(expression);
      node.valueChild = expression;
    }
    final CssDeclarations? detached = declaration.detachedRuleSet;
    if (detached != null) node.add(_declarations(detached));
    return node;
  }

  /// Upstream `MixinDeclaration` / `FunctionDeclaration`: the identifier
  /// (with its reference types), the parameter `Nodelist`, then the body.
  CssNavNode _declarationWithParameters({
    required int start,
    required int end,
    required CssIdentifier? identifier,
    required List<CssNode> children,
    required CssDeclarations? declarations,
    required int navType,
    required int referenceType,
  }) {
    final CssNavNode node = CssNavNode(navType, start, end);
    if (identifier != null) {
      node.add(
        _mixinIdentifierNode(identifier, <int>[referenceType]),
      );
    }
    final CssNode? nodelist = _childOfType(children, CssNodeType.nodelist);
    if (nodelist != null) node.add(_parameterList(nodelist));
    if (declarations != null) node.add(_declarations(declarations));
    return node;
  }

  CssNavNode _mixinDeclaration(CssMixinDeclaration declaration) {
    final CssNavNode node = CssNavNode(
      CssNavType.mixinDeclaration,
      declaration.start,
      declaration.end,
    );
    if (declaration.identifier != null) {
      node.add(
        _mixinIdentifierNode(
          declaration.identifier!,
          <int>[CssNavReferenceType.mixin],
        ),
      );
    }
    final CssNode? nodelist = _childOfType(
      declaration.children,
      CssNodeType.nodelist,
    );
    if (nodelist != null) node.add(_parameterList(nodelist));
    if (_isLess) {
      final CssNavNode? guard = _lessMixinGuard(declaration);
      if (guard != null) node.add(guard);
    }
    final CssDeclarations? declarations = declaration.declarations;
    if (declarations != null) node.add(_declarations(declarations));
    return node;
  }

  /// LESS mixin guards (`when (@a > 0)`) are kept as a trailing prelude value
  /// on the port's mixin declaration. Upstream wraps them in
  /// `LessGuard > Nodelist > GuardCondition > Expression`.
  CssNavNode? _lessMixinGuard(CssMixinDeclaration declaration) {
    // Wave150: the guard tree is modelled (`LessGuard > Nodelist >
    // GuardCondition > Expression`), so rebuild it directly from the nodes.
    final CssNode? guardNode = _childOfType(
      declaration.children,
      CssNodeType.lessGuard,
    );
    if (guardNode != null) return _lessGuardNode(guardNode);
    CssValueExpression? value;
    for (final CssNode child in declaration.children) {
      if (child is CssValueExpression) value = child;
    }
    if (value == null) {
      // The completion parser keeps guard conditions in `colorOnlyChildren`.
      for (final CssNode child in declaration.colorOnlyChildren) {
        if (child is CssValueExpression) value = child;
      }
    }
    if (value == null) return null;
    final String before = slice(declaration.start, value.start);
    final int whenIndex = before.toLowerCase().lastIndexOf('when');
    if (whenIndex < 0) return null;
    final int guardStart = declaration.start + whenIndex;
    final String prefix = slice(guardStart, value.start);
    final int openIndex = prefix.indexOf('(');
    if (openIndex < 0) return null;
    final int parenOpen = guardStart + openIndex;
    int parenClose = value.end;
    if (parenClose < text.length && text.codeUnitAt(parenClose) == 0x29) {
      parenClose += 1;
    }
    final CssNavNode guard = CssNavNode(
      CssNavType.undefined,
      guardStart,
      parenClose,
    );
    final CssNavNode list = CssNavNode(
      CssNavType.undefined,
      parenOpen,
      parenClose,
    )..isNodelist = true;
    guard.add(list);
    final CssNavNode condition = CssNavNode(
      CssNavType.undefined,
      parenOpen,
      parenClose,
    );
    list.add(condition);
    condition.add(_expression(value));
    return guard;
  }

  /// Builds the upstream `LessGuard > Nodelist > GuardCondition > Expression`
  /// nav subtree from a parsed `CssNodeType.lessGuard` node. Shared by
  /// mixin-declaration guards and selector-level CSS guards.
  CssNavNode? _lessGuardNode(CssNode guardNode) {
    final CssNavNode guard = CssNavNode(
      CssNavType.undefined,
      guardNode.start,
      guardNode.end,
    );
    final CssNode? listNode = _childOfType(
      guardNode.children,
      CssNodeType.nodelist,
    );
    if (listNode != null && listNode.start >= 0) {
      final CssNavNode list = CssNavNode(
        CssNavType.undefined,
        listNode.start,
        listNode.end,
      )..isNodelist = true;
      guard.add(list);
      for (final CssNode conditionNode in listNode.children) {
        if (conditionNode.type != CssNodeType.guardCondition) continue;
        final CssNavNode condition = CssNavNode(
          CssNavType.undefined,
          conditionNode.start,
          conditionNode.end,
        );
        list.add(condition);
        for (final CssNode child in conditionNode.children) {
          if (child is CssValueExpression) {
            condition.add(_expression(child));
          }
        }
      }
    }
    return guard;
  }

  CssNavNode _functionDeclarationNode(CssFunctionDeclaration declaration) {
    return _declarationWithParameters(
      start: declaration.start,
      end: declaration.end,
      identifier: declaration.identifier,
      children: declaration.children,
      declarations: declaration.declarations,
      navType: CssNavType.functionDeclaration,
      referenceType: CssNavReferenceType.function,
    );
  }

  CssNode? _childOfType(List<CssNode> children, CssNodeType type) {
    for (final CssNode child in children) {
      if (child.type == type) return child;
    }
    return null;
  }

  /// LESS mixin identifiers keep an inner plain `Identifier` child; SCSS
  /// identifiers do not.
  CssNavNode _mixinIdentifierNode(CssIdentifier identifier, List<int> refTypes) {
    final CssNavNode node = CssNavNode(
      CssNavType.identifier,
      identifier.start,
      identifier.end,
    )..referenceTypes = refTypes;
    for (final CssNode child in identifier.children) {
      if (child is CssIdentifier) {
        node.add(
          CssNavNode(CssNavType.identifier, child.start, child.end),
        );
      }
    }
    return node;
  }

  CssNavNode _parameterList(CssNode nodelist) {
    final CssNavNode node = CssNavNode(
      CssNavType.undefined,
      nodelist.start,
      nodelist.end,
    )..isNodelist = true;
    for (final CssNode child in nodelist.children) {
      if (child is CssFunctionParameter) {
        node.add(_functionParameter(child));
      }
    }
    return node;
  }

  CssNavNode _functionParameter(CssFunctionParameter parameter) {
    final CssNavNode node = CssNavNode(
      CssNavType.functionParameter,
      parameter.start,
      parameter.end,
    );
    // Upstream `setDefaultValue` inserts at index 0: the default `Expression`
    // precedes the `Variable` identifier child. The completion parser keeps
    // the default subtree out of `children` (in `colorOnlyChildren`), so it
    // is re-attached here in upstream order.
    for (final CssNode child in parameter.colorOnlyChildren) {
      if (child is CssValueExpression) {
        node.add(_expression(child));
      } else if (child is CssDeclarations) {
        node.add(_declarations(child));
      }
    }
    for (final CssNode child in parameter.children) {
      if (child is CssValueExpression) {
        node.add(_expression(child));
      } else if (child is CssDeclarations) {
        node.add(_declarations(child));
      }
    }
    final CssVariable? variable = parameter.variable;
    if (variable != null) node.add(_variableNode(variable));
    return node;
  }

  CssNavNode _mixinReference(CssMixinReference reference) {
    // LESS namespace chain (`#ns > .m(1px)`): the completion parser drops the
    // namespace identifiers and starts the reference at the final `.m`; the
    // upstream `MixinReference` spans the whole chain and keeps a namespace
    // `Nodelist` before the argument list.
    final _LessNamespacePrefix prefix = _isLess
        ? _lessNamespacePrefix(reference)
        : const _LessNamespacePrefix(start: -1, namespaces: []);
    final int nodeStart = prefix.start >= 0 ? prefix.start : reference.start;
    final CssNavNode node = CssNavNode(
      CssNavType.mixinReference,
      nodeStart,
      reference.end,
    );
    final CssIdentifier? identifier = reference.identifier;
    if (identifier != null) {
      // LESS argument-less references (`.mx;`) resolve rules too.
      final List<int> referenceTypes = _isLess && reference.arguments == null
          ? <int>[
              CssNavReferenceType.mixin,
              CssNavReferenceType.rule,
            ]
          : <int>[CssNavReferenceType.mixin];
      node.add(_mixinIdentifierNode(identifier, referenceTypes));
    }
    if (!_isLess) {
      // SCSS `@include module.mixin`: upstream `MixinReference` children are
      // `(Identifier, Module, Nodelist)`. The port parser models the Module
      // node (with the upstream current-token range quirk) and its module
      // identifier child; the qualifier is a module reference candidate used
      // by the highlight fallback.
      final CssNode? moduleNode = _childOfType(
        reference.children,
        CssNodeType.module,
      );
      if (moduleNode != null) {
        final CssNavNode module = CssNavNode(
          CssNavType.module,
          moduleNode.start,
          moduleNode.end,
        );
        for (final CssNode child in moduleNode.children) {
          if (child is CssIdentifier) {
            final CssNavNode qualifier = _identifierNode(
              child.start,
              child.end,
            );
            qualifier.referenceTypes = <int>[CssNavReferenceType.module];
            module.add(qualifier);
          }
        }
        node.add(module);
      }
    }
    if (prefix.namespaces.isNotEmpty) {
      final CssNavNode namespaces = CssNavNode(
        CssNavType.undefined,
        prefix.namespaces.first.start,
        prefix.namespaces.last.end,
      )..isNodelist = true;
      for (final ({int start, int end}) ns in prefix.namespaces) {
        final String nsText = slice(ns.start, ns.end);
        final CssNavNode nsNode = CssNavNode(
          CssNavType.identifier,
          ns.start,
          ns.end,
        )..referenceTypes = <int>[CssNavReferenceType.mixin];
        if (nsText.startsWith('.') && ns.end > ns.start + 1) {
          nsNode.add(
            CssNavNode(CssNavType.identifier, ns.start + 1, ns.end),
          );
        }
        namespaces.add(nsNode);
      }
      node.add(namespaces);
    }
    final CssArguments? arguments = reference.arguments;
    if (arguments != null && arguments.start < arguments.end) {
      final CssNavNode argsNode = CssNavNode(
        CssNavType.undefined,
        arguments.start,
        arguments.end,
      )..isNodelist = true;
      for (final CssNode child in arguments.children) {
        if (child is CssFunctionArgument) {
          argsNode.add(_functionArgument(child));
        }
      }
      node.add(argsNode);
    }
    final CssNode? content = _childOfType(
      reference.children,
      CssNodeType.mixinContentDeclaration,
    );
    if (content is CssMixinContentDeclaration) {
      node.add(_mixinContentDeclarationNode(content));
    }
    return node;
  }

  /// Walks backwards over the LESS namespace chain (`#a > .b > .m`) that
  /// precedes the reference's final identifier. Returns the chain start and
  /// the namespace identifier ranges in source order.
  _LessNamespacePrefix _lessNamespacePrefix(CssMixinReference reference) {
    if (reference.namespaces.isNotEmpty) {
      // Wave150: the completion parser now keeps the namespace chain on the
      // reference itself (upstream shape), so the backward text scan below is
      // only needed for references recovered without namespace nodes.
      return _LessNamespacePrefix(
        start: reference.start,
        namespaces: <({int start, int end})>[
          for (final CssIdentifier ns in reference.namespaces)
            (start: ns.start, end: ns.end),
        ],
      );
    }
    final List<({int start, int end})> namespaces = <({int start, int end})>[];
    int cursor = reference.start;
    while (true) {
      int i = cursor;
      while (i > 0 && _isWhitespace(text.codeUnitAt(i - 1))) {
        i--;
      }
      if (i == 0 || text.codeUnitAt(i - 1) != 0x3E) break; // '>'
      int j = i - 1;
      while (j > 0 && _isWhitespace(text.codeUnitAt(j - 1))) {
        j--;
      }
      int k = j;
      while (k > 0 && _isNameChar(text.codeUnitAt(k - 1))) {
        k--;
      }
      if (k == j) break;
      int identStart = k;
      if (identStart > 0 &&
          (text.codeUnitAt(identStart - 1) == 0x23 ||
              text.codeUnitAt(identStart - 1) == 0x2E)) {
        identStart--;
      }
      namespaces.insert(0, (start: identStart, end: j));
      cursor = identStart;
    }
    if (namespaces.isEmpty) {
      return _LessNamespacePrefix(start: -1, namespaces: namespaces);
    }
    return _LessNamespacePrefix(start: cursor, namespaces: namespaces);
  }

  CssNavNode _functionArgument(CssFunctionArgument argument) {
    final CssNavNode node = CssNavNode(
      CssNavType.functionArgument,
      argument.start,
      argument.end,
    );
    CssVariable? identifier;
    CssValueExpression? value;
    final List<CssNode> children = argument.children;
    if (children.isNotEmpty) {
      final CssNode first = children.first;
      if (first is CssVariable) {
        identifier = first;
      } else if (first is CssValueExpression &&
          first.children.length == 1 &&
          first.children.first is CssVariable &&
          argument.colorOnlyChildren.isNotEmpty) {
        // SCSS named argument: the port keeps the `$b` name as a one-variable
        // `Value` child and the actual value in `colorOnlyChildren`.
        identifier = first.children.first as CssVariable;
      }
    }
    if (identifier != null) {
      for (final CssNode child in argument.colorOnlyChildren) {
        if (child is CssValueExpression) {
          value = child;
          break;
        }
      }
      if (value == null) {
        for (final CssNode child in children) {
          if (child is CssValueExpression && child.start != identifier.start) {
            value = child;
            break;
          }
        }
      }
      if (value != null) node.add(_expression(value));
      node.add(_variableNode(identifier));
    } else {
      for (final CssNode child in children) {
        if (child is CssValueExpression) {
          value = child;
          break;
        }
      }
      if (value != null) node.add(_expression(value));
    }
    return node;
  }

  CssNavNode _mixinContentDeclarationNode(
    CssMixinContentDeclaration content,
  ) {
    final CssNavNode node = CssNavNode(
      CssNavType.mixinContentDeclaration,
      content.start,
      content.end,
    );
    final CssNode? nodelist = _childOfType(
      content.children,
      CssNodeType.nodelist,
    );
    if (nodelist != null) node.add(_parameterList(nodelist));
    final CssDeclarations? declarations = content.declarations;
    if (declarations != null) node.add(_declarations(declarations));
    return node;
  }

  /// SCSS `@extend` target: upstream `ExtendsReference > Nodelist >
  /// SimpleSelector(s)`, excluding `!optional` from the selector list.
  CssNavNode _extendsReference(CssExtendsReference reference) {
    if (parseResult.language == CssLanguage.less &&
        slice(reference.start, reference.end).startsWith('&:extend(')) {
      return _lessExtendBlockReference(reference);
    }
    final CssNavNode node = CssNavNode(
      CssNavType.extendsReference,
      reference.start,
      reference.end,
    );
    final int keywordEnd = _atKeywordEnd(reference.start);
    String target = slice(keywordEnd, reference.end);
    final int bang = target.indexOf('!');
    if (bang >= 0) target = target.substring(0, bang);
    final int targetStart = keywordEnd;
    final int targetEnd = targetStart + target.length;
    final List<CssToken> tokens = _tokensIn(targetStart, targetEnd);
    if (tokens.isEmpty) return node;
    final List<CssNavNode> selectors = <CssNavNode>[];
    List<CssToken> segment = <CssToken>[];
    for (final CssToken token in tokens) {
      if (token.type == CssTokenType.comma) {
        if (segment.isNotEmpty) {
          selectors.add(_simpleSelectorFromTokens(segment));
          segment = <CssToken>[];
        }
        continue;
      }
      segment.add(token);
    }
    if (segment.isNotEmpty) selectors.add(_simpleSelectorFromTokens(segment));
    if (selectors.isEmpty) return node;
    final CssNavNode list = CssNavNode(
      CssNavType.undefined,
      selectors.first.start,
      selectors.last.end,
    )..isNodelist = true;
    for (final CssNavNode selector in selectors) {
      list.add(selector);
    }
    node.add(list);
    return node;
  }

  CssNavNode _simpleSelectorFromTokens(List<CssToken> tokens) {
    final CssNavNode segment = CssNavNode(
      CssNavType.simpleSelector,
      tokens.first.start,
      tokens.last.end,
    );
    int i = 0;
    while (i < tokens.length) {
      final CssToken token = tokens[i];
      switch (token.type) {
        case CssTokenType.dot:
          if (i + 1 < tokens.length &&
              tokens[i + 1].type == CssTokenType.ident) {
            final CssToken name = tokens[i + 1];
            final CssNavNode cls = CssNavNode(
              CssNavType.classSelector,
              token.start,
              name.end,
            );
            cls.add(_identifierNode(name.start, name.end));
            segment.add(cls);
            i += 2;
            continue;
          }
          segment.add(
            CssNavNode(CssNavType.classSelector, token.start, token.end),
          );
        case CssTokenType.percent:
          if (i + 1 < tokens.length &&
              tokens[i + 1].type == CssTokenType.ident) {
            final CssToken name = tokens[i + 1];
            segment.add(
              CssNavNode(
                CssNavType.selectorPlaceholder,
                token.start,
                name.end,
              ),
            );
            i += 2;
            continue;
          }
          segment.add(
            CssNavNode(
              CssNavType.selectorPlaceholder,
              token.start,
              token.end,
            ),
          );
        case CssTokenType.hash:
          segment.add(
            CssNavNode(CssNavType.identifierSelector, token.start, token.end),
          );
        case CssTokenType.ident:
          final CssNavNode tag = CssNavNode(
            CssNavType.elementNameSelector,
            token.start,
            token.end,
          );
          tag.add(_identifierNode(token.start, token.end));
          segment.add(tag);
        case CssTokenType.ampersand:
          segment.add(
            CssNavNode(
              CssNavType.selectorCombinator,
              token.start,
              token.end,
            ),
          );
        default:
          segment.add(
            CssNavNode(CssNavType.undefined, token.start, token.end),
          );
      }
      i++;
    }
    return segment;
  }

  CssNavNode _interpolationNode(CssInterpolation interpolation) {
    final CssNavNode node = CssNavNode(
      CssNavType.interpolation,
      interpolation.start,
      interpolation.end,
    );
    for (final CssNode child in interpolation.children) {
      if (child is CssValueExpression) {
        node.add(_expression(child));
      } else if (child is CssVariable) {
        node.add(_variableNode(child));
      } else if (child is CssIdentifier) {
        node.add(_scssIdentifierPart(child));
      }
    }
    return node;
  }

  /// Builds an `Expression` from an explicit item list (value children or a
  /// function-argument segment).
  CssNavNode _expressionFromItems(
    int start,
    int end,
    List<CssNode> items,
  ) {
    final CssNavNode node = CssNavNode(CssNavType.expression, start, end);
    final List<CssNode> merged = _mergeLessLookups(
      _mergeModuleMembers(items),
    );
    for (final List<CssNode> group in _operatorGroups(
      _commaSegments(merged, includeValueSeparators: true),
    )) {
      node.add(_binaryExpression(group));
    }
    return node;
  }

  /// LESS lookups (`@map[key]`): upstream builds a `Variable` spanning
  /// `@map[key` (through the key, excluding `]`) with a plain child `Node`
  /// `[key` > `Identifier key`; the closing `]` stays only in the `Term`.
  List<CssNode> _mergeLessLookups(List<CssNode> items) {
    if (parseResult.language != CssLanguage.less) return items;
    final List<CssNode> merged = <CssNode>[];
    int i = 0;
    while (i < items.length) {
      final CssNode item = items[i];
      // Wave150 upstream-shaped lookup term: `Term > Variable [@map[a` >
      // `lookupValue Node [ [a ] > Identifier`. Rebuild the same nav nodes the
      // flat `Variable + bracket term` pair used to produce.
      if (item is CssTerm &&
          item.kind == CssTermKind.other &&
          item.children.length == 1 &&
          item.children.first is CssVariable) {
        final CssVariable variable = item.children.first as CssVariable;
        if (variable.children.isNotEmpty &&
            variable.children.first.type == CssNodeType.lookupValue) {
          final CssTerm bracket = CssTerm(
            start: variable.children.first.start,
            end: item.end,
            value: slice(variable.children.first.start, item.end),
            kind: CssTermKind.other,
          );
          for (final CssNode wrapper in variable.children) {
            for (final CssNode child in wrapper.children) {
              if (child is CssTerm && child.kind == CssTermKind.identifier) {
                bracket.addChild(
                  CssTerm(
                    start: child.start,
                    end: child.end,
                    value: child.value,
                    kind: CssTermKind.identifier,
                  )..isLookupIdentifier = child.isLookupIdentifier,
                );
              }
            }
          }
          merged.add(_LessLookupItem(variable, bracket));
          i++;
          continue;
        }
      }
      if (item is CssVariable && i + 1 < items.length) {
        final CssNode next = items[i + 1];
        if (next is CssTerm && next.kind == CssTermKind.other) {
          final String nextText = slice(next.start, next.end);
          if (nextText.startsWith('[')) {
            merged.add(_LessLookupItem(item, next));
            i += 2;
            continue;
          }
        }
      }
      merged.add(item);
      i++;
    }
    return merged;
  }

  CssNavNode _lessLookupVariable(_LessLookupItem item) {
    final String bracketText = slice(item.bracket.start, item.bracket.end);
    final int varEnd =
        item.bracket.end - (bracketText.endsWith(']') ? 1 : 0);
    final CssNavNode variable = CssNavNode(
      CssNavType.variableName,
      item.variable.start,
      varEnd,
    );
    final CssNavNode bracketNode = CssNavNode(
      CssNavType.undefined,
      item.bracket.start,
      varEnd,
    );
    variable.add(bracketNode);
    for (final CssNode child in item.bracket.children) {
      if (child is CssTerm && child.kind == CssTermKind.identifier) {
        bracketNode.add(_identifierNode(child.start, child.end));
      }
    }
    return variable;
  }

  /// SCSS module members (`t.$primary`, `m.div(...)`): upstream
  /// `Module > (Identifier [Module], Variable|Function)`. The port's SCSS
  /// parser keeps the qualifier as a plain term followed by the member, so
  /// the adjacent pair is merged here.
  List<CssNode> _mergeModuleMembers(List<CssNode> items) {
    if (parseResult.language != CssLanguage.scss) return items;
    final List<CssNode> merged = <CssNode>[];
    int i = 0;
    while (i < items.length) {
      final CssNode item = items[i];
      if (i + 1 < items.length &&
          item is CssTerm &&
          item.kind == CssTermKind.identifier &&
          (items[i + 1] is CssVariable || items[i + 1] is CssFunction) &&
          slice(item.end, items[i + 1].start) == '.') {
        merged.add(
          _ModuleMemberItem(
            item.start,
            items[i + 1].end,
            item,
            items[i + 1],
          ),
        );
        i += 2;
        continue;
      }
      merged.add(item);
      i++;
    }
    return merged;
  }

  CssNavNode _moduleMemberNode(_ModuleMemberItem item) {
    final CssNavNode node = CssNavNode(
      CssNavType.module,
      item.start,
      item.end,
    );
    final CssNavNode qualifier = _identifierNode(
      item.qualifier.start,
      item.qualifier.end,
    );
    qualifier.referenceTypes = <int>[CssNavReferenceType.module];
    node.add(qualifier);
    if (item.member is CssVariable) {
      node.add(_variableNode(item.member as CssVariable));
    } else if (item.member is CssFunction) {
      node.add(_function(item.member as CssFunction));
    } else {
      node.add(_termForNode(item.member));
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
    final CssDeclarations? nestedProperties = declaration.nestedProperties;
    if (nestedProperties != null) {
      // Upstream SCSS nested property: Declaration > NestedProperties >
      // Declarations (no value expression on the outer declaration).
      final CssNavNode nested = CssNavNode(
        CssNavType.nestedProperties,
        nestedProperties.start,
        nestedProperties.end,
      );
      nested.add(_declarations(nestedProperties));
      node.add(nested);
    }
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

  CssNavNode _expression(CssValueExpression value) =>
      _expressionFromItems(value.start, value.end, value.children);

  CssNavNode _termForNode(CssNode node) {
    final CssNavNode term = CssNavNode(CssNavType.term, node.start, node.end);
    if (node is _ModuleMemberItem) {
      term.add(_moduleMemberNode(node));
    } else if (node is _LessLookupItem) {
      term.add(_lessLookupVariable(node));
    } else if (node is CssTerm) {
      _addTermLeaf(term, node);
    } else if (node is CssFunction) {
      term.add(_function(node));
    } else if (node is CssVariable) {
      term.add(_variableNode(node));
    } else if (node is CssInterpolation) {
      term.add(_interpolationNode(node));
    } else if (node is CssMixinReference) {
      term.add(_mixinReference(node));
    } else if (node is CssIdentifier) {
      term.add(_scssIdentifierPart(node));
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
      if (_scssLess) {
        final CssNavNode? argsNode = _scssLessFunctionArguments(arguments);
        if (argsNode != null) node.add(argsNode);
      } else {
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
    }
    return node;
  }

  /// SCSS/LESS function-call arguments: upstream wraps each argument in a
  /// `FunctionArgument`; a SCSS named argument (`$y: 3px`) has the value
  /// `Expression` first and its `Variable` name second.
  CssNavNode? _scssLessFunctionArguments(CssArguments arguments) {
    final List<List<CssNode>> segments = _commaSegments(
      <CssNode>[...arguments.children],
      includeValueSeparators: false,
    );
    if (segments.isEmpty) return null;
    final CssNavNode argsNode = CssNavNode(
      CssNavType.undefined,
      arguments.start,
      arguments.end,
    )..isNodelist = true;
    for (final List<CssNode> segment in segments) {
      if (segment.length == 1 && segment.first is CssFunctionArgument) {
        // Wave150: SCSS named function-call arguments are modelled as a
        // `FunctionArgument` node with `[Expression(value), Variable(key)]`
        // children (upstream order). Rebuild the nav argument directly.
        final CssFunctionArgument argumentNode =
            segment.first as CssFunctionArgument;
        final CssNavNode argument = CssNavNode(
          CssNavType.functionArgument,
          argumentNode.start,
          argumentNode.end,
        );
        CssValueExpression? value;
        CssVariable? variable;
        for (final CssNode child in argumentNode.children) {
          if (child is CssValueExpression) value = child;
          if (child is CssVariable) variable = child;
        }
        if (value != null) argument.add(_expression(value));
        if (variable != null) argument.add(_variableNode(variable));
        argsNode.add(argument);
        continue;
      }
      final CssNavNode argument = CssNavNode(
        CssNavType.functionArgument,
        segment.first.start,
        segment.last.end,
      );
      bool named = false;
      if (segment.length >= 2 &&
          segment.first is CssVariable &&
          slice(segment.first.end, segment[1].start).contains(':')) {
        named = true;
      }
      if (named) {
        final List<CssNode> rest = segment.sublist(1);
        argument.add(
          _expressionFromItems(rest.first.start, rest.last.end, rest),
        );
        argument.add(_variableNode(segment.first as CssVariable));
      } else {
        argument.add(
          _expressionFromItems(
            segment.first.start,
            segment.last.end,
            segment,
          ),
        );
      }
      argsNode.add(argument);
    }
    return argsNode;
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
    if (_scssLess) {
      switch (value) {
        case '>':
        case '<':
        case '>=':
        case '<=':
        case '==':
        case '!=':
        case '%':
        case 'and':
        case 'or':
          return true;
      }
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
    if (_scssLess) return _scssLessAtRule(atRule);
    return _cssAtRule(atRule);
  }

  CssNavNode _cssAtRule(CssAtRule atRule) {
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

  // ---- SCSS / LESS at-rules ------------------------------------------------

  CssNavNode _scssLessAtRule(CssAtRule atRule) {
    switch (atRule.lowerName) {
      case 'import':
      case 'import-once':
        // Upstream LESS parses `@import-once` as an Import node too.
        return _scssLessImport(atRule);
      case 'use':
        return _moduleStatement(atRule, CssNavType.use, CssNavReferenceType.module);
      case 'forward':
        return _moduleStatement(
          atRule,
          CssNavType.forward,
          CssNavReferenceType.forward,
        );
      case 'if':
        return _ifStatementNode(atRule);
      case 'while':
        return _whileStatementNode(atRule);
      case 'for':
        return _forStatementNode(atRule);
      case 'each':
        return _eachStatementNode(atRule);
      case 'return':
        if (atRule.kind == CssAtRuleKind.other) {
          return _expressionStatementNode(atRule, CssNavType.returnStatement);
        }
        // Outside a `@function` body upstream falls through to the generic
        // unknown-at-rule parse: only the at-keyword becomes a node.
        return _unknownAtRule(atRule);
      case 'debug':
      case 'warn':
      case 'error':
        return _expressionStatementNode(atRule, CssNavType.debug);
      case 'content':
        return _mixinContentReferenceNode(atRule);
      case 'at-root':
        return _atRootNode(atRule);
      case 'keyframes':
        return _scssKeyframes(atRule);
      case 'media':
        return _scssMedia(atRule);
      case 'supports':
        return _scssSupports(atRule);
    }
    return _cssAtRule(atRule);
  }

  /// SCSS/LESS `@media`: the completion parser keeps no prelude node, so the
  /// upstream `Media > Medialist > MediaQuery > (Identifier, MediaCondition >
  /// MediaFeature)` tree is rebuilt from the prelude tokens.
  CssNavNode _scssMedia(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.media,
      atRule.start,
      atRule.end,
    );
    final int keywordEnd = _atKeywordEnd(atRule.start);
    final int blockStart = atRule.block?.start ?? atRule.end;
    final List<CssToken> all = _tokensIn(keywordEnd, blockStart);
    if (all.isNotEmpty) {
      final CssNavNode medialist = CssNavNode(
        CssNavType.undefined,
        all.first.start,
        all.last.end,
      );
      node.add(medialist);
      final List<List<CssToken>> queries = <List<CssToken>>[];
      List<CssToken> current = <CssToken>[];
      int depth = 0;
      for (final CssToken token in all) {
        if (token.type == CssTokenType.parenL) depth++;
        if (token.type == CssTokenType.parenR) depth--;
        if (depth == 0 && token.type == CssTokenType.comma) {
          if (current.isNotEmpty) queries.add(current);
          current = <CssToken>[];
          continue;
        }
        current.add(token);
      }
      if (current.isNotEmpty) queries.add(current);
      for (final List<CssToken> queryTokens in queries) {
        medialist.add(_scssMediaQuery(queryTokens));
      }
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  CssNavNode _scssMediaQuery(List<CssToken> tokens) {
    final CssNavNode query = CssNavNode(
      CssNavType.mediaQuery,
      tokens.first.start,
      tokens.last.end,
    );
    final List<CssNavNode> identifiers = <CssNavNode>[];
    final List<CssNavNode> features = <CssNavNode>[];
    int i = 0;
    while (i < tokens.length) {
      final CssToken token = tokens[i];
      if (token.type == CssTokenType.parenL) {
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
        if (close < 0) break;
        final int innerStart = token.end;
        final int innerEnd = tokens[close].start;
        final CssNavNode feature = _mediaFeatureFromTokens(innerStart, innerEnd);
        features.add(feature);
        i = close + 1;
        continue;
      }
      if (token.type == CssTokenType.ident &&
          !_isMediaKeyword(token.text)) {
        identifiers.add(_identifierNode(token.start, token.end));
      }
      i++;
    }
    // Upstream emits the media-type identifiers, then one MediaCondition
    // wrapping all parenthesized features.
    for (final CssNavNode identifier in identifiers) {
      query.add(identifier);
    }
    if (features.isNotEmpty) {
      // The condition spans from the opening `(` of the first feature to the
      // closing `)` of the last one.
      final int start = _parenBefore(text, features.first.start);
      final int end = _parenAfter(text, features.last.end);
      final CssNavNode condition = CssNavNode(
        CssNavType.mediaCondition,
        start >= 0 ? start : features.first.start,
        end >= 0 ? end : features.last.end,
      );
      query.add(condition);
      for (final CssNavNode feature in features) {
        condition.add(feature);
      }
    }
    return query;
  }

  int _parenBefore(String source, int offset) {
    for (int i = offset; i >= 0; i--) {
      final int code = source.codeUnitAt(i);
      if (code == 0x29) return -1;
      if (code == 0x28) return i;
      if (code != 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) {
        // only allow whitespace between the parenthesis and the feature
      }
    }
    return -1;
  }

  int _parenAfter(String source, int offset) {
    for (int i = offset; i < source.length; i++) {
      final int code = source.codeUnitAt(i);
      if (code == 0x28) return -1;
      if (code == 0x29) return i + 1;
    }
    return -1;
  }

  /// SCSS/LESS `@supports`: rebuild the upstream
  /// `Supports > SupportsCondition > SupportsCondition > Declaration` tree
  /// from the parenthesized prelude declarations.
  CssNavNode _scssSupports(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.supports,
      atRule.start,
      atRule.end,
    );
    final int keywordEnd = _atKeywordEnd(atRule.start);
    final int blockStart = atRule.block?.start ?? atRule.end;
    final List<CssToken> tokens = _tokensIn(keywordEnd, blockStart);
    int i = 0;
    while (i < tokens.length) {
      final CssToken token = tokens[i];
      if (token.type != CssTokenType.parenL) {
        i++;
        continue;
      }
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
      if (close < 0) break;
      final int parenStart = token.start;
      final int parenEnd = tokens[close].end;
      final CssDeclaration? declaration = _declarationFromTokens(
        tokens.sublist(i + 1, close),
      );
      if (declaration != null) {
        final CssNavNode outer = CssNavNode(
          CssNavType.supportsCondition,
          parenStart,
          parenEnd,
        );
        node.add(outer);
        final CssNavNode inner = CssNavNode(
          CssNavType.supportsCondition,
          parenStart,
          parenEnd,
        );
        outer.add(inner);
        inner.add(_declaration(declaration));
      }
      i = close + 1;
    }
    final CssDeclarations? block = atRule.block;
    if (block != null) node.add(_declarations(block));
    return node;
  }

  /// Rebuilds a `(property: value)` declaration from prelude tokens.
  CssDeclaration? _declarationFromTokens(List<CssToken> tokens) {
    if (tokens.isEmpty) return null;
    final int colonIndex = tokens.indexWhere(
      (CssToken token) => token.type == CssTokenType.colon,
    );
    if (colonIndex <= 0 || colonIndex + 1 >= tokens.length) return null;
    final CssToken name = tokens.first;
    if (name.type != CssTokenType.ident) return null;
    final List<CssToken> valueTokens = tokens.sublist(colonIndex + 1);
    final int valueStart = valueTokens.first.start;
    final int valueEnd = valueTokens.last.end;
    final CssValueExpression value = CssValueExpression(valueStart, valueEnd);
    for (final CssNode item in _itemsFromRange(valueStart, valueEnd)) {
      value.addChild(item);
    }
    final CssProperty property = CssProperty(name.start, name.end, name.text);
    return CssDeclaration(
      start: name.start,
      end: valueEnd,
      property: property,
      value: value,
    );
  }

  /// SCSS/LESS `@import`: upstream `Import` excludes the terminating `;` and
  /// keeps each string literal as a `StringLiteral` child.
  CssNavNode _scssLessImport(CssAtRule atRule) {
    final int end = atRule.semicolonOffset ?? atRule.end;
    final CssNavNode node = CssNavNode(
      CssNavType.importRule,
      atRule.start,
      end,
    );
    for (final CssNode child in atRule.children) {
      if (child is CssStringLiteral) {
        node.add(
          CssNavNode(CssNavType.stringLiteral, child.start, child.end),
        );
      }
    }
    return node;
  }

  /// SCSS `@use` / `@forward`: the string literal child plus the `as <name>`
  /// identifier (Module / Forward reference type).
  CssNavNode _moduleStatement(CssAtRule atRule, int navType, int referenceType) {
    final CssNavNode node = CssNavNode(navType, atRule.start, atRule.end);
    final List<CssToken> tokens = _tokensIn(atRule.start, atRule.end);
    for (int i = 0; i < tokens.length; i++) {
      if (tokens[i].type == CssTokenType.ident &&
          tokens[i].text.toLowerCase() == 'as' &&
          i + 1 < tokens.length &&
          tokens[i + 1].type == CssTokenType.ident) {
        final CssToken name = tokens[i + 1];
        final CssNavNode identifier = _identifierNode(name.start, name.end);
        identifier.referenceTypes = <int>[referenceType];
        node.add(identifier);
        break;
      }
    }
    for (final CssNode child in atRule.children) {
      if (child is CssStringLiteral) {
        node.add(
          CssNavNode(CssNavType.stringLiteral, child.start, child.end),
        );
      } else if (child.type == CssNodeType.forwardVisibility) {
        node.add(_forwardVisibilityNode(child));
      }
    }
    final CssNavNode? configs = _moduleConfigurationList(atRule, tokens);
    if (configs != null) node.add(configs);
    return node;
  }

  /// SCSS `@forward "x" show $a, b;` / `hide ...`: upstream
  /// `ForwardVisibility > (Identifier, VariableName, Identifier)`.
  CssNavNode _forwardVisibilityNode(CssNode visibility) {
    final CssNavNode node = CssNavNode(
      CssNavType.undefined,
      visibility.start,
      visibility.end,
    );
    for (final CssNode child in visibility.children) {
      if (child is CssVariable) {
        node.add(CssNavNode(CssNavType.variableName, child.start, child.end));
      } else if (child is CssIdentifier) {
        node.add(_identifierNode(child.start, child.end));
      }
    }
    return node;
  }

  /// `@use ... with ($x: value)` / `@forward ... with (...)`: upstream
  /// `Use/Forward > Nodelist > ModuleConfiguration > (Expression, Variable)`.
  /// The completion parser drops the `$name` configuration variables, so the
  /// list is rebuilt from the statement tokens.
  CssNavNode? _moduleConfigurationList(
    CssAtRule atRule,
    List<CssToken> tokens,
  ) {
    // Wave153: the completion parser now keeps the upstream AST
    // `Use/Forward > Nodelist > ModuleConfiguration > (value, Variable)`.
    // Build the nav subtree directly from those nodes; the token scan below
    // remains as the fallback for malformed preludes.
    final CssNode? configList = _childOfType(
      atRule.children,
      CssNodeType.nodelist,
    );
    if (configList != null &&
        configList.children.any(
          (CssNode child) =>
              child.type == CssNodeType.moduleConfiguration,
        )) {
      final CssNavNode list = CssNavNode(
        CssNavType.undefined,
        configList.start,
        configList.end,
      )..isNodelist = true;
      for (final CssNode configNode in configList.children) {
        if (configNode.type != CssNodeType.moduleConfiguration) continue;
        final CssNavNode config = CssNavNode(
          CssNavType.moduleConfiguration,
          configNode.start,
          configNode.end,
        );
        for (final CssNode child in configNode.children) {
          if (child is CssValueExpression) {
            config.add(_expression(child));
          } else if (child is CssVariable) {
            config.add(
              CssNavNode(CssNavType.variableName, child.start, child.end),
            );
          } else if (child is CssIdentifier) {
            config.add(_identifierNode(child.start, child.end));
          }
        }
        list.add(config);
      }
      if (list.children.isNotEmpty) return list;
    }
    int withIndex = -1;
    for (int i = 0; i < tokens.length; i++) {
      if (tokens[i].type == CssTokenType.ident &&
          tokens[i].text.toLowerCase() == 'with') {
        withIndex = i;
        break;
      }
    }
    if (withIndex < 0) return null;
    final int open = withIndex + 1;
    if (open >= tokens.length || tokens[open].type != CssTokenType.parenL) {
      return null;
    }
    int depth = 0;
    int close = -1;
    for (int i = open; i < tokens.length; i++) {
      if (tokens[i].type == CssTokenType.parenL) depth++;
      if (tokens[i].type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) {
          close = i;
          break;
        }
      }
    }
    if (close < 0) return null;
    final List<CssToken> inner = tokens.sublist(open + 1, close);
    final List<List<CssToken>> segments = <List<CssToken>>[];
    List<CssToken> current = <CssToken>[];
    int innerDepth = 0;
    for (final CssToken token in inner) {
      if (token.type == CssTokenType.parenL ||
          token.type == CssTokenType.bracketL) {
        innerDepth++;
      } else if (token.type == CssTokenType.parenR ||
          token.type == CssTokenType.bracketR) {
        innerDepth--;
      }
      if (innerDepth == 0 && token.type == CssTokenType.comma) {
        if (current.isNotEmpty) segments.add(current);
        current = <CssToken>[];
        continue;
      }
      current.add(token);
    }
    if (current.isNotEmpty) segments.add(current);
    if (segments.isEmpty) return null;
    final CssNavNode list = CssNavNode(
      CssNavType.undefined,
      segments.first.first.start,
      segments.last.last.end,
    )..isNodelist = true;
    for (final List<CssToken> segment in segments) {
      int colon = -1;
      int colonDepth = 0;
      for (int i = 0; i < segment.length; i++) {
        final CssToken token = segment[i];
        if (token.type == CssTokenType.parenL ||
            token.type == CssTokenType.bracketL) {
          colonDepth++;
        } else if (token.type == CssTokenType.parenR ||
            token.type == CssTokenType.bracketR) {
          colonDepth--;
        } else if (colonDepth == 0 && token.type == CssTokenType.colon) {
          colon = i;
          break;
        }
      }
      if (colon <= 0 || colon + 1 >= segment.length) continue;
      final CssToken name = segment.first;
      if (name.type != CssTokenType.dollar) continue;
      int varEnd = name.end;
      final int colonTokenIndex = colon;
      if (segment.length > 1 &&
          segment[1].type == CssTokenType.ident &&
          segment[1].start == name.end) {
        varEnd = segment[1].end;
      } else {
        continue;
      }
      final List<CssToken> valueTokens = segment.sublist(colonTokenIndex + 1);
      final int valueStart = valueTokens.first.start;
      final int valueEnd = valueTokens.last.end;
      final CssNavNode config = CssNavNode(
        CssNavType.moduleConfiguration,
        name.start,
        valueEnd,
      );
      CssNavNode? expression;
      for (final CssNode child in atRule.children) {
        if (child is CssValueExpression &&
            child.start >= valueStart &&
            child.end <= valueEnd) {
          expression = _expression(child);
          break;
        }
      }
      if (expression == null) {
        final List<CssNode> items = _itemsFromRange(valueStart, valueEnd);
        expression = _expressionFromItems(valueStart, valueEnd, items);
      }
      config.add(expression);
      config.add(CssNavNode(CssNavType.variableName, name.start, varEnd));
      list.add(config);
    }
    if (list.children.isEmpty) return null;
    list.start = list.children.first.start;
    list.end = list.children.last.end;
    return list;
  }

  CssNavNode _ifStatementNode(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.ifStatement,
      atRule.start,
      atRule.end,
    );
    bool sawBody = false;
    for (final CssNode child in atRule.children) {
      if (child is CssValueExpression) {
        node.add(_expression(child));
      } else if (child is CssDeclarations) {
        if (!sawBody) {
          node.add(_declarations(child));
          sawBody = true;
        } else {
          // Plain `@else { ... }`: upstream ElseStatement wraps the body.
          final CssNavNode elseNode = CssNavNode(
            CssNavType.elseStatement,
            child.start,
            child.end,
          );
          elseNode.add(_declarations(child));
          node.add(elseNode);
        }
      } else if (child is CssAtRule && child.lowerName == 'if') {
        node.add(_ifStatementNode(child));
      }
    }
    return node;
  }

  CssNavNode _whileStatementNode(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.whileStatement,
      atRule.start,
      atRule.end,
    );
    for (final CssNode child in atRule.children) {
      if (child is CssValueExpression) {
        _addConditionBinaries(node, child);
      } else if (child is CssDeclarations) {
        node.add(_declarations(child));
      }
    }
    return node;
  }

  /// Upstream `@for` / `@while` conditions add the `_parseBinaryExpr()` node
  /// directly (no `Expression` wrapper).
  void _addConditionBinaries(CssNavNode parent, CssValueExpression value) {
    final CssNavNode expression = _expression(value);
    for (final CssNavNode child in expression.children) {
      parent.add(child);
    }
  }

  CssNavNode _forStatementNode(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.forStatement,
      atRule.start,
      atRule.end,
    );
    for (final CssNode child in atRule.children) {
      if (child is CssVariable) {
        final CssNavNode variable = _variableNode(child);
        node.add(variable);
        node.loopVariables.add(variable);
      } else if (child is CssValueExpression) {
        _addConditionBinaries(node, child);
      } else if (child is CssDeclarations) {
        node.add(_declarations(child));
      }
    }
    return node;
  }

  CssNavNode _eachStatementNode(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.eachStatement,
      atRule.start,
      atRule.end,
    );
    final List<CssVariable> variables = <CssVariable>[];
    for (final CssNode child in atRule.children) {
      if (child is CssVariable) variables.add(child);
    }
    if (variables.isNotEmpty) {
      final CssNavNode list = CssNavNode(
        CssNavType.undefined,
        variables.first.start,
        variables.last.end,
      )..isNodelist = true;
      for (final CssVariable variable in variables) {
        final CssNavNode nodeVariable = _variableNode(variable);
        list.add(nodeVariable);
        node.loopVariables.add(nodeVariable);
      }
      node.add(list);
    }
    for (final CssNode child in atRule.children) {
      if (child is CssValueExpression) {
        node.add(_expression(child));
      } else if (child is CssDeclarations) {
        node.add(_declarations(child));
      }
    }
    return node;
  }

  CssNavNode _expressionStatementNode(CssAtRule atRule, int navType) {
    final CssNavNode node = CssNavNode(navType, atRule.start, atRule.end);
    for (final CssNode child in atRule.children) {
      if (child is CssValueExpression) node.add(_expression(child));
    }
    return node;
  }

  /// SCSS `@content` / `@content(...)`: upstream MixinContentReference with a
  /// Nodelist of FunctionArguments.
  CssNavNode _mixinContentReferenceNode(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.mixinContentReference,
      atRule.start,
      atRule.end,
    );
    final List<CssFunctionArgument> arguments = <CssFunctionArgument>[];
    for (final CssNode child in atRule.children) {
      if (child is CssFunctionArgument) arguments.add(child);
    }
    if (arguments.isNotEmpty) {
      final CssNavNode list = CssNavNode(
        CssNavType.undefined,
        arguments.first.start,
        arguments.last.end,
      )..isNodelist = true;
      for (final CssFunctionArgument argument in arguments) {
        list.add(_functionArgument(argument));
      }
      node.add(list);
    }
    return node;
  }

  /// SCSS `@at-root` is a RuleSet upstream. Simple `@at-root .x { ... }` is
  /// modelled with the upstream selector shape; query forms are tolerated.
  CssNavNode _atRootNode(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.ruleset,
      atRule.start,
      atRule.end,
    );
    // Wave153: the parser's synthetic at-root selector nodes mirror upstream
    // `Ruleset > Nodelist > Selector > (SimpleSelector placeholder + trailing
    // compounds)` (and comma-separated trailing selectors). Build the nav
    // tree from them so query variants, selector lists, interpolation and
    // pseudo/combinator selectors match upstream; the token fallback below
    // remains for malformed headers.
    List<CssNode> wrappers = <CssNode>[];
    int listStart = atRule.start;
    int listEnd = atRule.start;
    final CssNode? selectorList = _childOfType(
      atRule.children,
      CssNodeType.nodelist,
    );
    if (selectorList != null) {
      for (final CssNode child in selectorList.children) {
        if (child.type == CssNodeType.compoundSelector) wrappers.add(child);
      }
      if (wrappers.isNotEmpty) {
        listStart = selectorList.start;
        listEnd = selectorList.end;
      }
    }
    if (wrappers.isEmpty) {
      for (final CssNode child in atRule.children) {
        if (child.type == CssNodeType.compoundSelector) wrappers.add(child);
      }
      if (wrappers.isNotEmpty) {
        listStart = wrappers.first.start;
        listEnd = wrappers.last.end;
      }
    }
    if (wrappers.isNotEmpty) {
      final CssNavNode list = CssNavNode(
        CssNavType.undefined,
        listStart,
        listEnd,
      )..isNodelist = true;
      node.add(list);
      for (final CssNode wrapper in wrappers) {
        final CssNavNode selector = CssNavNode(
          CssNavType.selector,
          wrapper.start,
          wrapper.end,
        );
        list.add(selector);
        CssNavNode? segment;
        for (final CssNode part in wrapper.children) {
          if (part.type == CssNodeType.preludeTerm) {
            final CssNavNode simple = CssNavNode(
              CssNavType.simpleSelector,
              part.start,
              part.end,
            );
            final CssNavNode placeholder = CssNavNode(
              CssNavType.selectorPlaceholder,
              part.start,
              part.end,
            );
            simple.add(placeholder);
            for (final CssNode child in part.children) {
              if (child.type == CssNodeType.tagSelector ||
                  child.type == CssNodeType.identifier) {
                placeholder.add(_identifierNode(child.start, child.end));
              }
            }
            selector.add(simple);
            segment = simple;
            continue;
          }
          if (part.type == CssNodeType.combinator) {
            selector.add(_combinator(part));
            segment = null;
            continue;
          }
          if (part.type == CssNodeType.compoundSelector) {
            final CssNavNode target = CssNavNode(
              CssNavType.simpleSelector,
              part.start,
              part.end,
            );
            selector.add(target);
            _addCompoundParts(target, part);
            segment = target;
            continue;
          }
          if (segment != null && part.start > segment.end) segment = null;
          segment ??= _newSegment(selector, part);
          _addSelectorPart(segment, part);
        }
      }
      if (atRule.block != null) node.add(_declarations(atRule.block!));
      return node;
    }
    final int keywordEnd = _atKeywordEnd(atRule.start);
    final int blockStart = atRule.block?.start ?? atRule.end;
    final List<CssToken> tokens = _tokensIn(keywordEnd, blockStart);
    // Split the prelude tokens at top-level whitespace into `@at-root` and
    // selector segments: upstream parses `@at-root` as a SelectorPlaceholder
    // SimpleSelector followed by the trailing selector's SimpleSelectors.
    final CssNavNode list = CssNavNode(
      CssNavType.undefined,
      atRule.start + 1,
      blockStart > atRule.start + 1 ? _trimEnd(keywordEnd, blockStart) : atRule.start + 1,
    )..isNodelist = true;
    node.add(list);
    if (tokens.isNotEmpty) {
      final CssNavNode selector = CssNavNode(
        CssNavType.selector,
        atRule.start,
        list.end,
      );
      list.add(selector);
      final CssNavNode root = CssNavNode(
        CssNavType.simpleSelector,
        atRule.start,
        keywordEnd,
      );
      root.add(
        CssNavNode(CssNavType.selectorPlaceholder, atRule.start, keywordEnd),
      );
      selector.add(root);
      final List<CssToken> rest = tokens.where(
        (CssToken token) => token.start >= keywordEnd,
      ).toList();
      if (rest.isNotEmpty) {
        final CssNavNode tail = _simpleSelectorFromTokens(rest);
        selector.add(tail);
      }
      list.start = atRule.start;
      list.end = selector.end;
    }
    if (atRule.block != null) node.add(_declarations(atRule.block!));
    return node;
  }

  CssNavNode _scssKeyframes(CssAtRule atRule) {
    final CssNavNode node = CssNavNode(
      CssNavType.keyframe,
      atRule.start,
      atRule.end,
    );
    // Upstream `Keyframe.getIdentifier()` is the whole identifier node the
    // SCSS/LESS parser built: `#{...}` interpolation pieces included
    // (`@keyframes #{$name}` -> one identifier spanning `#{$name}`), and no
    // identifier node at all when it failed (`@keyframes;` / `@keyframes {`,
    // where the at-rule's range spans the resynced following tokens).
    final CssNode? identifier = atRule.keyframeIdentifier;
    if (identifier != null) {
      final CssNavNode identifierNode = _identifierNode(
        identifier.start,
        identifier.end,
      );
      identifierNode.referenceTypes = <int>[CssNavReferenceType.keyframe];
      node.add(identifierNode);
      node.keyframeIdentifier = identifierNode;
    }
    final int keywordEnd = _atKeywordEnd(atRule.start);
    if (identifier == null && atRule.block != null) {
      // Fallback for a parser shape that did not attach `keyframeIdentifier`
      // (no block: the missing-identifier recovery has no prelude at all).
      final List<CssToken> tokens = _tokensIn(keywordEnd, atRule.block!.start);
      for (final CssToken token in tokens) {
        if (token.type == CssTokenType.ident) {
          final CssNavNode identifier = _identifierNode(
            token.start,
            token.end,
          );
          identifier.referenceTypes = <int>[CssNavReferenceType.keyframe];
          node.add(identifier);
          node.keyframeIdentifier = identifier;
          break;
        }
      }
    }
    node.add(CssNavNode(CssNavType.undefined, atRule.start, keywordEnd));
    final CssDeclarations? block = atRule.block;
    if (block != null) {
      final CssNavNode declarations = CssNavNode(
        CssNavType.declarations,
        block.start,
        block.end,
      );
      for (final CssNode child in block.children) {
        if (child is CssRuleSet) {
          declarations.add(_scssKeyframeSelector(child));
        }
      }
      node.add(declarations);
    }
    return node;
  }

  CssNavNode _scssKeyframeSelector(CssRuleSet rule) {
    final CssNavNode node = CssNavNode(
      CssNavType.keyframeSelector,
      rule.start,
      rule.end,
    );
    final CssSelectorList? selectors = rule.selectorList;
    if (selectors != null) {
      for (final CssSelector selector
          in selectors.children.whereType<CssSelector>()) {
        final String text = slice(selector.start, selector.end);
        if (RegExp(r'^(from|to)$', caseSensitive: false).hasMatch(text)) {
          node.add(_identifierNode(selector.start, selector.end));
        }
      }
    }
    final CssDeclarations? declarations = rule.declarations;
    if (declarations != null) node.add(_declarations(declarations));
    return node;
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
      if (value != null) {
        _addPreludeValueLeaves(node, value.children);
        _appendUrlLiterals(node, value.start, value.end);
      }
      return node;
    }
    _addPreludeValueLeaves(node, feature.children);
    _appendUrlLiterals(node, feature.start + 1, feature.end - 1);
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
        if (declaration != null) {
          final CssNavNode declarationNode = _declaration(declaration);
          final CssValueExpression? value = declaration.value;
          final CssNavNode? valueNode = declarationNode.valueChild;
          if (value != null && valueNode != null) {
            _appendUrlLiterals(valueNode, value.start, value.end);
          }
          group.add(declarationNode);
        }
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
        _appendUrlLiterals(
          feature,
          valueTokens.first.start,
          valueTokens.last.end,
        );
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
    _appendUrlLiterals(feature, start, end);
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

  /// Adds `URILiteral` nodes for `url(...)` / `url-prefix(...)` functions in
  /// a raw at-rule prelude range.
  ///
  /// Upstream `_parseMediaFeatureValue` / supports `_tryToParseDeclaration`
  /// parse real function nodes (so `findDocumentLinks` sees the `URILiteral`
  /// child), while this port's prelude token trees keep only term leaves
  /// (`_addPreludeValueLeaves` / `_mediaFeatureFromTokens`). Re-adding the URI
  /// nodes here restores document-link parity for
  /// `@supports (background: url(x.png))`, `@media (foo: url(x.png))` and
  /// `@container (foo: url(x.png))` (including nested functions like
  /// `linear-gradient(red, url(x.png))`) without changing the existing leaf
  /// shape the navigation/hover oracles pin.
  void _appendUrlLiterals(CssNavNode parent, int start, int end) {
    final List<CssToken> tokens = _tokensIn(start, end);
    int index = 0;
    while (index < tokens.length) {
      final CssToken token = tokens[index];
      final String lower = token.type == CssTokenType.ident
          ? token.text.toLowerCase()
          : '';
      if ((lower == 'url' || lower == 'url-prefix') &&
          index + 1 < tokens.length &&
          tokens[index + 1].type == CssTokenType.parenL &&
          tokens[index + 1].start == token.end) {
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
        final int urlEnd = close >= 0 ? tokens[close].end : tokens.last.end;
        final CssNavNode node = CssNavNode(
          CssNavType.uriLiteral,
          token.start,
          urlEnd,
        );
        final int parenEnd = close >= 0 ? tokens[close].start : urlEnd;
        final int innerStart = _trimStart(tokens[index + 1].end, parenEnd);
        final int innerEnd = _trimEnd(tokens[index + 1].end, parenEnd);
        if (innerStart < innerEnd) {
          node.add(CssNavNode(CssNavType.undefined, innerStart, innerEnd));
        }
        parent.add(node);
        index = close >= 0 ? close + 1 : tokens.length;
        continue;
      }
      index++;
    }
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

/// Synthetic SCSS module member pair (`t.$primary`, `m.div(...)`).
class _ModuleMemberItem extends CssNode {
  _ModuleMemberItem(
    int start,
    int end,
    this.qualifier,
    this.member,
  ) : super(CssNodeType.term, start, end);

  final CssTerm qualifier;
  final CssNode member;
}

/// Synthetic LESS lookup pair (`@map[key]`).
class _LessLookupItem extends CssNode {
  _LessLookupItem(this.variable, this.bracket)
    : super(CssNodeType.term, variable.start, bracket.end);

  final CssVariable variable;
  final CssTerm bracket;
}

/// LESS namespace chain preceding a mixin reference.
class _LessNamespacePrefix {
  const _LessNamespacePrefix({required this.start, required this.namespaces});

  final int start;
  final List<({int start, int end})> namespaces;
}
