// Port of vscode-textmate `src/rule.ts` @faa1ee7b (v9.4.0).
//
// The compiled form of a grammar rule, and the scanner-pattern plumbing that feeds
// it. Four rule kinds mirror the four shapes a TextMate rule can take:
//
//   MatchRule       `{ match, captures }`            one-shot match
//   IncludeOnlyRule `{ include | patterns }`         a bundle of other rules
//   BeginEndRule    `{ begin, end, patterns }`       a region with a terminator
//   BeginWhileRule  `{ begin, while, patterns }`     a region re-tested per line
//
// A grammar compiles into a forest of these, each assigned a numeric `RuleId`.
// Tokenizing then reports "rule N matched at [start, end)" and the tokenizer
// looks N up.
//
// Two transformations in this file are load-bearing and easy to miss:
//
//   * `\z` is rewritten to `$(?!\n)(?<!\n)`. Oniguruma's `\z` means "absolute end
//     of string", but grammars use it to mean "end of line", and the scanner sees
//     one line at a time — so `\z` would only ever match at the line's true end.
//     The replacement says "here, unless a newline follows, and not after one".
//   * `\A` and `\G` are compiled four ways (`A0_G0`, `A0_G1`, `A1_G0`, `A1_G1`)
//     because whether they are allowed depends on where the scan started. The
//     disallowed spelling becomes `\uFFFF`, a character that cannot appear in the
//     input, so the alternative simply fails.
//
// `RuleId` is a branded number in TS (`{ __brand: Symbol }`); the port uses a plain
// `int` because the brand exists only to stop callers passing arbitrary numbers,
// and every call site here is internal.

import 'grammar_dependencies.dart';
import 'onig_lib.dart';
import 'raw_grammar.dart';
import 'utils.dart';

/// 1:1: `HAS_BACK_REFERENCES`.
final RegExp _hasBackReferences = RegExp(r'\\(\d+)');

/// 1:1: `BACK_REFERENCING_END`.
final RegExp _backReferencingEnd = RegExp(r'\\(\d+)');

/// 1:1: `endRuleId` — "the end pattern matched".
const int endRuleId = -1;

/// 1:1: `whileRuleId` — "the while pattern matched".
const int whileRuleId = -2;

/// 1:1: `RuleId` — a plain int in the port. See the file header.
typedef RuleId = int;

/// 1:1: `IRuleRegistry`.
abstract class IRuleRegistry {
  Rule getRule(int ruleId);

  /// Returns the rule for [ruleId], or null while that rule is still being compiled.
  ///
  /// Compilation is recursive and an id is assigned *before* the rule object exists
  /// (TS does `desc.id = id` at the top of the factory). A nested `include` that
  /// refers back to the rule currently being compiled therefore observes a
  /// not-yet-constructed entry — in TS that is `undefined`, and
  /// `undefined instanceof BeginEndRule` is false, so the "drop a rule with no
  /// resolvable patterns" check simply does not fire. This method lets the port
  /// reproduce that instead of throwing.
  Rule? peekRule(int ruleId);

  T registerRule<T extends Rule>(T Function(int id) factory);
}

/// 1:1: `IGrammarRegistry`.
abstract class IGrammarRegistry {
  RawGrammar? getExternalGrammar(String scopeName, RawRepository repository);
}

/// 1:1: `IRuleFactoryHelper`.
///
/// TS types the compile parameter as `IRuleRegistry & IOnigLib`, an intersection;
/// Dart has no intersections, so the helper is declared to be both. The grammar
/// implements this by delegating `createOnigScanner`/`createOnigString` to its
/// `IOnigLib`.
abstract class IRuleFactoryHelper
    implements IRuleRegistry, IGrammarRegistry, IOnigLib {}

/// 1:1: `Rule` — the base every compiled rule shares.
///
/// `name` and `contentName` may contain capture references (`$1`, `${1:/upcase}`),
/// which is why the raw strings are kept alongside a `hasCaptures` flag: resolving
/// them needs the line text and the capture indices, which only exist at match time.
abstract class Rule {
  Rule(
    this.location,
    this.id,
    String? name, [
    String? contentName,
  ])  : _name = (name == null || name.isEmpty) ? null : name,
        _nameIsCapturing = RegexSource.hasCaptures(
            (name == null || name.isEmpty) ? null : name),
        _contentName = (contentName == null || contentName.isEmpty)
            ? null
            : contentName,
        _contentNameIsCapturing = RegexSource.hasCaptures(
            (contentName == null || contentName.isEmpty) ? null : contentName);

  /// 1:1: `$location` — kept for `debugName`; null unless debug locations ran.
  final Object? location;

  final int id;

  final String? _name;
  final bool _nameIsCapturing;
  final String? _contentName;
  final bool _contentNameIsCapturing;

  void dispose();

