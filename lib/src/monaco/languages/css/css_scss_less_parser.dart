// SCSS / LESS completion parser and AST extensions.
//
// `vscode-css-languageservice@6.2.14` ships three services over a shared
// completion engine (`cssCompletion.js`):
//
//   * `getCSSLanguageService`  -> `CSSParser`  + `CSSCompletion`
//   * `getSCSSLanguageService` -> `SCSSParser` + `SCSSCompletion`
//   * `getLESSLanguageService` -> `LESSParser` + `LESSCompletion`
//
// Monaco's CSS worker picks one by languageId (`css`, `scss`, `less`) and
// configures the same settings. `css_completion.dart` already ports the shared
// engine; this file adds the completion-facing slice of the SCSS/LESS parsers
// so the same handlers (node path, `getVariableProposals`, `getTermProposals`,
// `getCompletionsForInterpolation`, `getCompletionsForMixinReference`,
// `getCompletionsForVariableDeclaration`, `getCompletionsForExtendsReference`,
// scss/less property/selector/top-level wrappers) can run against SCSS/LESS
// documents.
//
// It is deliberately NOT a full SCSS/LESS parser port. The constructs modelled
// here are exactly those completion dispatches on or ranges depend on:
//
//   * SCSS `$name: value` variable declarations (`VariableDeclaration` with
//     `colonOffset` / `semicolonOffset` / expression), `$name` references
//     (`Variable`), `#{...}` interpolation (`Interpolation` inside an
//     `Identifier`, carrying an `Expression`), `@mixin name(params) { body }`,
//     `@include name(args)` (`MixinReference` with `FunctionArgument`
//     children), `@include name using ($a, $b: 2px) { body }` / `@include
//     name { body }` content blocks (`CssMixinContentDeclaration` with
//     `FunctionParameter` children and a `Declarations` body), `@function
//     name(params) { body }` (`FunctionDeclaration`), `@extend selector`
//     (`ExtendsReference`), `%placeholder` / `&` selector pieces,
//     `@for $i ... { body }` / `@each $key, $value in ... { body }` (the
//     `controlVariables` live on the `CssAtRule` and are kept out of
//     `children`), `@use "path"` / `@forward "path"` (`CssStringLiteral` child
//     for import-path completion), and other `@`-prefixed control/at rules
//     parsed as tolerant blocks;
//   * LESS `@name: value` variable declarations, `@name` references,
//     `@{name}` / `${name}` interpolation in selectors / property names,
//     `.mixin(params) {}` / `#mixin(params) {}` declarations and
//     `.mixin(args)` / `#mixin(args)` references;
//   * shared rulesets / declarations / expressions / functions (`CssRuleSet`,
//     `CssDeclarations`, `CssDeclaration`, `CssValueExpression`, `CssFunction`,
//     `CssTerm`, ...) using the same node shapes/completion ranges as the CSS
//     parser (`css_parser.dart`).
//
// Scopes mirror `parser/cssSymbolScope.js`: a global scope plus one scope per
// `Declarations` node (and mixin/function/content parameter scopes), rule
// symbols for single-part selectors, variable symbols for variable
// declarations/parameters, `@for`/`@each` loop bindings (registered in the
// loop body's `Declarations` scope with no value) and custom properties.
// Completion builds that scope table in `css_completion.dart`.
//
// Notable upstream quirks reproduced here (they drive the completion oracle):
//   * a *complete* `$var` / `@var` reference is a `Variable` node, so
//     `getCompletionsForExpression` returns no items (it only continues for
//     `NumericValue`/`Identifier` children); only an *empty* `$` / `@` falls
//     back to declaration-value proposals (or the variable-prefix fallback
//     after the last parsed node);
//   * an unterminated `#{$}` interpolation in declaration value position
//     yields a two-character `#{` identifier, so the declaration keeps its
//     `value` ending before the cursor; in property position the same
//     `#{` identifier is the property and the declaration re-syncs to the
//     following `:`;
//   * LESS `@{...}` interpolation only exists in interpolated identifiers
//     (selectors/property names); in declaration values the declaration ends
//     at the colon and completion falls back to declaration-value proposals;
//   * `@mixin` parameters are `FunctionParameter` nodes whose symbol value is
//     the raw default-value text (or absent when there is none).
//   * `@include ... using (...)` parameters are `FunctionParameter` nodes in
//     the content block's `Declarations` scope; a bare `@include name { ... }`
//     block is still a declarations scope even without parameters.
//   * parenthesized SCSS values (`(a: 1, b: 2)` maps) keep their `:`, `,` and
//     `)` inside the expression text, so the variable symbol value matches
//     upstream; `@for` / `@each` bindings are only attached when the prelude
//     is complete enough that upstream reaches `_parseBody`.
//   * upstream `_parseModuleMember` leaves a dangling `.` in front of `}` out
//     of the expression (`a { width: math. }` has Expression `math`), so
//     completion after `math.|` / `foo.|` starts from the declaration value
//     list; before `;` (`math.|;`) the dot stays and yields no items.
//   * `@import` / `@import-once` literals: the first string or `url(...)`
//     literal is an `Import` child (`CssStringLiteral`; url spans through its
//     closing paren) so completion inside yields the upstream empty list
//     (participant-only `getCompletionForImportPath` /
//     `getCompletionForUriLiteralValue`); SCSS parses comma-separated literals
//     and attaches each, CSS/LESS only the first. The media query tail stays in
//     the at-rule span so a cursor there falls back to the top-level list;
//   * SCSS `@include module.mixin`: the first identifier is the module
//     qualifier (dropped), the second is the `MixinReference` identifier;
//     `m.|` emits `css-identifierexpected` at the token after the dot and
//     resyncs to the next `}` (or EOF) while the dot stays inside the
//     reference; whitespace around the dot disables the module accessor;
//   * SCSS identifiers with interpolation (`foo-#{$p}` property names and
//     `foo-#{$x}` values/selectors) and `%placeholder` selectors as a single
//     selector node covering `%name` (so selector completion ranges cover the
//     whole placeholder and rule-symbol registration yields `%name`).
//
// Not modelled (documented remaining gaps in `css_completion.dart`): `@if`/
// `@while` bodies without bindings are parsed tolerantly, `@content(...)`
// arguments (left to the generic at-rule; upstream throws for a complete
// variable/literal argument — captured in `scssCompletionThrows`, the port
// returns no items), malformed control-flow prelude recovery (upstream resyncs
// past the block instead of parsing the body), LESS detached rulesets, guards,
// lookups and `~`/`e()` escapes, and LESS interpolation in declaration-value
// identifiers (`width: foo-@{x|}`: the trailing interpolation is parsed as a
// property-interpolation declaration here rather than upstream's value-list
// fallback).
//
// Validation (contained slice, see `css_diagnostics.dart`): the parser scans
// with `CssScanner(lineComments: true)` (SCSS/LESS `//` comments are skipped,
// except inside `url(...)`), records upstream-shaped parse errors at the
// branches documented above (`css-colonexpected`, `css-propertyvalueexpected`,
// `css-varvalueexpected`, `css-rcurlyexpected`, `css-lcurlyexpected`,
// `css-lparentexpected`, `css-identifierexpected`, `css-varnameexpected`,
// `scss-fromexpected`, `scss-throughexpected`, `css-expressionexpected`,
// `css-semicolonexpected`, `css-stringliteralexpected`,
// `css-uriorstringexpected`) and exposes them through
// `CssParseResult.parseErrors` for `CssValidator`. The AST/recovery remains
// completion-oriented; gaps are listed per fixture in
// `reference/upstream_scss_less_validation_reference.json`.
//
// Pure Dart: offsets, `CssTextDocument`, local AST types.

import 'css_diagnostics.dart';
import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scanner.dart';
import 'css_text_document.dart';

/// `Identifier` (upstream `NodeType.Identifier`): an identifier, possibly
/// wrapped around an interpolation (SCSS selector/value/property `#{...}` or
/// LESS interpolated ident).
class CssIdentifier extends CssNode {
  CssIdentifier(int start, int end, [this.name = ''])
    : super(CssNodeType.identifier, start, end);

  final String name;
}

/// `Variable` (upstream `NodeType.VariableName`): the full reference text
/// including its prefix (`$name` / `@name`).
class CssVariable extends CssNode {
  CssVariable(int start, int end, this.name)
    : super(CssNodeType.variable, start, end);

  final String name;
}

/// SCSS/LESS `$name: value` / `@name: value` declaration.
class CssVariableDeclaration extends CssNode {
  CssVariableDeclaration(
    int start,
    int end, {
    required this.variable,
    this.value,
    this.colonOffset,
    this.semicolonOffset,
  }) : super(CssNodeType.variableDeclaration, start, end);

  final CssVariable variable;
  final CssValueExpression? value;
  final int? colonOffset;
  final int? semicolonOffset;

  String get name => variable.name;
}

/// SCSS `#{ ... }` interpolation node (upstream `Interpolation` instance).
/// LESS interpolation is a plain identifier node (upstream only creates a
/// generic `Node` with `NodeType.Interpolation`, which `doComplete` does not
/// match with `instanceof nodes.Interpolation`).
class CssInterpolation extends CssNode {
  CssInterpolation(int start, int end)
    : super(CssNodeType.interpolation, start, end);
}

/// SCSS/LESS mixin / function parameter (`FunctionParameter`).
class CssFunctionParameter extends CssNode {
  CssFunctionParameter(
    int start,
    int end, {
    required this.name,
    this.variable,
    this.defaultValueText,
  }) : super(CssNodeType.functionParameter, start, end);

  /// Parameter name as upstream `getName()` returns it (`$a` / `@color`).
  final String name;
  final CssVariable? variable;

  /// Raw default-value text, or `null` when the parameter has no default
  /// (upstream `symbol.value` is then `undefined`).
  final String? defaultValueText;
}

/// SCSS `@mixin name(params) { ... }` or LESS `.name(params) { ... }`.
class CssMixinDeclaration extends CssNode {
  CssMixinDeclaration(
    int start,
    int end, {
    required this.name,
    this.identifier,
    this.parameters = const <CssFunctionParameter>[],
    this.declarations,
  }) : super(CssNodeType.mixinDeclaration, start, end);

  final String name;
  final CssIdentifier? identifier;
  final List<CssFunctionParameter> parameters;
  final CssDeclarations? declarations;
}

/// SCSS `@function name(params) { ... }`.
class CssFunctionDeclaration extends CssNode {
  CssFunctionDeclaration(
    int start,
    int end, {
    required this.name,
    this.identifier,
    this.parameters = const <CssFunctionParameter>[],
    this.declarations,
  }) : super(CssNodeType.functionDeclaration, start, end);

  final String name;
  final CssIdentifier? identifier;
  final List<CssFunctionParameter> parameters;
  final CssDeclarations? declarations;
}

/// `FunctionArgument` inside a mixin reference argument list. Upstream's
/// `doComplete` dispatches `FunctionArgument` before the enclosing
/// `MixinReference`, which is why offsets inside `@include foo($a|)` /
/// `.mixin(@color|)` produce no items.
class CssFunctionArgument extends CssNode {
  CssFunctionArgument(int start, int end)
    : super(CssNodeType.functionArgument, start, end);
}

/// SCSS `@include name(args)` or LESS `.name(args)` / `#name(args)`.
class CssMixinReference extends CssNode {
  CssMixinReference(
    int start,
    int end, {
    required this.name,
    this.identifier,
    this.arguments,
  }) : super(CssNodeType.mixinReference, start, end);

  final String name;
  final CssIdentifier? identifier;

  /// Argument list with [CssFunctionArgument] children (only when a
  /// parenthesis pair was parsed).
  final CssArguments? arguments;
}

