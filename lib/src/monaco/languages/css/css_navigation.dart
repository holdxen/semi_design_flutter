// CSS definitions / references / document highlights / rename.
//
// Port of `vscode-css-languageservice`'s navigation service
// (`services/cssNavigation.js`) plus the symbol scope it depends on
// (`parser/cssSymbolScope.js`), which Monaco's CSS worker uses for:
//
//   findDefinition        -> CssNavigation.findDefinition
//   findReferences        -> CssNavigation.findReferences
//   findDocumentHighlights-> CssNavigation.findDocumentHighlights
//   prepareRename         -> CssNavigation.prepareRename
//   doRename              -> CssNavigation.doRename
//
// The upstream algorithm is:
//   1. `getNodeAtOffset(stylesheet, offset)`: the *shortest* node containing
//      the offset (a later pre-order node wins a tie).
//   2. `Symbols.findSymbolFromNode(node)`: resolve a symbol by walking the
//      scope chain built from `Ruleset` selectors (Rule), `@keyframes` names
//      (Keyframe) and `--custom-property` declarations (Variable).
//   3. `findDocumentHighlights` walks the whole stylesheet; for a resolved
//      symbol it keeps the nodes `matchesSymbol` (same text, same reference
//      types, same scope symbol) and stops descending into a match; without a
//      symbol it falls back to `same node type + same text`.
//   4. `prepareRename` returns the highlight node range; `doRename` replaces
//      every highlighted range with the new name.
//
// The node tree this walks is the upstream-shaped one from
// `css_navigation_ast.dart`; every quirk below is upstream behavior, not a
// port choice:
//   * go-to-definition does *not* promote `Identifier` → `ClassSelector`
//     (highlights do), so `.foo {}` has no definition for `foo` while its
//     highlights work (`SELECTOR.foo` symbols are named with the leading `.`);
//   * `#id` selectors resolve definitions (the identifier child is omitted
//     for hash tokens, so the name includes `#`), class selectors do not;
//   * declarations/values mostly fall back to text+type matches;
//   * `animation`/`animation-name` values referencing a `@keyframes` name
//     highlight through the Keyframe symbol;
//   * highlight kinds: Selector = Write, custom-property Identifier in a
//     Property = Write, Identifier whose parent is a FunctionDeclaration,
//     MixinDeclaration, Keyframe, VariableDeclaration or FunctionParameter =
//     Write, everything else = Read.
//
// SCSS / LESS (wave143): for `languageId` `scss` / `less` the service parses
// with `css_scss_less_parser.dart`, and `css_navigation_ast.dart` rebuilds
// the upstream-shaped SCSS/LESS node tree from that completion parser AST
// (variables, mixins, functions, parameters, function/mixin arguments, loop
// bindings, interpolation, placeholders, `@extend` targets, nested
// properties, `@media`/`@supports` preludes, `@at-root`, imports and module
// namespaces, LESS guards/namespaces/lookups/selector-level `:extend`). The
// same `Symbols` scope runs the upstream rules: variable/mixin/function/
// parameter/loop symbols live in the enclosing `Declarations` scope, call
// identifiers carry Mixin/Function reference types (LESS argument-less
// mixin references add Rule), an `Interpolation` node is promoted to its
// parent before resolving, a `FunctionParameter` child resolves in the body
// `Declarations` scope and a `FunctionArgument` child of a function call
// resolves in the called `@function`'s body scope. The oracle is
// `reference/upstream_scss_less_navigation_reference.json` (34 fixtures /
// 2,961 positions; 33 covered fixtures at exact parity + 1 documented
// parser-shape deviation).
//
// Documented deviations from upstream (see also `css_navigation_ast.dart`):
//   * custom property *sets* (`--x: { ... }`) are parsed as nested rules by
//     this port's parser, so their navigation shape differs (upstream
//     `CustomPropertyDeclaration` + `CustomPropertySet`);
//   * `[grid-line-names]` and `U+xxxx` unicode ranges inside values are not
//     modeled as upstream `GridLine`/`UnicodeRange` nodes;
//   * SCSS/LESS residual: LESS block-level `&:extend(.foo);` inside a
//     declarations block is dropped by the completion parser, so the upstream
//     `ExtendsReference` target is missing there (`covered:false` fixture
//     `less_extend_block`); selector-level `.bar:extend(.foo)` and SCSS
//     `@extend` targets are covered;
//   * SCSS/LESS formatting remains CSS-only; `@page` margin boxes and some
//     CSS prelude shapes stay approximated as listed in
//     `css_navigation_ast.dart`;
//   * the core is single-document, so `CssLocation.uri` is `null` (the
//     provider adapters keep the location document-local).
//
// Pure Dart: `CssParseResult`, `Position`, `Range`; no Flutter/controller.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_formatter.dart' show CssTextEdit;
import 'css_navigation_ast.dart';
import 'css_parser.dart';

