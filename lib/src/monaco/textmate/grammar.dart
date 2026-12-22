// Port of vscode-textmate `src/grammar/grammar.ts` @faa1ee7b (v9.4.0) — the
// `Grammar` class and its entry point. (The `AttributedScopeStack`, `StateStackImpl`
// and `LineTokens` halves of that file live in their own files here.)
//
// `Grammar` is the hub: it owns the rule registry, resolves external grammars, builds
// the injection list, and drives tokenization. Three of its behaviours are the ones
// that trip people up:
//
//   * **Root initialisation is lazy and admits injections.** The first `tokenizeLine`
//     compiles `repository.$self` and then *forces* `getInjections()`. That looks
//     gratuitous but it makes rule ids deterministic between a renderer and a worker
//     — both compile in the same order. Dropping the call changes ids, not output.
//   * **`$base` is what makes `include: $base` work.** `initGrammar` injects a
//     synthetic `$self` (this grammar's own top level) and `$base` (the includer's
//     `$self` when the grammar was pulled in as a dependency). A grammar loaded
//     standalone gets `$base == $self`.
//   * **A newline is appended to every line before scanning.** Grammars routinely
//     match `$` or `\n` at end of line; the appended `\n` is what lets them. The
//     token that covers it is dropped by `LineTokens.getResult`.

import 'attributed_scope_stack.dart';
import 'basic_scopes_attribute_provider.dart';
import 'encoded_token_attributes.dart';
import 'line_tokens.dart';
import 'matcher.dart';
import 'onig_lib.dart';
import 'raw_grammar.dart';
import 'rule.dart';
import 'state_stack.dart';
import 'theme.dart';
import 'tokenize_string.dart';

/// 1:1: `IThemeProvider`.
abstract class IThemeProvider {
  ThemeStyleAttributes? themeMatch(ScopeStack scopePath);

  ThemeStyleAttributes getDefaults();
}

/// 1:1: `IGrammarRepository`.
abstract class IGrammarRepository {
  RawGrammar? lookup(String scopeName);

  List<String> injections(String scopeName);
}

/// 1:1: `Injection`.
class Injection {
  const Injection({
    required this.debugSelector,
    required this.matcher,
    required this.priority,
    required this.ruleId,
    required this.grammar,
  });

  final String debugSelector;

  /// 1:1: `Matcher<string[]>`. The input is the stack's scope names.
  final bool Function(List<String>) matcher;

  /// 0 by default; -1 for `L:` and 1 for `R:`.
  final int priority;

  final int ruleId;
  final RawGrammar grammar;
}

/// 1:1: `createGrammar`.
Grammar createGrammar({
  required String scopeName,
  required RawGrammar grammar,
  required int initialLanguage,
  Map<String, int>? embeddedLanguages,
  Map<String, int>? tokenTypes,
  BalancedBracketSelectors? balancedBracketSelectors,
  required GrammarRepositoryAndThemeProvider grammarRepository,
  required IOnigLib onigLib,
}) =>
    Grammar(
      rootScopeName: scopeName,
      grammar: grammar,
      initialLanguage: initialLanguage,
      embeddedLanguages: embeddedLanguages,
      tokenTypes: tokenTypes,
      balancedBracketSelectors: balancedBracketSelectors,
      grammarRepository: grammarRepository,
      onigLib: onigLib,
    );

/// The combined repository/theme interface `Grammar` needs.
///
/// TS writes the parameter as `IGrammarRepository & IThemeProvider`; Dart cannot
/// express the intersection, so this class names it.
abstract class GrammarRepositoryAndThemeProvider
    implements IGrammarRepository, IThemeProvider {}

/// 1:1: `ITokenizeLineResult`.
class ITokenizeLineResult {
  const ITokenizeLineResult({
    required this.tokens,
    required this.ruleStack,
    required this.stoppedEarly,
    required this.fonts,
  });

  final List<IToken> tokens;
  final StateStackImpl ruleStack;
  final bool stoppedEarly;
  final List<FontInfo> fonts;
}