/// SCSS `@include foo using ($a, $b: 2px) { ... }` / `@include foo { ... }`
/// content block (upstream `MixinContentDeclaration`). Upstream parses the
/// optional `using (...)` parameters as `FunctionParameter` nodes and the
/// `{ ... }` body as `Declarations`; `ScopeBuilder.visitFunctionParameterNode`
/// puts the parameters in the body `Declarations` scope (no
/// `argument from '<mixin>'` detail, because the parent is not a
/// `MixinDeclaration`). A plain `@content;` inside a mixin is not this node.
class CssMixinContentDeclaration extends CssNode {
  CssMixinContentDeclaration(
    int start,
    int end, {
    this.parameters = const <CssFunctionParameter>[],
    this.declarations,
    this.hasUsing = false,
  }) : super(CssNodeType.mixinContentDeclaration, start, end);

  final List<CssFunctionParameter> parameters;
  final CssDeclarations? declarations;

  /// Whether the block was introduced by `using (...)`. Upstream does not
  /// expose this on the node; it is kept for tests/diagnostics only.
  final bool hasUsing;
}

/// SCSS `@extend selector` (upstream `ExtendsReference`).
class CssExtendsReference extends CssNode {
  CssExtendsReference(int start, int end)
    : super(CssNodeType.extendsReference, start, end);
}

/// `StringLiteral` child of an SCSS `@use` / `@forward` statement or an
/// `@import` / `@import-once` literal (CSS `@import` uses the same node type
/// for its string and `url(...)` import path). Completion dispatches
/// `getCompletionForImportPath` when the cursor is inside it
/// (`isImportPathParent` includes `Use`, `Forward` and `Import`); module
/// statements propose the `sass:*` modules, while import paths are
/// participant-only upstream and yield an empty list in Monaco's worker.
class CssStringLiteral extends CssNode {
  CssStringLiteral(int start, int end)
    : super(CssNodeType.stringLiteral, start, end);
}

/// Completion-facing SCSS/LESS parser over `CssScanner`.
class CssScssLessParser {
  CssScssLessParser(this.text, this.language) : document = CssTextDocument(text);

  final String text;
  final CssLanguage language;
  final CssTextDocument document;

  late List<CssToken> _tokens;
  int _index = 0;
  int _lastEnd = 0;
  CssToken? _prevToken;
  final List<CssParseError> _errors = <CssParseError>[];
  final Set<int> _errorTokens = <int>{};
  /// Whether the declaration block currently being parsed belongs to a style
  /// rule set or mixin body (upstream `_parseRuleSetDeclaration` context).
  /// At-rule bodies use `_parseStylesheetStatement` in the SCSS/LESS parser,
  /// where `@use`/`@forward` (SCSS) and `@plugin` (LESS) are valid; inside
  /// rule/mixin bodies they fall through to the unknown-at-rule handler.
  bool _inStyleRuleBody = false;

  bool get _isScss => language == CssLanguage.scss;
  bool get _isLess => language == CssLanguage.less;

  CssParseResult parse() {
    final CssScanner scanner = CssScanner(text, lineComments: true);
    final List<CssToken> allTokens = scanner.tokenize(includeComments: true);
    _tokens = allTokens
        .where((CssToken t) => t.type != CssTokenType.comment)
        .toList(growable: false);
    _index = 0;
    _lastEnd = 0;
    _prevToken = null;
    _errors.clear();
    _errorTokens.clear();
    final CssStylesheet sheet = _parseStylesheet();
    if (sheet.children.isNotEmpty) {
      sheet.start = sheet.children.first.start;
      sheet.end = sheet.children.last.end;
    } else {
      sheet.start = text.length;
      sheet.end = text.length;
    }
    return CssParseResult(
      text: text,
      document: document,
      stylesheet: sheet,
      tokens: _tokens,
      allTokens: allTokens,
      comments: allTokens
          .where((CssToken t) => t.type == CssTokenType.comment)
          .toList(growable: false),
      scanIssues: scanner.issues,
      parseErrors: List<CssParseError>.of(_errors),
      language: language,
    );
  }

  // -------------------------------------------------------------------------
  // Token helpers.
  // -------------------------------------------------------------------------

  CssToken get _current => _tokens[_index];

  /// Token at absolute index [i] (clamped to the EOF token).
  CssToken _tokenAt(int i) {
    if (i >= _tokens.length) return _tokens.last;
    if (i < 0) return _tokens.first;
    return _tokens[i];
  }

  /// Records an upstream-shaped parse error at [token] (offset range is the
  /// token's range; the EOF token collapses to an empty range at document
  /// end, matching upstream markers at EOF). Errors on the same token start
  /// are deduplicated like upstream `markError` (`lastErrorToken`).
  void _emitError(String code, CssToken token, {String? message}) {
    if (_errorTokens.contains(token.start)) return;
    _errorTokens.add(token.start);
    _errors.add(
      CssParseError(
        start: token.start,
        end: token.end,
        code: code,
        message: message ?? cssParseErrorMessages[code] ?? code,
      ),
    );
  }

  /// Upstream `finish(node, error, [CurlyR])`: consume through the next `}`
  /// (inclusive), or EOF.
  void _resyncToCurlyR() {
    while (!_atEnd) {
      final CssToken token = _advance();
      if (token.type == CssTokenType.curlyR) break;
    }
  }

  bool get _atEnd => _current.type == CssTokenType.eof;

  CssToken _peek([int offset = 0]) {
    final int i = _index + offset;
    if (i >= _tokens.length) return _tokens.last;
    if (i < 0) return _tokens.first;
    return _tokens[i];
  }

  CssToken _advance() {
    final CssToken token = _current;
    if (token.type != CssTokenType.eof) {
      _prevToken = token;
      _index++;
      if (token.end > _lastEnd) _lastEnd = token.end;
    }
    return token;
  }

  List<Object?> _markState() => <Object?>[_index, _lastEnd, _prevToken];

  void _restoreState(List<Object?> state) {
    _index = state[0] as int;
    _lastEnd = state[1] as int;
    _prevToken = state[2] as CssToken?;
  }

  bool _contiguous(int i) => _tokens[i + 1].start == _tokens[i].end;

  /// Whether the token at [i] opens an SCSS `#{` / LESS `@{` or `${`
  /// interpolation (prefix and `{` adjacent).
  bool _isInterpolationStartAt(int i) {
    if (i + 1 >= _tokens.length) return false;
    final CssToken t = _tokens[i];
    final CssToken n = _tokens[i + 1];
    if (n.type != CssTokenType.curlyL || n.start != t.end) return false;
    if (_isScss) {
      return t.type == CssTokenType.delimiter && t.text == '#';
    }
    if (_isLess) {
      return (t.type == CssTokenType.delimiter && t.text == '@') ||
          t.type == CssTokenType.dollar;
    }
    return false;
  }

  bool _isInterpolationStart() => _isInterpolationStartAt(_index);

  bool _isScssVariableStart() =>
      _isScss &&
      _current.type == CssTokenType.dollar &&
      _peek(1).type == CssTokenType.ident &&
      _peek(1).start == _current.end;

  bool _isLessVariableReferenceStart() {
    if (!_isLess) return false;
    if (_current.type == CssTokenType.atKeyword) return true;
    return _current.type == CssTokenType.dollar &&
        _peek(1).type == CssTokenType.ident &&
        _peek(1).start == _current.end;
  }

  /// Index after the `}` matching the interpolation opened at [i], or -1.
  int _skipInterpolationAt(int i) {
    int depth = 0;
    for (int j = i + 1; j < _tokens.length; j++) {
      final CssTokenType type = _tokens[j].type;
      if (type == CssTokenType.curlyL) depth++;
      if (type == CssTokenType.curlyR) {
        depth--;
        if (depth == 0) return j + 1;
      }
      if (type == CssTokenType.eof) return -1;
    }
    return -1;
  }

  // -------------------------------------------------------------------------
  // Stylesheet / statements.
  // -------------------------------------------------------------------------

  CssStylesheet _parseStylesheet() {
    final CssStylesheet sheet = CssStylesheet(text.length, text.length);
    // Upstream `_parseStylesheet` keeps a single `inRecovery` flag: after an
    // unexpected top-level token it reports `css-ruleorselectorexpected`
    // once and then consumes following junk tokens without new diagnostics
    // until a statement parses again.
    bool inRecovery = false;
    while (!_atEnd) {
      if (_current.type == CssTokenType.semicolon) {
        // Empty statements between rules are tolerated without diagnostics.
        // Upstream's `while (accept(SemiColon))` also clears `inRecovery`.
        _advance();
        inRecovery = false;
        continue;
      }
      final int before = _index;
      final CssNode? statement = _parseStatement(topLevel: true);
      if (statement != null) {
        sheet.addChild(statement);
        _consumeSemicolons();
        inRecovery = false;
      } else if (_index == before) {
        // Upstream `_parseStylesheet` recovery: unexpected top-level token
        // (e.g. a stray `}`) reports `css-ruleorselectorexpected` once at the
        // token and consumes it; later junk tokens stay silent until a
        // statement parses again.
        if (!inRecovery) {
          _emitError(CssErrorCode.ruleOrSelectorExpected, _current);
          inRecovery = true;
        }
        _advance();
      }
      if (_index == before) _advance();
    }
    return sheet;
  }

  void _consumeSemicolons() {
    while (_current.type == CssTokenType.semicolon) {
      _advance();
    }
  }

  CssNode? _parseStatement({required bool topLevel}) {
    if (_isScss) {
      if (_current.type == CssTokenType.atKeyword) {
        return _parseScssAtStatement(topLevel: topLevel);
      }
      if (_current.type == CssTokenType.dollar) {
        if (_isScssVariableStart()) {
          final CssVariableDeclaration? declaration =
              _parseScssVariableDeclaration();
          if (declaration != null) return declaration;
        }
        if (topLevel) return null;
        return _parseScssBlockStatement();
      }
      if (topLevel) return _parseRuleSet(nested: false);
      return _parseScssBlockStatement();
    }
    return _parseLessStatement(topLevel: topLevel);
  }

  CssNode? _parseScssBlockStatement() {
    if (_current.type == CssTokenType.atKeyword) {
      return _parseScssAtStatement(topLevel: false);
    }
    if (_isScssVariableStart()) {
      final CssVariableDeclaration? declaration =
          _parseScssVariableDeclaration();
      if (declaration != null) return declaration;
    }
    if (_looksLikeNestedRule()) return _parseRuleSet(nested: true);
    return _parseDeclaration();
  }

  CssNode? _parseScssAtStatement({required bool topLevel}) {
    final String lower = _current.text.substring(1).toLowerCase();
    switch (lower) {
      case 'mixin':
        return _parseMixinDeclaration(isScss: true);
      case 'function':
        return _parseScssFunctionDeclaration();
      case 'include':
        return _parseScssMixinReference();
      case 'import':
        return _parseScssImport();
      case 'extend':
        // Upstream: `@extend` is a rule-set declaration; at stylesheet level
        // it falls through to the unknown-at-rule handler (linted as
        // `unknownAtRules`).
        if (topLevel) return _parseGenericAtRule();
        return _parseExtendsReference();
      case 'use':
      case 'forward':
        if (_inStyleRuleBody) return _parseGenericAtRule();
        return _parseScssModuleStatement();
      case 'for': {
        // Upstream `_parseForStatement` stores the loop variable on the
        // `ForStatement` node; `ScopeBuilder` adds it to the body
        // `Declarations` scope. Only a complete prelude reaches `_parseBody`
        // upstream, so only then is the binding registered.
        final bool valid = _validateScssForPrelude();
        final CssVariable? variable = valid ? _scssVariableAt(_index + 1) : null;
        final CssAtRule atRule = _finishScssBlockAtRule(_parseGenericAtRule());
        if (variable != null && atRule.block != null) {
          atRule.controlVariables.add(variable);
        }
        return atRule;
      }
      case 'each': {
        // Upstream `_parseEachStatement`: comma-separated variables before
        // `in`; all are added to the body `Declarations` scope.
        final bool valid = _validateScssEachPrelude();
        final List<CssNode> variables =
            valid ? _scssEachVariables() : const <CssNode>[];
        final CssAtRule atRule = _finishScssBlockAtRule(_parseGenericAtRule());
        if (atRule.block != null) {
          atRule.controlVariables.addAll(variables);
        }
        return atRule;
      }
      case 'if':
      case 'while':
        _validateScssConditionPrelude();
        return _finishScssBlockAtRule(_parseGenericAtRule());
      default:
        return _parseGenericAtRule();
    }
  }