  /// 1:1: `debugName`.
  String get debugName => '${runtimeType.toString()}#$id';

  /// 1:1: `getName` — resolves capture references when the name has any.
  String? getName(String? lineText, List<IOnigCaptureIndex>? captureIndices) {
    if (!_nameIsCapturing || _name == null || lineText == null ||
        captureIndices == null) {
      return _name;
    }
    return RegexSource.replaceCaptures(_name, lineText, captureIndices);
  }

  /// 1:1: `getContentName`.
  String? getContentName(
    String lineText,
    List<IOnigCaptureIndex> captureIndices,
  ) {
    if (!_contentNameIsCapturing || _contentName == null) return _contentName;
    return RegexSource.replaceCaptures(
        _contentName, lineText, captureIndices);
  }

  void collectPatterns(IRuleRegistry grammar, RegExpSourceList out);

  CompiledRule compile(IRuleFactoryHelper grammar, String? endRegexSource);

  CompiledRule compileAG(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
    bool allowA,
    bool allowG,
  );
}

/// 1:1: `ICompilePatternsResult`.
class ICompilePatternsResult {
  const ICompilePatternsResult({
    required this.patterns,
    required this.hasMissingPatterns,
  });

  final List<int> patterns;

  /// True when some `include` could not be resolved — those entries are absent from
  /// [patterns], and a rule left with nothing to match is dropped entirely.
  final bool hasMissingPatterns;
}

/// 1:1: `CaptureRule`.
///
/// A capture group's styling. It never matches anything itself, which is why the
/// three matching methods throw.
class CaptureRule extends Rule {
  CaptureRule(
    super.location,
    super.id,
    super.name,
    super.contentName, {
    required this.retokenizeCapturedWithRuleId,
  });

  /// 0 when the capture has no `patterns` (the common case).
  final int retokenizeCapturedWithRuleId;

  @override
  void dispose() {}

  @override
  void collectPatterns(IRuleRegistry grammar, RegExpSourceList out) {
    throw UnsupportedError('Not supported!');
  }

  @override
  CompiledRule compile(IRuleFactoryHelper grammar, String? endRegexSource) {
    throw UnsupportedError('Not supported!');
  }

  @override
  CompiledRule compileAG(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
    bool allowA,
    bool allowG,
  ) {
    throw UnsupportedError('Not supported!');
  }
}

/// 1:1: `MatchRule`.
class MatchRule extends Rule {
  /// 1:1: `new MatchRule($location, id, name, match, captures)`.
  ///
  /// `Rule`'s constructor also takes a `contentName`; a match rule has none, so the
  /// parameter goes before it as null (Dart has no argument skipping).
  MatchRule(
    super.location,
    super.id,
    super.name,
    String match,
    this.captures,
  ) : _match = RegExpSource<RuleId>(match, id);

  final RegExpSource<RuleId> _match;
  final List<CaptureRule?> captures;
  RegExpSourceList<RuleId>? _cachedCompiledPatterns;

  String get debugMatchRegExp => _match.source;

  @override
  void dispose() {
    _cachedCompiledPatterns?.dispose();
    _cachedCompiledPatterns = null;
  }

  @override
  void collectPatterns(IRuleRegistry grammar, RegExpSourceList out) {
    out.push(_match);
  }

  RegExpSourceList<RuleId> _getCachedCompiledPatterns(IRuleFactoryHelper grammar) {
    if (_cachedCompiledPatterns == null) {
      _cachedCompiledPatterns = RegExpSourceList<RuleId>();
      collectPatterns(grammar, _cachedCompiledPatterns!);
    }
    return _cachedCompiledPatterns!;
  }

  @override
  CompiledRule<RuleId> compile(IRuleFactoryHelper grammar, String? endRegexSource) =>
      _getCachedCompiledPatterns(grammar).compile(grammar);

  @override
  CompiledRule<RuleId> compileAG(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
    bool allowA,
    bool allowG,
  ) =>
      _getCachedCompiledPatterns(grammar).compileAG(grammar, allowA, allowG);
}

/// 1:1: `IncludeOnlyRule` — a rule whose whole content is other rules.
class IncludeOnlyRule extends Rule {
  IncludeOnlyRule(
    super.location,
    super.id,
    super.name,
    super.contentName,
    ICompilePatternsResult patterns,
  )   : patterns = patterns.patterns,
        hasMissingPatterns = patterns.hasMissingPatterns;

  final List<int> patterns;
  final bool hasMissingPatterns;
  RegExpSourceList<RuleId>? _cachedCompiledPatterns;

  @override
  void dispose() {
    _cachedCompiledPatterns?.dispose();
    _cachedCompiledPatterns = null;
  }

  @override
  void collectPatterns(IRuleRegistry grammar, RegExpSourceList out) {
    for (final int pattern in patterns) {
      final Rule rule = grammar.getRule(pattern);
      rule.collectPatterns(grammar, out);
    }
  }