/// One navigation location (upstream LSP `Location`).
///
/// The CSS core is text-in/value-out for a single document, so [uri] is
/// always null here; provider adapters return document-local locations.
class CssLocation {
  const CssLocation({required this.range, this.uri});

  final Range range;
  final String? uri;

  @override
  String toString() => 'CssLocation($range)';
}

/// Document highlight kinds with the LSP/upstream numbering
/// (`DocumentHighlightKind`: text=1, read=2, write=3).
enum CssDocumentHighlightKind {
  text(1),
  read(2),
  write(3);

  const CssDocumentHighlightKind(this.lspValue);

  final int lspValue;
}

/// One document highlight (upstream LSP `DocumentHighlight`).
class CssDocumentHighlight {
  const CssDocumentHighlight({required this.range, required this.kind});

  final Range range;
  final CssDocumentHighlightKind kind;

  @override
  String toString() => 'CssDocumentHighlight(${kind.name}, $range)';
}

/// The CSS / SCSS / LESS navigation features sharing one upstream-shaped
/// AST and the upstream `Symbols` scope.
class CssNavigation {
  CssNavigation(this.parseResult) : ast = CssNavigationAst.fromParseResult(parseResult);

  final CssParseResult parseResult;
  final CssNavigationAst ast;

  // -------------------------------------------------------------------------
  // Public feature surface.
  // -------------------------------------------------------------------------

  /// Upstream `findDefinition`: the range of the symbol declaration at
  /// [position], or null when the position resolves no symbol.
  CssLocation? findDefinition(Position position) {
    final CssNavNode? node = _nodeAtOffset(position);
    if (node == null) return null;
    final _Symbol? symbol = _Symbols(ast).findSymbolFromNode(node);
    if (symbol == null) return null;
    return CssLocation(range: _rangeOf(symbol.node));
  }

  /// Upstream `findReferences`: every highlighted range as a location.
  ///
  /// Upstream derives references from document highlights, so the declaring
  /// occurrence is always included (`includeDeclaration` has no effect here).
  List<CssLocation> findReferences(Position position) {
    return <CssLocation>[
      for (final CssDocumentHighlight highlight in findDocumentHighlights(
        position,
      ))
        CssLocation(range: highlight.range),
    ];
  }

  /// Upstream `findDocumentHighlights`.
  List<CssDocumentHighlight> findDocumentHighlights(Position position) {
    final CssNavNode? node = _highlightNode(position);
    if (node == null) return <CssDocumentHighlight>[];
    final _Symbols symbols = _Symbols(ast);
    final _Symbol? symbol = symbols.findSymbolFromNode(node);
    final String name = ast.textOf(node);
    final List<CssDocumentHighlight> result = <CssDocumentHighlight>[];
    ast.stylesheet.walkPruned((CssNavNode candidate) {
      if (symbol != null) {
        if (symbols.matchesSymbol(candidate, symbol)) {
          result.add(
            CssDocumentHighlight(
              range: _rangeOf(candidate),
              kind: _highlightKind(candidate),
            ),
          );
          return false;
        }
      } else if (node.type == candidate.type && _matches(candidate, name)) {
        result.add(
          CssDocumentHighlight(
            range: _rangeOf(candidate),
            kind: _highlightKind(candidate),
          ),
        );
      }
      return true;
    });
    return result;
  }

  /// Upstream `prepareRename`: the range/placeholder of the highlight node.
  Range? prepareRename(Position position) {
    final CssNavNode? node = _highlightNode(position);
    if (node == null) return null;
    return _rangeOf(node);
  }

  /// Upstream `doRename` as single-document edits: replace every highlight
  /// range with [newName].
  List<CssTextEdit> doRename(Position position, String newName) {
    return <CssTextEdit>[
      for (final CssDocumentHighlight highlight in findDocumentHighlights(
        position,
      ))
        CssTextEdit(range: highlight.range, newText: newName),
    ];
  }