  /// Upstream `_parseUse` / `_parseForward`: the module URL must be a string
  /// literal; a failure finishes the node at the current token (the stylesheet
  /// loop then recovers on the remaining tokens, which is how `@use x;` also
  /// ends up with a `css-lcurlyexpected` at `;`).
  CssAtRule _parseScssModuleStatement() {
    final CssToken at = _advance();
    final String name = at.text.substring(1);
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: name.toLowerCase(),
      kind: CssAtRuleKind.other,
    );
    if (_current.type != CssTokenType.string) {
      _emitError(CssErrorCode.stringLiteralExpected, _current);
      return atRule;
    }
    final CssToken stringToken = _advance(); // string literal
    // Upstream attaches the literal to the Use/Forward node; completion
    // dispatches `getCompletionForImportPath` on it (the cursor can be inside
    // the quotes or right at its end).
    atRule.addChild(CssStringLiteral(stringToken.start, stringToken.end));
    int paren = 0;
    int bracket = 0;
    while (!_atEnd) {
      final CssToken t = _current;
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 &&
          bracket == 0 &&
          (t.type == CssTokenType.semicolon ||
              t.type == CssTokenType.curlyL ||
              t.type == CssTokenType.curlyR)) {
        break;
      }
      _advance();
    }
    if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
    }
    return atRule;
  }

  /// Upstream SCSS `_parseImport`: `@import` followed by a `url(...)` or string
  /// literal (`_parseURILiteral() || _parseStringLiteral()`), then SCSS-only
  /// comma-separated literals, then an optional media query list up to `;` /
  /// EOF. Each literal becomes a `CssStringLiteral` child of the `@import`
  /// at-rule so completion inside any of them reaches the import-path branch
  /// (`isImportPathParent(Import)`; participant-only upstream -> empty list).
  /// A missing literal reports `css-uriorstringexpected` and finishes the
  /// at-rule at the `@import` keyword.
  CssAtRule _parseScssImport() {
    final CssToken at = _advance();
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: at.text.substring(1),
      lowerName: at.text.substring(1).toLowerCase(),
      kind: CssAtRuleKind.importRule,
    );
    CssStringLiteral? literal = _parseImportLiteral();
    if (literal == null) {
      _emitError(CssErrorCode.uriOrStringExpected, _current);
      // Upstream finishes the Import at `@import`; the remaining tokens are
      // consumed by stylesheet recovery. Keep them in this at-rule's span so
      // completion falls through to the top-level list like upstream (the
      // port's stylesheet root is not a node-path ancestor candidate).
      return _finishImportAtRule(atRule, at);
    }
    atRule.addChild(literal);
    while (_current.type == CssTokenType.comma) {
      _advance();
      literal = _parseImportLiteral();
      if (literal == null) {
        // Upstream `finish(node, URIOrStringExpected)` ends the Import at the
        // previous token (the comma); the stylesheet recovery sees the rest.
        _emitError(CssErrorCode.uriOrStringExpected, _current);
        return _finishImportAtRule(atRule, at);
      }
      atRule.addChild(literal);
    }
    return _finishImportAtRule(atRule, at);
  }

  /// Consumes the media query list / remaining prelude tokens of an `@import`
  /// statement up to `;`, `{`, `}`, or EOF (paren/bracket aware). The at-rule
  /// span includes the tail so a cursor there falls through to the top-level
  /// list like upstream (the tail nodes are not completion targets).
  CssAtRule _finishImportAtRule(CssAtRule atRule, CssToken at) {
    int paren = 0;
    int bracket = 0;
    while (!_atEnd) {
      final CssToken t = _current;
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 &&
          bracket == 0 &&
          (t.type == CssTokenType.semicolon ||
              t.type == CssTokenType.curlyL ||
              t.type == CssTokenType.curlyR)) {
        break;
      }
      _advance();
    }
    if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      atRule.end = laterEnd(at.end, _lastEnd);
    }
    return atRule;
  }

  /// `_parseURILiteral() || _parseStringLiteral()` for `@import`: a `url(...)`
  /// / `url-prefix(...)` sequence spans from the identifier through the
  /// closing `)`; a string token is its own span. Both are surfaced as
  /// `CssStringLiteral` (upstream `URILiteral` uses participant-only
  /// `getCompletionForUriLiteralValue`, `StringLiteral` uses participant-only
  /// `getCompletionForImportPath`; Monaco registers no participants, so both
  /// produce the same empty list).
  CssStringLiteral? _parseImportLiteral() {
    final String lower = _current.text.toLowerCase();
    if (_current.type == CssTokenType.ident &&
        (lower == 'url' || lower == 'url-prefix') &&
        _peek(1).type == CssTokenType.parenL &&
        _peek(1).start == _current.end) {
      final CssToken url = _advance();
      _advance(); // `(`
      int depth = 1;
      int end = _lastEnd;
      while (!_atEnd) {
        final CssToken token = _current;
        if (token.type == CssTokenType.semicolon ||
            token.type == CssTokenType.curlyL ||
            token.type == CssTokenType.curlyR) {
          // Unclosed `url(`: upstream `_parseURILiteral` reports
          // `css-rparenthesisexpected` and finishes at the previous token.
          break;
        }
        if (token.type == CssTokenType.parenL) depth++;
        if (token.type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) {
            final CssToken close = _advance();
            return CssStringLiteral(url.start, close.end);
          }
        }
        end = _advance().end;
      }
      return CssStringLiteral(url.start, laterEnd(url.end, end));
    }
    if (_current.type == CssTokenType.string) {
      final CssToken string = _advance();
      return CssStringLiteral(string.start, string.end);
    }
    return null;
  }

  /// Upstream `_parseBody` for SCSS control statements: a missing `{` body
  /// reports `css-lcurlyexpected` at the statement terminator / EOF.
  CssAtRule _finishScssBlockAtRule(CssAtRule atRule) {
    if (atRule.hasBlock) return atRule;
    final int? semi = atRule.semicolonOffset;
    CssToken? token;
    if (semi != null) {
      for (final CssToken t in _tokens) {
        if (t.start == semi) {
          token = t;
          break;
        }
      }
    }
    _emitError(CssErrorCode.leftCurlyExpected, token ?? _current);
    return atRule;
  }

  /// Upstream `_parseForStatement`: `@for $var from <expr> through|to <expr>`.
  /// Only the prelude errors are reported; the tolerant AST stays the same.
  /// Returns true when the prelude is complete enough that upstream reaches
  /// `_parseBody` (and therefore registers the loop variable).
  bool _validateScssForPrelude() {
    int i = _index + 1;
    if (!_isScssVariableAt(i)) {
      _emitError(CssErrorCode.variableNameExpected, _tokenAt(i));
      return false;
    }
    i += 2;
    if (!_isIdentAt(i, 'from')) {
      _emitError(CssErrorCode.scssFromExpected, _tokenAt(i));
      return false;
    }
    i += 1;
    if (_isPreludeBoundary(_tokenAt(i))) {
      _emitError(CssErrorCode.expressionExpected, _tokenAt(i));
      return false;
    }
    int paren = 0;
    int bracket = 0;
    while (true) {
      final CssToken token = _tokenAt(i);
      if (token.type == CssTokenType.eof) return false;
      if (token.type == CssTokenType.parenL) paren++;
      if (token.type == CssTokenType.parenR && paren > 0) paren--;
      if (token.type == CssTokenType.bracketL) bracket++;
      if (token.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 && bracket == 0) {
        if ((token.type == CssTokenType.ident) &&
            (token.text.toLowerCase() == 'to' ||
                token.text.toLowerCase() == 'through')) {
          i += 1;
          if (_isPreludeBoundary(_tokenAt(i))) {
            _emitError(CssErrorCode.expressionExpected, _tokenAt(i));
            return false;
          }
          return true;
        }
        if (_isPreludeBoundary(token)) {
          _emitError(CssErrorCode.scssThroughOrToExpected, token);
          return false;
        }
      }
      i++;
    }
  }

  /// Upstream `_parseEachStatement`: `@each $var[, $var]* in <expr>`.
  /// Returns true when the prelude reaches the `in <expr>` part (so upstream
  /// calls `_parseBody` and registers the loop variables).
  bool _validateScssEachPrelude() {
    int i = _index + 1;
    if (!_isScssVariableAt(i)) {
      _emitError(CssErrorCode.variableNameExpected, _tokenAt(i));
      return false;
    }
    i += 2;
    while (_tokenAt(i).type == CssTokenType.comma) {
      i += 1;
      if (!_isScssVariableAt(i)) {
        _emitError(CssErrorCode.variableNameExpected, _tokenAt(i));
        return false;
      }
      i += 2;
    }
    if (!_isIdentAt(i, 'in')) {
      _emitError(
        CssErrorCode.scssFromExpected,
        _tokenAt(i),
        message: "'in' expected",
      );
      return false;
    }
    i += 1;
    if (_isPreludeBoundary(_tokenAt(i))) {
      _emitError(CssErrorCode.expressionExpected, _tokenAt(i));
      return false;
    }
    return true;
  }

  /// `CssVariable` for the SCSS variable starting at token index [i], or null.
  CssVariable? _scssVariableAt(int i) {
    if (!_isScssVariableAt(i)) return null;
    final CssToken dollar = _tokenAt(i);
    final CssToken ident = _tokenAt(i + 1);
    return CssVariable(dollar.start, ident.end, '\$${ident.text}');
  }

  /// The comma-separated `@each` bindings (`$key, $value`); called only when
  /// [_validateScssEachPrelude] succeeded.
  List<CssNode> _scssEachVariables() {
    final List<CssNode> variables = <CssNode>[];
    int i = _index + 1;
    while (true) {
      final CssVariable? variable = _scssVariableAt(i);
      if (variable == null) break;
      variables.add(variable);
      if (_tokenAt(i + 2).type != CssTokenType.comma) break;
      i += 3;
    }
    return variables;
  }

  /// Upstream `_parseIfStatement` / `_parseWhileStatement`: an expression is
  /// required before the block (or statement terminator).
  void _validateScssConditionPrelude() {
    final CssToken token = _tokenAt(_index + 1);
    if (_isPreludeBoundary(token)) {
      _emitError(CssErrorCode.expressionExpected, token);
    }
  }

  bool _isScssVariableAt(int i) {
    final CssToken token = _tokenAt(i);
    final CssToken next = _tokenAt(i + 1);
    return token.type == CssTokenType.dollar &&
        next.type == CssTokenType.ident &&
        next.start == token.end;
  }

  bool _isIdentAt(int i, String lowerText) {
    final CssToken token = _tokenAt(i);
    return token.type == CssTokenType.ident &&
        token.text.toLowerCase() == lowerText;
  }

  bool _isPreludeBoundary(CssToken token) =>
      token.type == CssTokenType.curlyL ||
      token.type == CssTokenType.curlyR ||
      token.type == CssTokenType.semicolon ||
      token.type == CssTokenType.eof;

  CssNode? _parseLessStatement({required bool topLevel}) {
    if (_current.type == CssTokenType.atKeyword) {
      if (_peek(1).type == CssTokenType.colon) {
        return _parseLessVariableDeclaration();
      }
      final String lower = _current.text.substring(1).toLowerCase();
      if (lower == 'plugin' && !_inStyleRuleBody) {
        return _parseLessPluginStatement();
      }
      if (lower == 'import' || lower == 'import-once') {
        return _parseLessImport();
      }
      return _parseGenericAtRule();
    }
    if (_looksLikeLessMixinDeclaration()) {
      return _parseMixinDeclaration(isScss: false);
    }
    final bool mixinRefStart = _isLessMixinReferenceStart();
    if (topLevel) {
      if (mixinRefStart && !_looksLikeNestedRule()) {
        final CssNode? reference = _tryParseLessMixinReference();
        if (reference != null) return reference;
      }
      return _parseRuleSet(nested: false);
    }
    if (mixinRefStart && !_looksLikeNestedRule()) {
      final CssNode? reference = _tryParseLessMixinReference();
      if (reference != null) return reference;
    }
    if (_looksLikeNestedRule()) return _parseRuleSet(nested: true);
    return _parseDeclaration();
  }

  /// Upstream LESS `_parsePlugin`: `@plugin "string";` — a string literal and a
  /// terminating `;` are required.
  CssAtRule _parseLessPluginStatement() {
    final CssToken at = _advance();
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: at.text.substring(1),
      lowerName: at.text.substring(1).toLowerCase(),
      kind: CssAtRuleKind.other,
    );
    if (_current.type != CssTokenType.string) {
      _emitError(CssErrorCode.stringLiteralExpected, _current);
      return atRule;
    }
    _advance();
    if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      _emitError(CssErrorCode.semiColonExpected, _current);
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
    }
    return atRule;
  }

  /// Upstream LESS `_parseImport` for `@import` and `@import-once`: an optional
  /// `(less, css, ...)` option list, then one `url(...)` or string literal
  /// (shown up as an `Import` child for completion), then an optional media
  /// query list up to `;`/EOF. A missing literal reports
  /// `css-uriorstringexpected` and resyncs consuming through the next `;`
  /// (matching the previous `@import-once` recovery).
  CssAtRule _parseLessImport() {
    final CssToken at = _advance();
    final String name = at.text.substring(1);
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: name.toLowerCase(),
      kind: CssAtRuleKind.importRule,
    );
    if (_current.type == CssTokenType.parenL) {
      // `@import (less, css) "x";`: consume the balanced option list.
      int depth = 0;
      while (!_atEnd) {
        final CssToken token = _advance();
        if (token.type == CssTokenType.parenL) depth++;
        if (token.type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) break;
        }
        if (token.type == CssTokenType.semicolon ||
            token.type == CssTokenType.curlyL ||
            token.type == CssTokenType.curlyR) {
          break;
        }
      }
    }
    final CssStringLiteral? literal = _parseImportLiteral();
    if (literal == null) {
      _emitError(CssErrorCode.uriOrStringExpected, _current);
      while (!_atEnd) {
        final CssToken token = _advance();
        if (token.type == CssTokenType.semicolon) {
          atRule.semicolonOffset = token.start;
          atRule.end = token.end;
          break;
        }
      }
      if (_atEnd) atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
      return atRule;
    }
    atRule.addChild(literal);
    return _finishImportAtRule(atRule, at);
  }

  bool _isLessMixinReferenceStart() {
    if (!_isLess) return false;
    final CssToken t = _current;
    if (t.type == CssTokenType.dot) {
      return _peek(1).type == CssTokenType.ident &&
          _peek(1).start == t.end;
    }
    if (t.type == CssTokenType.hash) return true;
    return false;
  }

  bool _looksLikeLessMixinDeclaration() {
    if (!_isLess) return false;
    int i = _index;
    final CssToken t = _tokens[i];
    if (t.type == CssTokenType.dot) {
      if (i + 1 >= _tokens.length) return false;
      if (_tokens[i + 1].type != CssTokenType.ident ||
          _tokens[i + 1].start != t.end) {
        return false;
      }
      i += 2;
    } else if (t.type == CssTokenType.hash) {
      i += 1;
    } else {
      return false;
    }
    if (i >= _tokens.length || _tokens[i].type != CssTokenType.parenL) {
      return false;
    }
    int depth = 0;
    while (i < _tokens.length) {
      if (_tokens[i].type == CssTokenType.parenL) depth++;
      if (_tokens[i].type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) break;
      }
      if (_tokens[i].type == CssTokenType.eof) return false;
      i++;
    }
    if (i >= _tokens.length || depth != 0) return false;
    i++;
    // Optional `when (...)` guard before the body.
    while (i < _tokens.length && _tokens[i].type != CssTokenType.curlyL) {
      if (_tokens[i].type == CssTokenType.semicolon ||
          _tokens[i].type == CssTokenType.curlyR ||
          _tokens[i].type == CssTokenType.eof) {
        return false;
      }
      i++;
    }
    return i < _tokens.length && _tokens[i].type == CssTokenType.curlyL;
  }

  /// Scans forward at top level; true when the next boundary is `{`
  /// (interpolation braces are skipped).
  bool _looksLikeNestedRule() {
    int paren = 0;
    int bracket = 0;
    int i = _index;
    while (i < _tokens.length) {
      final CssToken t = _tokens[i];
      if (t.type == CssTokenType.eof) return false;
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 && bracket == 0) {
        if (_isInterpolationStartAt(i)) {
          final int next = _skipInterpolationAt(i);
          if (next < 0) return false;
          i = next;
          continue;
        }
        if (t.type == CssTokenType.curlyL) return true;
        if (t.type == CssTokenType.semicolon || t.type == CssTokenType.curlyR) {
          return false;
        }
      }
      i++;
    }
    return false;
  }

  // -------------------------------------------------------------------------
  // At rules (shared tolerant handling).
  // -------------------------------------------------------------------------

  CssAtRule _parseGenericAtRule() {
    final CssToken at = _advance();
    final String name = at.text.substring(1);
    final String lower = name.toLowerCase();
    final CssAtRule atRule = CssAtRule(
      start: at.start,
      end: at.end,
      name: name,
      lowerName: lower,
      kind: _classifyAtRule(lower),
    );
    int paren = 0;
    int bracket = 0;
    while (!_atEnd) {
      final CssToken t = _current;
      if (t.type == CssTokenType.parenL) paren++;
      if (t.type == CssTokenType.parenR && paren > 0) paren--;
      if (t.type == CssTokenType.bracketL) bracket++;
      if (t.type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 && bracket == 0) {
        if (t.type == CssTokenType.curlyL ||
            t.type == CssTokenType.semicolon ||
            t.type == CssTokenType.curlyR) {
          break;
        }
      }
      _advance();
    }
    if (_current.type == CssTokenType.curlyL) {
      final CssDeclarations block = _parseDeclarations();
      atRule.hasBlock = true;
      atRule.addChild(block);
      atRule.block = block;
      atRule.end = block.end;
    } else if (_current.type == CssTokenType.semicolon) {
      final CssToken semi = _advance();
      atRule.semicolonOffset = semi.start;
      atRule.end = semi.end;
    } else {
      atRule.end = _lastEnd > at.end ? _lastEnd : at.end;
    }
    return atRule;
  }

  static CssAtRuleKind _classifyAtRule(String lower) {
    switch (lower) {
      case 'media':
        return CssAtRuleKind.media;
      case 'supports':
        return CssAtRuleKind.supports;
      case 'keyframes':
      case '-webkit-keyframes':
      case '-moz-keyframes':
      case '-o-keyframes':
      case '-ms-keyframes':
        return CssAtRuleKind.keyframes;
      case 'font-face':
        return CssAtRuleKind.fontFace;
      case 'import':
        return CssAtRuleKind.importRule;
      case 'page':
        return CssAtRuleKind.page;
      case 'layer':
        return CssAtRuleKind.layer;
      case 'container':
        return CssAtRuleKind.container;
      case 'property':
        return CssAtRuleKind.property;
      case 'viewport':
      case '-ms-viewport':
      case '-o-viewport':
        return CssAtRuleKind.viewport;
      case 'document':
      case '-moz-document':
        return CssAtRuleKind.document;
      case 'namespace':
        return CssAtRuleKind.namespace;
      case 'charset':
        return CssAtRuleKind.charset;
      default:
        return CssAtRuleKind.unknown;
    }
  }

  // -------------------------------------------------------------------------
  // Rulesets and selectors.
  // -------------------------------------------------------------------------

  CssRuleSet? _parseRuleSet({required bool nested}) {
    final CssSelectorList? selectors = _parseSelectorList(nested: nested);
    if (selectors == null) return null;
    final CssRuleSet rule = CssRuleSet(selectors.start, selectors.end);
    rule.addChild(selectors);
    rule.selectorList = selectors;
    if (_current.type == CssTokenType.curlyL) {
      final CssDeclarations declarations = _parseDeclarations(styleRuleBody: true);
      rule.addChild(declarations);
      rule.declarations = declarations;
      rule.end = declarations.end;
      return rule;
    }
    // Missing `{`: upstream `_parseRuleset` finishes with a
    // `css-lcurlyexpected` error and re-syncs towards the next `{`/EOF.
    // Top-level rulesets consume stray tokens (e.g. the trailing `$}` of a
    // failed `#{$}` interpolation); nested ones must not swallow the
    // enclosing block's `}`.
    _emitError(CssErrorCode.leftCurlyExpected, _current);
    if (nested) {
      while (!_atEnd &&
          _current.type != CssTokenType.curlyL &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.semicolon) {
        _advance();
      }
    } else {
      while (!_atEnd &&
          _current.type != CssTokenType.curlyL &&
          _current.type != CssTokenType.semicolon &&
          _current.type != CssTokenType.atKeyword) {
        _advance();
      }
    }
    rule.end = _lastEnd > rule.start ? _lastEnd : rule.end;
    return rule;
  }

  bool _isSelectorStartToken(CssToken token) {
    switch (token.type) {
      case CssTokenType.ident:
      case CssTokenType.dot:
      case CssTokenType.hash:
      case CssTokenType.star:
      case CssTokenType.colon:
      case CssTokenType.ampersand:
      case CssTokenType.bracketL:
      case CssTokenType.pipe:
      case CssTokenType.combinator:
      case CssTokenType.percent:
      case CssTokenType.dollar:
        return true;
      default:
        return false;
    }
  }

  bool _isSelectorStartHere() {
    if (_isInterpolationStart()) return true;
    if (_isLess && _current.type == CssTokenType.hash) return true;
    if (_isScss && _current.type == CssTokenType.atKeyword) {
      // `@at-root` can appear as a selector placeholder; tolerant.
      return _current.text.toLowerCase() == '@at-root';
    }
    return _isSelectorStartToken(_current);
  }

  CssSelectorList? _parseSelectorList({required bool nested}) {
    final List<CssSelector> selectors = <CssSelector>[];
    while (true) {
      final CssSelector? selector = _parseSelector(nested: nested);
      if (selector == null) {
        if (selectors.isEmpty) return null;
        break;
      }
      selectors.add(selector);
      if (_current.type == CssTokenType.comma) {
        _advance();
        continue;
      }
      break;
    }
    if (selectors.isEmpty) return null;
    final CssSelectorList list = CssSelectorList(
      selectors.first.start,
      selectors.last.end,
    );
    for (final CssSelector selector in selectors) {
      list.addChild(selector);
    }
    return list;
  }

  CssSelector? _parseSelector({required bool nested}) {
    final List<CssNode> compounds = <CssNode>[];
    bool hasContent = false;
    if (nested && _current.type == CssTokenType.combinator) {
      final CssToken combinator = _advance();
      compounds.add(
        CssNode(CssNodeType.combinator, combinator.start, combinator.end),
      );
    }
    while (true) {
      final CssNode? compound = _parseCompoundSelector();
      if (compound == null) break;
      compounds.add(compound);
      hasContent = true;
      if (_current.type == CssTokenType.combinator) {
        final CssToken combinator = _advance();
        compounds.add(
          CssNode(CssNodeType.combinator, combinator.start, combinator.end),
        );
        continue;
      }
      if (_current.leadingWhitespace && _isSelectorStartHere()) continue;
      break;
    }
    if (!hasContent || compounds.isEmpty) return null;
    int start = compounds.first.start;
    int end = compounds.last.end;
    for (final CssNode node in compounds) {
      if (node.start < start) start = node.start;
      if (node.end > end) end = node.end;
    }
    final CssSelector selector = CssSelector(start, end);
    for (final CssNode node in compounds) {
      selector.addChild(node);
    }
    return selector;
  }

  CssNode? _parseCompoundSelector() {
    final List<CssNode> parts = <CssNode>[];
    while (true) {
      final CssToken token = _current;
      if (token.type == CssTokenType.ident ||
          token.type == CssTokenType.star ||
          token.type == CssTokenType.ampersand) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        _advance();
        parts.add(CssNode(CssNodeType.tagSelector, token.start, token.end));
        continue;
      }
      if (_isInterpolationStart()) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        if (_isLess) {
          // LESS `@{name}` / `${name}` is a plain `Node` (upstream
          // `LESSParser._parseInterpolation` / `SelectorInterpolation`), not an
          // `Interpolation` instance: no `getVariableProposals` dispatch.
          // Wrap it in the selector-name node so `_findSelectorNodeInPath`
          // replaces the whole `@{...}` span on selector completion (`@{|}` ->
          // selector list, not variables).
          final CssNode? interpolation = _parseLessInterpolationNode();
          if (interpolation == null) break;
          final CssNode nameNode = CssNode(
            CssNodeType.tagSelector,
            interpolation.start,
            interpolation.end,
          );
          nameNode.addChild(interpolation);
          parts.add(nameNode);
          continue;
        }
        parts.add(_parseScssValueInterpolation());
        continue;
      }
      if (token.type == CssTokenType.dot) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final int start = token.start;
        _advance();
        int end = token.end;
        CssNode? child;
        if (_isLess &&
            (_isInterpolationStart() ||
                (_current.type == CssTokenType.ident &&
                    _isInterpolationStartAt(_index + 1) &&
                    _tokens[_index + 1].start == _current.end))) {
          // LESS selector ident with embedded interpolation
          // (`.prefix-@{x}`): upstream `_parseClass` -> `_parseSelectorIdent`
          // -> `SelectorInterpolation`; the whole class selector is the
          // replace range and the interpolation emits no variable proposals.
          final CssIdentifier? ident = _parseLessInterpolatedSelectorIdent();
          if (ident != null) {
            end = ident.end;
            child = ident;
          }
        }
        if (_isLess && _isInterpolationStart()) {
          final CssNode? interpolation = _parseLessInterpolationNode();
          if (interpolation != null) {
            end = interpolation.end;
            child = interpolation;
          }
        }
        if (child == null &&
            _current.type == CssTokenType.ident &&
            !_current.leadingWhitespace) {
          final CssToken name = _advance();
          end = name.end;
          child = CssNode(
            CssNodeType.tagSelector,
            name.start,
            name.end,
          );
        }
        if (child == null) {
          parts.add(CssNode(CssNodeType.classSelector, start, end));
          continue;
        }
        final CssNode cls = CssNode(CssNodeType.classSelector, start, end);
        cls.addChild(child);
        parts.add(cls);
        continue;
      }
      if (token.type == CssTokenType.hash) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        _advance();
        final CssNode id = CssNode(CssNodeType.idSelector, token.start, token.end);
        if (token.end - token.start > 1) {
          id.addChild(
            CssNode(CssNodeType.tagSelector, token.start + 1, token.end),
          );
        }
        parts.add(id);
        continue;
      }
      if (token.type == CssTokenType.colon) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final CssNode? pseudo = _parsePseudoSelector();
        if (pseudo == null) break;
        parts.add(pseudo);
        continue;
      }
      if (token.type == CssTokenType.bracketL) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final CssNode attribute = _parseAttributeSelector();
        parts.add(attribute);
        continue;
      }
      if (token.type == CssTokenType.percent) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final CssToken placeholder = _advance();
        int end = placeholder.end;
        if (_current.type == CssTokenType.ident &&
            !_current.leadingWhitespace) {
          end = _advance().end;
        }
        // Upstream `_parseSelectorPlaceholder` is one `SelectorPlaceholder`
        // node covering `%placeholder` (no child for the name). A single node
        // here keeps selector completion replace ranges over the whole
        // placeholder (`%ph|` replaces `%ph`, not just `ph`).
        parts.add(CssNode(CssNodeType.tagSelector, placeholder.start, end));
        continue;
      }
      if (token.type == CssTokenType.pipe) {
        _advance();
        parts.add(CssNode(CssNodeType.tagSelector, token.start, token.end));
        continue;
      }
      break;
    }
    if (parts.isEmpty) return null;
    if (parts.length == 1) return parts.first;
    final CssNode compound = CssNode(
      CssNodeType.compoundSelector,
      parts.first.start,
      parts.last.end,
    );
    for (final CssNode part in parts) {
      compound.addChild(part);
    }
    return compound;
  }

  /// LESS interpolated selector identifier after a `.` (`prefix-@{x}` /
  /// `@{x}`): consumes adjacent ident segments and `@{...}` / `${...}`
  /// interpolations, with no whitespace between pieces (upstream
  /// `_acceptInterpolatedIdent`). The interpolation nodes are plain
  /// `CssIdentifier` wrappers (no `CssInterpolation`), so completion inside
  /// them falls through to the selector handler.
  CssIdentifier? _parseLessInterpolatedSelectorIdent() {
    if (!_isLess) return null;
    if (!(_current.type == CssTokenType.ident || _isInterpolationStart())) {
      return null;
    }
    final int start = _current.start;
    final List<CssNode> interpolations = <CssNode>[];
    bool hasContent = false;
    while (!_atEnd) {
      if (_isInterpolationStart() &&
          (hasContent ? !_current.leadingWhitespace : true)) {
        final CssNode? interpolation = _parseLessInterpolationNode();
        if (interpolation == null) break;
        interpolations.add(interpolation);
        hasContent = true;
        continue;
      }
      if (_current.type == CssTokenType.ident &&
          (hasContent ? !_current.leadingWhitespace : true)) {
        _advance();
        hasContent = true;
        continue;
      }
      break;
    }
    if (!hasContent) return null;
    final CssIdentifier identifier = CssIdentifier(
      start,
      _lastEnd,
      text.substring(start, _lastEnd),
    );
    for (final CssNode interpolation in interpolations) {
      identifier.addChild(interpolation);
    }
    return identifier;
  }

  CssNode? _parsePseudoSelector() {
    final CssToken colon = _current;
    if (colon.type != CssTokenType.colon) return null;
    bool isElement = false;
    int offset = 1;
    if (_peek(1).type == CssTokenType.colon && !_peek(1).leadingWhitespace) {
      isElement = true;
      offset = 2;
    }
    final CssToken name = _peek(offset);
    if (name.type != CssTokenType.ident || name.leadingWhitespace) return null;
    final int start = colon.start;
    int end = name.end;
    _advance();
    if (isElement) _advance();
    _advance();
    final CssNode pseudo = CssNode(CssNodeType.pseudoSelector, start, end);
    pseudo.addChild(CssNode(CssNodeType.tagSelector, name.start, name.end));
    if (_current.type == CssTokenType.parenL &&
        !_current.leadingWhitespace) {
      int depth = 0;
      int lastEnd = end;
      while (!_atEnd) {
        if (_current.type == CssTokenType.parenL) depth++;
        if (_current.type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) {
            lastEnd = _advance().end;
            break;
          }
        }
        if (_current.type == CssTokenType.semicolon ||
            _current.type == CssTokenType.curlyL ||
            _current.type == CssTokenType.curlyR) {
          break;
        }
        lastEnd = _advance().end;
      }
      pseudo.end = lastEnd;
    }
    return pseudo;
  }

  CssNode _parseAttributeSelector() {
    final CssToken open = _advance();
    final CssNode attribute = CssNode(
      CssNodeType.attributeSelector,
      open.start,
      open.end,
    );
    while (!_atEnd) {
      final CssToken token = _current;
      if (token.type == CssTokenType.bracketR) {
        _advance();
        attribute.end = token.end;
        break;
      }
      if (token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.semicolon ||
          token.type == CssTokenType.eof) {
        attribute.end = _lastEnd > open.end ? _lastEnd : open.end;
        break;
      }
      _advance();
      attribute.end = token.end;
    }
    return attribute;
  }

  // -------------------------------------------------------------------------
  // Declarations.
  // -------------------------------------------------------------------------

  CssDeclarations _parseDeclarations({bool styleRuleBody = false}) {
    final bool previousStyleRuleBody = _inStyleRuleBody;
    _inStyleRuleBody = styleRuleBody;
    final CssToken open = _current; // `{`
    _advance();
    final CssDeclarations node = CssDeclarations(
      start: open.start,
      end: open.end,
      innerStart: open.end,
      innerEnd: open.end,
    );
    while (!_atEnd && _current.type != CssTokenType.curlyR) {
      if (_current.type == CssTokenType.semicolon) {
        _advance();
        continue;
      }
      final int before = _index;
      final CssNode? child = _parseStatement(topLevel: false);
      if (child != null) {
        node.addChild(child);
        _consumeSemicolons();
      }
      if (_index == before) _advance();
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.innerEnd = close.start;
      node.end = close.end;
      node.closed = true;
    } else {
      // Upstream `_parseDeclarations`: unclosed block at EOF reports
      // `css-rcurlyexpected` at the EOF token (empty range at document end).
      _emitError(CssErrorCode.rightCurlyExpected, _current);
      node.innerEnd = text.length;
      node.end = text.length;
    }
    _inStyleRuleBody = previousStyleRuleBody;
    return node;
  }

  CssProperty? _parsePropertyName() {
    final CssToken token = _current;
    if (token.type == CssTokenType.ident) {
      if (_isScss &&
          _isInterpolationStartAt(_index + 1) &&
          _tokens[_index + 1].start == token.end) {
        // SCSS `_parseIdent` accepts `#{...}` segments inside an identifier:
        // `foo-#{$p}` is one Identifier (Property child) carrying an
        // Interpolation, so completion inside the interpolation proposes
        // variables and `foo-#{$p|}:` replaces the `$p` word. This is the
        // only case where a leading ident is wrapped; a plain property ident
        // keeps the previous leaf shape.
        final CssIdentifier identifier = _parseScssInterpolatedIdentifier();
        final CssProperty property = CssProperty(
          identifier.start,
          identifier.end,
          identifier.name,
        );
        property.addChild(identifier);
        return property;
      }
      _advance();
      return CssProperty(token.start, token.end, token.text);
    }
    if (_isScss && _isInterpolationStart()) {
      final int start = token.start;
      final CssInterpolation interpolation = _parseScssInterpolation();
      final int end = interpolation.end;
      final String name = text.substring(start, end);
      final CssProperty property = CssProperty(start, end, name);
      final CssIdentifier identifier = CssIdentifier(start, end, name);
      identifier.addChild(interpolation);
      property.addChild(identifier);
      return property;
    }
    if (_isLess && _isInterpolationStart()) {
      final CssNode? interpolation = _parseLessInterpolationNode();
      if (interpolation == null) return null;
      final String name = text.substring(interpolation.start, interpolation.end);
      final CssProperty property =
          CssProperty(interpolation.start, interpolation.end, name);
      property.addChild(interpolation);
      return property;
    }
    // IE star/underscore property hacks (`*zoom`, `_height`).
    if (token.type == CssTokenType.star ||
        (token.type == CssTokenType.delimiter && token.text == '_')) {
      final List<Object?> mark = _markState();
      _advance();
      if (_current.type == CssTokenType.ident && !_current.leadingWhitespace) {
        final CssToken name = _advance();
        return CssProperty(
          token.start,
          name.end,
          text.substring(token.start, name.end),
        );
      }
      _restoreState(mark);
    }
    return null;
  }

  /// SCSS identifier starting with an ident token and continuing with adjacent
  /// `#{...}` interpolation segments and ident segments, mirroring upstream
  /// `SCSSParser._parseIdent` (`while (accept(Ident) || addChild(indentInterpolation())
  /// || (hasContent && acceptRegexp(/^[\w-]/)))`). Whitespace ends the
  /// identifier. The leading `#{...}`-only case is handled by the existing
  /// `_parsePropertyName` interpolation branch.
  CssIdentifier _parseScssInterpolatedIdentifier() {
    final int start = _current.start;
    final List<CssNode> pieces = <CssNode>[];
    _advance(); // leading ident
    while (!_atEnd) {
      if (_isInterpolationStart() && !_current.leadingWhitespace) {
        pieces.add(_parseScssValueInterpolation());
        continue;
      }
      if (_current.type == CssTokenType.ident && !_current.leadingWhitespace) {
        _advance();
        continue;
      }
      break;
    }
    final CssIdentifier identifier = CssIdentifier(
      start,
      _lastEnd,
      text.substring(start, _lastEnd),
    );
    for (final CssNode piece in pieces) {
      identifier.addChild(piece);
    }
    return identifier;
  }

  CssDeclaration? _parseDeclaration() {
    final CssProperty? property = _parsePropertyName();
    if (property == null) return null;
    if (_current.type != CssTokenType.colon) {
      // Upstream's colon-expected recovery skips tokens until the `:` of the
      // declaration (e.g. the `$}` remainder of a failed SCSS `#{$}`
      // property). Only do that when a colon exists before the next statement
      // boundary.
      int i = _index;
      bool found = false;
      while (i < _tokens.length) {
        final CssToken t = _tokens[i];
        if (t.type == CssTokenType.colon) {
          found = true;
          break;
        }
        if (t.type == CssTokenType.semicolon ||
            t.type == CssTokenType.curlyR ||
            t.type == CssTokenType.curlyL ||
            t.type == CssTokenType.atKeyword ||
            t.type == CssTokenType.eof) {
          break;
        }
        i++;
      }
      if (found) {
        while (_index < i) {
          _advance();
        }
        final CssToken colon = _advance();
        final CssDeclaration declaration = CssDeclaration(
          start: property.start,
          end: colon.end,
          property: property,
          colonOffset: colon.start,
        );
        declaration.addChild(property);
        return declaration;
      }
      // No colon before the declaration boundary: upstream reports
      // `css-colonexpected` at the next token and resyncs to `;` / `}`.
      _emitError(CssErrorCode.colonExpected, _current);
      while (!_atEnd &&
          _current.type != CssTokenType.semicolon &&
          _current.type != CssTokenType.curlyR) {
        _advance();
      }
      final CssDeclaration declaration = CssDeclaration(
        start: property.start,
        end: property.end,
        property: property,
      );
      declaration.addChild(property);
      return declaration;
    }
    final CssToken colon = _advance();
    CssValueExpression? value;
    if (!(_atEnd ||
        _current.type == CssTokenType.semicolon ||
        _current.type == CssTokenType.curlyR ||
        _current.type == CssTokenType.curlyL ||
        _current.type == CssTokenType.bang)) {
      value = _parseValue();
    }
    int? semicolonOffset;
    if (value == null) {
      // Upstream `_parseDeclaration`: missing value reports
      // `css-propertyvalueexpected` at the current token.
      _emitError(CssErrorCode.propertyValueExpected, _current);
      // Upstream `_parseDeclaration`: a missing property value finishes the
      // declaration at the colon and re-syncs to the next `;` (consuming it)
      // or stops before `}` / EOF. This is why a failed LESS `@{...}` value
      // does not produce a second declaration for the interpolation tokens.
      while (!_atEnd &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.curlyL) {
        final CssToken token = _advance();
        if (token.type == CssTokenType.semicolon) break;
      }
    } else if (_current.type == CssTokenType.semicolon) {
      semicolonOffset = _current.start;
    }
    final int end = value?.end ?? colon.end;
    final CssDeclaration declaration = CssDeclaration(
      start: property.start,
      end: end,
      property: property,
      value: value,
      colonOffset: colon.start,
      semicolonOffset: semicolonOffset,
    );
    declaration.addChild(property);
    if (value != null) declaration.addChild(value);
    return declaration;
  }

  // -------------------------------------------------------------------------
  // SCSS / LESS variables.
  // -------------------------------------------------------------------------

  CssVariableDeclaration? _parseScssVariableDeclaration() {
    if (!_isScssVariableStart()) return null;
    final CssToken dollar = _advance();
    final CssToken ident = _advance();
    final CssVariable variable =
        CssVariable(dollar.start, ident.end, '\$${ident.text}');
    if (_current.type != CssTokenType.colon) {
      // Upstream `_parseVariableDeclaration`: colon expected at the current
      // token (the declaration node finishes before it).
      _emitError(CssErrorCode.colonExpected, _current);
      final CssVariableDeclaration declaration = CssVariableDeclaration(
        dollar.start,
        variable.end,
        variable: variable,
      );
      declaration.addChild(variable);
      return declaration;
    }
    return _finishVariableDeclaration(variable, dollar.start);
  }

  CssVariableDeclaration? _parseLessVariableDeclaration() {
    if (!_isLess) return null;
    if (_current.type != CssTokenType.atKeyword) return null;
    final CssToken at = _advance();
    final CssVariable variable = CssVariable(at.start, at.end, at.text);
    if (_current.type != CssTokenType.colon) {
      final CssVariableDeclaration declaration = CssVariableDeclaration(
        at.start,
        variable.end,
        variable: variable,
      );
      declaration.addChild(variable);
      return declaration;
    }
    return _finishVariableDeclaration(variable, at.start);
  }

  CssVariableDeclaration _finishVariableDeclaration(
    CssVariable variable,
    int start,
  ) {
    final CssToken colon = _advance();
    CssValueExpression? value;
    if (!(_atEnd ||
        _current.type == CssTokenType.semicolon ||
        _current.type == CssTokenType.curlyR ||
        _current.type == CssTokenType.curlyL ||
        _current.type == CssTokenType.bang)) {
      value = _parseValue();
    }
    int? semicolonOffset;
    if (value == null) {
      // Upstream `_parseVariableDeclaration`: missing value reports
      // `css-varvalueexpected` at the current token.
      _emitError(CssErrorCode.variableValueExpected, _current);
    }
    if (_current.type == CssTokenType.semicolon) {
      semicolonOffset = _current.start;
    }
    final CssVariableDeclaration declaration = CssVariableDeclaration(
      start,
      value?.end ?? colon.end,
      variable: variable,
      value: value,
      colonOffset: colon.start,
      semicolonOffset: semicolonOffset,
    );
    declaration.addChild(variable);
    if (value != null) declaration.addChild(value);
    return declaration;
  }

  CssVariable _parseScssVariableReference() {
    final CssToken dollar = _advance();
    final CssToken ident = _advance();
    return CssVariable(dollar.start, ident.end, '\$${ident.text}');
  }

  CssVariable _parseLessVariableReference() {
    final CssToken token = _advance();
    if (token.type == CssTokenType.atKeyword) {
      return CssVariable(token.start, token.end, token.text);
    }
    // `$` + ident property reference (`$prop`).
    final CssToken ident = _advance();
    return CssVariable(token.start, ident.end, '\$${ident.text}');
  }

  // -------------------------------------------------------------------------
  // SCSS interpolation / LESS interpolation.
  // -------------------------------------------------------------------------

  /// Parses an SCSS `#{ ... }` interpolation starting at the current token.
  /// An incomplete interpolation yields a node covering up to the last token
  /// consumed by the failed attempt (e.g. `#{`).
  CssInterpolation _parseScssInterpolation() {
    final CssToken hash = _advance();
    _advance(); // `{`
    final CssInterpolation node = CssInterpolation(hash.start, _lastEnd);
    final CssValueExpression? expr = _parseValue(stopAtCurlyR: true);
    if (expr != null) node.addChild(expr);
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.end = close.end;
    } else {
      node.end = _prevToken?.end ?? node.start;
    }
    return node;
  }

  /// Value-position SCSS interpolation is wrapped in an `Identifier`
  /// (`Identifier > Interpolation > Expression`), matching upstream.
  CssIdentifier _parseScssValueInterpolation() {
    final int start = _current.start;
    final CssInterpolation interpolation = _parseScssInterpolation();
    final CssIdentifier identifier =
        CssIdentifier(start, interpolation.end, text.substring(start, interpolation.end));
    identifier.addChild(interpolation);
    return identifier;
  }

  /// Parses a LESS `@{name}` / `${name}` interpolation. Upstream creates a
  /// plain node (not an `Interpolation` instance) holding an `Identifier`;
  /// the wrapper is represented here as an `Identifier` node containing the
  /// name identifier.
  CssNode? _parseLessInterpolationNode() {
    if (!_isLess || !_isInterpolationStart()) return null;
    final CssToken prefix = _advance();
    _advance(); // `{`
    final String prefixText = prefix.type == CssTokenType.dollar ? '\$' : '@';
    int end = _lastEnd;
    CssIdentifier? name;
    if (_current.type == CssTokenType.ident) {
      final CssToken ident = _advance();
      name = CssIdentifier(ident.start, ident.end, ident.text);
      end = ident.end;
    }
    if (name == null) {
      // Upstream `_parseInterpolation`: identifier expected -> node finished at
      // the consumed `@{` / `${`.
      return CssIdentifier(prefix.start, _lastEnd, prefixText);
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      end = close.end;
    }
    final CssIdentifier wrapper = CssIdentifier(
      prefix.start,
      end,
      text.substring(prefix.start, end),
    );
    wrapper.addChild(name);
    return wrapper;
  }

  // -------------------------------------------------------------------------
  // Mixins / functions.
  // -------------------------------------------------------------------------

  List<CssFunctionParameter> _parseParameters({required bool isScss}) {
    final List<CssFunctionParameter> parameters = <CssFunctionParameter>[];
    if (_current.type != CssTokenType.parenL) return parameters;
    _advance();
    while (!_atEnd && _current.type != CssTokenType.parenR) {
      final CssFunctionParameter? parameter = _parseParameter(isScss: isScss);
      if (parameter == null) break;
      parameters.add(parameter);
      if (_current.type == CssTokenType.comma ||
          (!isScss && _current.type == CssTokenType.semicolon)) {
        _advance();
        continue;
      }
      break;
    }
    if (_current.type == CssTokenType.parenR) _advance();
    return parameters;
  }

  CssFunctionParameter? _parseParameter({required bool isScss}) {
    final int start = _current.start;
    CssVariable? variable;
    String? name;
    if (isScss) {
      if (!_isScssVariableStart()) return null;
      variable = _parseScssVariableReference();
      name = variable.name;
    } else {
      if (_current.type == CssTokenType.atKeyword) {
        final CssToken token = _advance();
        variable = CssVariable(token.start, token.end, token.text);
        name = token.text;
      } else if (_current.type == CssTokenType.dollar &&
          _peek(1).type == CssTokenType.ident &&
          _peek(1).start == _current.end) {
        variable = _parseLessVariableReference();
        name = variable.name;
      } else if (_current.type == CssTokenType.dot &&
          _peek(1).type == CssTokenType.dot &&
          _peek(2).type == CssTokenType.dot) {
        // `...` varargs parameter.
        _advance();
        _advance();
        final CssToken last = _advance();
        return CssFunctionParameter(
          start,
          last.end,
          name: '...',
        );
      } else {
        return null;
      }
    }
    int end = variable.end;
    // SCSS rest parameter `$args...`.
    if (isScss &&
        _current.type == CssTokenType.dot &&
        _peek(1).type == CssTokenType.dot &&
        _peek(2).type == CssTokenType.dot &&
        _contiguous(_index) &&
        _peek(1).start == _peek(0).end &&
        _peek(2).start == _peek(1).end) {
      _advance();
      _advance();
      final CssToken dot = _advance();
      end = dot.end;
    }
    String? defaultValueText;
    if (_current.type == CssTokenType.colon) {
      _advance();
      final CssValueExpression? value = _parseValue(
        stopAtComma: true,
        stopAtParenR: true,
      );
      if (value != null) {
        defaultValueText = text.substring(value.start, value.end);
        end = value.end;
      } else {
        // Upstream `_parseParameterDeclaration`: missing default value reports
        // `css-varvalueexpected` at the current token.
        _emitError(CssErrorCode.variableValueExpected, _current);
      }
    }
    final CssFunctionParameter parameter = CssFunctionParameter(
      start,
      end,
      name: name,
      variable: variable,
      defaultValueText: defaultValueText,
    );
    parameter.addChild(variable);
    return parameter;
  }

  CssNode? _parseMixinDeclaration({required bool isScss}) {
    int start;
    CssIdentifier identifier;
    if (isScss) {
      final CssToken at = _advance();
      start = at.start;
      if (_current.type != CssTokenType.ident) {
        // Upstream `_parseMixinDeclaration`: identifier expected at the
        // current token, resync consuming through the next `}` / EOF.
        _emitError(CssErrorCode.identifierExpected, _current);
        _resyncToCurlyR();
        return null;
      }
      final CssToken name = _advance();
      identifier = CssIdentifier(name.start, name.end, name.text);
    } else {
      final CssToken token = _current;
      if (token.type == CssTokenType.dot) {
        _advance();
        if (_current.type != CssTokenType.ident) return null;
        final CssToken name = _advance();
        identifier = CssIdentifier(
          token.start,
          name.end,
          text.substring(token.start, name.end),
        );
      } else if (token.type == CssTokenType.hash) {
        _advance();
        identifier = CssIdentifier(token.start, token.end, token.text);
      } else {
        return null;
      }
      start = token.start;
    }
    final List<CssFunctionParameter> parameters =
        _parseParameters(isScss: isScss);
    // Skip an optional LESS guard (`when ...`) up to the body.
    while (_current.type != CssTokenType.curlyL &&
        !_atEnd &&
        _current.type != CssTokenType.semicolon &&
        _current.type != CssTokenType.curlyR) {
      _advance();
    }
    CssDeclarations? declarations;
    if (_current.type == CssTokenType.curlyL) {
      declarations = _parseDeclarations(styleRuleBody: true);
    } else {
      // Upstream `_parseBody`: missing block reports `css-lcurlyexpected` at
      // the current token (`;`, EOF, ...).
      _emitError(CssErrorCode.leftCurlyExpected, _current);
    }
    final int end = declarations?.end ??
        (_lastEnd > identifier.end ? _lastEnd : identifier.end);
    final CssMixinDeclaration node = CssMixinDeclaration(
      start,
      end,
      name: identifier.name,
      identifier: identifier,
      parameters: parameters,
      declarations: declarations,
    );
    node.addChild(identifier);
    for (final CssFunctionParameter parameter in parameters) {
      node.addChild(parameter);
    }
    if (declarations != null) node.addChild(declarations);
    return node;
  }

  /// Upstream SCSS `_parseFunctionBodyDeclaration`: a `@function` body only
  /// parses variable declarations, `@return`, `@warn`/`@debug`/`@error` and
  /// control statements — plain CSS declarations are NOT parsed there. This
  /// matters for completion: `@function f() { $z: 1px; color: $|; }` falls
  /// through to the declarations handler with `$z` as its last child and
  /// proposes the property list.
  CssDeclarations _parseFunctionBodyDeclarations() {
    final CssToken open = _advance();
    final CssDeclarations node = CssDeclarations(
      start: open.start,
      end: open.end,
      innerStart: open.end,
      innerEnd: open.end,
    );
    while (!_atEnd && _current.type != CssTokenType.curlyR) {
      if (_current.type == CssTokenType.semicolon) {
        _advance();
        continue;
      }
      final int before = _index;
      CssNode? child;
      if (_current.type == CssTokenType.atKeyword) {
        child = _parseScssAtStatement(topLevel: false);
      } else if (_isScssVariableStart()) {
        child = _parseScssVariableDeclaration();
      }
      if (child != null) {
        node.addChild(child);
        _consumeSemicolons();
      }
      if (_index == before) _advance();
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.innerEnd = close.start;
      node.end = close.end;
      node.closed = true;
    } else {
      // Upstream `_parseDeclarations`: unclosed function body at EOF.
      _emitError(CssErrorCode.rightCurlyExpected, _current);
      node.innerEnd = text.length;
      node.end = text.length;
    }
    return node;
  }

  CssNode? _parseScssFunctionDeclaration() {
    final CssToken at = _advance();
    if (_current.type != CssTokenType.ident) {
      _emitError(CssErrorCode.identifierExpected, _current);
      _resyncToCurlyR();
      return null;
    }
    final CssToken name = _advance();
    final CssIdentifier identifier =
        CssIdentifier(name.start, name.end, name.text);
    if (_current.type != CssTokenType.parenL) {
      // Upstream `_parseFunctionDeclaration`: `(` expected after the name.
      _emitError(CssErrorCode.leftParentExpected, _current);
    }
    final List<CssFunctionParameter> parameters =
        _parseParameters(isScss: true);
    while (_current.type != CssTokenType.curlyL &&
        !_atEnd &&
        _current.type != CssTokenType.semicolon &&
        _current.type != CssTokenType.curlyR) {
      _advance();
    }
    CssDeclarations? declarations;
    if (_current.type == CssTokenType.curlyL) {
      declarations = _parseFunctionBodyDeclarations();
    } else {
      _emitError(CssErrorCode.leftCurlyExpected, _current);
    }
    final int end = declarations?.end ??
        (_lastEnd > identifier.end ? _lastEnd : identifier.end);
    final CssFunctionDeclaration node = CssFunctionDeclaration(
      at.start,
      end,
      name: name.text,
      identifier: identifier,
      parameters: parameters,
      declarations: declarations,
    );
    node.addChild(identifier);
    for (final CssFunctionParameter parameter in parameters) {
      node.addChild(parameter);
    }
    if (declarations != null) node.addChild(declarations);
    return node;
  }

  CssNode? _parseScssMixinReference() {
    final CssToken at = _advance(); // `@include`
    if (_current.type != CssTokenType.ident) {
      // `finish(node, IdentifierExpected, [CurlyR])`: upstream re-syncs to the
      // next `}` / `;` (consuming it), so `@include | }` still has the cursor
      // inside the MixinReference node and proposes the mixins.
      while (!_atEnd) {
        final CssToken token = _advance();
        if (token.type == CssTokenType.curlyR ||
            token.type == CssTokenType.semicolon) {
          break;
        }
      }
      return CssMixinReference(
        at.start,
        _lastEnd > at.end ? _lastEnd : at.end,
        name: '',
      );
    }
    final CssToken name = _advance();
    CssIdentifier identifier = CssIdentifier(name.start, name.end, name.text);
    int referenceEnd = identifier.end;
    // Module accessor `module.mixin`: the first identifier becomes the Module
    // identifier (dropped from completion), the second is the reference's
    // identifier. Upstream requires no whitespace before or after the dot;
    // an adjacent dot with no adjacent ident is a failed `_parseIdent` ->
    // `css-identifierexpected` with a resync to the next `}` (or EOF), so the
    // dot is still inside the MixinReference and `@include m.|` proposes the
    // in-scope mixins replacing `m.`.
    if (_current.type == CssTokenType.dot && !_current.leadingWhitespace) {
      final CssToken dot = _advance();
      referenceEnd = dot.end;
      if (_current.type == CssTokenType.ident && !_current.leadingWhitespace) {
        final CssToken second = _advance();
        identifier = CssIdentifier(second.start, second.end, second.text);
        referenceEnd = second.end;
      } else if (!_current.leadingWhitespace) {
        _emitError(CssErrorCode.identifierExpected, _current);
        while (!_atEnd) {
          final CssToken token = _advance();
          referenceEnd = token.end;
          if (token.type == CssTokenType.curlyR) break;
        }
        return CssMixinReference(
          at.start,
          laterEnd(at.end, referenceEnd),
          name: identifier.name,
          identifier: identifier,
        );
      }
      // Whitespace after the dot: the module branch is skipped without an
      // error and the reference finishes at the dot (upstream `finish(node)`
      // uses the previous token).
    }
    if (_current.type != CssTokenType.parenL) {
      // Upstream: `if (peekIdent('using') || peek(CurlyL)) setContent(...)`.
      final CssMixinContentDeclaration? content =
          _isScssContentStart() ? _parseScssMixinContentDeclaration() : null;
      final CssMixinReference ref = CssMixinReference(
        at.start,
        content?.end ?? referenceEnd,
        name: identifier.name,
        identifier: identifier,
      );
      ref.addChild(identifier);
      if (content != null) ref.addChild(content);
      return ref;
    }
    final CssToken open = _advance();
    final CssArguments arguments = CssArguments(open.end, open.end);
    bool ok = true;
    if (_current.type != CssTokenType.parenR) {
      while (true) {
        final CssFunctionArgument? argument = _parseMixinArgument();
        if (argument == null) {
          ok = false;
          break;
        }
        arguments.addChild(argument);
        if (_current.type == CssTokenType.comma) {
          _advance();
          if (_current.type == CssTokenType.parenR) break;
          continue;
        }
        break;
      }
    }
    if (!ok || _current.type != CssTokenType.parenR) {
      // Upstream returns the node with the argument list parsed so far and
      // `css-rparenthesisexpected` at the current token; the node range ends
      // at the previous token (e.g. the opening `(`).
      return CssMixinReference(
        at.start,
        _prevToken?.end ?? open.end,
        name: identifier.name,
        identifier: identifier,
      );
    }
    final CssToken close = _advance();
    arguments.end = close.start;
    final CssMixinContentDeclaration? content =
        _isScssContentStart() ? _parseScssMixinContentDeclaration() : null;
    final CssMixinReference ref = CssMixinReference(
      at.start,
      content?.end ?? close.end,
      name: identifier.name,
      identifier: identifier,
      arguments: arguments,
    );
    ref.addChild(identifier);
    ref.addChild(arguments);
    if (content != null) ref.addChild(content);
    return ref;
  }

  /// Upstream `_parseMixinReference` tail: `using (...)` or a bare `{ ... }`
  /// block after `@include name(args)`.
  bool _isScssContentStart() =>
      _current.type == CssTokenType.curlyL ||
      (_current.type == CssTokenType.ident &&
          _current.text.toLowerCase() == 'using');

  /// Upstream `_parseMixinContentDeclaration`: optional `using (...)` with
  /// `FunctionParameter`s (the same grammar as mixin/function parameters),
  /// then an optional `{ ... }` body parsed as declarations.
  CssMixinContentDeclaration _parseScssMixinContentDeclaration() {
    final int start = _current.start;
    bool hasUsing = false;
    List<CssFunctionParameter> parameters = const <CssFunctionParameter>[];
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == 'using') {
      hasUsing = true;
      _advance();
      if (_current.type != CssTokenType.parenL) {
        // Upstream `finish(node, LeftParenthesisExpected, [CurlyL])`.
        _emitError(CssErrorCode.leftParentExpected, _current);
        return CssMixinContentDeclaration(
          start,
          _lastEnd > start ? _lastEnd : start,
          hasUsing: hasUsing,
        );
      }
      parameters = _parseParameters(isScss: true);
    }
    CssDeclarations? declarations;
    if (_current.type == CssTokenType.curlyL) {
      declarations = _parseDeclarations(styleRuleBody: true);
    }
    final int end = declarations?.end ?? (_lastEnd > start ? _lastEnd : start);
    final CssMixinContentDeclaration content = CssMixinContentDeclaration(
      start,
      end,
      parameters: parameters,
      declarations: declarations,
      hasUsing: hasUsing,
    );
    for (final CssFunctionParameter parameter in parameters) {
      content.addChild(parameter);
    }
    if (declarations != null) content.addChild(declarations);
    return content;
  }

  CssFunctionArgument? _parseMixinArgument() {
    final CssValueExpression? expression = _parseValue(
      stopAtComma: true,
      stopAtParenR: true,
    );
    if (expression == null) return null;
    int end = expression.end;
    // Named argument `$name: value`: the colon is part of the argument.
    if (_current.type == CssTokenType.colon) {
      _advance();
      final CssValueExpression? value = _parseValue(
        stopAtComma: true,
        stopAtParenR: true,
      );
      if (value != null) end = value.end;
    }
    final CssFunctionArgument argument =
        CssFunctionArgument(expression.start, end);
    argument.addChild(expression);
    return argument;
  }

  CssNode? _tryParseLessMixinReference() {
    if (!_isLess) return null;
    final List<Object?> mark = _markState();
    CssIdentifier? identifier;
    final CssToken token = _current;
    if (token.type == CssTokenType.dot) {
      _advance();
      if (_current.type != CssTokenType.ident) {
        _restoreState(mark);
        return null;
      }
      final CssToken name = _advance();
      identifier = CssIdentifier(
        token.start,
        name.end,
        text.substring(token.start, name.end),
      );
    } else if (token.type == CssTokenType.hash) {
      _advance();
      identifier = CssIdentifier(token.start, token.end, token.text);
    } else {
      return null;
    }
    // Namespace chain (`#ns > .mixin` / `#ns.mixin`).
    while (_current.type == CssTokenType.combinator &&
        _current.text == '>') {
      final List<Object?> namespaceMark = _markState();
      _advance();
      CssIdentifier? next;
      if (_current.type == CssTokenType.dot) {
        final CssToken dot = _advance();
        if (_current.type == CssTokenType.ident) {
          final CssToken ident = _advance();
          next = CssIdentifier(
            dot.start,
            ident.end,
            text.substring(dot.start, ident.end),
          );
        }
      } else if (_current.type == CssTokenType.hash) {
        final CssToken hash = _advance();
        next = CssIdentifier(hash.start, hash.end, hash.text);
      }
      if (next == null) {
        _restoreState(namespaceMark);
        break;
      }
      identifier = next;
    }
    final CssIdentifier? resolved = identifier;
    if (resolved == null) {
      _restoreState(mark);
      return null;
    }
    if (_current.type == CssTokenType.parenL) {
      final CssToken open = _advance();
      final CssArguments list = CssArguments(open.end, open.end);
      bool ok = true;
      if (_current.type != CssTokenType.parenR) {
        while (true) {
          final CssFunctionArgument? argument = _parseMixinArgument();
          if (argument == null) {
            ok = false;
            break;
          }
          list.addChild(argument);
          if (_current.type == CssTokenType.comma ||
              _current.type == CssTokenType.semicolon) {
            _advance();
            if (_current.type == CssTokenType.parenR) break;
            continue;
          }
          break;
        }
      }
      if (!ok || _current.type != CssTokenType.parenR) {
        _restoreState(mark);
        return null;
      }
      final CssToken close = _advance();
      list.end = close.start;
      final CssMixinReference ref = CssMixinReference(
        resolved.start,
        close.end,
        name: resolved.name,
        identifier: resolved,
        arguments: list,
      );
      ref.addChild(resolved);
      ref.addChild(list);
      return ref;
    }
    // No arguments: only valid when followed by `;`, `}` or EOF.
    if (!(_atEnd ||
        _current.type == CssTokenType.semicolon ||
        _current.type == CssTokenType.curlyR)) {
      _restoreState(mark);
      return null;
    }
    final CssMixinReference ref = CssMixinReference(
      resolved.start,
      resolved.end,
      name: resolved.name,
      identifier: resolved,
    );
    ref.addChild(resolved);
    return ref;
  }

  CssNode? _parseExtendsReference() {
    final CssToken at = _advance(); // `@extend`
    int end = at.end;
    // Parse the selector-ish tail up to `;`/`}`/EOF.
    while (!_atEnd &&
        _current.type != CssTokenType.semicolon &&
        _current.type != CssTokenType.curlyR &&
        _current.type != CssTokenType.curlyL) {
      end = _advance().end;
    }
    final int nodeEnd = laterEnd(at.end, end);
    return CssExtendsReference(at.start, nodeEnd);
  }

  int laterEnd(int a, int b) => a > b ? a : b;

  // -------------------------------------------------------------------------
  // Values / expressions.
  // -------------------------------------------------------------------------

  CssValueExpression? _parseValue({
    bool stopAtParenR = false,
    bool stopAtCurlyR = false,
    bool stopAtComma = false,
  }) {
    final int start = _current.start;
    final CssValueExpression expression = CssValueExpression(start, start);
    int end = start;
    bool hasContent = false;
    // Parenthesized expressions (`(a: 1, b: 2)` maps, grouping) keep `:`,
    // `,` and `)` inside the value; only top-level commas/parens stop a
    // function argument or parameter default.
    int parenDepth = 0;
    while (!_atEnd) {
      final CssToken token = _current;
      if (stopAtParenR &&
          parenDepth == 0 &&
          token.type == CssTokenType.parenR) {
        break;
      }
      if (stopAtCurlyR && token.type == CssTokenType.curlyR) break;
      if (stopAtComma &&
          parenDepth == 0 &&
          token.type == CssTokenType.comma) {
        break;
      }
      if (token.type == CssTokenType.semicolon ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.bang) {
        break;
      }
      // `ident:` is the next declaration's property (missing `;`).
      if (hasContent &&
          parenDepth == 0 &&
          token.type == CssTokenType.ident &&
          _peek(1).type == CssTokenType.colon &&
          !_peek(1).leadingWhitespace) {
        break;
      }
      if (_isScss && _isScssVariableStart()) {
        final CssVariable variable = _parseScssVariableReference();
        expression.addChild(variable);
        end = variable.end;
        hasContent = true;
        continue;
      }
      if (_isScss && _isInterpolationStart()) {
        final CssIdentifier identifier = _parseScssValueInterpolation();
        expression.addChild(identifier);
        end = identifier.end;
        hasContent = true;
        continue;
      }
      if (_isLess) {
        if (_isInterpolationStart()) {
          // Upstream does not parse `@{...}` in LESS expression position:
          // the expression fails and the declaration keeps no value.
          break;
        }
        if (_isLessVariableReferenceStart()) {
          final CssVariable variable = _parseLessVariableReference();
          expression.addChild(variable);
          end = variable.end;
          hasContent = true;
          continue;
        }
        if (token.type == CssTokenType.delimiter && token.text == '@') {
          // A bare `@` cannot start a LESS value.
          break;
        }
        if (token.type == CssTokenType.dollar) {
          // Bare `$` (without `{` or an identifier) cannot start a value.
          break;
        }
      }
      if (_isScss && token.type == CssTokenType.dollar) {
        // Bare `$` (no variable name) cannot start a value.
        break;
      }
      if (token.type == CssTokenType.ident &&
          _peek(1).type == CssTokenType.parenL &&
          !_peek(1).leadingWhitespace) {
        final CssFunction function = _parseFunction();
        expression.addChild(function);
        end = function.end;
        hasContent = true;
        continue;
      }
      if (token.type == CssTokenType.hash) {
        _advance();
        expression.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.hash,
          ),
        );
        end = token.end;
        hasContent = true;
        continue;
      }
      if (token.type == CssTokenType.ident) {
        _advance();
        expression.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.identifier,
          ),
        );
        end = token.end;
        hasContent = true;
        continue;
      }
      if (token.type == CssTokenType.number) {
        _advance();
        expression.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.number,
          ),
        );
        end = token.end;
        hasContent = true;
        continue;
      }
      if (token.type == CssTokenType.string) {
        _advance();
        expression.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.string,
          ),
        );
        end = token.end;
        hasContent = true;
        continue;
      }
      if (_isScss &&
          token.type == CssTokenType.dot &&
          _peek(1).type == CssTokenType.curlyR) {
        // Upstream SCSS `_parseModuleMember` failure: a dangling `.` at the
        // end of a declaration value before `}` is not attached to the
        // expression (`a { width: math. }` has Expression "math"), so
        // completion after the dot falls back to the normal declaration-value
        // proposals. (`math.;` keeps the dot as part of the failed Module
        // node upstream and yields no items; numeric `10.` is one scanner
        // token.) `_parseDeclarations` then skips the stray `.` silently.
        break;
      }
      // Any other delimiter/operator is part of the value.
      if (token.type == CssTokenType.parenL) parenDepth++;
      if (token.type == CssTokenType.parenR && parenDepth > 0) parenDepth--;
      _advance();
      expression.addChild(
        CssTerm(
          start: token.start,
          end: token.end,
          value: token.text,
          kind: CssTermKind.other,
        ),
      );
      end = token.end;
      hasContent = true;
    }
    if (!hasContent) return null;
    expression.end = end;
    return expression;
  }

  CssFunction _parseFunction() {
    final CssToken name = _advance();
    final CssToken open = _advance();
    final CssFunction function = CssFunction(
      start: name.start,
      end: open.end,
      name: name.text,
      nameEnd: name.end,
    );
    function.addChild(
      CssTerm(
        start: name.start,
        end: name.end,
        value: name.text,
        kind: CssTermKind.identifier,
      ),
    );
    final CssArguments args = CssArguments(open.end, open.end);
    _parseFunctionArgumentsInto(args, name: name.text);
    function.arguments = args;
    function.addChild(args);
    function.end = _lastEnd > args.end ? _lastEnd : args.end;
    return function;
  }

  void _parseFunctionArgumentsInto(
    CssArguments args, {
    required String name,
  }) {
    final bool raw = name.toLowerCase() == 'url' ||
        name.toLowerCase() == 'url-prefix';
    int parenDepth = 0;
    int bracketDepth = 0;
    while (!_atEnd) {
      final CssToken token = _current;
      if (token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.semicolon) {
        break;
      }
      if (token.type == CssTokenType.parenR) {
        if (parenDepth == 0 && bracketDepth == 0) {
          args.end = token.start;
          final CssToken close = _advance();
          _lastEnd = close.end;
          return;
        }
        parenDepth--;
        _advance();
        continue;
      }
      if (raw) {
        _advance();
        continue;
      }
      if (token.type == CssTokenType.parenL) {
        parenDepth++;
        _advance();
        continue;
      }
      if (token.type == CssTokenType.bracketL) {
        bracketDepth++;
        _advance();
        continue;
      }
      if (token.type == CssTokenType.bracketR && bracketDepth > 0) {
        bracketDepth--;
        _advance();
        continue;
      }
      if (_isScss && _isScssVariableStart()) {
        args.addChild(_parseScssVariableReference());
        continue;
      }
      if (_isScss && _isInterpolationStart()) {
        args.addChild(_parseScssValueInterpolation());
        continue;
      }
      if (_isLess && _isLessVariableReferenceStart()) {
        args.addChild(_parseLessVariableReference());
        continue;
      }
      if (_isLess && _isInterpolationStart()) {
        final CssNode? interpolation = _parseLessInterpolationNode();
        if (interpolation != null) {
          args.addChild(interpolation);
          continue;
        }
      }
      if (token.type == CssTokenType.ident &&
          _peek(1).type == CssTokenType.parenL &&
          !_peek(1).leadingWhitespace) {
        args.addChild(_parseFunction());
        continue;
      }
      if (token.type == CssTokenType.ident) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.identifier,
          ),
        );
        continue;
      }
      if (token.type == CssTokenType.number) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.number,
          ),
        );
        continue;
      }
      if (token.type == CssTokenType.string) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.string,
          ),
        );
        continue;
      }
      if (token.type == CssTokenType.hash) {
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.hash,
          ),
        );
        continue;
      }
      _advance();
    }
    args.end = _current.start;
    _lastEnd = args.end;
  }
}