  /// 1:1: `_getCachedCompiledPatterns(grammar)`.
  RegExpSourceList<RuleId> _getCachedCompiledPatterns(IRuleRegistry grammar) {
    if (_cachedCompiledPatterns == null) {
      _cachedCompiledPatterns = RegExpSourceList<RuleId>();
      collectPatterns(grammar, _cachedCompiledPatterns!);
    }
    return _cachedCompiledPatterns!;
  }

  @override
  CompiledRule<RuleId> compile(IRuleFactoryHelper grammar, String? endRegexSource) =>
      _getCachedCompiledPatterns(grammar).compile(grammar);

  @override
  CompiledRule<RuleId> compileAG(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
    bool allowA,
    bool allowG,
  ) =>
      _getCachedCompiledPatterns(grammar).compileAG(grammar, allowA, allowG);
}

/// 1:1: `BeginEndRule` — `begin` opens the region, `end` closes it.
class BeginEndRule extends Rule {
  BeginEndRule(
    super.location,
    super.id,
    super.name,
    super.contentName,
    String begin,
    this.beginCaptures,
    String? end,
    this.endCaptures,
    bool? applyEndPatternLast,
    ICompilePatternsResult patterns,
  )   : _begin = RegExpSource<RuleId>(begin, id),
        _end = RegExpSource(end ?? '', endRuleId),
        endHasBackReferences = RegExpSource(end ?? '', endRuleId).hasBackReferences,
        applyEndPatternLast = applyEndPatternLast ?? false,
        patterns = patterns.patterns,
        hasMissingPatterns = patterns.hasMissingPatterns;

  final RegExpSource<RuleId> _begin;
  final List<CaptureRule?> beginCaptures;
  final RegExpSource<int> _end;

  /// Whether `end` contains `\1`-style references resolved from the begin match.
  final bool endHasBackReferences;

  final List<CaptureRule?> endCaptures;

  /// Whether the end pattern is tried after the region's own patterns.
  final bool applyEndPatternLast;

  final List<int> patterns;
  final bool hasMissingPatterns;
  RegExpSourceList<RuleId>? _cachedCompiledPatterns;

  String get debugBeginRegExp => _begin.source;
  String get debugEndRegExp => _end.source;

  /// 1:1: `getEndWithResolvedBackReferences`.
  String getEndWithResolvedBackReferences(
    String lineText,
    List<IOnigCaptureIndex> captureIndices,
  ) =>
      _end.resolveBackReferences(lineText, captureIndices);

  @override
  void dispose() {
    _cachedCompiledPatterns?.dispose();
    _cachedCompiledPatterns = null;
  }

  @override
  void collectPatterns(IRuleRegistry grammar, RegExpSourceList out) {
    out.push(_begin);
  }

  RegExpSourceList<RuleId> _getCachedCompiledPatterns(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
  ) {
    if (_cachedCompiledPatterns == null) {
      final RegExpSourceList<RuleId> list = RegExpSourceList<RuleId>();
      _cachedCompiledPatterns = list;

      for (final int pattern in patterns) {
        final Rule rule = grammar.getRule(pattern);
        rule.collectPatterns(grammar, list);
      }

      // The end pattern's position decides precedence when several alternatives
      // match at the same offset: first for `begin/end`, last for
      // `applyEndPatternLast`.
      if (applyEndPatternLast) {
        list.push(_end.hasBackReferences ? _end.clone() : _end);
      } else {
        list.unshift(_end.hasBackReferences ? _end.clone() : _end);
      }
    }
    if (_end.hasBackReferences) {
      final String resolved = endRegexSource ?? '';
      if (applyEndPatternLast) {
        _cachedCompiledPatterns!
            .setSource(_cachedCompiledPatterns!.length() - 1, resolved);
      } else {
        _cachedCompiledPatterns!.setSource(0, resolved);
      }
    }
    return _cachedCompiledPatterns!;
  }

  @override
  CompiledRule<RuleId> compile(IRuleFactoryHelper grammar, String? endRegexSource) =>
      _getCachedCompiledPatterns(grammar, endRegexSource).compile(grammar);

  @override
  CompiledRule<RuleId> compileAG(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
    bool allowA,
    bool allowG,
  ) =>
      _getCachedCompiledPatterns(grammar, endRegexSource)
          .compileAG(grammar, allowA, allowG);
}

/// 1:1: `BeginWhileRule` — a region re-tested at the start of every line.
class BeginWhileRule extends Rule {
  BeginWhileRule(
    super.location,
    super.id,
    super.name,
    super.contentName,
    String begin,
    this.beginCaptures,
    String whileText,
    this.whileCaptures,
    ICompilePatternsResult patterns,
  )   : _begin = RegExpSource<RuleId>(begin, id),
        _while = RegExpSource(whileText, whileRuleId),
        whileHasBackReferences =
            RegExpSource(whileText, whileRuleId).hasBackReferences,
        patterns = patterns.patterns,
        hasMissingPatterns = patterns.hasMissingPatterns;