  // -------------------------------------------------------------------------
  // Node lookup (upstream `getNodeAtOffset`, `getHighlightNode`).
  // -------------------------------------------------------------------------

  CssNavNode? _nodeAtOffset(Position position) {
    final int offset = parseResult.document.offsetAt(position);
    final CssNavNode root = ast.stylesheet;
    if (offset < root.start || offset > root.end) return null;
    CssNavNode? candidate;
    root.walkPruned((CssNavNode node) {
      if (node.start <= offset && node.end >= offset) {
        if (candidate == null || node.length <= candidate!.length) {
          candidate = node;
        }
        return true;
      }
      return false;
    });
    return candidate;
  }

  /// Upstream `CSSNavigation.getHighlightNode`.
  CssNavNode? _highlightNode(Position position) {
    CssNavNode? node = _nodeAtOffset(position);
    if (node == null) return null;
    if (node.type == CssNavType.stylesheet ||
        node.type == CssNavType.declarations) {
      return null;
    }
    if (node.type == CssNavType.identifier &&
        node.parent != null &&
        node.parent!.type == CssNavType.classSelector) {
      node = node.parent;
    }
    return node;
  }

  Range _rangeOf(CssNavNode node) {
    final Position start = parseResult.document.positionAt(node.start);
    final Position end = parseResult.document.positionAt(node.end);
    return Range(
      start.lineNumber,
      start.column,
      end.lineNumber,
      end.column,
    );
  }

  bool _matches(CssNavNode node, String name) =>
      node.length == name.length && ast.textOf(node) == name;

  /// Upstream `getHighlightKind`.
  CssDocumentHighlightKind _highlightKind(CssNavNode node) {
    if (node.type == CssNavType.selector) {
      return CssDocumentHighlightKind.write;
    }
    if (node.type == CssNavType.identifier) {
      if (node.parent != null &&
          node.parent!.type == CssNavType.property &&
          node.isCustomProperty) {
        return CssDocumentHighlightKind.write;
      }
    }
    final CssNavNode? parent = node.parent;
    if (parent != null) {
      switch (parent.type) {
        case CssNavType.functionDeclaration:
        case CssNavType.mixinDeclaration:
        case CssNavType.keyframe:
        case CssNavType.variableDeclaration:
        case CssNavType.functionParameter:
          return CssDocumentHighlightKind.write;
      }
    }
    return CssDocumentHighlightKind.read;
  }
}

// ---------------------------------------------------------------------------
// Symbol scope (upstream `parser/cssSymbolScope.js`, CSS subset).
// ---------------------------------------------------------------------------

class _Symbol {
  _Symbol(this.name, this.value, this.node, this.type);

  final String name;
  final String? value;
  final CssNavNode node;
  final int type;
}

class _Scope {
  _Scope(this.offset, this.length);

  final int offset;
  final int length;
  final List<_Symbol> symbols = <_Symbol>[];
  _Scope? parent;
  final List<_Scope> children = <_Scope>[];

  void addChild(_Scope scope) {
    children.add(scope);
    scope.parent = this;
  }

  /// Upstream `Scope.findScope`.
  _Scope? findScope(int offset, [int length = 0]) {
    if ((this.offset <= offset && this.offset + this.length > offset + length) ||
        (this.offset == offset && this.length == length)) {
      return findInScope(offset, length);
    }
    return null;
  }

  _Scope findInScope(int offset, int length) {
    final int end = offset + length;
    int index = children.length;
    for (int i = 0; i < children.length; i++) {
      if (children[i].offset > end) {
        index = i;
        break;
      }
    }
    if (index == 0) return this;
    final _Scope res = children[index - 1];
    if (res.offset <= offset &&
        res.offset + res.length >= offset + length) {
      return res.findInScope(offset, length);
    }
    return this;
  }

  _Symbol? getSymbol(String name, int type) {
    for (final _Symbol symbol in symbols) {
      if (symbol.name == name && symbol.type == type) return symbol;
    }
    return null;
  }
}

class _Symbols {
  _Symbols(this.ast) {
    global = _Scope(0, 0x7fffffff);
    ast.stylesheet.walkPruned((CssNavNode node) {
      _visitNode(node);
      return true;
    });
  }

  final CssNavigationAst ast;
  late final _Scope global;