/// 1:1: `ITokenizeLineResult2`.
class ITokenizeLineResult2 {
  const ITokenizeLineResult2({
    required this.tokens,
    required this.ruleStack,
    required this.stoppedEarly,
    required this.fonts,
  });

  /// Flat pairs of `[startIndex, metadata]`.
  final List<int> tokens;
  final StateStackImpl ruleStack;
  final bool stoppedEarly;
  final List<FontInfo> fonts;
}

/// 1:1: `collectInjections`.
/// 1:1: `collectInjections`.
///
/// [rule] is a `RawRule`; the TS signature also accepts a whole `IRawGrammar` here
/// (an injection grammar's top level is itself rule-shaped), which is why the
/// grammar call sites pass one. Both are `Map<String, Object?>` in the port.
void collectInjections(
  List<Injection> result,
  String selector,
  RawRule rule,
  IRuleFactoryHelper ruleFactoryHelper,
  RawGrammar grammar,
) {
  final List<MatcherWithPriority<List<String>>> matchers =
      createMatchers<List<String>>(selector, nameMatcher);
  final int ruleId = getCompiledRuleId(
      rule,
      ruleFactoryHelper,
      rawRepository(grammar, 'repository') ?? <String, Object?>{});
  for (final MatcherWithPriority<List<String>> matcher in matchers) {
    result.add(Injection(
      debugSelector: selector,
      matcher: matcher.matcher,
      ruleId: ruleId,
      grammar: grammar,
      priority: matcher.priority,
    ));
  }
}

/// 1:1: `Grammar`.
class Grammar implements IRuleFactoryHelper, IScopeMetadataProvider {
  Grammar({
    required String rootScopeName,
    required RawGrammar grammar,
    required int initialLanguage,
    Map<String, int>? embeddedLanguages,
    Map<String, int>? tokenTypes,
    required this.balancedBracketSelectors,
    required GrammarRepositoryAndThemeProvider grammarRepository,
    required IOnigLib onigLib,
  })  : _rootScopeName = rootScopeName,
        _basicScopeAttributesProvider = BasicScopeAttributesProvider(
            initialLanguage, embeddedLanguages),
        _ruleId2desc = <int, Rule>{},
        _compilingRuleIds = <int>{},
        _grammarRepository = grammarRepository,
        _onigLib = onigLib,
        _grammar = _initGrammar(grammar, null) {
    if (tokenTypes != null) {
      for (final String selector in tokenTypes.keys) {
        final List<MatcherWithPriority<List<String>>> matchers =
            createMatchers<List<String>>(selector, nameMatcher);
        for (final MatcherWithPriority<List<String>> matcher in matchers) {
          _tokenTypeMatchers.add(TokenTypeMatcher(
            matcher.matcher,
            tokenTypes[selector]!,
          ));
        }
      }
    }
  }

  final String _rootScopeName;

  /// 1:1: `Grammar._rootScopeName` — the scope this grammar was compiled for.
  String get scopeName => _rootScopeName;

  /// Port-only accessor for the encoded id passed to `createGrammar` as
  /// `initialLanguage` (vscode-textmate `loadGrammarWithConfiguration`).
  ///
  /// Upstream's `TokenizationSupportWithLineLimit` keeps this number itself to
  /// build `nullTokenizeEncoded(encodedLanguageId, state)` for an over-long
  /// line; the port's `SyntaxHighlighter` holds only the grammar, so exposing
  /// the same number here lets its fallback reuse the grammar's language slot
  /// without a second constructor parameter.
  int get initialLanguageId =>
      _basicScopeAttributesProvider.getDefaultAttributes().languageId;

  final BalancedBracketSelectors? balancedBracketSelectors;
  final GrammarRepositoryAndThemeProvider _grammarRepository;
  final IOnigLib _onigLib;

  /// -1 until the first tokenization.
  int _rootId = -1;
  int _lastRuleId = 0;