  final RegExpSource<RuleId> _begin;
  final List<CaptureRule?> beginCaptures;
  final List<CaptureRule?> whileCaptures;
  final RegExpSource<int> _while;
  final bool whileHasBackReferences;
  final List<int> patterns;
  final bool hasMissingPatterns;
  RegExpSourceList<RuleId>? _cachedCompiledPatterns;
  RegExpSourceList<int>? _cachedCompiledWhilePatterns;

  String get debugBeginRegExp => _begin.source;
  String get debugWhileRegExp => _while.source;

  /// 1:1: `getWhileWithResolvedBackReferences`.
  String getWhileWithResolvedBackReferences(
    String lineText,
    List<IOnigCaptureIndex> captureIndices,
  ) =>
      _while.resolveBackReferences(lineText, captureIndices);

  @override
  void dispose() {
    _cachedCompiledPatterns?.dispose();
    _cachedCompiledPatterns = null;
    _cachedCompiledWhilePatterns?.dispose();
    _cachedCompiledWhilePatterns = null;
  }

  @override
  void collectPatterns(IRuleRegistry grammar, RegExpSourceList out) {
    out.push(_begin);
  }

  RegExpSourceList<RuleId> _getCachedCompiledPatterns(IRuleFactoryHelper grammar) {
    if (_cachedCompiledPatterns == null) {
      final RegExpSourceList<RuleId> list = RegExpSourceList<RuleId>();
      _cachedCompiledPatterns = list;
      for (final int pattern in patterns) {
        final Rule rule = grammar.getRule(pattern);
        rule.collectPatterns(grammar, list);
      }
    }
    return _cachedCompiledPatterns!;
  }

  @override
  CompiledRule<RuleId> compile(IRuleFactoryHelper grammar, String? endRegexSource) =>
      _getCachedCompiledPatterns(grammar).compile(grammar);

  @override
  CompiledRule<RuleId> compileAG(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
    bool allowA,
    bool allowG,
  ) =>
      _getCachedCompiledPatterns(grammar).compileAG(grammar, allowA, allowG);

  /// 1:1: `compileWhile`.
  CompiledRule<int> compileWhile(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
  ) =>
      _getCachedCompiledWhilePatterns(grammar, endRegexSource).compile(grammar);

  /// 1:1: `compileWhileAG`.
  CompiledRule<int> compileWhileAG(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
    bool allowA,
    bool allowG,
  ) =>
      _getCachedCompiledWhilePatterns(grammar, endRegexSource)
          .compileAG(grammar, allowA, allowG);

  RegExpSourceList<int> _getCachedCompiledWhilePatterns(
    IRuleFactoryHelper grammar,
    String? endRegexSource,
  ) {
    if (_cachedCompiledWhilePatterns == null) {
      final RegExpSourceList<int> list = RegExpSourceList<int>();
      _cachedCompiledWhilePatterns = list;
      list.push(_while.hasBackReferences ? _while.clone() : _while);
    }
    if (_while.hasBackReferences) {
      _cachedCompiledWhilePatterns!.setSource(0, endRegexSource ?? '');
    }
    return _cachedCompiledWhilePatterns!;
  }
}

/// 1:1: `RuleFactory.createCaptureRule`.
///
/// A thin helper so the Dart call site reads like the TS one; `registerRule` is the
/// only thing that happens.
CaptureRule createCaptureRule(
  IRuleFactoryHelper helper,
  Object? location,
  String? name,
  String? contentName,
  int retokenizeCapturedWithRuleId,
) =>
    helper.registerRule<CaptureRule>((int id) => CaptureRule(
          location,
          id,
          name,
          contentName,
          retokenizeCapturedWithRuleId: retokenizeCapturedWithRuleId,
        ));

