// CSS parser and AST for the language core.
//
// A tolerant recursive-descent parser over `css_scanner.dart` tokens. It is
// modelled on the CSS Syntax Level 3 grammar and on the shapes the upstream
// `vscode-css-languageservice` parser produces (RuleSet / Selector /
// Declarations / Declaration / AtRule / Keyframe), because document symbols,
// folding, selection ranges, document colors and the lint rules are all
// defined in terms of those node ranges:
//
//   * RuleSet: selector start .. closing `}` end.
//   * Declarations block: `{` .. closing `}` end; its "inner" range is after
//     `{` .. before `}` (the smart-select "declarations" range).
//   * Declaration: property start .. value end (priority included).
//   * Value: expression range over the trimmed value; terms, functions,
//     argument lists and `!important` are child nodes.
//   * AtRule: `@name` .. block/semicolon end; media/supports preludes are
//     parsed into query/feature nodes; `@keyframes` bodies into keyframe rules.
//   * `@supports` at-rules also carry a completion-only upstream-shaped
//     `SupportsCondition` tree (`atRule.supportsCondition`: nested condition
//     groups with `lParent`/`rParent` offsets and `Declaration` children,
//     including declarations without a value). It is intentionally kept out of
//     the shared `children` list so selection ranges and navigation keep the
//     documented prelude shape; completion swaps it in for the prelude subtree
//     (see `css_completion.dart`). Building it never emits diagnostics.
//
// Errors mirror upstream `parser/cssErrors.js` codes, messages and token
// ranges (`css-rcurlyexpected`, `css-colonexpected`, ...). Extensions required
// by the task (`css-unclosedstring`, `css-unclosedcomment`, `css-semicolonexpected`
// for missing separators, `css-invalidvalue` for malformed hex/function
// values) are emitted as documented in `css_diagnostics.dart`.
//
// SCSS/LESS completion extensions: `CssNodeType` also carries the node kinds
// produced by `css_scss_less_parser.dart` (`identifier`, `variable`,
// `variableDeclaration`, `interpolation`, `mixinDeclaration`,
// `mixinReference`, `functionDeclaration`, `functionParameter`,
// `functionArgument`, `extendsReference`), and `CssParseResult.language`
// records the mode (`css` for this parser). This class never produces those
// nodes; the CSS parser/AST and its diagnostics are unchanged.
//
// Pure Dart: only offsets, `CssTextDocument`, and local AST types.


import 'css_diagnostics.dart';
import 'css_language_mode.dart';
import 'css_scanner.dart';
import 'css_text_document.dart';

/// AST node kinds (generic tree; typed data lives on subclasses).
enum CssNodeType {
  stylesheet,
  ruleSet,
  selectorList,
  selector,
  compoundSelector,
  classSelector,
  idSelector,
  tagSelector,
  attributeSelector,
  pseudoSelector,
  combinator,
  declarations,
  declaration,
  property,
  value,
  term,
  function,
  arguments,
  priority,
  atRule,
  mediaQueryList,
  mediaQuery,
  mediaFeature,
  preludeTerm,
  keyframeRule,
  keyframeSelector,
  prelude,
  supportsCondition,

  // SCSS/LESS completion nodes (see `css_scss_less_parser.dart`). Only the
  // SCSS/LESS parser produces these; the CSS parser never does.
  identifier,
  variable,
  variableDeclaration,
  interpolation,
  mixinDeclaration,
  mixinReference,
  functionDeclaration,
  functionParameter,
  functionArgument,
  extendsReference,
  stringLiteral,
  mixinContentDeclaration,
  /// Upstream `Nodelist`: a transparent wrapper around the comma/semicolon
  /// separated children of a parameter list, argument list or condition
  /// list. Only the SCSS/LESS parser creates one (for mixin/function/content
  /// parameters), so selection ranges can include the upstream parameter-list
  /// step (`@mixin foo($a, $b)` -> `$a, $b`). It carries no completion
  /// dispatch (upstream `NodeType.Undefined`), so the completion walk falls
  /// through it like any other unhandled node.
  nodelist,

  /// LESS lookup `[...]` wrapper (`@map[a]`): upstream plain `Node` holding
  /// the lookup key identifier (`a`) under the `Variable` node.
  lookupValue,

  /// LESS `when (...)` guard (`LessGuard`) and one `(...)` condition
  /// (`GuardCondition`). The guard holds a `nodelist` of conditions, each
  /// holding the condition's value expression.
  lessGuard,
  guardCondition,

  /// SCSS parenthesized map/list operation (`(a: 1, b: 2)`), its `ListEntry`
  /// items and the per-entry key/value `BinaryExpression` wrappers.
  operation,
  listEntry,
  binaryExpression,

  /// Media condition group (`(...)` / nested condition) inside a media query
  /// prelude.
  mediaCondition,

  /// SCSS `@use` / `@forward ... with (...)` configuration entry
  /// (`ModuleConfiguration`: `$var: value [!default]`) and its parent
  /// `Nodelist`; the node carries the `Variable` and value children.
  moduleConfiguration,

  /// SCSS `@forward "x" as ns;` / `@include ns.mixin`: upstream `Module`
  /// wrapper. For mixin references its range is the current token at creation
  /// time (the opening `(`), which is why selection ranges inside an
  /// `@include ns.f(...)` path see that upstream quirk.
  module,

  /// SCSS `@forward "x" show $a, b;` / `hide ...` visibility list
  /// (upstream `ForwardVisibility`): the keyword identifier followed by the
  /// listed variables / identifiers.
  forwardVisibility,
}

/// Base class for all CSS AST nodes. Offsets are UTF-16, `end` exclusive.
class CssNode {
  CssNode(this.type, this.start, this.end);

  final CssNodeType type;
  int start;
  int end;
  CssNode? parent;
  final List<CssNode> children = <CssNode>[];

  /// Extra AST subtrees that are **not** part of [children]: they are walked
  /// only by document-color discovery (`CssDocumentColors`). The SCSS/LESS
  /// parser stores captured upstream-shaped expression trees here when the
  /// completion/selection spine keeps a deliberately different shape:
  ///
  ///   * SCSS/LESS function/mixin parameter default expressions (upstream
  ///     `FunctionParameter` children; the port keeps them on the side so
  ///     selection ranges inside defaults stay as captured);
  ///   * SCSS named mixin-reference argument values and `@content(...)`
  ///     arguments (LESS guard condition expressions and SCSS module
  ///     `with (...)` config values are ordinary AST children since
  ///     wave153: `LessGuard` under the selector/mixin declaration,
  ///     `Nodelist > ModuleConfiguration` under `@use`/`@forward`);
  ///   * SCSS/LESS `@media` / `@container` prelude expressions (wrapped in a
  ///     synthetic `mediaFeature` node) and `@supports` declaration values.
  ///
  /// Offsets are absolute document offsets exactly like [children].
  final List<CssNode> colorOnlyChildren = <CssNode>[];

  void addChild(CssNode child) {
    child.parent = this;
    children.add(child);
  }

  /// Upstream `findChildAtOffset(offset, true)`:
  /// pick the last child whose start is `<= offset`; descend only when that
  /// child's end is `>= offset` (right bound inclusive).
  CssNode? findChildAtOffset(int offset) {
    for (int i = children.length - 1; i >= 0; i--) {
      final CssNode child = children[i];
      if (child.start <= offset) {
        if (child.end >= offset) {
          return child.findChildAtOffset(offset) ?? child;
        }
        return null;
      }
    }
    return null;
  }

  /// Pre-order walk (`stylesheet.accept` upstream).
  void walk(void Function(CssNode node) visit) {
    visit(this);
    for (final CssNode child in children) {
      child.walk(visit);
    }
  }

  @override
  String toString() => '${type.name}@$start..$end';
}

class CssStylesheet extends CssNode {
  CssStylesheet(int start, int end) : super(CssNodeType.stylesheet, start, end);
}

class CssSelectorList extends CssNode {
  CssSelectorList(int start, int end)
    : super(CssNodeType.selectorList, start, end);

  List<CssSelector> get selectors => children.whereType<CssSelector>().toList();
}

class CssSelector extends CssNode {
  CssSelector(int start, int end) : super(CssNodeType.selector, start, end);
}

class CssRuleSet extends CssNode {
  CssRuleSet(int start, int end) : super(CssNodeType.ruleSet, start, end);

  CssSelectorList? selectorList;
  CssDeclarations? declarations;
}

class CssDeclarations extends CssNode {
  CssDeclarations({
    required int start,
    required int end,
    required this.innerStart,
    required this.innerEnd,
    this.closed = false,
  }) : super(CssNodeType.declarations, start, end);

  /// Offset just after the opening `{`.
  int innerStart;

  /// Offset of the closing `}` (or end of text when unclosed).
  int innerEnd;

  /// Whether the closing brace was found.
  bool closed;

  /// SCSS `@else { ... }` body. Upstream attaches this `Declarations` block to
  /// an equal-range `ElseStatement` wrapper, which makes the selection walk
  /// skip both the `Declarations` node and the "inside the braces" step (the
  /// upstream `@if` body keeps that step). The flag lets
  /// `css_selection_ranges.dart` mirror the upstream chain without adding a
  /// wrapper node that the completion/navigation walks do not expect.
  bool isElseStatementBody = false;

  List<CssDeclaration> get declarations =>
      children.whereType<CssDeclaration>().toList();
}