  // ---- ScopeBuilder.visitNode -------------------------------------------------

  /// Upstream `BodyDeclaration` node types (`node.parent.getParent()
  /// instanceof BodyDeclaration` in `Symbols.internalFindSymbol` and
  /// `ScopeBuilder.visitFunctionParameterNode`).
  static const Set<int> _bodyDeclarationTypes = <int>{
    CssNavType.ruleset,
    CssNavType.page,
    CssNavType.keyframe,
    CssNavType.fontFace,
    CssNavType.mixinDeclaration,
    CssNavType.mixinContentDeclaration,
    CssNavType.functionDeclaration,
    CssNavType.ifStatement,
    CssNavType.elseStatement,
    CssNavType.forStatement,
    CssNavType.eachStatement,
    CssNavType.whileStatement,
    CssNavType.media,
    CssNavType.supports,
    CssNavType.layer,
    CssNavType.propertyAtRule,
    CssNavType.document,
    CssNavType.container,
    CssNavType.viewport,
    CssNavType.unknownAtRule,
    CssNavType.keyframeSelector,
    CssNavType.nestedProperties,
    CssNavType.customPropertySet,
  };

  void _visitNode(CssNavNode node) {
    switch (node.type) {
      case CssNavType.keyframe:
        final String name = node.keyframeIdentifier == null
            ? ''
            : ast.textOf(node.keyframeIdentifier!);
        _addSymbol(node, name, null, CssNavReferenceType.keyframe);
      case CssNavType.customPropertyDeclaration:
        _visitCustomPropertyDeclaration(node);
      case CssNavType.variableDeclaration:
        _visitVariableDeclaration(node);
      case CssNavType.ruleset:
        _visitRuleSet(node);
      case CssNavType.mixinDeclaration:
        _visitNamedDeclaration(node, CssNavReferenceType.mixin);
      case CssNavType.functionDeclaration:
        _visitNamedDeclaration(node, CssNavReferenceType.function);
      case CssNavType.functionParameter:
        _visitFunctionParameter(node);
      case CssNavType.forStatement:
        _visitLoopBindings(node);
      case CssNavType.eachStatement:
        _visitLoopBindings(node);
      case CssNavType.declarations:
        _addScope(node);
      default:
        break;
    }
  }

  /// Upstream `Node.getParent()` skips `Nodelist` wrappers; `findAParent` and
  /// `accept` do not.
  CssNavNode? _getParent(CssNavNode node) {
    CssNavNode? parent = node.parent;
    while (parent != null && parent.isNodelist) {
      parent = parent.parent;
    }
    return parent;
  }

  CssNavNode? _firstChildOfType(CssNavNode node, int type) {
    for (final CssNavNode child in node.children) {
      if (child.type == type) return child;
    }
    return null;
  }

  CssNavNode? _declarationsOf(CssNavNode node) =>
      _firstChildOfType(node, CssNavType.declarations);

  /// Upstream `ScopeBuilder.visitVariableDeclarationNode`.
  void _visitVariableDeclaration(CssNavNode node) {
    final CssNavNode? variable = node.variableChild;
    if (variable == null) return;
    final String name = ast.textOf(variable);
    final String? value =
        node.valueChild == null ? null : ast.textOf(node.valueChild!);
    _addSymbol(node, name, value, CssNavReferenceType.variable);
  }

  /// Upstream `ScopeBuilder.visitNode` for `MixinDeclaration` /
  /// `FunctionDeclaration`: the identifier text is the symbol name and the
  /// declaration node itself is the definition range.
  void _visitNamedDeclaration(CssNavNode node, int referenceType) {
    final CssNavNode? identifier = _firstChildOfType(
      node,
      CssNavType.identifier,
    );
    if (identifier == null) return;
    _addSymbol(node, ast.textOf(identifier), null, referenceType);
  }

  /// Upstream `ScopeBuilder.visitFunctionParameterNode`: parameters live in
  /// the body `Declarations` scope (the definition range is the
  /// `FunctionParameter` node).
  void _visitFunctionParameter(CssNavNode node) {
    final CssNavNode? parent = _getParent(node);
    if (parent == null || !_bodyDeclarationTypes.contains(parent.type)) {
      return;
    }
    final CssNavNode? declarations = _declarationsOf(parent);
    if (declarations == null) return;
    final CssNavNode? variable = _firstChildOfType(
      node,
      CssNavType.variableName,
    );
    if (variable == null) return;
    final CssNavNode? defaultValue = _firstChildOfType(
      node,
      CssNavType.expression,
    );
    _addSymbolToChildScope(
      declarations,
      node,
      ast.textOf(variable),
      defaultValue == null ? null : ast.textOf(defaultValue),
      CssNavReferenceType.variable,
    );
  }