/// 1:1: `RuleFactory.getCompiledRuleId`.
///
/// Memoised on the raw rule's own `id` field: a rule described in two places in a
/// grammar compiles once and both references share it. The mutation of `desc['id']`
/// is deliberate — the raw map is the cache key.
int getCompiledRuleId(
  RawRule desc,
  IRuleFactoryHelper helper,
  RawRepository repository,
) {
  final Object? existingId = desc['id'];
  if (existingId is int) return existingId;

  helper.registerRule<Rule>((int id) {
    desc['id'] = id;

    final String? match = rawString(desc, 'match');
    if (match != null) {
      return MatchRule(
        desc[r'$vscodeTextmateLocation'],
        id,
        rawString(desc, 'name'),
        match,
        _compileCaptures(rawCaptures(desc, 'captures'), helper, repository),
      );
    }

    final String? begin = rawString(desc, 'begin');
    if (begin == null) {
      RawRepository repo = repository;
      final RawRepository? ownRepository = rawRepository(desc, 'repository');
      if (ownRepository != null) {
        repo = mergeObjects(<String, Object?>{}, <Map<String, Object?>>[
          repository,
          ownRepository,
        ]);
      }
      List<RawRule>? patterns = rawRules(desc, 'patterns');
      if (patterns == null) {
        final String? include = rawString(desc, 'include');
        if (include != null) {
          patterns = <RawRule>[
            <String, Object?>{'include': include},
          ];
        }
      }
      return IncludeOnlyRule(
        desc[r'$vscodeTextmateLocation'],
        id,
        rawString(desc, 'name'),
        rawString(desc, 'contentName'),
        _compilePatterns(patterns, helper, repo),
      );
    }

    final String? whileText = rawString(desc, 'while');
    if (whileText != null) {
      return BeginWhileRule(
        desc[r'$vscodeTextmateLocation'],
        id,
        rawString(desc, 'name'),
        rawString(desc, 'contentName'),
        begin,
        _compileCaptures(
            rawCaptures(desc, 'beginCaptures') ?? rawCaptures(desc, 'captures'),
            helper,
            repository),
        whileText,
        _compileCaptures(
            rawCaptures(desc, 'whileCaptures') ?? rawCaptures(desc, 'captures'),
            helper,
            repository),
        _compilePatterns(rawRules(desc, 'patterns'), helper, repository),
      );
    }

    return BeginEndRule(
      desc[r'$vscodeTextmateLocation'],
      id,
      rawString(desc, 'name'),
      rawString(desc, 'contentName'),
      begin,
      _compileCaptures(
          rawCaptures(desc, 'beginCaptures') ?? rawCaptures(desc, 'captures'),
          helper,
          repository),
      rawString(desc, 'end'),
      _compileCaptures(
          rawCaptures(desc, 'endCaptures') ?? rawCaptures(desc, 'captures'),
          helper,
          repository),
      rawBool(desc, 'applyEndPatternLast'),
      _compilePatterns(rawRules(desc, 'patterns'), helper, repository),
    );
  });

  // TS returns `desc.id!`; the closure above assigned it.
  return desc['id']! as int;
}

/// 1:1: `RuleFactory._compileCaptures`.
///
/// The result is indexed by capture group number, so it is as long as the largest
/// key present and may contain nulls for gaps.
List<CaptureRule?> _compileCaptures(
  RawCaptures? captures,
  IRuleFactoryHelper helper,
  RawRepository repository,
) {
  final List<CaptureRule?> r = <CaptureRule?>[];

  if (captures != null) {
    // Find the maximum capture id.
    int maximumCaptureId = 0;
    for (final String captureId in captures.keys) {
      if (captureId == r'$vscodeTextmateLocation') continue;
      final int? numericCaptureId = int.tryParse(captureId);
      if (numericCaptureId != null && numericCaptureId > maximumCaptureId) {
        maximumCaptureId = numericCaptureId;
      }
    }

    for (int i = 0; i <= maximumCaptureId; i++) {
      r.add(null);
    }

    for (final MapEntry<String, Object?> entry in captures.entries) {
      final String captureId = entry.key;
      if (captureId == r'$vscodeTextmateLocation') continue;
      final int? numericCaptureId = int.tryParse(captureId);
      final Object? value = entry.value;
      if (numericCaptureId == null || value is! Map<String, Object?>) continue;

      // 1:1: `if (captures[captureId].patterns)` — the *presence* of a `patterns`
      // key, nothing else. A capture with only a `name` is styling; one with
      // `patterns` is re-tokenized. Checking for `match`/`begin` as well (as an
      // earlier draft did) re-tokenizes captures upstream leaves opaque, which
      // splits heredoc bodies into keywords the reference output keeps whole.
      int retokenizeCapturedWithRuleId = 0;
      if (value.containsKey('patterns')) {
        retokenizeCapturedWithRuleId =
            getCompiledRuleId(value, helper, repository);
      }
      if (numericCaptureId < r.length) {
        r[numericCaptureId] = createCaptureRule(
          helper,
          value[r'$vscodeTextmateLocation'],
          rawString(value, 'name'),
          rawString(value, 'contentName'),
          retokenizeCapturedWithRuleId,
        );
      }
    }
  }

  return r;
}