class CssDeclaration extends CssNode {
  CssDeclaration({
    required int start,
    required int end,
    required this.property,
    this.value,
    this.priority,
    this.nestedProperties,
    this.colonOffset,
    this.semicolonOffset,
  }) : super(CssNodeType.declaration, start, end);

  final CssProperty property;
  final CssValueExpression? value;
  final CssPriority? priority;

  /// SCSS nested properties (`font: { family: serif; }`), upstream
  /// `Declaration.nestedProperties` (`NestedProperties` node). When present
  /// the declaration has no value; its nested declarations are attached as
  /// children (and are not linted through the enclosing rule's property
  /// table, matching upstream where they sit under `NestedProperties`).
  final CssDeclarations? nestedProperties;
  final int? colonOffset;
  final int? semicolonOffset;

  /// Original property text (upstream `getFullPropertyName()`).
  String get name => property.name;

  /// Lower-cased property name for lint comparisons.
  String get fullPropertyName => property.name.toLowerCase();
}

class CssProperty extends CssNode {
  CssProperty(int start, int end, this.name)
    : super(CssNodeType.property, start, end);

  final String name;
}

class CssValueExpression extends CssNode {
  CssValueExpression(int start, int end)
    : super(CssNodeType.value, start, end);
}

enum CssTermKind { identifier, number, string, hash, other }

class CssTerm extends CssNode {
  CssTerm({
    required int start,
    required int end,
    required this.value,
    required this.kind,
  }) : super(CssNodeType.term, start, end);

  final String value;
  final CssTermKind kind;

  /// SCSS map key (`(red: 1)`): upstream resolves a named color only when
  /// the `Identifier`'s `Term` is not the `ListEntry.key`; the port marks the
  /// key's top-level identifier terms during the parenthesized SCSS value
  /// parse. Hex key terms keep reporting (upstream `HexColorValue` has no
  /// parent check).
  bool isMapKey = false;

  /// LESS lookup identifier (`@map[red]`): upstream parses `[red]` as an
  /// `Identifier` under a plain `Node` (not a `Term`), so `getColorValue`
  /// never treats it as a color. The port marks the identifier term while
  /// parsing the lookup.
  bool isLookupIdentifier = false;

  bool get isIdentifier => kind == CssTermKind.identifier;
  bool get isHash => kind == CssTermKind.hash;
}

class CssFunction extends CssNode {
  CssFunction({
    required int start,
    required int end,
    required this.name,
    required this.nameEnd,
    this.arguments,
  }) : super(CssNodeType.function, start, end);

  final String name;
  final int nameEnd;
  CssArguments? arguments;
}

class CssArguments extends CssNode {
  CssArguments(int start, int end) : super(CssNodeType.arguments, start, end);
}

class CssPriority extends CssNode {
  CssPriority(int start, int end) : super(CssNodeType.priority, start, end);
}

/// Classification of at-rules for symbols, folding and lint.
enum CssAtRuleKind {
  media,
  supports,
  keyframes,
  fontFace,
  importRule,
  page,
  layer,
  container,
  property,
  viewport,
  document,
  namespace,
  charset,
  other,
  unknown,
}

class CssAtRule extends CssNode {
  CssAtRule({
    required int start,
    required int end,
    required this.name,
    required this.lowerName,
    required this.kind,
    this.hasBlock = false,
    this.block,
    this.prelude,
    this.keyframeIdentifier,
    this.semicolonOffset,
  }) : super(CssNodeType.atRule, start, end);

  /// At-keyword without `@` (original casing).
  final String name;
  final String lowerName;
  final CssAtRuleKind kind;
  bool hasBlock;
  CssDeclarations? block;

  /// Parsed prelude node (media query list, supports condition, generic
  /// prelude).
  CssNode? prelude;

  /// Upstream-shaped `@supports` condition AST (nested `SupportsCondition`
  /// nodes with `lParent`/`rParent` parenthesized ranges and `Declaration`
  /// children). Used only by completion (`getCompletionsForSupports*`); it is
  /// deliberately kept out of [children] so selection ranges and navigation
  /// keep their documented prelude shape.
  CssSupportsCondition? supportsCondition;

  /// `@keyframes <name>` identifier range (used as symbol selection range).
  CssNode? keyframeIdentifier;
  int? semicolonOffset;

  /// SCSS `@for` / `@each` loop bindings (upstream `ForStatement.variable` /
  /// `EachStatement.getVariables()`). Only the SCSS/LESS completion parser
  /// populates this, and the entries (`CssVariable` nodes) stay out of
  /// [children]: `ScopeBuilder` registers them in the body `Declarations`
  /// scope, exactly like upstream `visitNode` `NodeType.For` / `NodeType.Each`
  /// (see `css_scss_less_parser.dart` / `css_completion.dart`).
  final List<CssNode> controlVariables = <CssNode>[];

  List<CssKeyframeRule> get keyframes =>
      block?.children.whereType<CssKeyframeRule>().toList() ??
      const <CssKeyframeRule>[];
}

/// Upstream `SupportsCondition` node: a `@supports` condition (negation,
/// conjunction, disjunction or parenthesized group). Only the children
/// upstream attaches are modelled:
///
///   * a top-level condition's [children] are the `SupportsConditionInParens`
///     operands (`not (...)`, `(...)`, or an `and`/`or` chain);
///   * a parenthesized operand stores its `lParent`/`rParent` offsets and a
///     [CssDeclaration] child when the parenthesis holds a declaration;
///   * nested parenthesized conditions are parsed but discarded (upstream
///     parses them inside `_parseSupportsConditionInParens` without attaching
///     them), so inner declarations are not completion-visible.
class CssSupportsCondition extends CssNode {
  CssSupportsCondition(int start)
    : super(CssNodeType.supportsCondition, start, start);

  /// Offset of the opening `(` (null for `not`/functional conditions).
  int? lParent;

  /// Offset of the closing `)` (null while unclosed).
  int? rParent;
}

class CssKeyframeRule extends CssNode {
  CssKeyframeRule(int start, int end)
    : super(CssNodeType.keyframeRule, start, end);

  CssKeyframeSelector? selector;
  CssDeclarations? declarations;
}

class CssKeyframeSelector extends CssNode {
  CssKeyframeSelector(int start, int end)
    : super(CssNodeType.keyframeSelector, start, end);
}

/// One parse error (1-based range is computed by the service).
class CssParseError {
  const CssParseError({
    required this.start,
    required this.end,
    required this.code,
    required this.message,
  });

  final int start;
  final int end;
  final String code;
  final String message;
}

/// Upstream parse-error messages (`parser/cssErrors.js`, `scssErrors.js`) keyed
/// by diagnostic code. Shared by the CSS parser and the SCSS/LESS parser; an
/// emitter can override the message for codes that upstream reuses with a
/// different message (`@each` reports `scss-fromexpected` with `'in' expected`).
const Map<String, String> cssParseErrorMessages = <String, String>{
  CssErrorCode.ruleOrSelectorExpected: 'at-rule or selector expected',
  CssErrorCode.colonExpected: 'colon expected',
  CssErrorCode.semiColonExpected: 'semi-colon expected',
  CssErrorCode.propertyValueExpected: 'property value expected',
  CssErrorCode.leftCurlyExpected: '{ expected',
  CssErrorCode.rightCurlyExpected: '} expected',
  CssErrorCode.leftSquareBracketExpected: '[ expected',
  CssErrorCode.rightSquareBracketExpected: '] expected',
  CssErrorCode.rightParenthesisExpected: ') expected',
  CssErrorCode.conditionExpected: 'condition expected',
  CssErrorCode.mediaQueryExpected: 'media query expected',
  CssErrorCode.selectorExpected: 'selector expected',
  CssErrorCode.unknownAtRule: 'at-rule unknown',
  CssErrorCode.identifierExpected: 'identifier expected',
  CssErrorCode.variableNameExpected: 'variable name expected',
  CssErrorCode.variableValueExpected: 'variable value expected',
  CssErrorCode.expressionExpected: 'expression expected',
  CssErrorCode.termExpected: 'term expected',
  CssErrorCode.unknownKeyword: 'unknown keyword',
  CssErrorCode.identifierOrWildcardExpected:
      'identifier or wildcard expected',
  CssErrorCode.identifierOrVariableExpected:
      'identifier or variable expected',
  CssErrorCode.wildcardExpected: 'wildcard expected',
  CssErrorCode.leftParentExpected: '( expected',
  CssErrorCode.stringLiteralExpected: 'string literal expected',
  CssErrorCode.uriOrStringExpected: 'uri or string expected',
  CssErrorCode.scssFromExpected: "'from' expected",
  CssErrorCode.scssThroughOrToExpected: "'through' or 'to' expected",
  CssErrorCode.invalidValue: 'invalid property value',
};

/// Result of parsing a document.
class CssParseResult {
  CssParseResult({
    required this.text,
    required this.document,
    required this.stylesheet,
    required this.tokens,
    required this.allTokens,
    required this.comments,
    required this.scanIssues,
    required this.parseErrors,
    this.language = CssLanguage.css,
  });

  /// Language flavour that produced this tree (CSS for `CssParser`; SCSS/LESS
  /// for `CssScssLessParser`). Completion reads it to apply the matching
  /// SCSS/LESS rules.
  final CssLanguage language;

  final String text;
  final CssTextDocument document;
  final CssStylesheet stylesheet;

  /// Non-comment tokens, ending with EOF.
  final List<CssToken> tokens;