  /// Upstream `ScopeBuilder.visitNode` for `For` / `Each`: loop bindings are
  /// registered in the loop body's `Declarations` scope with the variable
  /// node as the definition range and no value.
  void _visitLoopBindings(CssNavNode node) {
    final CssNavNode? declarations = _declarationsOf(node);
    if (declarations == null) return;
    for (final CssNavNode variable in node.loopVariables) {
      _addSymbolToChildScope(
        declarations,
        variable,
        ast.textOf(variable),
        null,
        CssNavReferenceType.variable,
      );
    }
  }

  void _addSymbolToChildScope(
    CssNavNode scopeNode,
    CssNavNode node,
    String name,
    String? value,
    int type,
  ) {
    if (scopeNode.start == -1) return;
    final _Scope? current = _addScope(scopeNode);
    if (current != null) {
      current.symbols.add(_Symbol(name, value, node, type));
    }
  }

  void _visitRuleSet(CssNavNode node) {
    final _Scope? current = global.findScope(node.start, node.length);
    if (current == null) return;
    for (final CssNavNode child in node.children) {
      // The selector list is the first child; only single-compound selectors
      // become Rule symbols upstream.
      if (child.type != CssNavType.undefined) continue;
      for (final CssNavNode selector in child.children) {
        if (selector.type != CssNavType.selector) continue;
        if (selector.children.length != 1) continue;
        final CssNavNode single = selector.children.first;
        current.symbols.add(
          _Symbol(
            ast.textOf(single),
            null,
            selector,
            CssNavReferenceType.rule,
          ),
        );
      }
    }
  }

  void _visitCustomPropertyDeclaration(CssNavNode node) {
    final CssNavNode? property = node.propertyChild;
    if (property == null) return;
    final String value = node.valueChild == null
        ? ''
        : ast.textOf(node.valueChild!);
    final String name = _propertyName(property);
    global.symbols.add(
      _Symbol(name, value, property, CssNavReferenceType.variable),
    );
  }

  String _propertyName(CssNavNode property) =>
      ast.textOf(property).replaceFirst(RegExp(r'[_\+]+$'), '');

  void _addSymbol(CssNavNode node, String name, String? value, int type) {
    if (node.start == -1) return;
    final _Scope? current = global.findScope(node.start, node.length);
    current?.symbols.add(_Symbol(name, value, node, type));
  }

  _Scope? _addScope(CssNavNode node) {
    if (node.start == -1) return null;
    final _Scope? current = global.findScope(node.start, node.length);
    if (current != null &&
        (current.offset != node.start || current.length != node.length)) {
      final _Scope newScope = _Scope(node.start, node.length);
      current.addChild(newScope);
      return newScope;
    }
    return current;
  }

  // ---- Symbols -----------------------------------------------------------------

  /// Upstream `Symbols.findSymbolFromNode`: an `Interpolation` node is
  /// promoted to its parent before reference types are evaluated.
  _Symbol? findSymbolFromNode(CssNavNode? node) {
    if (node == null) return null;
    CssNavNode current = node;
    while (current.type == CssNavType.interpolation &&
        current.parent != null) {
      current = current.parent!;
    }
    final List<int>? referenceTypes = evaluateReferenceTypes(current);
    if (referenceTypes == null) return null;
    return internalFindSymbol(current, referenceTypes);
  }

  /// Upstream `Symbols.matchesSymbol` (also promotes an `Interpolation`).
  bool matchesSymbol(CssNavNode? node, _Symbol symbol) {
    if (node == null) return false;
    CssNavNode current = node;
    while (current.type == CssNavType.interpolation &&
        current.parent != null) {
      current = current.parent!;
    }
    if (!_nodeMatches(current, symbol.name)) return false;
    final List<int>? referenceTypes = evaluateReferenceTypes(current);
    if (referenceTypes == null || !referenceTypes.contains(symbol.type)) {
      return false;
    }
    final _Symbol? nodeSymbol = internalFindSymbol(current, referenceTypes);
    return identical(nodeSymbol, symbol);
  }