/// 1:1: `RuleFactory._compilePatterns`.
///
/// Resolves every `include` to a rule id and records whether any failed, which the
/// caller uses to drop rules that ended up with nothing to match.
ICompilePatternsResult _compilePatterns(
  List<RawRule>? patterns,
  IRuleFactoryHelper helper,
  RawRepository repository,
) {
  final List<int> r = <int>[];

  if (patterns != null) {
    for (final RawRule pattern in patterns) {
      int ruleId = -1;

      final String? include = rawString(pattern, 'include');
      if (include != null) {
        final IncludeReference reference = parseInclude(include);

        switch (reference.kind) {
          case IncludeReferenceKind.base:
          case IncludeReferenceKind.self:
            final Object? selfRule = repository[include];
            if (selfRule is Map<String, Object?>) {
              ruleId = getCompiledRuleId(selfRule, helper, repository);
            }
            break;

          case IncludeReferenceKind.relativeReference:
            // A local include: `#name` resolved in the current repository.
            final Object? localIncludedRule = repository[reference.ruleName];
            if (localIncludedRule is Map<String, Object?>) {
              ruleId =
                  getCompiledRuleId(localIncludedRule, helper, repository);
            }
            break;

          case IncludeReferenceKind.topLevelReference:
          case IncludeReferenceKind.topLevelRepositoryReference:
            final String externalGrammarName = reference.scopeName!;
            final String? externalGrammarInclude =
                reference.kind ==
                        IncludeReferenceKind.topLevelRepositoryReference
                    ? reference.ruleName
                    : null;

            final RawGrammar? externalGrammar =
                helper.getExternalGrammar(externalGrammarName, repository);

            if (externalGrammar != null) {
              final RawRepository? externalRepository =
                  rawRepository(externalGrammar, 'repository');
              if (externalGrammarInclude != null) {
                final Object? externalIncludedRule =
                    externalRepository?[externalGrammarInclude];
                if (externalIncludedRule is Map<String, Object?>) {
                  ruleId = getCompiledRuleId(
                      externalIncludedRule, helper, externalRepository!);
                }
              } else if (externalRepository != null) {
                final Object? externalSelf = externalRepository[r'$self'];
                if (externalSelf is Map<String, Object?>) {
                  ruleId = getCompiledRuleId(
                      externalSelf, helper, externalRepository);
                }
              }
            }
            break;
        }
      } else {
        ruleId = getCompiledRuleId(pattern, helper, repository);
      }

      if (ruleId != -1) {
        // 1:1: `helper.getRule(ruleId)` — may be an in-progress rule; see
        // [IRuleRegistry.peekRule].
        final Rule? rule = helper.peekRule(ruleId);

        // A rule whose patterns all failed to resolve matches nothing forever, so
        // leaving it in the list would only add a dead alternative to every scan.
        bool skipRule = false;
        if (rule is IncludeOnlyRule ||
            rule is BeginEndRule ||
            rule is BeginWhileRule) {
          final List<int> rulePatterns = rule is IncludeOnlyRule
              ? rule.patterns
              : rule is BeginEndRule
                  ? rule.patterns
                  : (rule as BeginWhileRule).patterns;
          final bool hasMissing = rule is IncludeOnlyRule
              ? rule.hasMissingPatterns
              : rule is BeginEndRule
                  ? rule.hasMissingPatterns
                  : (rule as BeginWhileRule).hasMissingPatterns;
          if (hasMissing && rulePatterns.isEmpty) skipRule = true;
        }
        if (skipRule) continue;

        r.add(ruleId);
      }
    }
  }

  return ICompilePatternsResult(
    patterns: r,
    hasMissingPatterns: (patterns?.length ?? 0) != r.length,
  );
}

/// 1:1: `IRegExpSourceAnchorCache`.
class _RegExpSourceAnchorCache {
  const _RegExpSourceAnchorCache({
    required this.a0g0,
    required this.a0g1,
    required this.a1g0,
    required this.a1g1,
  });

  final String a0g0;
  final String a0g1;
  final String a1g0;
  final String a1g1;
}

/// A `RuleId` for a `RegExpSource` that only needs the value as an opaque payload.
///
/// TS brands the number; the port passes it through, so this is pure documentation
/// of intent at the two construction sites that take a rule id.
int ruleIdOf(int id) => id;

/// 1:1: `RegExpSource` — a pattern source plus its anchor variants.
class RegExpSource<TRuleId> {
  RegExpSource(this._rawSource, this.ruleId) {
    final String regExpSource = _rawSource;
    if (regExpSource.isNotEmpty) {
      final int len = regExpSource.length;
      int lastPushedPos = 0;
      final List<String> output = <String>[];

      bool hasAnchor = false;
      for (int pos = 0; pos < len; pos++) {
        final String ch = regExpSource[pos];

        if (ch == r'\') {
          if (pos + 1 < len) {
            final String nextCh = regExpSource[pos + 1];
            if (nextCh == 'z') {
              // `\z` becomes "end of line", not "end of string". See the file
              // header.
              output.add(regExpSource.substring(lastPushedPos, pos));
              output.add(r'$(?!\n)(?<!\n)');
              lastPushedPos = pos + 2;
            } else if (nextCh == 'A' || nextCh == 'G') {
              hasAnchor = true;
            }
            pos++;
          }
        }
      }

      this.hasAnchor = hasAnchor;
      if (lastPushedPos == 0) {
        // No `\z` was rewritten.
        source = regExpSource;
      } else {
        output.add(regExpSource.substring(lastPushedPos, len));
        source = output.join('');
      }
    } else {
      hasAnchor = false;
      source = regExpSource;
    }

    _anchorCache = hasAnchor ? _buildAnchorCache() : null;

    hasBackReferences = _hasBackReferences.hasMatch(source);
  }