  /// All tokens including comments, in source order (used by folding).
  final List<CssToken> allTokens;

  /// All `/* ... */` comments in source order.
  final List<CssToken> comments;

  final List<CssScanIssue> scanIssues;
  final List<CssParseError> parseErrors;
}

class CssParser {
  CssParser(this.text) : document = CssTextDocument(text);

  final String text;
  final CssTextDocument document;

  /// Set when a parenthesized value operation stopped at a `:` (upstream
  /// `_parseOperation` fails with `) expected` there); `_parseDeclarations`
  /// mirrors upstream's `semi-colon expected` + resync for that declaration.
  bool _parenValueFailedAtColon = false;

  late List<CssToken> _tokens;
  late List<CssToken> _allTokens;
  int _index = 0;
  int _lastEnd = 0;
  CssToken? _prevToken;
  final List<CssParseError> _errors = <CssParseError>[];
  final Set<int> _errorTokens = <int>{};
  bool _suppressErrors = false;
  bool _stopAtParenR = false;

  static const Set<String> _implementedAtRules = <String>{
    '@charset',
    '@container',
    '@counter-style',
    '@document',
    '@font-face',
    '@font-feature-values',
    '@import',
    '@keyframes',
    '@layer',
    '@media',
    '@namespace',
    '@page',
    '@property',
    '@supports',
    '@viewport',
    '@-moz-document',
    '@-moz-keyframes',
    '@-ms-keyframes',
    '@-ms-viewport',
    '@-o-keyframes',
    '@-o-viewport',
    '@-webkit-keyframes',
  };

  /// Whether [atRuleName] (with or without `@`) is a known CSS at-rule for
  /// parsing/lint purposes. Combines the upstream data list with the at-rules
  /// the upstream parser has dedicated handlers for (`@container`, `@viewport`,
  /// `@document`, `@counter-style`, `@font-feature-values`, ...).
  static bool isKnownAtRuleName(String atRuleName) {
    final String lower = atRuleName.startsWith('@')
        ? atRuleName.toLowerCase()
        : '@${atRuleName.toLowerCase()}';
    return _implementedAtRules.contains(lower);
  }

  /// Parses [text] into a tolerant AST plus parse/lexical errors.
  CssParseResult parse() {
    final CssScanner scanner = CssScanner(text);
    _allTokens = scanner.tokenize(includeComments: true);
    _tokens = _allTokens
        .where((CssToken t) => t.type != CssTokenType.comment)
        .toList(growable: false);
    _index = 0;
    _lastEnd = 0;
    _errors.clear();
    _errorTokens.clear();
    final CssStylesheet stylesheet = _parseStylesheet();
    // Upstream's Stylesheet node starts at its first child and ends at its last
    // child's end (leading/trailing comments and whitespace excluded); an
    // empty/comment-only document gets a collapsed node at the document end.
    if (stylesheet.children.isNotEmpty) {
      stylesheet.start = stylesheet.children.first.start;
      stylesheet.end = stylesheet.children.last.end;
    } else {
      stylesheet.start = text.length;
      stylesheet.end = text.length;
    }
    return CssParseResult(
      text: text,
      document: document,
      stylesheet: stylesheet,
      tokens: _tokens,
      allTokens: _allTokens,
      comments: _allTokens
          .where((CssToken t) => t.type == CssTokenType.comment)
          .toList(growable: false),
      scanIssues: scanner.issues,
      parseErrors: List<CssParseError>.of(_errors),
    );
  }

  // -------------------------------------------------------------------------
  // Token helpers.
  // -------------------------------------------------------------------------

  CssToken get _current => _tokens[_index];

  CssToken _peek([int offset = 0]) {
    final int i = _index + offset;
    if (i >= _tokens.length) return _tokens.last;
    return _tokens[i];
  }

  bool get _atEnd => _current.type == CssTokenType.eof;

  CssToken _advance() {
    final CssToken token = _current;
    if (token.type != CssTokenType.eof) {
      _prevToken = token;
      _index++;
      if (token.end > _lastEnd) _lastEnd = token.end;
    }
    return token;
  }

  void _emitError(String code, CssToken token, {String? message}) {
    if (_suppressErrors) return;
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

  /// Resync helper: consume tokens until one of [stopTypes] (inclusive when
  /// [consumeStop]) or EOF.
  void _resync(
    Set<CssTokenType> stopTypes, {
    bool consumeStop = false,
  }) {
    while (!_atEnd) {
      if (stopTypes.contains(_current.type)) {
        if (consumeStop) _advance();
        return;
      }
      _advance();
    }
  }

  bool _isSelectorStart(CssToken token) {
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
        return true;
      default:
        return false;
    }
  }

  bool _isHexColor(String text) {
    if (text.isEmpty || !text.startsWith('#')) return false;
    final int length = text.length - 1;
    if (length != 3 && length != 4 && length != 6 && length != 8) return false;
    for (int i = 1; i < text.length; i++) {
      final int c = text.codeUnitAt(i);
      final bool hex =
          (c >= 0x30 && c <= 0x39) ||
          (c >= 0x61 && c <= 0x66) ||
          (c >= 0x41 && c <= 0x46);
      if (!hex) return false;
    }
    return true;
  }

  // -------------------------------------------------------------------------
  // Stylesheet.
  // -------------------------------------------------------------------------

  CssStylesheet _parseStylesheet() {
    final CssStylesheet sheet = CssStylesheet(text.length, text.length);
    while (!_atEnd) {
      final CssToken token = _current;
      if (token.type == CssTokenType.atKeyword) {
        final CssAtRule atRule = _parseAtRule(context: _AtRuleContext.stylesheet);
        sheet.addChild(atRule);
        continue;
      }
      if (token.type == CssTokenType.semicolon) {
        // Empty statements between rules are tolerated (upstream skips them
        // during recovery without a diagnostic).
        _advance();
        continue;
      }
      if (_isSelectorStart(token)) {
        final CssRuleSet? rule = _parseRuleSet(nested: false);
        if (rule != null) {
          sheet.addChild(rule);
          continue;
        }
      }
      // Unexpected token at stylesheet level.
      _emitError(CssErrorCode.ruleOrSelectorExpected, token);
      _advance();
      // Skip garbage up to the next likely statement boundary so a single
      // stray token does not produce a cascade of errors.
      while (!_atEnd &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.curlyL &&
          _current.type != CssTokenType.atKeyword &&
          !(_current.leadingWhitespace && _isSelectorStart(_current))) {
        if (_current.type == CssTokenType.semicolon) {
          _advance();
          break;
        }
        _advance();
      }
    }
    return sheet;
  }

  // -------------------------------------------------------------------------
  // Rule sets and selectors.
  // -------------------------------------------------------------------------

  CssRuleSet? _parseRuleSet({required bool nested}) {
    final CssSelectorList? selectors = _parseSelectorList(nested: nested);
    if (selectors == null) return null;
    final CssRuleSet rule = CssRuleSet(selectors.start, selectors.end);
    rule.addChild(selectors);
    rule.selectorList = selectors;

    if (_current.type != CssTokenType.curlyL) {
      _emitError(CssErrorCode.leftCurlyExpected, _current);
      // Upstream `_parseBody` resyncs on `}`/`;` (consuming the stop token).
      _resync(
        <CssTokenType>{CssTokenType.semicolon, CssTokenType.curlyR},
        consumeStop: true,
      );
      rule.end = _lastEnd;
      return rule;
    }
    final CssDeclarations declarations = _parseDeclarations(
      bodyKind: _BodyKind.rule,
    );
    rule.addChild(declarations);
    rule.declarations = declarations;
    rule.end = declarations.end;
    return rule;
  }