  bool _nodeMatches(CssNavNode node, String name) =>
      node.length == name.length && ast.textOf(node) == name;

  /// Upstream `Symbols.evaluateReferenceTypes`.
  List<int>? evaluateReferenceTypes(CssNavNode node) {
    if (node.isIdentifier) {
      final List<int>? referenceTypes = node.referenceTypes;
      if (referenceTypes != null) return referenceTypes;
      if (node.isCustomProperty) {
        return <int>[CssNavReferenceType.variable];
      }
      final CssNavNode? declaration = _getParentDeclaration(node);
      if (declaration != null) {
        final String propertyName = _nonPrefixedPropertyName(declaration);
        if ((propertyName == 'animation' || propertyName == 'animation-name') &&
            declaration.valueChild != null &&
            declaration.valueChild!.start == node.start) {
          return <int>[CssNavReferenceType.keyframe];
        }
      }
    } else if (node.isVariable) {
      return <int>[CssNavReferenceType.variable];
    }
    final CssNavNode? selector = _findAParent(node, <int>[
      CssNavType.selector,
      CssNavType.extendsReference,
    ]);
    if (selector != null) return <int>[CssNavReferenceType.rule];
    return null;
  }

  CssNavNode? _findAParent(CssNavNode node, List<int> types) {
    CssNavNode? current = node;
    while (current != null && !types.contains(current.type)) {
      current = current.parent;
    }
    return current;
  }

  CssNavNode? _getParentDeclaration(CssNavNode node) {
    CssNavNode? declaration;
    CssNavNode? current = node;
    while (current != null) {
      if (current.type == CssNavType.declaration) {
        declaration = current;
        break;
      }
      current = current.parent;
    }
    if (declaration == null) return null;
    final CssNavNode? value = declaration.valueChild;
    if (value != null && value.encloses(node)) return declaration;
    return null;
  }

  String _nonPrefixedPropertyName(CssNavNode declaration) {
    final CssNavNode? property = declaration.propertyChild;
    final String propertyName =
        property == null ? 'unknown' : _propertyName(property);
    if (propertyName.isNotEmpty && propertyName.codeUnitAt(0) == 0x2D) {
      final int prefixEnd = propertyName.indexOf('-', 1);
      if (prefixEnd != -1) return propertyName.substring(prefixEnd + 1);
    }
    return propertyName;
  }

  /// Upstream `Symbols.internalFindSymbol`.
  ///
  /// * A `FunctionParameter` child resolves in the enclosing body's
  ///   `Declarations` scope (`node.parent.getParent() instanceof
  ///   BodyDeclaration`).
  /// * A `FunctionArgument` child of a function call resolves in the called
  ///   `@function`'s `Declarations` scope (the function is resolved from the
  ///   call's identifier first).
  _Symbol? internalFindSymbol(CssNavNode node, List<int> referenceTypes) {
    final String name = ast.textOf(node);
    CssNavNode scopeNode = node;
    final CssNavNode? parent = node.parent;
    if (parent != null && parent.type == CssNavType.functionParameter) {
      final CssNavNode? body = _getParent(parent);
      if (body != null && _bodyDeclarationTypes.contains(body.type)) {
        final CssNavNode? declarations = _declarationsOf(body);
        if (declarations != null) scopeNode = declarations;
      }
    }
    if (parent != null && parent.type == CssNavType.functionArgument) {
      final CssNavNode? function = _getParent(parent);
      if (function != null && function.type == CssNavType.function) {
        final CssNavNode? functionIdentifier = function.functionIdentifier;
        if (functionIdentifier != null) {
          final _Symbol? functionSymbol = internalFindSymbol(
            functionIdentifier,
            <int>[CssNavReferenceType.function],
          );
          if (functionSymbol != null) {
            final CssNavNode? declarations = _declarationsOf(
              functionSymbol.node,
            );
            if (declarations != null) scopeNode = declarations;
          }
        }
      }
    }
    _Scope? scope = global.findScope(scopeNode.start, scopeNode.length);
    while (scope != null) {
      for (final int type in referenceTypes) {
        final _Symbol? symbol = scope.getSymbol(name, type);
        if (symbol != null) return symbol;
      }
      scope = scope.parent;
    }
    return null;
  }
}