  final String _rawSource;

  /// Assigned in the constructor body (the `\z` rewrite decides the value).
  late String source;
  final TRuleId ruleId;
  late bool hasAnchor;
  late final bool hasBackReferences;
  _RegExpSourceAnchorCache? _anchorCache;

  RegExpSource<TRuleId> clone() => RegExpSource<TRuleId>(source, ruleId);

  void setSource(String newSource) {
    if (source == newSource) return;
    source = newSource;
    if (hasAnchor) {
      _anchorCache = _buildAnchorCache();
    }
  }

  /// 1:1: `resolveBackReferences` — `\1` becomes the escaped captured text.
  String resolveBackReferences(
    String lineText,
    List<IOnigCaptureIndex> captureIndices,
  ) {
    final List<String> capturedValues = <String>[
      for (final IOnigCaptureIndex capture in captureIndices)
        // An unmatched group reports start == end == -1. JS's
        // `substring(-1, -1)` clamps to `''`; Dart throws, so the empty string is
        // substituted explicitly. Upstream relies on the clamp and never checks.
        capture.start < 0 || capture.end < 0
            ? ''
            : lineText.substring(capture.start, capture.end),
    ];
    return source.replaceAllMapped(_backReferencingEnd, (Match match) {
      final int index = int.parse(match.group(1)!);
      final String value =
          index < capturedValues.length ? capturedValues[index] : '';
      return escapeRegExpCharacters(value);
    });
  }