  CssSelectorList? _parseSelectorList({required bool nested}) {
    final List<CssSelector> selectors = <CssSelector>[];
    while (true) {
      final CssSelector? selector = _parseSelector(nested: nested);
      if (selector == null) {
        if (selectors.isEmpty) return null;
        _emitError(CssErrorCode.selectorExpected, _current);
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
        CssNode(
          CssNodeType.combinator,
          combinator.start,
          combinator.end,
        ),
      );
    }
    while (true) {
      final CssNode? compound = _parseCompoundSelector();
      if (compound == null) break;
      compounds.add(compound);
      hasContent = true;
      // Optional combinator (`>`, `+`, `~`) between compounds.
      if (_current.type == CssTokenType.combinator) {
        final CssToken combinator = _advance();
        compounds.add(
          CssNode(CssNodeType.combinator, combinator.start, combinator.end),
        );
        continue;
      }
      // Descendant combinator: next compound starts after whitespace.
      if (_current.leadingWhitespace && _isSelectorStart(_current)) {
        continue;
      }
      break;
    }
    if (!hasContent || compounds.isEmpty) return null;
    int start = compounds.first.start;
    int end = compounds.last.end;
    for (final CssNode node in compounds) {
      if (node.type == CssNodeType.combinator) {
        if (node.start < start) start = node.start;
        if (node.end > end) end = node.end;
      }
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
        // A second ident with leading whitespace starts a descendant compound.
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        _advance();
        parts.add(
          CssNode(CssNodeType.tagSelector, token.start, token.end),
        );
        continue;
      }
      if (token.type == CssTokenType.dot) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        final int start = token.start;
        _advance();
        int end = token.end;
        if (_current.type == CssTokenType.ident &&
            !_current.leadingWhitespace) {
          final CssToken name = _advance();
          end = name.end;
          final CssNode ident = CssNode(
            CssNodeType.tagSelector,
            name.start,
            name.end,
          );
          final CssNode cls = CssNode(
            CssNodeType.classSelector,
            start,
            end,
          );
          cls.addChild(ident);
          parts.add(cls);
          continue;
        }
        parts.add(CssNode(CssNodeType.classSelector, start, end));
        continue;
      }
      if (token.type == CssTokenType.hash) {
        if (parts.isNotEmpty && token.leadingWhitespace) break;
        _advance();
        final CssNode id = CssNode(
          CssNodeType.idSelector,
          token.start,
          token.end,
        );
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
      if (token.type == CssTokenType.pipe) {
        // Namespace prefix (`svg|a`) - keep it as a tag part.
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

  CssNode? _parsePseudoSelector() {
    final CssToken colon = _current;
    if (colon.type != CssTokenType.colon) return null;
    // A pseudo must be `:`/`::` immediately followed by an identifier. A bare
    // colon (e.g. `color: red`) is left unconsumed so the selector ends here.
    bool isElement = false;
    int offset = 1;
    if (_peek(1).type == CssTokenType.colon && !_peek(1).leadingWhitespace) {
      isElement = true;
      offset = 2;
    }
    final CssToken name = _peek(offset);
    if (name.type != CssTokenType.ident || name.leadingWhitespace) {
      return null;
    }
    final int start = colon.start;
    int end = name.end;
    // Consume `:` or `::` and the name.
    _advance();
    if (isElement) _advance();
    _advance();
    final CssNode pseudo = CssNode(CssNodeType.pseudoSelector, start, end);
    pseudo.addChild(CssNode(CssNodeType.tagSelector, name.start, name.end));
    // Functional pseudo-class such as `:not(...)` / `:nth-child(2n + 1)`.
    if (_current.type == CssTokenType.parenL &&
        !_current.leadingWhitespace) {
      final int openIndex = _index;
      final int closeIndex = _findMatchingParen(openIndex);
      if (closeIndex >= 0) {
        final CssToken closeToken = _tokens[closeIndex];
        final CssToken openToken = _tokens[openIndex];
        final CssNode args = CssNode(
          CssNodeType.arguments,
          openToken.end,
          closeToken.start,
        );
        for (int i = openIndex + 1; i < closeIndex; i++) {
          final CssToken token = _tokens[i];
          final CssTermKind? kind = switch (token.type) {
            CssTokenType.ident => CssTermKind.identifier,
            CssTokenType.number => CssTermKind.number,
            CssTokenType.string => CssTermKind.string,
            CssTokenType.hash => CssTermKind.hash,
            _ => null,
          };
          if (kind != null) {
            args.addChild(
              CssTerm(
                start: token.start,
                end: token.end,
                value: token.text,
                kind: kind,
              ),
            );
          }
        }
        for (int i = openIndex; i <= closeIndex; i++) {
          _advance();
        }
        end = closeToken.end;
        final CssNode extended = CssNode(
          CssNodeType.pseudoSelector,
          start,
          end,
        );
        for (final CssNode child in pseudo.children) {
          extended.addChild(child);
        }
        extended.addChild(args);
        return extended;
      }
    }
    return pseudo;
  }

  /// Returns the index of the matching `)` for the `(` at [openIndex], or -1.
  int _findMatchingParen(int openIndex) {
    int depth = 0;
    for (int i = openIndex; i < _tokens.length; i++) {
      final CssTokenType type = _tokens[i].type;
      if (type == CssTokenType.parenL) depth++;
      if (type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) return i;
      }
      if (type == CssTokenType.eof) return -1;
    }
    return -1;
  }

  CssNode _parseAttributeSelector() {
    final CssToken open = _advance(); // [
    final CssNode attribute = CssNode(
      CssNodeType.attributeSelector,
      open.start,
      open.end,
    );
    CssNode? nameNode;
    CssNode? operatorNode;
    CssNode? valueNode;
    while (!_atEnd) {
      final CssToken token = _current;
      if (token.type == CssTokenType.bracketR) {
        _advance();
        attribute.end = token.end;
        break;
      }
      if (token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.semicolon ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.eof) {
        _emitError(CssErrorCode.rightSquareBracketExpected, token);
        attribute.end = _lastEnd;
        break;
      }
      if (nameNode == null && token.type == CssTokenType.ident) {
        _advance();
        nameNode = CssNode(CssNodeType.tagSelector, token.start, token.end);
        attribute.addChild(nameNode);
        continue;
      }
      if (token.type == CssTokenType.equals ||
          token.type == CssTokenType.combinator ||
          token.type == CssTokenType.pipe ||
          token.type == CssTokenType.delimiter ||
          token.type == CssTokenType.caret ||
          token.type == CssTokenType.dollar ||
          token.type == CssTokenType.star) {
        _advance();
        operatorNode ??= CssNode(
          CssNodeType.tagSelector,
          token.start,
          token.end,
        );
        if (operatorNode.parent == null) attribute.addChild(operatorNode);
        continue;
      }
      if (token.type == CssTokenType.string ||
          token.type == CssTokenType.ident ||
          token.type == CssTokenType.number) {
        _advance();
        valueNode = CssNode(CssNodeType.tagSelector, token.start, token.end);
        attribute.addChild(valueNode);
        continue;
      }
      if (token.type == CssTokenType.hash) {
        if (!_isHexColor(token.text)) {
          // Upstream `_parseAttrib`: the attribute value is a
          // `_parseBinaryExpr()`; an invalid hash (`#GGG`, `#12`) cannot start
          // a term, so `accept(BracketR)` fails at the hash and `finish` ends
          // the AttributeSelector at the previous token (`=`), leaving the
          // hash for the selector (`IdentifierSelector`) and the broken rule
          // for the stylesheet's `{` resync. The following declaration is
          // therefore lost, matching upstream document colors.
          _emitError(CssErrorCode.rightSquareBracketExpected, token);
          attribute.end = _lastEnd;
          return attribute;
        }
        _advance();
        valueNode = CssNode(CssNodeType.tagSelector, token.start, token.end);
        attribute.addChild(valueNode);
        continue;
      }
      _advance();
    }
    if (attribute.end == open.end && _lastEnd > open.end) {
      attribute.end = _lastEnd;
    }
    return attribute;
  }

  // -------------------------------------------------------------------------
  // At-rules.
  // -------------------------------------------------------------------------

  CssAtRule _parseAtRule({required _AtRuleContext context}) {
    final CssToken atToken = _advance();
    final String name = atToken.text.substring(1);
    final String lower = name.toLowerCase();
    final CssAtRuleKind kind = _classifyAtRule(lower);

    // Collect prelude tokens up to a top-level `{`, `;`, or EOF.
    final int preludeStartIndex = _index;
    int paren = 0;
    int bracket = 0;
    while (!_atEnd) {
      final CssTokenType type = _current.type;
      if (type == CssTokenType.parenL) paren++;
      if (type == CssTokenType.parenR && paren > 0) paren--;
      if (type == CssTokenType.bracketL) bracket++;
      if (type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren == 0 && bracket == 0) {
        if (type == CssTokenType.curlyL ||
            type == CssTokenType.semicolon ||
            type == CssTokenType.curlyR) {
          break;
        }
      }
      _advance();
    }
    final int preludeEndIndex = _index; // exclusive
    final List<CssToken> preludeTokens = _tokens.sublist(
      preludeStartIndex,
      preludeEndIndex,
    );

    final CssAtRule atRule = CssAtRule(
      start: atToken.start,
      end: atToken.end,
      name: name,
      lowerName: lower,
      kind: kind,
    );

    // Upstream `@supports (color: (red: 1))` recovery: the declaration value's
    // parenthesized operation fails at the inner `:`, the condition's
    // `)`-resync consumes the first closing paren, and the missing `{` then
    // resyncs through the first `;` in the would-be body (losing the rule).
    // Detect that shape before the generic prelude scan result is used.
    final int supportsFailedPreludeEnd =
        kind == CssAtRuleKind.supports
            ? _supportsColonParenFailure(preludeTokens)
            : -1;

    // Completion-only upstream condition tree for `@supports` (see
    // `_parseSupportsConditionPrelude`); parsing here re-reads the prelude
    // tokens without touching the shared prelude/nav shape below.
    if (kind == CssAtRuleKind.supports) {
      atRule.supportsCondition = _parseSupportsConditionPrelude(
        preludeStartIndex,
      );
    }

    // Parse the prelude into selection-friendly nodes.
    switch (kind) {
      case CssAtRuleKind.media:
        if (preludeTokens.isEmpty) {
          // Upstream reports `media query expected` at `{`, `;` or EOF.
          _emitError(CssErrorCode.mediaQueryExpected, _current);
          atRule.prelude = null;
        } else {
          atRule.prelude = _parseMediaPrelude(preludeTokens);
          atRule.addChild(atRule.prelude!);
        }
      case CssAtRuleKind.keyframes:
        // Upstream's Keyframe node keeps the at-keyword as a child after the
        // identifier, so selection inside `@keyframes` resolves to the
        // keyword range. The identifier/body recovery lives in
        // `_finishKeyframesAtRule` (upstream `_parseKeyframe`'s
        // `_parseKeyframeIdent()` + `_parseBody` resync).
        atRule.prelude = null;
        atRule.addChild(
          CssNode(CssNodeType.preludeTerm, atToken.start, atToken.end),
        );
      case CssAtRuleKind.supports:
        final List<CssToken> supportsPreludeTokens =
            supportsFailedPreludeEnd >= 0
                ? preludeTokens.sublist(0, supportsFailedPreludeEnd)
                : preludeTokens;
        if (supportsPreludeTokens.isNotEmpty) {
          atRule.prelude = _parseSupportsPrelude(supportsPreludeTokens);
          atRule.addChild(atRule.prelude!);
        }
      case CssAtRuleKind.unknown:
        if (preludeTokens.isNotEmpty) {
          atRule.prelude = _parseGenericPrelude(preludeTokens);
          if (atRule.prelude != null) atRule.addChild(atRule.prelude!);
        }
      default:
        if (preludeTokens.isNotEmpty) {
          atRule.prelude = _parseGenericPrelude(preludeTokens);
          if (atRule.prelude != null) atRule.addChild(atRule.prelude!);
        }
    }

    if (kind == CssAtRuleKind.keyframes) {
      return _finishKeyframesAtRule(
        atRule,
        atToken,
        preludeStartIndex,
        preludeEndIndex,
      );
    }

    if (supportsFailedPreludeEnd >= 0) {
      // Replay upstream's recovery from the failed condition: the position
      // returns to the first unconsumed token (the unmatched `)` after the
      // condition's resync); `_parseBody` reports `css-lcurlyexpected` there
      // and consumes through the first `}`/`;`.
      _index = preludeStartIndex + supportsFailedPreludeEnd;
      final CssToken lastConsumed = preludeTokens[supportsFailedPreludeEnd - 1];
      _lastEnd = lastConsumed.end;
      _prevToken = lastConsumed;
      _emitError(CssErrorCode.leftCurlyExpected, _current);
      while (!_atEnd &&
          _current.type != CssTokenType.curlyR &&
          _current.type != CssTokenType.semicolon) {
        _advance();
      }
      if (!_atEnd) {
        final CssToken stop = _advance();
        atRule.end = stop.end > atToken.end ? stop.end : atToken.end;
      } else {
        atRule.end = _lastEnd > atToken.end ? _lastEnd : atToken.end;
      }
      return atRule;
    }

    // Completion-only `Import` path literal: upstream `_parseImport` attaches
    // the first `URILiteral` (`url(...)`) or `StringLiteral` as a child of the
    // `Import` node (`isImportPathParent(Import)` -> participant-only
    // `getCompletionForImportPath` / `getCompletionForUriLiteralValue`).
    // Adding it *after* the prelude keeps it the innermost node at the same
    // span (`_nodePath` prefers the later, equal-length candidate), so the
    // cursor inside the literal reaches the import-path branch and yields the
    // upstream empty list instead of the generic at-rule default. CSS
    // `_parseImport` parses only one literal (no comma list); a cursor in the
    // rest of the prelude still falls back to the top-level list like
    // upstream.
    if (kind == CssAtRuleKind.importRule) {
      final CssNode? literal = _importPathLiteral(preludeTokens);
      if (literal != null) atRule.addChild(literal);
    }

    // Blocks that require a `{ ... }` body upstream: missing `{` reports
    // `css-lcurlyexpected` at the current token (`;`, EOF, ...). `@layer` and
    // unknown at-rules may be statements and are exempt.
    const Set<CssAtRuleKind> blockRequired = <CssAtRuleKind>{
      CssAtRuleKind.media,
      CssAtRuleKind.supports,
      CssAtRuleKind.keyframes,
      CssAtRuleKind.fontFace,
      CssAtRuleKind.page,
      CssAtRuleKind.container,
      CssAtRuleKind.property,
      CssAtRuleKind.viewport,
      CssAtRuleKind.document,
    };
    if (blockRequired.contains(kind) &&
        _current.type != CssTokenType.curlyL) {
      _emitError(CssErrorCode.leftCurlyExpected, _current);
    }

    if (_current.type == CssTokenType.curlyL) {
      atRule.hasBlock = true;
      final CssDeclarations block = _parseDeclarations(
        bodyKind: _bodyKindFor(kind),
      );
      atRule.addChild(block);
      atRule.block = block;
      atRule.end = block.end;
    } else if (_current.type == CssTokenType.semicolon) {
      final CssToken semicolon = _advance();
      atRule.semicolonOffset = semicolon.start;
      atRule.end = semicolon.end;
    } else {
      atRule.end = _lastEnd > atToken.end ? _lastEnd : atToken.end;
    }
    return atRule;
  }

  /// Upstream `_parseKeyframe()` after the at-keyword:
  ///
  /// ```
  /// if (!node.setIdentifier(this._parseKeyframeIdent())) {
  ///     return this.finish(node, IdentifierExpected, [CurlyR]);
  /// }
  /// return this._parseBody(node, this._parseKeyframeSelector.bind(this));
  /// ```
  ///
  /// CSS `_parseKeyframeIdent()` is `_parseIdent([Keyframe])`, which accepts
  /// exactly one `Ident` token. A missing identifier therefore reports
  /// `css-identifierexpected` at the first token after the at-keyword and
  /// resyncs `[CurlyR]`: it scans token by token (no brace nesting) to the
  /// first `}` of the rest of the document and CONSUMES it. That is why
  /// `@keyframes { from { opacity: 0; } }` ends at the first keyframe
  /// selector's `}` (leaving the outer `}` to stylesheet recovery), and
  /// `@keyframes; .b { ... }` spans the following ruleset. When no `}` is
  /// found the node ends at the at-keyword (upstream `finish` uses
  /// `prevToken`, which resync does not advance past EOF).
  ///
  /// A parsed identifier is followed by `_parseBody`: the token after it must
  /// be `{`, otherwise `css-lcurlyexpected` is reported there and
  /// `[CurlyR, SemiColon]` is resynced (both stop tokens are consumed).
  CssAtRule _finishKeyframesAtRule(
    CssAtRule atRule,
    CssToken atToken,
    int preludeStartIndex,
    int preludeEndIndex,
  ) {
    final CssToken? ident = preludeStartIndex < preludeEndIndex &&
            _tokens[preludeStartIndex].type == CssTokenType.ident
        ? _tokens[preludeStartIndex]
        : null;
    if (ident == null) {
      // Rewind to the first token after the at-keyword: upstream calls
      // `_parseKeyframeIdent()` there (not at the token after the prelude).
      _index = preludeStartIndex;
      _lastEnd = atToken.end;
      _prevToken = atToken;
      _emitError(CssErrorCode.identifierExpected, _current);
      while (!_atEnd && _current.type != CssTokenType.curlyR) {
        // Upstream `resync([CurlyR])` scans without updating `prevToken`.
        _index++;
      }
      if (!_atEnd) {
        final CssToken stop = _tokens[_index];
        _index++;
        _lastEnd = stop.end;
        _prevToken = stop;
        atRule.end = stop.end;
      } else {
        atRule.end = atToken.end;
      }
      return atRule;
    }
    atRule.keyframeIdentifier = CssNode(
      CssNodeType.preludeTerm,
      ident.start,
      ident.end,
    );
    // Move to the token after the identifier (it may be before the scanned
    // prelude end when extra tokens follow the identifier).
    _index = preludeStartIndex + 1;
    _lastEnd = ident.end;
    _prevToken = ident;
    if (_current.type == CssTokenType.curlyL) {
      atRule.hasBlock = true;
      final CssDeclarations block = _parseDeclarations(
        bodyKind: _BodyKind.keyframes,
      );
      atRule.addChild(block);
      atRule.block = block;
      atRule.end = block.end;
      return atRule;
    }
    _emitError(CssErrorCode.leftCurlyExpected, _current);
    while (!_atEnd &&
        _current.type != CssTokenType.curlyR &&
        _current.type != CssTokenType.semicolon) {
      _advance();
    }
    if (!_atEnd) {
      final CssToken stop = _advance();
      atRule.end = stop.end;
    } else {
      // `resync` did not consume a stop token: `finish` uses `prevToken`.
      atRule.end = ident.end;
    }
    return atRule;
  }

  /// `StringLiteral` / `URILiteral` span of an `@import` prelude: only the
  /// first token (string) or a leading `url(...)` / `url-prefix(...)` literal
  /// (without a space before `(`). Returns `null` when the prelude does not
  /// start with a literal (`@import |;`, `@import "a", "b"` keeps only the
  /// first literal). `url(...)` is surfaced as a `stringLiteral` node because
  /// completion treats both forms identically (participant-only upstream).
  CssNode? _importPathLiteral(List<CssToken> preludeTokens) {
    if (preludeTokens.isEmpty) return null;
    final CssToken first = preludeTokens.first;
    if (first.type == CssTokenType.string) {
      return CssNode(CssNodeType.stringLiteral, first.start, first.end);
    }
    final String lower = first.text.toLowerCase();
    if (first.type == CssTokenType.ident &&
        (lower == 'url' || lower == 'url-prefix') &&
        preludeTokens.length > 1 &&
        preludeTokens[1].type == CssTokenType.parenL &&
        !preludeTokens[1].leadingWhitespace) {
      int depth = 0;
      int end = preludeTokens.last.end;
      for (int i = 1; i < preludeTokens.length; i++) {
        final CssToken token = preludeTokens[i];
        if (token.type == CssTokenType.parenL) depth++;
        if (token.type == CssTokenType.parenR) {
          depth--;
          if (depth == 0) {
            end = token.end;
            break;
          }
        }
      }
      return CssNode(CssNodeType.stringLiteral, first.start, end);
    }
    return null;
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
        return isKnownAtRuleName(lower)
            ? CssAtRuleKind.other
            : CssAtRuleKind.unknown;
    }
  }