  /// Rule id → rule.
  ///
  /// A `Map` rather than a `List`: rules are registered *recursively* — compiling a
  /// rule registers the rules it includes — so ids are handed out in a depth-first
  /// order and the container is read at an id that has not been appended yet. TS's
  /// sparse array tolerates that (`list[i] = x` grows it); a Dart list does not, and
  /// `getRule(3)` on a 2-element list throws. A map has no such ordering constraint.
  final Map<int, Rule> _ruleId2desc;

  /// Ids assigned but not yet backed by a constructed rule. See [peekRule].
  final Set<int> _compilingRuleIds;

  final Map<String, RawGrammar> _includedGrammars = <String, RawGrammar>{};
  final RawGrammar _grammar;
  List<Injection>? _injections;

  final BasicScopeAttributesProvider _basicScopeAttributesProvider;
  final List<TokenTypeMatcher> _tokenTypeMatchers = <TokenTypeMatcher>[];

  /// 1:1: `themeProvider`.
  IThemeProvider get themeProvider => _grammarRepository;

  void dispose() {
    for (final Rule rule in _ruleId2desc.values) {
      rule.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // IOnigLib — delegated so a Grammar can be the compile helper
  // ---------------------------------------------------------------------------

  /// 1:1: `createOnigScanner`.
  OnigScanner createOnigScanner(List<String> sources) =>
      _onigLib.createOnigScanner(sources);

  /// 1:1: `createOnigString`.
  OnigString createOnigString(String sources) =>
      _onigLib.createOnigString(sources);

  // ---------------------------------------------------------------------------
  // IRuleFactoryHelper
  // ---------------------------------------------------------------------------

  /// 1:1: `getMetadataForScope`.
  @override
  BasicScopeAttributes getMetadataForScope(String scope) =>
      _basicScopeAttributesProvider.getBasicScopeAttributes(scope);

  /// 1:1: `registerRule`.
  @override
  T registerRule<T extends Rule>(T Function(int id) factory) {
    final int id = ++_lastRuleId;
    _compilingRuleIds.add(id);
    try {
      final T result = factory(id);
      _ruleId2desc[id] = result;
      return result;
    } finally {
      _compilingRuleIds.remove(id);
    }
  }

  /// 1:1: `getRule`.
  /// 1:1: the `undefined` that `_ruleId2desc[id]` yields mid-compilation.
  @override
  Rule? peekRule(int ruleId) => _ruleId2desc[ruleId];

  @override
  Rule getRule(int ruleId) {
    final Rule? rule = _ruleId2desc[ruleId];
    if (rule == null) {
      throw StateError('No rule registered for id $ruleId '
          '(registered: ${_ruleId2desc.length})');
    }
    return rule;
  }

  /// 1:1: `getExternalGrammar`.
  @override
  RawGrammar? getExternalGrammar(String scopeName, RawRepository? repository) {
    final RawGrammar? cached = _includedGrammars[scopeName];
    if (cached != null) return cached;

    final RawGrammar? rawIncludedGrammar =
        _grammarRepository.lookup(scopeName);
    if (rawIncludedGrammar != null) {
      final RawRule? baseRule = repository == null
          ? null
          : repository[r'$base'] as RawRule?;
      _includedGrammars[scopeName] =
          _initGrammar(rawIncludedGrammar, baseRule);
      return _includedGrammars[scopeName];
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Injections
  // ---------------------------------------------------------------------------

  /// 1:1: `_collectInjections`.
  List<Injection> _collectInjections() {
    final String scopeName = _rootScopeName;

    RawGrammar? lookupInRepo(String name) {
      if (name == scopeName) return _grammar;
      return getExternalGrammar(name, null);
    }

    final List<Injection> result = <Injection>[];

    final RawGrammar? grammar = lookupInRepo(scopeName);
    if (grammar != null) {
      // Injections declared inside this grammar.
      final Object? rawInjections = grammar['injections'];
      if (rawInjections is Map<String, Object?>) {
        for (final MapEntry<String, Object?> entry
            in rawInjections.entries) {
          final Object? rule = entry.value;
          if (rule is RawRule) {
            collectInjections(result, entry.key, rule, this, grammar);
          }
        }
      }

      // Injection grammars contributed for this scope by the registry.
      final List<String> injectionScopeNames =
          _grammarRepository.injections(scopeName);
      for (final String injectionScopeName in injectionScopeNames) {
        final RawGrammar? injectionGrammar =
            getExternalGrammar(injectionScopeName, null);
        if (injectionGrammar != null) {
          final String? selector =
              rawString(injectionGrammar, 'injectionSelector');
          if (selector != null) {
            collectInjections(result, selector, injectionGrammar, this,
                injectionGrammar);
          }
        }
      }
    }

    // Sort by priority: -1 (`L:`), then 0, then 1 (`R:`).
    result.sort((Injection a, Injection b) => a.priority - b.priority);

    return result;
  }

  /// 1:1: `getInjections`.
  List<Injection> getInjections() {
    final List<Injection>? existing = _injections;
    if (existing != null) return existing;
    final List<Injection> collected = _collectInjections();
    _injections = collected;
    return collected;
  }

  // ---------------------------------------------------------------------------
  // Tokenization
  // ---------------------------------------------------------------------------

  /// 1:1: `tokenizeLine`.
  ITokenizeLineResult tokenizeLine(
    String lineText,
    StateStackImpl? prevState, {
    int timeLimit = 0,
  }) {
    final _TokenizeOutcome r =
        _tokenize(lineText, prevState, false, timeLimit);
    return ITokenizeLineResult(
      tokens: r.tokenHandler.getTokenResult(r.ruleStack, r.lineLength),
      ruleStack: r.ruleStack,
      stoppedEarly: r.stoppedEarly,
      fonts: r.tokenHandler.getFontResult(),
    );
  }

  /// 1:1: `tokenizeLine2`.
  ITokenizeLineResult2 tokenizeLine2(
    String lineText,
    StateStackImpl? prevState, {
    int timeLimit = 0,
  }) {
    final _TokenizeOutcome r =
        _tokenize(lineText, prevState, true, timeLimit);
    return ITokenizeLineResult2(
      tokens: r.tokenHandler.getBinaryTokenResult(r.ruleStack, r.lineLength),
      ruleStack: r.ruleStack,
      stoppedEarly: r.stoppedEarly,
      fonts: r.tokenHandler.getFontResult(),
    );
  }

  _TokenizeOutcome _tokenize(
    String lineText,
    StateStackImpl? prevState,
    bool emitBinaryTokens,
    int timeLimit,
  ) {
    if (_rootId == -1) {
      final RawRepository repository =
          rawRepository(_grammar, 'repository')!;
      final Object? self = repository[r'$self'];
      _rootId = getCompiledRuleId(self! as RawRule, this, repository);
      // Forcing the injection list here keeps rule ids deterministic; see the file
      // header.
      getInjections();
    }

    bool isFirstLine;
    if (prevState == null ||
        identical(prevState, StateStackImpl.nullState)) {
      isFirstLine = true;
      final BasicScopeAttributes rawDefaultMetadata =
          _basicScopeAttributesProvider.getDefaultAttributes();
      final ThemeStyleAttributes defaultStyle = getDefaults();
      final int defaultMetadata = EncodedTokenAttributes.set(
        0,
        languageId: rawDefaultMetadata.languageId,
        tokenType: rawDefaultMetadata.tokenType,
        fontStyle: defaultStyle.fontStyle,
        foreground: defaultStyle.foregroundId,
        background: defaultStyle.backgroundId,
      );
      final FontAttribute fontAttribute = FontAttribute.from(
        defaultStyle.fontFamily,
        defaultStyle.fontSize,
        defaultStyle.lineHeight,
      );

      final String? rootScopeName = getRule(_rootId).getName(null, null);

      final AttributedScopeStack scopeList;
      if (rootScopeName != null) {
        scopeList = AttributedScopeStack.createRootAndLookUpScopeName(
          rootScopeName,
          defaultMetadata,
          fontAttribute,
          this,
        );
      } else {
        scopeList = AttributedScopeStack.createRoot(
          'unknown',
          defaultMetadata,
          fontAttribute,
        );
      }

      prevState = StateStackImpl(
        parent: null,
        ruleId: _rootId,
        enterPos: -1,
        anchorPos: -1,
        beginRuleCapturedEOL: false,
        endRule: null,
        nameScopesList: scopeList,
        contentNameScopesList: scopeList,
      );
    } else {
      isFirstLine = false;
      prevState.reset();
    }

    // Grammars match end-of-line with `$` or `\n`; the appended newline makes both
    // work. The token covering it is dropped later.
    final String scannedLineText = '$lineText\n';
    final OnigString onigLineText = createOnigString(scannedLineText);
    final int lineLength = onigLineText.content.length;
    final TokenHandler tokenHandler = TokenHandler(
      emitBinaryTokens,
      scannedLineText,
      _tokenTypeMatchers,
      balancedBracketSelectors,
    );
    final TokenizeStringResult r = tokenizeString(
      this,
      onigLineText,
      isFirstLine,
      0,
      prevState,
      tokenHandler,
      true,
      timeLimit,
    );

    disposeOnigString(onigLineText);

    return _TokenizeOutcome(
      lineLength: lineLength,
      tokenHandler: tokenHandler,
      ruleStack: r.stack,
      stoppedEarly: r.stoppedEarly,
    );
  }

  // ---------------------------------------------------------------------------
  // IScopeMetadataProvider — implemented directly so AttributedScopeStack can take
  // a Grammar without the two files importing each other.
  // ---------------------------------------------------------------------------

  @override
  ThemeStyleAttributes? themeMatch(ScopeStack scopePath) =>
      _grammarRepository.themeMatch(scopePath);

  @override
  ThemeStyleAttributes getDefaults() => _grammarRepository.getDefaults();
}

/// The return shape of `_tokenize`.
class _TokenizeOutcome {
  const _TokenizeOutcome({
    required this.lineLength,
    required this.tokenHandler,
    required this.ruleStack,
    required this.stoppedEarly,
  });

  final int lineLength;
  final TokenHandler tokenHandler;
  final StateStackImpl ruleStack;
  final bool stoppedEarly;
}

/// 1:1: `initGrammar`.
///
/// Clones the raw grammar (it is mutated below), then synthesises the two pseudo
/// entries every `include` can reference:
///
///   `$self` — this grammar's top level (its `patterns` under its `scopeName`)
///   `$base` — the `$self` of whichever grammar included this one, or `$self`
///
/// The clone matters: the same `RawGrammar` map may be loaded by several `Grammar`
/// instances (one per embedding scope), and each needs its own `$base`.
RawGrammar _initGrammar(RawGrammar grammar, RawRule? base) {
  final RawGrammar cloned = cloneRawGrammar(grammar);

  RawRepository repository = rawRepository(cloned, 'repository') ??
      <String, Object?>{};
  cloned['repository'] = repository;

  final RawRule self = <String, Object?>{
    r'$vscodeTextmateLocation': cloned[r'$vscodeTextmateLocation'],
    'patterns': cloned['patterns'],
    'name': cloned['scopeName'],
  };
  repository[r'$self'] = self;
  repository[r'$base'] = base ?? self;
  return cloned;
}

/// Deep-copies a raw grammar.
///
/// `utils.clone` in TS walks arrays and plain objects generically. The raw grammar is
/// exactly that, but a typed version is used here because `_initGrammar` then writes
/// into the copy and a `Map<String, dynamic>` round-trip would fight the type alias.
RawGrammar cloneRawGrammar(RawGrammar grammar) {
  final RawGrammar result = <String, Object?>{};
  for (final MapEntry<String, Object?> entry in grammar.entries) {
    result[entry.key] = _cloneValue(entry.value);
  }
  return result;
}

Object? _cloneValue(Object? value) {
  if (value is Map<String, Object?>) return cloneRawGrammar(value);
  if (value is List) return <Object?>[for (final Object? v in value) _cloneValue(v)];
  return value;
}