  /// 1:1: `_buildAnchorCache`.
  ///
  /// Four spellings, differing only in how `\A` and `\G` are written: allowed
  /// (`A`/`G`, i.e. the anchor is live) or forbidden (`\uFFFF`, which cannot occur
  /// in the input and therefore never matches).
  _RegExpSourceAnchorCache _buildAnchorCache() {
    // TS mutates a sparse array (`result[pos + 1] = ch`) and only appends on the
    // next iteration. Dart lists are dense, so the same effect is produced by
    // appending the escaped character's replacement immediately: the `\\` was
    // appended on the previous line, and its partner goes here.
    final StringBuffer a0g0 = StringBuffer();
    final StringBuffer a0g1 = StringBuffer();
    final StringBuffer a1g0 = StringBuffer();
    final StringBuffer a1g1 = StringBuffer();

    final int len = source.length;
    for (int pos = 0; pos < len; pos++) {
      final String ch = source[pos];

      if (ch == r'\' && pos + 1 < len) {
        final String nextCh = source[pos + 1];
        // Emit the backslash itself, then the possibly-rewritten partner.
        a0g0.write(r'\');
        a0g1.write(r'\');
        a1g0.write(r'\');
        a1g1.write(r'\');
        if (nextCh == 'A') {
          a0g0.write('\uFFFF');
          a0g1.write('\uFFFF');
          a1g0.write('A');
          a1g1.write('A');
        } else if (nextCh == 'G') {
          a0g0.write('\uFFFF');
          a0g1.write('G');
          a1g0.write('\uFFFF');
          a1g1.write('G');
        } else {
          a0g0.write(nextCh);
          a0g1.write(nextCh);
          a1g0.write(nextCh);
          a1g1.write(nextCh);
        }
        pos++;
      } else {
        a0g0.write(ch);
        a0g1.write(ch);
        a1g0.write(ch);
        a1g1.write(ch);
      }
    }

    return _RegExpSourceAnchorCache(
      a0g0: a0g0.toString(),
      a0g1: a0g1.toString(),
      a1g0: a1g0.toString(),
      a1g1: a1g1.toString(),
    );
  }

  /// 1:1: `resolveAnchors`.
  String resolveAnchors(bool allowA, bool allowG) {
    final _RegExpSourceAnchorCache? cache = _anchorCache;
    if (!hasAnchor || cache == null) return source;

    if (allowA) {
      return allowG ? cache.a1g1 : cache.a1g0;
    } else {
      return allowG ? cache.a0g1 : cache.a0g0;
    }
  }
}

/// 1:1: `IRegExpSourceListAnchorCache`.
class _RegExpSourceListAnchorCache<TRuleId> {
  CompiledRule<TRuleId>? a0g0;
  CompiledRule<TRuleId>? a0g1;
  CompiledRule<TRuleId>? a1g0;
  CompiledRule<TRuleId>? a1g1;
}

/// 1:1: `RegExpSourceList` — the alternatives one rule tries, in precedence order.
class RegExpSourceList<TRuleId> {
  final List<RegExpSource<TRuleId>> _items = <RegExpSource<TRuleId>>[];
  bool _hasAnchors = false;
  CompiledRule<TRuleId>? _cached;
  final _RegExpSourceListAnchorCache<TRuleId> _anchorCache =
      _RegExpSourceListAnchorCache<TRuleId>();

  void dispose() => _disposeCaches();

  void _disposeCaches() {
    _cached?.dispose();
    _cached = null;
    _anchorCache.a0g0?.dispose();
    _anchorCache.a0g0 = null;
    _anchorCache.a0g1?.dispose();
    _anchorCache.a0g1 = null;
    _anchorCache.a1g0?.dispose();
    _anchorCache.a1g0 = null;
    _anchorCache.a1g1?.dispose();
    _anchorCache.a1g1 = null;
  }

  void push(RegExpSource<TRuleId> item) {
    _items.add(item);
    _hasAnchors = _hasAnchors || item.hasAnchor;
  }

  void unshift(RegExpSource<TRuleId> item) {
    _items.insert(0, item);
    _hasAnchors = _hasAnchors || item.hasAnchor;
  }

  int length() => _items.length;

  void setSource(int index, String newSource) {
    if (_items[index].source != newSource) {
      // Changing a source invalidates every compiled variant.
      _disposeCaches();
      _items[index].setSource(newSource);
    }
  }

  CompiledRule<TRuleId> compile(IOnigLib onigLib) {
    CompiledRule<TRuleId>? cached = _cached;
    if (cached == null) {
      final List<String> regExps =
          <String>[for (final RegExpSource<TRuleId> e in _items) e.source];
      cached = CompiledRule<TRuleId>(
        onigLib,
        regExps,
        <TRuleId>[for (final RegExpSource<TRuleId> e in _items) e.ruleId],
      );
      _cached = cached;
    }
    return cached;
  }

  CompiledRule<TRuleId> compileAG(IOnigLib onigLib, bool allowA, bool allowG) {
    if (!_hasAnchors) return compile(onigLib);

    if (allowA) {
      if (allowG) {
        return _anchorCache.a1g1 ??=
            _resolveAnchors(onigLib, allowA, allowG);
      } else {
        return _anchorCache.a1g0 ??=
            _resolveAnchors(onigLib, allowA, allowG);
      }
    } else {
      if (allowG) {
        return _anchorCache.a0g1 ??=
            _resolveAnchors(onigLib, allowA, allowG);
      } else {
        return _anchorCache.a0g0 ??=
            _resolveAnchors(onigLib, allowA, allowG);
      }
    }
  }

  CompiledRule<TRuleId> _resolveAnchors(
    IOnigLib onigLib,
    bool allowA,
    bool allowG,
  ) {
    final List<String> regExps = <String>[
      for (final RegExpSource<TRuleId> e in _items)
        e.resolveAnchors(allowA, allowG),
    ];
    return CompiledRule<TRuleId>(
      onigLib,
      regExps,
      <TRuleId>[for (final RegExpSource<TRuleId> e in _items) e.ruleId],
    );
  }
}

/// 1:1: `CompiledRule` — a scanner plus the rule ids behind each of its patterns.
class CompiledRule<TRuleId> {
  CompiledRule(
    IOnigLib onigLib,
    this.regExps,
    this.rules,
  ) : scanner = onigLib.createOnigScanner(regExps);

  final OnigScanner scanner;
  final List<String> regExps;
  final List<TRuleId> rules;

  void dispose() => scanner.dispose();

  @override
  String toString() {
    final List<String> r = <String>[];
    for (int i = 0; i < rules.length; i++) {
      r.add('   - ${rules[i]}: ${regExps[i]}');
    }
    return r.join('\n');
  }

  /// 1:1: `findNextMatchSync`.
  IFindNextMatchResult<TRuleId>? findNextMatchSync(
    Object string,
    int startPosition,
    int options,
  ) {
    final IOnigMatch? result =
        scanner.findNextMatchSync(string, startPosition, options);
    if (result == null) return null;

    return IFindNextMatchResult<TRuleId>(
      ruleId: rules[result.index],
      captureIndices: result.captureIndices,
    );
  }
}

/// 1:1: `IFindNextMatchResult`.
class IFindNextMatchResult<TRuleId> {
  const IFindNextMatchResult({
    required this.ruleId,
    required this.captureIndices,
  });

  final TRuleId ruleId;
  final List<IOnigCaptureIndex> captureIndices;
}