  static _BodyKind _bodyKindFor(CssAtRuleKind kind) {
    switch (kind) {
      case CssAtRuleKind.keyframes:
        return _BodyKind.keyframes;
      case CssAtRuleKind.fontFace:
      case CssAtRuleKind.page:
      case CssAtRuleKind.property:
      case CssAtRuleKind.viewport:
        return _BodyKind.declarations;
      default:
        return _BodyKind.rules;
    }
  }

  CssNode? _parseGenericPrelude(List<CssToken> tokens) {
    if (tokens.isEmpty) return null;
    final CssNode prelude = CssNode(
      CssNodeType.prelude,
      tokens.first.start,
      tokens.last.end,
    );
    _addTermChildrenForPrelude(prelude, tokens);
    return prelude;
  }

  void _addTermChildrenForPrelude(CssNode parent, List<CssToken> tokens) {
    for (final CssToken token in tokens) {
      if (token.type == CssTokenType.ident) {
        parent.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.identifier,
          ),
        );
      } else if (token.type == CssTokenType.string) {
        parent.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.string,
          ),
        );
      } else if (token.type == CssTokenType.number) {
        parent.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.number,
          ),
        );
      }
    }
  }

  /// Parses a media query list prelude into query + feature + declaration
  /// nodes matching upstream selection ranges.
  CssNode _parseMediaPrelude(List<CssToken> tokens) {
    final CssNode list = CssNode(
      CssNodeType.mediaQueryList,
      tokens.first.start,
      tokens.last.end,
    );
    // Split into top-level queries on commas.
    int start = 0;
    int depth = 0;
    final List<List<CssToken>> queries = <List<CssToken>>[];
    for (int i = 0; i < tokens.length; i++) {
      final CssTokenType type = tokens[i].type;
      if (type == CssTokenType.parenL) depth++;
      if (type == CssTokenType.parenR && depth > 0) depth--;
      if (type == CssTokenType.comma && depth == 0) {
        queries.add(tokens.sublist(start, i));
        start = i + 1;
      }
    }
    queries.add(tokens.sublist(start));
    for (final List<CssToken> queryTokens in queries) {
      if (queryTokens.isEmpty) continue;
      final CssNode query = CssNode(
        CssNodeType.mediaQuery,
        queryTokens.first.start,
        queryTokens.last.end,
      );
      _parseFeaturePrelude(query, queryTokens);
      list.addChild(query);
    }
    return list;
  }

  /// Returns the number of prelude tokens consumed by upstream's failed
  /// `@supports` condition parse when the first condition is a declaration
  /// (`(property: ...)`) whose value starts with a parenthesized operation
  /// containing a top-level `:` (e.g. `(color: (red: 1))`), or `-1` otherwise.
  ///
  /// Upstream: declaration value `(red` fails with `) expected` at the inner
  /// colon; the condition resyncs `[ParenthesisR]` and consumes the first `)`
  /// after that colon. The extra tokens (e.g. the outer `)`) stay unconsumed
  /// and the missing `{` recovery consumes the following body up to `;`.
  int _supportsColonParenFailure(List<CssToken> tokens) {
    if (tokens.length < 5 ||
        tokens[0].type != CssTokenType.parenL ||
        tokens[1].type != CssTokenType.ident ||
        tokens[2].type != CssTokenType.colon ||
        tokens[3].type != CssTokenType.parenL) {
      return -1;
    }
    int depth = 0;
    int innerColon = -1;
    for (int i = 3; i < tokens.length; i++) {
      final CssTokenType type = tokens[i].type;
      if (type == CssTokenType.parenL) depth++;
      if (type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) break;
      }
      if (type == CssTokenType.colon && depth >= 1) {
        innerColon = i;
        break;
      }
    }
    if (innerColon < 0) return -1;
    for (int i = innerColon + 1; i < tokens.length; i++) {
      if (tokens[i].type == CssTokenType.parenR) return i + 1;
    }
    return -1;
  }

  CssNode _parseSupportsPrelude(List<CssToken> tokens) {
    final CssNode condition = CssNode(
      CssNodeType.prelude,
      tokens.first.start,
      tokens.last.end,
    );
    _parseFeaturePrelude(condition, tokens);
    return condition;
  }

  /// Parses the upstream-shaped `@supports` condition tree used by completion
  /// (`getCompletionsForSupports` / `getCompletionsForSupportsCondition`).
  ///
  /// Mirrors `cssParser.js` `_parseSupports`, `_parseSupportsCondition` and
  /// `_parseSupportsConditionInParens`, including the upstream behaviour that
  /// nested parenthesized conditions are parsed but not attached as children,
  /// and that declarations inside parentheses exist even without a value
  /// (`(display: )` keeps the declaration with `colonOffset`). Diagnostics are
  /// suppressed: this tree is completion-only and must not change validation.
  CssSupportsCondition _parseSupportsConditionPrelude(int startIndex) {
    final int savedIndex = _index;
    final int savedLastEnd = _lastEnd;
    final CssToken? savedPrev = _prevToken;
    final bool savedSuppressErrors = _suppressErrors;
    final bool savedStopAtParenR = _stopAtParenR;
    _index = startIndex;
    _prevToken = startIndex > 0 ? _tokens[startIndex - 1] : null;
    _suppressErrors = true;
    _stopAtParenR = true;
    final CssSupportsCondition condition = _parseSupportsConditionNode();
    _index = savedIndex;
    _lastEnd = savedLastEnd;
    _prevToken = savedPrev;
    _suppressErrors = savedSuppressErrors;
    _stopAtParenR = savedStopAtParenR;
    return condition;
  }

  void _finishSupportsNode(CssNode node) {
    final int prevEnd = _prevToken?.end ?? 0;
    node.end = prevEnd > node.start ? prevEnd : node.start;
  }

  bool _condAccept(CssTokenType type) {
    if (_current.type == type) {
      _advance();
      return true;
    }
    return false;
  }

  bool _condAcceptIdent(String lowerText) {
    if (_current.type == CssTokenType.ident &&
        _current.text.toLowerCase() == lowerText) {
      _advance();
      return true;
    }
    return false;
  }

  /// Upstream `resync([ParenthesisR], [])`: the scanner skips tokens without
  /// updating `prevToken` until a `)` is consumed or EOF is reached.
  void _condResyncToParenR() {
    while (true) {
      if (_current.type == CssTokenType.parenR) {
        _advance();
        return;
      }
      if (_current.type == CssTokenType.eof) return;
      _index++;
    }
  }

  /// Upstream `_parseSupportsCondition`: `not` negation, or one
  /// `supports_condition_in_parens` followed by `and`/`or` operands.
  CssSupportsCondition _parseSupportsConditionNode() {
    final CssSupportsCondition node = CssSupportsCondition(_current.start);
    if (_condAcceptIdent('not')) {
      node.addChild(_parseSupportsConditionInParens());
    } else {
      node.addChild(_parseSupportsConditionInParens());
      if (_current.type == CssTokenType.ident) {
        final String operator = _current.text.toLowerCase();
        if (operator == 'and' || operator == 'or') {
          while (_condAcceptIdent(operator)) {
            node.addChild(_parseSupportsConditionInParens());
          }
        }
      }
    }
    _finishSupportsNode(node);
    return node;
  }

  /// Upstream `_parseSupportsConditionInParens`: `( declaration )`,
  /// `( supports_condition )` (parsed but not attached as a child), or a
  /// functional `general_enclosed` group `ident(...)`.
  CssSupportsCondition _parseSupportsConditionInParens() {
    final CssSupportsCondition node = CssSupportsCondition(_current.start);
    if (_condAccept(CssTokenType.parenL)) {
      node.lParent = _prevToken!.start;
      final CssDeclaration? declaration = _tryParseSupportsDeclaration();
      if (declaration != null) {
        node.addChild(declaration);
      } else {
        _parseSupportsConditionNode();
      }
      if (!_condAccept(CssTokenType.parenR)) {
        _condResyncToParenR();
        _finishSupportsNode(node);
        return node;
      }
      node.rParent = _prevToken!.start;
      _finishSupportsNode(node);
      return node;
    }
    if (_current.type == CssTokenType.ident) {
      final int mark = _index;
      final CssToken? markPrev = _prevToken;
      final CssToken ident = _advance();
      if (_prevToken == ident &&
          _current.start == ident.end &&
          _condAccept(CssTokenType.parenL)) {
        int openParentCount = 1;
        while (_current.type != CssTokenType.eof && openParentCount != 0) {
          if (_current.type == CssTokenType.parenL) {
            openParentCount++;
          } else if (_current.type == CssTokenType.parenR) {
            openParentCount--;
          }
          _advance();
        }
        _finishSupportsNode(node);
        return node;
      }
      _index = mark;
      _prevToken = markPrev;
    }
    _finishSupportsNode(node);
    return node;
  }

  /// Upstream `_tryToParseDeclaration([ParenthesisR])` inside a parenthesized
  /// condition: only a declaration when `property` is immediately followed by
  /// `:`, otherwise the tokens belong to a nested condition and nothing is
  /// attached.
  CssDeclaration? _tryParseSupportsDeclaration() {
    if (_current.type != CssTokenType.ident ||
        _peek(1).type != CssTokenType.colon) {
      return null;
    }
    final CssToken propertyToken = _advance();
    final CssToken colon = _advance();
    final CssProperty property = CssProperty(
      propertyToken.start,
      propertyToken.end,
      propertyToken.text,
    );
    CssValueExpression? value;
    CssPriority? priority;
    final CssTokenType next = _current.type;
    if (next != CssTokenType.parenR &&
        next != CssTokenType.eof &&
        next != CssTokenType.curlyL &&
        next != CssTokenType.curlyR &&
        next != CssTokenType.semicolon) {
      value = _parseValue();
      priority = _parsePriority();
    }
    final int end = priority?.end ?? value?.end ?? colon.end;
    final CssDeclaration declaration = CssDeclaration(
      start: property.start,
      end: end,
      property: property,
      value: value,
      priority: priority,
      colonOffset: colon.start,
    );
    declaration.addChild(property);
    if (value != null) declaration.addChild(value);
    if (priority != null) declaration.addChild(priority);
    return declaration;
  }

  /// Adds ident terms and parenthesized feature/declaration nodes to [parent].
  void _parseFeaturePrelude(CssNode parent, List<CssToken> tokens) {
    int i = 0;
    while (i < tokens.length) {
      final CssToken token = tokens[i];
      if (token.type == CssTokenType.ident) {
        final String lower = token.text.toLowerCase();
        if (lower == 'and' || lower == 'or' || lower == 'not' || lower == 'only') {
          // Upstream media/supports conditions treat these as keywords
          // between the condition operands (no node of their own): the
          // media query's children are its media type identifier and
          // `MediaCondition` operands; a supports condition's children are
          // its nested `SupportsCondition` operands.
          i++;
          continue;
        }
        parent.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.identifier,
          ),
        );
        i++;
        continue;
      }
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
        if (close < 0) {
          // Unclosed feature parenthesis: consume the rest as a feature.
          final CssNode feature = CssNode(
            CssNodeType.mediaFeature,
            token.start,
            tokens.last.end,
          );
          _parseFeatureDeclaration(feature, tokens.sublist(i + 1));
          parent.addChild(feature);
          break;
        }
        final CssNode feature = CssNode(
          CssNodeType.mediaFeature,
          token.start,
          tokens[close].end,
        );
        _parseFeatureDeclaration(feature, tokens.sublist(i + 1, close));
        parent.addChild(feature);
        i = close + 1;
        continue;
      }
      if (token.type == CssTokenType.number ||
          token.type == CssTokenType.string ||
          token.type == CssTokenType.hash) {
        parent.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: token.type == CssTokenType.number
                ? CssTermKind.number
                : (token.type == CssTokenType.string
                      ? CssTermKind.string
                      : CssTermKind.hash),
          ),
        );
      }
      i++;
    }
  }

  void _parseFeatureDeclaration(CssNode feature, List<CssToken> tokens) {
    if (tokens.isEmpty) return;
    // Colon at top level splits `name: value` (e.g. `min-width: 768px`).
    int colonIndex = -1;
    int depth = 0;
    for (int i = 0; i < tokens.length; i++) {
      final CssTokenType type = tokens[i].type;
      if (type == CssTokenType.parenL) depth++;
      if (type == CssTokenType.parenR && depth > 0) depth--;
      if (type == CssTokenType.colon && depth == 0) {
        colonIndex = i;
        break;
      }
    }
    if (colonIndex <= 0) {
      // Range syntax (`width >= 600px`) or a boolean feature: add terms.
      for (final CssToken token in tokens) {
        if (token.type == CssTokenType.ident) {
          feature.addChild(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.identifier,
            ),
          );
        } else if (token.type == CssTokenType.number) {
          feature.addChild(
            CssTerm(
              start: token.start,
              end: token.end,
              value: token.text,
              kind: CssTermKind.number,
            ),
          );
        }
      }
      return;
    }
    final CssToken nameToken = tokens.first;
    final CssToken colonToken = tokens[colonIndex];
    final List<CssToken> valueTokens = tokens.sublist(colonIndex + 1);
    if (nameToken.type != CssTokenType.ident || valueTokens.isEmpty) return;
    final CssProperty property = CssProperty(
      nameToken.start,
      nameToken.end,
      nameToken.text,
    );
    final CssValueExpression value = _parsePreludeValue(valueTokens);
    final CssDeclaration declaration = CssDeclaration(
      start: property.start,
      end: value.end,
      property: property,
      value: value,
      colonOffset: colonToken.start,
    );
    declaration.addChild(property);
    declaration.addChild(value);
    feature.addChild(declaration);
  }

  CssValueExpression _parsePreludeValue(List<CssToken> tokens) {
    final CssValueExpression value = CssValueExpression(
      tokens.first.start,
      tokens.last.end,
    );
    for (final CssToken token in tokens) {
      final CssTermKind? kind = switch (token.type) {
        CssTokenType.ident => CssTermKind.identifier,
        CssTokenType.number => CssTermKind.number,
        CssTokenType.string => CssTermKind.string,
        CssTokenType.hash => CssTermKind.hash,
        _ => null,
      };
      if (kind == null) continue;
      value.addChild(
        CssTerm(
          start: token.start,
          end: token.end,
          value: token.text,
          kind: kind,
        ),
      );
    }
    return value;
  }

  // -------------------------------------------------------------------------
  // Declaration blocks.
  // -------------------------------------------------------------------------

  CssDeclarations _parseDeclarations({required _BodyKind bodyKind}) {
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
      if (bodyKind == _BodyKind.keyframes) {
        final CssKeyframeRule? rule = _parseKeyframeRule();
        if (rule != null) {
          node.addChild(rule);
          _consumeSemicolons();
          continue;
        }
        _emitError(CssErrorCode.selectorExpected, _current);
        _advance();
        continue;
      }
      if (_current.type == CssTokenType.atKeyword) {
        final CssAtRule atRule = _parseAtRule(context: _AtRuleContext.block);
        node.addChild(atRule);
        _consumeSemicolons();
        continue;
      }
      final CssNode? child = _parseBlockStatement();
      if (child != null) {
        node.addChild(child);
        if (_parenValueFailedAtColon && child is CssDeclaration) {
          // Upstream `_parseDeclarations`: a declaration whose expression
          // stopped at `:` (the failed parenthesized operation above) is not
          // followed by `;`; the block reports `css-semicolonexpected` at the
          // colon, resyncs `[SemiColon, CurlyR]` consuming the stop and
          // returns immediately. The following `background: ...` tokens are
          // recovered at stylesheet level (as a broken ruleset), so its value
          // is not parsed and its color is not reported.
          _parenValueFailedAtColon = false;
          _emitError(CssErrorCode.semiColonExpected, _current);
          while (!_atEnd &&
              _current.type != CssTokenType.semicolon &&
              _current.type != CssTokenType.curlyR) {
            _advance();
          }
          if (_atEnd) {
            node.innerEnd = text.length;
            node.end = text.length;
          } else {
            final CssToken stop = _advance();
            node.innerEnd = stop.start;
            node.end = stop.end;
            if (stop.type == CssTokenType.curlyR) node.closed = true;
          }
          return node;
        }
        _consumeSemicolons();
        continue;
      }
      _emitError(CssErrorCode.ruleOrSelectorExpected, _current);
      _advance();
    }
    if (_current.type == CssTokenType.curlyR) {
      final CssToken close = _advance();
      node.innerEnd = close.start;
      node.end = close.end;
      node.closed = true;
    } else {
      _emitError(CssErrorCode.rightCurlyExpected, _current);
      node.innerEnd = text.length;
      node.end = text.length;
    }
    return node;
  }

  void _consumeSemicolons() {
    while (_current.type == CssTokenType.semicolon) {
      _advance();
    }
  }

  CssNode? _parseBlockStatement() {
    // Try a nested rule first when the tokens before the next `{`/`;`/`}` show
    // a `{` (upstream `_tryParseRuleset(true) || _parseDeclaration()`).
    if (_looksLikeNestedRule()) {
      return _parseRuleSet(nested: true);
    }
    return _parseDeclaration();
  }

  /// Scans forward at top level; returns true when the next boundary is `{`.
  bool _looksLikeNestedRule() {
    int paren = 0;
    int bracket = 0;
    for (int i = _index; i < _tokens.length; i++) {
      final CssTokenType type = _tokens[i].type;
      if (type == CssTokenType.eof) return false;
      if (type == CssTokenType.parenL) paren++;
      if (type == CssTokenType.parenR && paren > 0) paren--;
      if (type == CssTokenType.bracketL) bracket++;
      if (type == CssTokenType.bracketR && bracket > 0) bracket--;
      if (paren != 0 || bracket != 0) continue;
      if (type == CssTokenType.curlyL) return true;
      if (type == CssTokenType.semicolon || type == CssTokenType.curlyR) {
        return false;
      }
    }
    return false;
  }

  CssDeclaration? _parseDeclaration() {
    final CssToken propertyToken = _current;
    if (propertyToken.type != CssTokenType.ident) return null;
    _advance();
    final CssProperty property = CssProperty(
      propertyToken.start,
      propertyToken.end,
      propertyToken.text,
    );
    if (_current.type != CssTokenType.colon) {
      _emitError(CssErrorCode.colonExpected, _current);
      // Upstream stops at `;` (not consumed), `}` or EOF.
      _resync(<CssTokenType>{
        CssTokenType.semicolon,
        CssTokenType.curlyR,
      });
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
    CssPriority? priority;
    _parenValueFailedAtColon = false;
    if (_current.type == CssTokenType.semicolon ||
        _current.type == CssTokenType.curlyR ||
        _current.type == CssTokenType.eof ||
        _current.type == CssTokenType.curlyL) {
      _emitError(CssErrorCode.propertyValueExpected, _current);
    } else {
      value = _parseValue();
      priority = _parsePriority();
    }
    // Missing semicolon before the next declaration: `color: red background:
    // blue;`. The value parser stopped before `background:`; report it here.
    if (value != null &&
        _current.type == CssTokenType.ident &&
        _peek(1).type == CssTokenType.colon &&
        !_peek(1).leadingWhitespace) {
      _emitError(CssErrorCode.semiColonExpected, _current);
    }
    int? semicolonOffset;
    if (_current.type == CssTokenType.semicolon) {
      semicolonOffset = _current.start;
    }
    final int end = priority?.end ?? value?.end ?? property.end;
    final CssDeclaration declaration = CssDeclaration(
      start: property.start,
      end: end,
      property: property,
      value: value,
      priority: priority,
      colonOffset: colon.start,
      semicolonOffset: semicolonOffset,
    );
    declaration.addChild(property);
    if (value != null) declaration.addChild(value);
    if (priority != null) declaration.addChild(priority);
    return declaration;
  }

  CssValueExpression _parseValue() {
    final int start = _current.start;
    int end = start;
    final CssValueExpression expression = CssValueExpression(start, start);
    while (!_atEnd) {
      final CssToken token = _current;
      if (_stopAtParenR && token.type == CssTokenType.parenR) break;
      if (token.type == CssTokenType.semicolon ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.bang) {
        break;
      }
      if (token.type == CssTokenType.comma) {
        // Upstream `_parseExpr` accepts commas between binary expressions
        // without creating a node; comma-separated values are distinct
        // expression children.
        _advance();
        continue;
      }
      // `ident:` indicates the next declaration's property (missing `;`).
      if (token.type == CssTokenType.ident &&
          _peek(1).type == CssTokenType.colon &&
          !_peek(1).leadingWhitespace &&
          end > start) {
        break;
      }
      if (token.type == CssTokenType.ident &&
          _peek(1).type == CssTokenType.parenL &&
          !_peek(1).leadingWhitespace) {
        final CssFunction function = _parseFunction();
        expression.addChild(function);
        end = function.end;
        continue;
      }
      if (token.type == CssTokenType.hash) {
        if (!_isHexColor(token.text)) {
          _emitError(
            CssErrorCode.invalidValue,
            token,
            message: "invalid property value '${token.text}'",
          );
        }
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
        continue;
      }
      if (token.type == CssTokenType.parenL) {
        // Bare parenthesised group in a value (`(a)` / `(red: 1)`).
        final bool failedBefore = _parenValueFailedAtColon;
        final CssFunction? group = _parseBareParenGroup(expression);
        if (group != null) {
          end = group.end;
          // Upstream `_parseExpr` stops before a `:` after a failed operation.
          if (_parenValueFailedAtColon && !failedBefore) break;
          continue;
        }
      }
      // Any other delimiter/operator/string-like token is part of the value.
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
    }
    expression.end = end;
    return expression;
  }

  CssFunction? _parseBareParenGroup(CssValueExpression expression) {
    final CssToken open = _current;
    if (open.type != CssTokenType.parenL) return null;
    // Bare `(...)` value = upstream `_parseOperation`. When a `:` appears at
    // the operation's top level, upstream's expression stops there, the `)`
    // is missing and the operation finishes before the colon with
    // `css-rparentexpected`; the enclosing declaration then ends early.
    int depth = 0;
    int colonIndex = -1;
    for (int i = _index; i < _tokens.length; i++) {
      final CssTokenType type = _tokens[i].type;
      if (type == CssTokenType.parenL) depth++;
      if (type == CssTokenType.parenR) {
        depth--;
        if (depth == 0) break;
      }
      if (type == CssTokenType.colon && depth == 1) {
        colonIndex = i;
        break;
      }
    }
    final bool stopsAtColon = colonIndex >= 0;
    _advance();
    final CssFunction group = CssFunction(
      start: open.start,
      end: open.end,
      name: '',
      nameEnd: open.start,
    );
    final CssArguments args = CssArguments(open.end, open.end);
    _parseArgumentsInto(
      args,
      closeOnParen: true,
      raw: false,
      stopAtColon: stopsAtColon,
    );
    group.arguments = args;
    group.addChild(args);
    group.end = _lastEnd > args.end ? _lastEnd : args.end;
    expression.addChild(group);
    if (stopsAtColon && _current.type == CssTokenType.colon) {
      _parenValueFailedAtColon = true;
    }
    return group;
  }

  CssFunction _parseFunction() {
    final CssToken name = _advance();
    final CssToken open = _advance(); // (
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
    final bool isUrl =
        name.text.toLowerCase() == 'url' ||
        name.text.toLowerCase() == 'url-prefix';
    _parseArgumentsInto(args, closeOnParen: true, raw: isUrl);
    function.arguments = args;
    function.addChild(args);
    function.end = _lastEnd > args.end ? _lastEnd : args.end;
    return function;
  }

  void _parseArgumentsInto(
    CssArguments args, {
    required bool closeOnParen,
    required bool raw,
    bool stopAtColon = false,
  }) {
    int parenDepth = 0;
    int bracketDepth = 0;
    while (!_atEnd) {
      final CssToken token = _current;
      if (token.type == CssTokenType.curlyL ||
          token.type == CssTokenType.curlyR ||
          token.type == CssTokenType.semicolon) {
        break;
      }
      if (stopAtColon &&
          token.type == CssTokenType.colon &&
          parenDepth == 0 &&
          bracketDepth == 0) {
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
        // `url(...)` content is opaque (may contain `//`, `#`, etc.).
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
      if (token.type == CssTokenType.ident &&
          _peek(1).type == CssTokenType.parenL &&
          !_peek(1).leadingWhitespace) {
        final CssFunction nested = _parseFunction();
        args.addChild(nested);
        continue;
      }
      if (token.type == CssTokenType.hash) {
        if (!_isHexColor(token.text)) {
          _emitError(
            CssErrorCode.invalidValue,
            token,
            message: "invalid property value '${token.text}'",
          );
        }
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
      if (token.type == CssTokenType.slash ||
          token.type == CssTokenType.star ||
          token.type == CssTokenType.equals ||
          token.type == CssTokenType.combinator ||
          token.type == CssTokenType.delimiter ||
          token.type == CssTokenType.percent) {
        // Upstream parses a function argument as an `Expression` whose
        // `BinaryExpression` carries `Operator` children (`calc(100% - 10px)`),
        // while the comma between `FunctionArgument`s is a gap, not a node.
        _advance();
        args.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.other,
          ),
        );
        continue;
      }
      _advance();
    }
    // No closing `)` before `;`/`}`/EOF.
    args.end = _current.start;
    _emitError(CssErrorCode.rightParenthesisExpected, _current);
    _lastEnd = args.end;
  }

  CssPriority? _parsePriority() {
    if (_current.type != CssTokenType.bang) return null;
    final CssToken bang = _advance();
    if (!_isImportantKeyword(_current)) {
      // Not `!important`: leave the bang consumed as part of the priority.
      return CssPriority(bang.start, bang.end);
    }
    final CssToken important = _advance();
    return CssPriority(bang.start, important.end);
  }

  bool _isImportantKeyword(CssToken token) =>
      token.type == CssTokenType.ident && token.text.toLowerCase() == 'important';

  // -------------------------------------------------------------------------
  // Keyframes.
  // -------------------------------------------------------------------------

  CssKeyframeRule? _parseKeyframeRule() {
    final int startIndex = _index;
    final int start = _current.start;
    // Keyframe selector: ident and/or percentage(s), comma separated, until `{`.
    while (!_atEnd) {
      final CssTokenType type = _current.type;
      if (type == CssTokenType.curlyL ||
          type == CssTokenType.curlyR ||
          type == CssTokenType.semicolon) {
        break;
      }
      _advance();
    }
    if (_current.type != CssTokenType.curlyL) {
      // Not a keyframe selector; error at current token.
      return null;
    }
    final List<CssToken> selectorTokens = _tokens.sublist(
      startIndex,
      _index,
    );
    if (selectorTokens.isEmpty) return null;
    final CssDeclarations declarations = _parseDeclarations(
      bodyKind: _BodyKind.declarations,
    );
    final CssKeyframeRule rule = CssKeyframeRule(
      start,
      declarations.end,
    );
    // Upstream's KeyframeSelector node (the keyframe rule) attaches
    // identifiers (`from`, `to`) directly; percentage selectors (`50%`) are
    // not child nodes, so selection at a percentage resolves to the rule.
    for (final CssToken token in selectorTokens) {
      if (token.type == CssTokenType.ident) {
        rule.addChild(
          CssTerm(
            start: token.start,
            end: token.end,
            value: token.text,
            kind: CssTermKind.identifier,
          ),
        );
      }
    }
    rule.addChild(declarations);
    rule.declarations = declarations;
    return rule;
  }
}

enum _AtRuleContext { stylesheet, block }

enum _BodyKind { rule, declarations, rules, keyframes }

/// Helper used by `_parseCompoundSelector`/`_parsePseudoSelector` to expose
/// argument terms for selection inside functional pseudos.
extension on CssNode {
  // Intentionally empty: kept for documentation; real helpers live below.
}
