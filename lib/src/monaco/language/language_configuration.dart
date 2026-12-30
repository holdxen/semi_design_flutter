// Language configuration understood by the editing commands.
//
// This is the small, pure-data part of Monaco's `LanguageConfiguration`
// (src/vs/editor/common/languages.ts) that the M3 comment/indentation work
// needs: comment tokens, brackets, auto-closing pairs and indentation rules.
// Providers/grammars are a later layer; a language is configured here by id.
//
// Dart differences: TypeScript string unions become plain nullable fields and
// every TypeScript `RegExp` value (`wordPattern`, `indentationRules`,
// `onEnterRules`, `autoClosingPairs[].beforeText`, `folding.markers`) is
// carried as source text plus the JavaScript flag string (`...Flags`) so a
// config can be declared const and compiled lazily by the consumer with the
// shared [compileLanguageRegex] / [languageRegexHasMatch] helpers.

import 'electric_character.dart'
    show BracketElectricCharacterSupport, RichEditBrackets;
import 'language_features.dart' show MonacoDisposable;

class BlockCommentConfig {
  const BlockCommentConfig({required this.start, required this.end});

  final String start;
  final String end;
}

/// Upstream `CommentRule`
/// (`common/languages/languageConfiguration.ts:26-40`, VS Code 1.148.0).
///
/// Upstream `lineComment` is `string | LineCommentConfig | null`, where
/// `LineCommentConfig` is `{ comment: string; noIndent?: boolean }`
/// (`languageConfiguration.ts:14-24`). The port keeps the token in the plain
/// [lineComment] string and carries the optional `noIndent` flag next to it
/// as [lineCommentNoIndent] (default `false`, upstream "Defaults to false"),
/// so every existing `CommentRule(lineComment: ...)` call site stays a const
/// string-form declaration. The JSON object form `{comment, noIndent}` is
/// parsed into these two fields by
/// `MonacoLanguageConfiguration.fromJson` (`standalone/monaco.dart`).
///
/// Upstream's registry flattens both forms into `ICommentsConfiguration`
/// (`languageConfigurationRegistry.ts:28-33`):
/// `lineCommentToken` / `lineCommentNoIndent`
/// (`_handleComments`, `languageConfigurationRegistry.ts:452-478`).
/// Consumers in the port: `LineCommentCommand._analyzeLines`
/// (`contrib/comment/browser/lineCommentCommand.ts:115-190`) reads
/// [lineCommentNoIndent] to place the token in the first column; snippet
/// `LINE_COMMENT` (`snippetVariables.ts:261`) and section headers only read
/// the token.
class CommentRule {
  const CommentRule({
    this.lineComment,
    this.lineCommentNoIndent = false,
    this.blockComment,
  });

  /// Upstream `ICommentsConfiguration.lineCommentToken` (the string form, or
  /// `LineCommentConfig.comment` in the object form).
  final String? lineComment;

  /// Upstream `ICommentsConfiguration.lineCommentNoIndent`:
  /// `LineCommentConfig.noIndent ?? false` — "Whether the comment token should
  /// not be indented and placed at the first column" (`languageConfiguration.ts:20-24`).
  /// Only meaningful when [lineComment] is non-null; the string form has no
  /// `noIndent` and keeps the default `false`.
  final bool lineCommentNoIndent;

  final BlockCommentConfig? blockComment;
}

class CharacterPair {
  const CharacterPair(
    this.open,
    this.close, {
    this.notIn,
    this.beforeText,
    this.beforeTextFlags = '',
  });

  final String open;
  final String close;

  /// Upstream `IAutoClosingPairConditional.notIn`
  /// (`normal/languages/languageConfiguration.ts:190-196`): the token types
  /// (`string`, `comment`) where this auto-closing pair must not apply.
  ///
  /// Only meaningful for entries of `LanguageConfiguration.autoClosingPairs`;
  /// `null` means the configuration did not declare it. The port's
  /// auto-closing helpers do not consult this field yet (the token guards in
  /// `CursorTypeOperations.shouldAutoClosePair` are a tracked gap), but the
  /// registered configuration preserves the JSON value so a later token-gate
  /// implementation can read it from the resolved configuration.
  final List<String>? notIn;

  /// Upstream `IAutoClosingPairConditional.beforeText`
  /// (`normal/languages/languageConfiguration.ts:197-198`): regex source that
  /// must match the text before the cursor for this auto-closing pair to
  /// apply. `null` when the configuration did not declare it. Consulted by
  /// `matchesBeforeText` in `auto_closing.dart` for both the
  /// `_findAutoClosingPairOpen` candidate scan and `shouldAutoClosePair`.
  final String? beforeText;

  /// JavaScript `RegExp.prototype.flags` string for [beforeText] (default
  /// `''`, a non-stateful case-sensitive regex). `matchesBeforeText` in
  /// `auto_closing.dart` compiles the source with these flags (`i`/`m`/`s`/`u`/
  /// `v`; sticky `y` requires the match at index 0; `g`/`d` have no effect on
  /// a single test).
  final String beforeTextFlags;
}

/// Upstream `IDocComment` (`languageConfiguration.ts:194-203`): the legacy
/// doc-comment pair carried by `__electricCharacterSupport.docComment`
/// (e.g. `open: '/**'`, `close: ' * /'`).
class DocComment {
  const DocComment({required this.open, this.close});

  /// The string that starts a doc comment (e.g. `/**`).
  final String open;

  /// The string that appears on the last line and closes the doc comment
  /// (e.g. ` * /`); `null` when the configuration omitted it. Upstream
  /// pushes the auto-closing pair with `close || ''`
  /// (`characterPair.ts:30`), so an omitted close becomes the empty string
  /// there (see [LanguageConfiguration.effectiveAutoClosingPairs]).
  final String? close;
}

/// Upstream `LanguageConfiguration.__electricCharacterSupport`
/// (`languageConfiguration.ts:101-107`): the **deprecated** field whose
/// only member is [docComment].
///
/// Upstream composes the whole object per language registration
/// (`entry.__electricCharacterSupport || result.__electricCharacterSupport`,
/// `languageConfigurationRegistry.ts:268`), so a higher-priority
/// registration that omits the field keeps the lower one's object and one
/// that declares it replaces it wholesale. It is consumed by
/// [LanguageConfiguration.effectiveAutoClosingPairs], which mirrors
/// `CharacterPairSupport` pushing the doc-comment pair
/// (`characterPair.ts:27-31`), and by the electric-character typing
/// interceptor through the `brackets` it is registered alongside
/// (`electric_character.dart`).
class ElectricCharacterSupport {
  const ElectricCharacterSupport({this.docComment});

  /// Upstream `__electricCharacterSupport.docComment`; null means the
  /// configuration declared the object without a doc comment, which
  /// upstream treats the same as absent for auto-closing (the pair is only
  /// pushed when `docComment` is truthy, `characterPair.ts:27`).
  final DocComment? docComment;
}

class IndentationRules {
  const IndentationRules({
    required this.increaseIndentPattern,
    required this.decreaseIndentPattern,
    this.indentNextLinePattern,
    this.unIndentedLinePattern,
    this.increaseIndentFlags = '',
    this.decreaseIndentFlags = '',
    this.indentNextLineFlags = '',
    this.unIndentedLineFlags = '',
  });

  final String increaseIndentPattern;
  final String decreaseIndentPattern;

  /// Upstream `IndentationRule.indentNextLinePattern`: if a line matches, only
  /// the next line is indented once.
  final String? indentNextLinePattern;

  /// Upstream `IndentationRule.unIndentedLinePattern`: matching lines keep
  /// their indentation and are skipped when looking for the inherited indent.
  final String? unIndentedLinePattern;

  /// JavaScript `RegExp.prototype.flags` strings for the four patterns
  /// (upstream `IndentationRule` fields are `RegExp`s). Read by the
  /// indentation consumers: `IndentRulesSupport`,
  /// `MoveLinesIndentSupport._should*` and the controller's
  /// `_matchesPattern` calls.
  final String increaseIndentFlags;
  final String decreaseIndentFlags;
  final String indentNextLineFlags;
  final String unIndentedLineFlags;
}

class OnEnterRule {
  const OnEnterRule({
    required this.afterPattern,
    required this.beforePattern,
    required this.action,
    this.previousLineText,
    this.appendText,
    this.removeText,
    this.afterPatternFlags = '',
    this.beforePatternFlags = '',
    this.previousLineFlags = '',
  });

  /// Regex matched against the text on the current line before the caret
  /// (upstream `OnEnterRule.beforeText`).
  final String afterPattern;

  /// Regex matched against the text on the current line after the caret
  /// (upstream `OnEnterRule.afterText`). Empty means "always matches".
  final String beforePattern;

  /// Upstream `OnEnterRule.previousLineText`: regex matched against the
  /// previous line's content.
  final String? previousLineText;

  /// JavaScript `RegExp.prototype.flags` strings for [afterPattern]
  /// (upstream `beforeText`), [beforePattern] (upstream `afterText`) and
  /// [previousLineText]. Read by `MoveLinesIndentSupport.onEnterSupport` and
  /// the controller's `_getEnterAction`.
  final String afterPatternFlags;
  final String beforePatternFlags;
  final String previousLineFlags;

  /// Upstream `EnterAction.appendText`: text appended after the new line's
  /// indentation.
  final String? appendText;

  /// Upstream `EnterAction.removeText`: number of characters removed from the
  /// new line's indentation.
  final int? removeText;

  final OnEnterAction action;
}

enum OnEnterAction {
  indent,
  outdent,
  indentOutdent,
  none,
}

/// `FoldingMarkers` (`languageConfiguration.ts:117-120` in the pinned VS Code
/// tree): `{ start: RegExp; end: RegExp }`. Both must start with `^` for
/// efficient line-by-line matching.
///
/// Dart has no regex literal, so the port carries the regex **source** plus
/// the JavaScript flag string separately (`startFlags` / `endFlags`). The
/// flags follow the JS `RegExp.prototype.flags` vocabulary — `d`, `g`, `i`,
/// `m`, `s`, `u`, `v`, `y` — and are mapped onto Dart's `RegExp` options by
/// the folding scanner ([computeIndentRanges] in `folding_range.dart`):
/// `i`/`m`/`s`/`u` directly, `v` as Unicode, `y` emulated by requiring the
/// match at index 0, and `g`/`d` (which only affect `lastIndex` bookkeeping /
/// match indices) are validated but do not change a single per-line match.
/// Upstream compares `start.flags === end.flags`; the port normalises both
/// flag strings to the canonical JS order before that comparison, exactly
/// like the JS `.flags` getter. An unknown or duplicated flag is rejected
/// with a [FormatException] (JS throws a SyntaxError while compiling).
class FoldingMarkers {
  const FoldingMarkers({
    required this.start,
    required this.end,
    this.startFlags = '',
    this.endFlags = '',
  });

  /// Regex source matched against the line to open a region.
  final String start;

  /// Regex source matched against the line to close a region.
  final String end;

  /// JS flags for [start] (default `''`, a non-stateful global-less regex).
  final String startFlags;

  /// JS flags for [end].
  final String endFlags;

  /// Upstream `markers.start.flags === markers.end.flags`: the JS `.flags`
  /// getter returns the flags in canonical (`dgimsuvy`) order, so `/x/ig` and
  /// `/x/gi` compare equal and share the combined alternation pattern. The
  /// scanner normalises the same way before choosing its regex branch.
  bool get hasSameFlags =>
      _canonicalMarkerFlags(startFlags) == _canonicalMarkerFlags(endFlags);

  /// A copy with the flag strings replaced.
  FoldingMarkers copyWith({
    String? start,
    String? end,
    String? startFlags,
    String? endFlags,
  }) => FoldingMarkers(
    start: start ?? this.start,
    end: end ?? this.end,
    startFlags: startFlags ?? this.startFlags,
    endFlags: endFlags ?? this.endFlags,
  );
}

/// `FoldingRules` (`languageConfiguration.ts`): language-specific folding
/// rules — the off-side rule (empty lines belong to the next block) and
/// region markers.
class FoldingRules {
  const FoldingRules({
    this.offSide = false,
    this.markers,
  });

  /// `offSide` (`languageConfiguration.ts`): when true, blocks in this
  /// language are expressed by their indentation and empty lines belong to
  /// the next block (the off-side rule). When false (default), empty lines
  /// belong to the previous block.
  final bool offSide;

  /// `markers`: the start/end regexes that open/close foldable regions.
  final FoldingMarkers? markers;
}

class LanguageConfiguration {
  const LanguageConfiguration({
    this.comments,
    List<CharacterPair>? brackets,
    List<CharacterPair>? colorizedBracketPairs,
    List<CharacterPair>? autoClosingPairs,
    this.surroundingPairs,
    this.indentationRules,
    List<OnEnterRule>? onEnterRules,
    this.wordPattern,
    this.wordPatternFlags = '',
    this.foldingRules,
    this.autoCloseBefore,
    this.electricCharacterSupport,
  })  : _configuredBrackets = brackets,
        _configuredColorizedBracketPairs = colorizedBracketPairs,
        _configuredAutoClosingPairs = autoClosingPairs,
        _configuredOnEnterRules = onEnterRules;

  final CommentRule? comments;

  /// The explicitly configured brackets, or `null` when the configuration did
  /// not declare any. Upstream `LanguageConfiguration.brackets` is optional
  /// (`languageConfiguration.ts`), and `combineLanguageConfigurations`
  /// (`languageConfigurationRegistry.ts:242-273`) treats an undefined field as
  /// "fall back to the lower-priority registration" while an explicit empty
  /// list is a defined value (`[]` is truthy in TypeScript). Keeping the raw
  /// value lets the registry compose registrations per field; [brackets] is
  /// the effective list consumers read.
  final List<CharacterPair>? _configuredBrackets;

  /// Upstream `LanguageConfiguration.brackets`: the registered pairs, or `[]`
  /// when the configuration did not declare brackets.
  List<CharacterPair> get brackets =>
      _configuredBrackets ?? const <CharacterPair>[];

  /// The raw `LanguageConfiguration.brackets` value without the `[]`
  /// fallback: `null` when the key was not declared (upstream `undefined`),
  /// and an empty list when `brackets: []` was explicitly declared.
  List<CharacterPair>? get declaredBrackets => _configuredBrackets;

  /// The explicitly configured `colorizedBracketPairs`, or `null` when the
  /// configuration did not declare the field (upstream
  /// `LanguageConfiguration.colorizedBracketPairs?: CharacterPair[]`,
  /// `languageConfiguration.ts:85`). Keeping the raw value distinguishes
  /// "not declared" from an explicit `[]`, which upstream treats as
  /// configured (`[]` is truthy in TypeScript) so [effectiveColorizedBracketPairs]
  /// stays empty instead of falling back to [brackets].
  final List<CharacterPair>? _configuredColorizedBracketPairs;

  /// Upstream `LanguageConfiguration.colorizedBracketPairs`: the declared
  /// subset, or `[]` when the configuration did not declare the field.
  List<CharacterPair> get colorizedBracketPairs =>
      _configuredColorizedBracketPairs ?? const <CharacterPair>[];

  /// The raw `LanguageConfiguration.colorizedBracketPairs` value without the
  /// `[]` fallback: `null` when the key was not declared (upstream
  /// `undefined`), and an empty list when `colorizedBracketPairs: []` was
  /// explicitly declared.
  List<CharacterPair>? get declaredColorizedBracketPairs =>
      _configuredColorizedBracketPairs;

  /// The subset of [brackets] (plus explicitly declared extra pairs) that is
  /// colorized by nesting level — 1:1 of upstream
  /// `LanguageBracketsConfiguration`'s colorized-pair resolution
  /// (`languageBracketsConfiguration.ts:51-57`):
  ///
  ///  * declared → `filterValidBrackets(config.colorizedBracketPairs)` (`:52`,
  ///    empty open/close dropped per `:103-105`), used verbatim — pairs that
  ///    are not part of `brackets` are still recognized (`:62-64` treats
  ///    colorized pairs as brackets);
  ///  * absent → `bracketPairs` (the filtered `brackets`) minus `<`...`>`
  ///    (`:53-57`): many languages list `<`/`>` as a bracket pair while also
  ///    using it as a comparison operator, so it is only colorized when
  ///    explicitly configured (microsoft/vscode#132476).
  List<CharacterPair> get effectiveColorizedBracketPairs {
    final List<CharacterPair>? declared = _configuredColorizedBracketPairs;
    if (declared != null) {
      return _filterValidBracketPairs(declared);
    }
    return <CharacterPair>[
      for (final CharacterPair pair in _filterValidBracketPairs(brackets))
        if (!(pair.open == '<' && pair.close == '>')) pair,
    ];
  }

  /// Every pair the bracket-pair structure recognizes for this configuration:
  /// the filtered [brackets] plus, when `colorizedBracketPairs` is declared,
  /// the declared subset appended in declaration order (deduplicated).
  ///
  /// Upstream builds one `LanguageBracketsConfiguration` where colorized
  /// pairs are inserted into the same opening/closing maps as `brackets`
  /// ("Treat colorized brackets as brackets", `languageBracketsConfiguration.ts:50,58-65`),
  /// so the bracket regexp — and with it the bracket-pair tree that feeds
  /// `getBracketPairsInRange` (guides), `getBracketsInRange` (colorizer
  /// decorations) and `matchBracket` — sees both sets. With the field absent
  /// the colorized fallback is a subset of `brackets`, so the union is just
  /// `brackets` (parity with today's port).
  List<CharacterPair> get recognizedBracketPairs {
    final List<CharacterPair> result =
        List<CharacterPair>.of(_filterValidBracketPairs(brackets));
    final List<CharacterPair>? declared = _configuredColorizedBracketPairs;
    if (declared == null) return result;
    for (final CharacterPair pair in _filterValidBracketPairs(declared)) {
      final bool present = result.any(
        (CharacterPair known) =>
            known.open == pair.open && known.close == pair.close,
      );
      if (!present) result.add(pair);
    }
    return result;
  }

  /// Upstream truthiness of
  /// `underlyingConfig.brackets || underlyingConfig.indentationRules ||
  /// underlyingConfig.onEnterRules` (`languageConfigurationRegistry.ts:373-378`),
  /// which decides whether `ResolvedLanguageConfiguration._onEnterSupport` is
  /// constructed at all.
  ///
  /// In JavaScript an empty list `[]` is truthy, so an explicit `brackets: []`
  /// or `onEnterRules: []` still produces `_onEnterSupport`; only `null`
  /// (`undefined` / absent) counts as not declared.
  bool get hasOnEnterSupportSource =>
      _configuredBrackets != null ||
      indentationRules != null ||
      _configuredOnEnterRules != null;

  /// `foldingRules` (`languageConfiguration.ts`): the off-side rule and
  /// region markers for this language.
  final FoldingRules? foldingRules;

  /// The explicitly configured auto-closing pairs, or `null` when the language
  /// configuration did not declare any (upstream distinguishes "undefined"
  /// from an explicit empty list in `CharacterPairSupport`).
  final List<CharacterPair>? _configuredAutoClosingPairs;

  /// Explicitly configured auto-closing pairs (`const []` when none were given).
  List<CharacterPair> get autoClosingPairs =>
      _configuredAutoClosingPairs ?? const <CharacterPair>[];

  /// Upstream `LanguageConfiguration.surroundingPairs`; `null` means "not
  /// declared" and falls back to the effective auto-closing pairs, while an
  /// explicitly empty list stays empty (`config.surroundingPairs || ...` in
  /// `CharacterPairSupport`).
  final List<CharacterPair>? surroundingPairs;

  /// The explicitly configured on-enter rules, or `null` when the
  /// configuration did not declare any. Upstream
  /// `combineLanguageConfigurations` uses `entry.onEnterRules ||
  /// result.onEnterRules` (`languageConfigurationRegistry.ts:262`), so
  /// [onEnterRules] exposes the effective value and this raw value lets
  /// composition fall back for an undeclared field and let an explicit empty
  /// list override a lower registration.
  final List<OnEnterRule>? _configuredOnEnterRules;

  /// Upstream `LanguageConfiguration.onEnterRules`: the registered rules, or
  /// `[]` when the configuration did not declare any.
  List<OnEnterRule> get onEnterRules =>
      _configuredOnEnterRules ?? const <OnEnterRule>[];

  /// Upstream `CharacterPairSupport.getAutoClosingPairs()`
  /// (`characterPair.ts:14-32`): the explicitly configured list, else pairs
  /// derived from [brackets] (the `else if (config.brackets)` branch), else
  /// empty — then, when `__electricCharacterSupport.docComment` is
  /// declared, the legacy doc-comment pair is pushed at the end with
  /// `close: docComment.close || ''` (`characterPair.ts:27-31`).
  ///
  /// Without a `docComment` this returns the same list object as before the
  /// field was modeled, so an absent `__electricCharacterSupport` is a
  /// no-op for every consumer (auto-closing, surround, the input bridge).
  List<CharacterPair> get effectiveAutoClosingPairs {
    final List<CharacterPair>? configured = _configuredAutoClosingPairs;
    final List<CharacterPair> base;
    if (configured != null) {
      base = configured;
    } else if (brackets.isNotEmpty) {
      base = brackets;
    } else {
      base = const <CharacterPair>[];
    }
    final DocComment? docComment = electricCharacterSupport?.docComment;
    if (docComment == null) return base;
    // `IDocComment` is legacy, only partially supported: `close` may be
    // missing and becomes '' (`characterPair.ts:28-30`).
    return <CharacterPair>[
      ...base,
      CharacterPair(docComment.open, docComment.close ?? ''),
    ];
  }

  /// Upstream `CharacterPairSupport.getSurroundingPairs()`:
  /// `surroundingPairs ?? effectiveAutoClosingPairs` (an explicit empty
  /// surrounding-pairs list is kept, unlike the previous Dart fallback).
  List<CharacterPair> get effectiveSurroundingPairs =>
      surroundingPairs ?? effectiveAutoClosingPairs;
  final IndentationRules? indentationRules;
  final String? wordPattern;

  /// JavaScript `RegExp.prototype.flags` string for [wordPattern] (default
  /// `''`). Follows the same conventions as `FoldingMarkers.startFlags`:
  /// `i`/`m`/`s`/`u`/`v` map onto Dart's `RegExp` options, `g`/`d` are
  /// accepted and only affect stateful iteration / match indices, and `y` is
  /// sticky. Word-definition consumers additionally apply upstream
  /// `ensureValidWordDefinition` (a non-global pattern is recompiled with `g`
  /// plus `i`/`m`/`u`, dropping `s`/`d`/`v`/`y`).
  final String wordPatternFlags;

  /// Upstream `LanguageConfiguration.autoCloseBefore`
  /// (`languageConfiguration.ts:97-104`): the characters that must follow the
  /// cursor for `autoClosingBrackets`/`autoClosingQuotes:
  /// 'languageDefined'` to insert a pair. `null` means the configuration did
  /// not declare it (upstream falls back to the built-in per-pair default
  /// sets).
  ///
  /// Added in wave126 so `monaco.languages.setLanguageConfiguration` can
  /// round-trip the upstream field. The port's auto-closing helper
  /// (`language/auto_closing.dart`) still uses the built-in default sets and
  /// does not read this value yet; that consumer wiring is a tracked gap.
  final String? autoCloseBefore;

  /// Upstream `LanguageConfiguration.__electricCharacterSupport`
  /// (`languageConfiguration.ts:101-107`): the deprecated field, `null`
  /// when the configuration did not declare it (upstream `undefined`).
  ///
  /// Composition replaces it as a whole
  /// (`languageConfigurationRegistry.ts:268`); [effectiveAutoClosingPairs]
  /// consumes `docComment`, and `electric_character.dart` consumes the
  /// `brackets` a language registers alongside it to build
  /// `BracketElectricCharacterSupport` (upstream
  /// `ResolvedLanguageConfiguration.electricCharacter`,
  /// `languageConfigurationRegistry.ts:414-419`).
  final ElectricCharacterSupport? electricCharacterSupport;
}

/// 1:1: `LanguageConfigurationChangeEvent`
/// (`common/languages/languageConfigurationRegistry.ts:292-294`): names the
/// language whose configuration was registered or whose registration was
/// disposed.
class LanguageConfigurationChangeEvent {
  const LanguageConfigurationChangeEvent(this.languageId);

  /// The language id the change applies to.
  final String languageId;

  @override
  String toString() => 'LanguageConfigurationChangeEvent($languageId)';
}

/// One `register` call. Kept as an object so a registration disposable can
/// remove exactly the entry it created, even when two registrations carry the
/// same configuration instance.
class _RegisteredLanguageConfiguration {
  _RegisteredLanguageConfiguration(this.configuration, this.priority, this.order);

  final LanguageConfiguration configuration;

  /// Upstream `LanguageConfigurationContribution.priority`
  /// (`languageConfigurationRegistry.ts:275-280`): a higher number wins.
  final int priority;

  /// Registration order. `LanguageConfigurationContribution.cmp` (`:282-289`)
  /// breaks equal priorities by order, with the later registration last, so
  /// later registrations win ties per field.
  final int order;
}

/// Mutable registry of language configurations (`languageId -> registrations`).
///
/// Mirrors `LanguageConfigurationRegistry`
/// (`common/languages/languageConfigurationRegistry.ts:296-349`) including
/// composition, resolved-configuration caching and change notification:
///
/// ```ts
/// public readonly onDidChange: Event<LanguageConfigurationChangeEvent>
///   = this._onDidChange.event;
/// public register(languageId, configuration, priority = 0): IDisposable {
///   const entries = this._entries.get(languageId) ?? new ComposedLanguageConfiguration(languageId);
///   const disposable = entries.register(configuration, priority);
///   this._onDidChange.fire(new LanguageConfigurationChangeEvent(languageId));
///   return markAsSingleton(toDisposable(() => {
///     disposable.dispose();
///     this._onDidChange.fire(new LanguageConfigurationChangeEvent(languageId));
///   }));
/// }
/// public getLanguageConfiguration(languageId): ResolvedLanguageConfiguration | null {
///   return this._entries.get(languageId)?.getResolvedConfiguration() || null;
/// }
/// ```
///
/// [register] therefore returns a [MonacoDisposable] (the port's
/// `IDisposable`), fires [onDidChange] when the registration is added and
/// again when that registration is disposed (`:337,339-342`), even when the
/// resolved values do not change.
///
/// Several registrations for one language are composed per field by priority,
/// then registration order (`ComposedLanguageConfiguration`, `:187-240`;
/// `combineLanguageConfigurations`, `:242-273`): higher priority wins, equal
/// priorities let the later registration win, and an undefined field of the
/// higher entry falls back to the lower entry (`entry.field || result.field`).
/// An explicit empty list is a defined value and overrides a lower list
/// because `[]` is truthy in TypeScript. The resolved composition is cached
/// per language until the next registration or disposal (`_resolved`,
/// `:190,208,213,220-231`). A single live registration is returned as the
/// same object; when the highest-priority/order registration defines every
/// field any lower registration declares it is returned as-is; otherwise a
/// new [LanguageConfiguration] carries the merged fields.
class LanguageConfigurationRegistry {
  LanguageConfigurationRegistry();

  final Map<String, List<_RegisteredLanguageConfiguration>> _configurations =
      <String, List<_RegisteredLanguageConfiguration>>{};

  /// Resolved compositions, cached until a registration for the language is
  /// added or removed (`ComposedLanguageConfiguration._resolved`,
  /// `languageConfigurationRegistry.ts:190,208,213,220-231`).
  final Map<String, LanguageConfiguration> _resolvedConfigurations =
      <String, LanguageConfiguration>{};

  int _nextOrder = 0;

  final List<void Function(LanguageConfigurationChangeEvent)>
      _changeListeners = <void Function(LanguageConfigurationChangeEvent)>[];

  /// The composed configuration currently in effect for [languageId] — the
  /// fields of every live registration merged by priority, then registration
  /// order — or null when the language has no live registration.
  ///
  /// Equivalent to upstream `getLanguageConfiguration(languageId)` minus the
  /// `ResolvedLanguageConfiguration` wrapper
  /// (`languageConfigurationRegistry.ts:345-348`). The result is cached until
  /// a registration for this language changes (`:220-231`).
  LanguageConfiguration? get(String languageId) {
    final List<_RegisteredLanguageConfiguration>? entries =
        _configurations[languageId];
    if (entries == null || entries.isEmpty) return null;
    final LanguageConfiguration? cached =
        _resolvedConfigurations[languageId];
    if (cached != null) return cached;
    final List<_RegisteredLanguageConfiguration> ordered =
        List<_RegisteredLanguageConfiguration>.of(entries)
          ..sort(_compareRegistrations);
    final LanguageConfiguration resolved;
    if (ordered.length == 1) {
      resolved = ordered.first.configuration;
    } else if (_shadowsLowerRegistrations(
      ordered.last.configuration,
      ordered.take(ordered.length - 1).map(
            (_RegisteredLanguageConfiguration entry) => entry.configuration,
          ),
    )) {
      // The highest-priority/order registration defines every field any lower
      // registration defines, so the composed result has exactly its fields.
      // Returning it as-is keeps the composed values upstream produces while
      // preserving object identity for callers that register one replacement
      // configuration for an existing language.
      resolved = ordered.last.configuration;
    } else {
      resolved = _combineLanguageConfigurations(<LanguageConfiguration>[
            for (final _RegisteredLanguageConfiguration entry in ordered)
              entry.configuration,
          ]);
    }
    _resolvedConfigurations[languageId] = resolved;
    return resolved;
  }

  /// Upstream name for [get] (`languageConfigurationRegistry.ts:345`). The
  /// port keeps [get] for its existing call sites; the service layer uses
  /// this accessor.
  LanguageConfiguration? getLanguageConfiguration(String languageId) =>
      get(languageId);

  static int _compareRegistrations(
      _RegisteredLanguageConfiguration a, _RegisteredLanguageConfiguration b) {
    final int byPriority = a.priority.compareTo(b.priority);
    if (byPriority != 0) return byPriority;
    return a.order.compareTo(b.order);
  }

  /// Registers [configuration] for [languageId] and fires [onDidChange]
  /// (`languageConfigurationRegistry.ts:329-343`).
  ///
  /// [priority] follows upstream `register(languageId, configuration,
  /// priority = 0)`: use a higher number for higher priority. A later
  /// registration at the same priority wins per field while both exist.
  /// Disposing the returned [MonacoDisposable] removes only this registration,
  /// drops the cached composition and fires [onDidChange] like upstream's
  /// registration disposable (`:339-342`); disposing it twice is a no-op.
  /// When the last registration for a language is disposed, [get] returns
  /// null and the id disappears from [languageIds] again.
  MonacoDisposable register(
      String languageId, LanguageConfiguration configuration,
      [int priority = 0]) {
    final _RegisteredLanguageConfiguration entry =
        _RegisteredLanguageConfiguration(configuration, priority, _nextOrder++);
    final List<_RegisteredLanguageConfiguration> entries =
        _configurations.putIfAbsent(
            languageId, () => <_RegisteredLanguageConfiguration>[]);
    entries.add(entry);
    _resolvedConfigurations.remove(languageId);
    _notify(languageId);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      final List<_RegisteredLanguageConfiguration>? entries =
          _configurations[languageId];
      if (entries == null || !entries.remove(entry)) return;
      if (entries.isEmpty) _configurations.remove(languageId);
      _resolvedConfigurations.remove(languageId);
      _notify(languageId);
    };
  }

  /// Registers [listener] for configuration changes; the returned disposable
  /// removes only that listener.
  ///
  /// Upstream exposes `onDidChange: Event<LanguageConfigurationChangeEvent>`;
  /// the port's callback-list-plus-disposable shape follows
  /// `LanguageFeatureRegistry.onDidChange` (`language_features.dart`).
  MonacoDisposable onDidChange(
      void Function(LanguageConfigurationChangeEvent event) listener) {
    _changeListeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _changeListeners.remove(listener);
    };
  }

  /// Whether any [onDidChange] listener is attached.
  bool get hasChangeListeners => _changeListeners.isNotEmpty;

  Iterable<String> get languageIds => _configurations.keys;

  void _notify(String languageId) {
    if (_changeListeners.isEmpty) return;
    // A listener may register/dispose registrations or unsubscribe while being
    // notified; work on a snapshot so every listener registered at
    // notification time sees this event exactly once.
    final LanguageConfigurationChangeEvent event =
        LanguageConfigurationChangeEvent(languageId);
    for (final void Function(LanguageConfigurationChangeEvent) listener
        in List<void Function(LanguageConfigurationChangeEvent)>.of(
            _changeListeners)) {
      listener(event);
    }
  }
}

/// 1:1: `combineLanguageConfigurations`
/// (`languageConfigurationRegistry.ts:242-273`), restricted to the fields the
/// port's [LanguageConfiguration] models (`comments`, `brackets`,
/// `colorizedBracketPairs`, `wordPattern`, `indentationRules`, `onEnterRules`,
/// `autoClosingPairs`, `surroundingPairs`, `foldingRules`, `autoCloseBefore`).
///
/// [configurations] are passed in ascending priority/registration order, so
/// each later defined field replaces the earlier one; `null` means "not
/// declared" and keeps the earlier value. Each field is replaced as a whole
/// (upstream `entry.comments || result.comments`): a higher-priority
/// [CommentRule] does not merge its `lineComment` (or its
/// `lineCommentNoIndent`) with a lower-priority `blockComment`. Lists compare
/// by presence, not length: an explicit `[]` overrides a lower list because
/// `[]` is truthy upstream.
LanguageConfiguration _combineLanguageConfigurations(
    List<LanguageConfiguration> configurations) {
  CommentRule? comments;
  List<CharacterPair>? brackets;
  List<CharacterPair>? colorizedBracketPairs;
  String? wordPattern;
  String wordPatternFlags = '';
  IndentationRules? indentationRules;
  List<OnEnterRule>? onEnterRules;
  List<CharacterPair>? autoClosingPairs;
  List<CharacterPair>? surroundingPairs;
  FoldingRules? foldingRules;
  String? autoCloseBefore;
  ElectricCharacterSupport? electricCharacterSupport;
  for (final LanguageConfiguration configuration in configurations) {
    comments = configuration.comments ?? comments;
    brackets = configuration._configuredBrackets ?? brackets;
    // Upstream `entry.colorizedBracketPairs || result.colorizedBracketPairs`
    // (`languageConfigurationRegistry.ts:267`): a later defined field
    // replaces the earlier one as a whole, and an explicit `[]` (truthy)
    // overrides a lower registration.
    colorizedBracketPairs =
        configuration._configuredColorizedBracketPairs ?? colorizedBracketPairs;
    // Upstream replaces the whole `wordPattern` regex (`entry.wordPattern ||
    // result.wordPattern`), so the flags travel with the winning source; a
    // higher entry declaring a flag-less pattern must not inherit lower flags.
    if (configuration.wordPattern != null) {
      wordPattern = configuration.wordPattern;
      wordPatternFlags = configuration.wordPatternFlags;
    }
    indentationRules = configuration.indentationRules ?? indentationRules;
    onEnterRules = configuration._configuredOnEnterRules ?? onEnterRules;
    autoClosingPairs =
        configuration._configuredAutoClosingPairs ?? autoClosingPairs;
    surroundingPairs = configuration.surroundingPairs ?? surroundingPairs;
    foldingRules = configuration.foldingRules ?? foldingRules;
    autoCloseBefore = configuration.autoCloseBefore ?? autoCloseBefore;
    // Upstream `entry.__electricCharacterSupport ||
    // result.__electricCharacterSupport` (`languageConfigurationRegistry.ts:
    // 268`): a later defined field replaces the whole object (there is no
    // per-member merge of `docComment`).
    electricCharacterSupport =
        configuration.electricCharacterSupport ?? electricCharacterSupport;
  }
  return LanguageConfiguration(
    comments: comments,
    brackets: brackets,
    colorizedBracketPairs: colorizedBracketPairs,
    autoClosingPairs: autoClosingPairs,
    surroundingPairs: surroundingPairs,
    indentationRules: indentationRules,
    onEnterRules: onEnterRules,
    wordPattern: wordPattern,
    wordPatternFlags: wordPatternFlags,
    foldingRules: foldingRules,
    autoCloseBefore: autoCloseBefore,
    electricCharacterSupport: electricCharacterSupport,
  );
}

/// Whether [winner] defines every raw field declared by any [lower]
/// registration. When true, combining `[lower..., winner]` can only produce
/// [winner]'s field values, so the registry can return [winner] itself
/// instead of a fresh composed object.
bool _shadowsLowerRegistrations(
  LanguageConfiguration winner,
  Iterable<LanguageConfiguration> lower,
) {
  for (final LanguageConfiguration configuration in lower) {
    if (configuration.comments != null && winner.comments == null) return false;
    if (configuration._configuredBrackets != null &&
        winner._configuredBrackets == null) {
      return false;
    }
    if (configuration._configuredColorizedBracketPairs != null &&
        winner._configuredColorizedBracketPairs == null) {
      return false;
    }
    if (configuration.wordPattern != null && winner.wordPattern == null) {
      return false;
    }
    if (configuration.indentationRules != null &&
        winner.indentationRules == null) {
      return false;
    }
    if (configuration._configuredOnEnterRules != null &&
        winner._configuredOnEnterRules == null) {
      return false;
    }
    if (configuration._configuredAutoClosingPairs != null &&
        winner._configuredAutoClosingPairs == null) {
      return false;
    }
    if (configuration.surroundingPairs != null &&
        winner.surroundingPairs == null) {
      return false;
    }
    if (configuration.foldingRules != null && winner.foldingRules == null) {
      return false;
    }
    if (configuration.autoCloseBefore != null &&
        winner.autoCloseBefore == null) {
      return false;
    }
    if (configuration.electricCharacterSupport != null &&
        winner.electricCharacterSupport == null) {
      return false;
    }
  }
  return true;
}

/// 1:1: `LanguageConfigurationServiceChangeEvent`
/// (`languageConfigurationRegistry.ts:49-55`): the service-wide change event.
///
/// [languageId] is `null` for a global configuration change: one of the
/// customized language-configuration keys (`editor.language.brackets`,
/// `editor.language.colorizedBracketPairs`, `:146-149`) changed globally and
/// the resolved-configuration cache was cleared for every language
/// (`:90-92`). Otherwise it names the single language whose registration or
/// language-scoped override changed (`:94-99,103-106`).
class LanguageConfigurationServiceChangeEvent {
  const LanguageConfigurationServiceChangeEvent(this.languageId);

  /// The affected language id, or `null` when every language is affected.
  final String? languageId;

  /// 1:1: upstream `affects(languageId: string): boolean` (`:52-54`):
  /// `return !this.languageId ? true : this.languageId === languageId;`.
  ///
  /// A global event ([languageId] is null — or empty, which is falsy upstream)
  /// affects every language; otherwise only the named language is affected.
  bool affects(String languageId) {
    final String? changed = this.languageId;
    return changed == null || changed.isEmpty || changed == languageId;
  }

  @override
  String toString() => 'LanguageConfigurationServiceChangeEvent($languageId)';
}

/// Immutable resolved view of a language's composed configuration.
///
/// Contained subset of upstream `ResolvedLanguageConfiguration`
/// (`languageConfigurationRegistry.ts:351-478`): this layer exposes the
/// language id and the composed [underlyingConfig], plus the two bracket
/// supports the electric-character typing interceptor reads ([brackets] and
/// [electricCharacter], upstream `_brackets` / `_electricCharacter` at
/// `:405-419`). The other derived support objects upstream builds
/// (`comments` tokens, `characterPair`, `wordDefinition`,
/// `indentRulesSupport`, `foldingRules`, `bracketsNew`) are not re-wrapped
/// here; the port's existing [LanguageConfiguration] getters and editing
/// consumers already operate on the raw fields.
class ResolvedLanguageConfiguration {
  const ResolvedLanguageConfiguration(this.languageId, this.underlyingConfig);

  /// The language id this configuration was resolved for (the requested id
  /// for an unregistered language, `:135-137`).
  final String languageId;

  /// The composed configuration: registry registrations merged by priority
  /// (`:129-142`) plus customized `editor.language.brackets` /
  /// `editor.language.colorizedBracketPairs` overrides
  /// (`:140-141,151-164`).
  final LanguageConfiguration underlyingConfig;

  /// Whether upstream's `_onEnterSupport` is non-null
  /// (`languageConfigurationRegistry.ts:373-378`): `underlyingConfig`
  /// declares `brackets`, `indentationRules` or `onEnterRules` (JS truthiness,
  /// so `[]` counts as declared). When false, upstream
  /// `ResolvedLanguageConfiguration.onEnter` returns `null` (`:425-434`).
  bool get hasOnEnterSupport => underlyingConfig.hasOnEnterSupportSource;

  /// 1:1: `ResolvedLanguageConfiguration.brackets`
  /// (`languageConfigurationRegistry.ts:405-412`): `new RichEditBrackets(
  /// languageId, underlyingConfig.brackets)` when the configuration
  /// declares `brackets` (JS truthiness, so an explicit `[]` counts and
  /// builds an empty group list), else null.
  ///
  /// The port builds the value on demand instead of caching it in a
  /// `_brackets` field: this class has a `const` constructor, and the
  /// caching consumer upstream effectively has — one cursor configuration
  /// snapshot per editor — keeps its own instance in
  /// `controller/cursor_configuration.dart`.
  RichEditBrackets? get brackets =>
      underlyingConfig.declaredBrackets == null
          ? null
          : RichEditBrackets(languageId, underlyingConfig.brackets);

  /// 1:1: `ResolvedLanguageConfiguration.electricCharacter`
  /// (`languageConfigurationRegistry.ts:414-419`): `new
  /// BracketElectricCharacterSupport(this.brackets)`; `getElectricCharacters`
  /// and `onElectricCharacter` live in `electric_character.dart`.
  ///
  /// Built on demand like [brackets] (upstream caches it in
  /// `_electricCharacter`).
  BracketElectricCharacterSupport get electricCharacter =>
      BracketElectricCharacterSupport(brackets);
}

/// Service-wide language-configuration layer mirroring
/// `LanguageConfigurationService` (`languageConfigurationRegistry.ts:59-121`).
///
/// Upstream wraps a private [LanguageConfigurationRegistry], resolves and
/// caches one `ResolvedLanguageConfiguration` per language
/// (`configurations`, `:70,113-120`), and re-emits registry changes through
/// its own [onDidChange] after dropping the affected cache entry
/// (`:103-106`). A configuration change touching a global
/// language-configuration key clears the whole cache and fires an event with
/// `languageId: undefined` (`:80-101`).
///
/// The port has no `IConfigurationService` and no `ILanguageService` here, so
/// contained subsets of the two configuration keys and of language
/// registration are modeled explicitly (following the port's
/// `setMaxTokenizationLineLengthOverride` convention):
///
///  * [setGlobalBracketsOverride] replaces the effective value of upstream
///    `editor.language.brackets` (`:146-149`) for every language and fires the
///    global ([LanguageConfigurationServiceChangeEvent.languageId] null) event
///    after clearing the whole cache (`:90-92`).
///  * [setBracketsOverride] replaces the `"[languageId]"` override value of
///    `editor.language.brackets` (`getValue(..., {overrideIdentifier})`,
///    `:151-154`) and fires only that language's event when the language is
///    considered registered (`:94-99`). The predicate defaults to
///    [LanguageConfigurationRegistry.languageIds] and can be supplied with
///    [isRegisteredLanguageId].
  ///  * [setGlobalColorizedBracketPairsOverride] /
  ///    [setColorizedBracketPairsOverride] replace the effective value of
  ///    upstream `editor.language.colorizedBracketPairs` (`:148,156-162`:
  ///    `customizedLanguageConfigKeys` → `getCustomizedLanguageConfig` →
  ///    `validateBracketPairs`), and the merged value feeds the same resolved
  ///    configuration the brackets configuration reads (`:140-142`).
///
/// Note: the editor controller still subscribes to the raw registry; wiring it
/// to this service (and turning global events into `affects(languageId)`
/// filtering) is intentionally outside this layer.
class LanguageConfigurationService {
  LanguageConfigurationService({
    LanguageConfigurationRegistry? registry,
    this.isRegisteredLanguageId,
  }) : _registry = registry ?? LanguageConfigurationRegistry() {
    _registrySubscription = _registry.onDidChange(_handleRegistryChange);
  }

  final LanguageConfigurationRegistry _registry;

  /// Upstream's `ILanguageService.isRegisteredLanguageId` check used by the
  /// local configuration-change branch (`:95`). When `null`, a language counts
  /// as registered when the wrapped [registry] currently has an entry for it.
  final bool Function(String languageId)? isRegisteredLanguageId;

  /// The registry this service wraps: [register] delegates to it and every
  /// registry change invalidates this service's resolved-configuration cache.
  LanguageConfigurationRegistry get registry => _registry;

  final Map<String, ResolvedLanguageConfiguration> _configurations =
      <String, ResolvedLanguageConfiguration>{};

  final List<void Function(LanguageConfigurationServiceChangeEvent)>
      _serviceChangeListeners =
      <void Function(LanguageConfigurationServiceChangeEvent)>[];

  MonacoDisposable? _registrySubscription;

  bool _disposed = false;

  /// 1:1: upstream `onDidChangeEmitter.event` (`:64-68`), the service-wide
  /// change event. The port's callback-list-plus-disposable shape follows
  /// [LanguageConfigurationRegistry.onDidChange].
  ///
  /// Like a disposed VS Code `Emitter` (`base/common/event.ts`), subscribing
  /// after [dispose] returns an inert disposable and never fires.
  MonacoDisposable onDidChange(
      void Function(LanguageConfigurationServiceChangeEvent event) listener) {
    if (_disposed) return () {};
    _serviceChangeListeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _serviceChangeListeners.remove(listener);
    };
  }

  /// Whether any [onDidChange] listener is attached.
  bool get hasChangeListeners => _serviceChangeListeners.isNotEmpty;

  /// 1:1: upstream `register(languageId, configuration, priority?)`
  /// (`:109-111`), delegating to [registry] with the same priority semantics:
  /// higher priority wins, equal priorities let the later registration win,
  /// and fields compose per registration.
  MonacoDisposable register(
      String languageId, LanguageConfiguration configuration,
      [int priority = 0]) {
    return _registry.register(languageId, configuration, priority);
  }

  /// 1:1: upstream `getLanguageConfiguration(languageId)`
  /// (`:113-120`).
  ///
  /// Returns the cached [ResolvedLanguageConfiguration] when present; on a
  /// cache miss computes it from the registry's composed configuration plus
  /// the `editor.language.brackets` / `editor.language.colorizedBracketPairs`
  /// overrides (`computeConfig`, `:123-144`) and caches it. The same
  /// instance is returned — without consulting the
  /// registry again — until a change invalidates the cache: a registry change
  /// drops only that language's entry (`:103-106`), a language-scoped brackets
  /// override drops only that language's entry when it is registered
  /// (`:94-99`), and a global brackets override clears every entry
  /// (`:90-92`).
  ///
  /// An unregistered language resolves to an empty configuration
  /// (`:131-136` returns `new ResolvedLanguageConfiguration(languageId, {})`
  /// before applying customized settings), so global/per-language bracket
  /// overrides do not reach it. A language registered without a configuration
  /// (only possible via a supplied [isRegisteredLanguageId] predicate) gets an
  /// empty base configuration plus customized `brackets` /
  /// `colorizedBracketPairs` (`:137-143`). The
  /// port has no `ILanguageService`; by default "registered" means the
  /// wrapped registry has an entry for the id.
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) {
    final ResolvedLanguageConfiguration? cached =
        _configurations[languageId];
    if (cached != null) return cached;
    final LanguageConfiguration? registryConfig = _registry.get(languageId);
    final bool registered =
        registryConfig != null || _isRegistered(languageId);
    final List<CharacterPair>? bracketsOverride =
        bracketsOverrideFor(languageId);
    final List<CharacterPair>? colorizedOverride =
        colorizedBracketPairsOverrideFor(languageId);
    final LanguageConfiguration underlying;
    if (!registered) {
      // Upstream `:131-136`: early return with no customized settings.
      underlying = const LanguageConfiguration();
    } else if (registryConfig == null) {
      // Upstream `:137-143`: registered language without a configuration.
      underlying = LanguageConfiguration(
        brackets: bracketsOverride,
        colorizedBracketPairs: colorizedOverride,
      );
    } else if (bracketsOverride == null && colorizedOverride == null) {
      underlying = registryConfig;
    } else {
      // Upstream `:140-142`: `combineLanguageConfigurations([registryConfig,
      // customizedConfig])`; the customized `brackets` /
      // `colorizedBracketPairs` values replace the registered lists while
      // every other field comes from the registry.
      underlying = _combineLanguageConfigurations(<LanguageConfiguration>[
        registryConfig,
        LanguageConfiguration(
          brackets: bracketsOverride,
          colorizedBracketPairs: colorizedOverride,
        ),
      ]);
    }
    final ResolvedLanguageConfiguration resolved =
        ResolvedLanguageConfiguration(languageId, underlying);
    _configurations[languageId] = resolved;
    return resolved;
  }

  List<CharacterPair>? _globalBracketsOverride;

  final Map<String, List<CharacterPair>> _bracketsOverrides =
      <String, List<CharacterPair>>{};

  /// The global `editor.language.brackets` override currently in effect, or
  /// `null` when the setting is unset.
  List<CharacterPair>? get globalBracketsOverride => _globalBracketsOverride;

  /// The `editor.language.brackets` value resolved for [languageId]:
  /// upstream `getValue('editor.language.brackets', {overrideIdentifier:
  /// languageId})` (`languageConfigurationRegistry.ts:151-154`) — the
  /// language-scoped override when set, otherwise the global value, otherwise
  /// `null` (unset).
  List<CharacterPair>? bracketsOverrideFor(String languageId) =>
      _bracketsOverrides[languageId] ?? _globalBracketsOverride;

  List<CharacterPair>? _globalColorizedBracketPairsOverride;

  final Map<String, List<CharacterPair>> _colorizedBracketPairsOverrides =
      <String, List<CharacterPair>>{};

  /// The global `editor.language.colorizedBracketPairs` override currently in
  /// effect, or `null` when the setting is unset.
  List<CharacterPair>? get globalColorizedBracketPairsOverride =>
      _globalColorizedBracketPairsOverride;

  /// The `editor.language.colorizedBracketPairs` value resolved for
  /// [languageId]: upstream `getValue('editor.language.colorizedBracketPairs',
  /// {overrideIdentifier: languageId})` (`languageConfigurationRegistry.ts:156-160`,
  /// key from `customizedLanguageConfigKeys` `:148`) — the language-scoped
  /// override when set, otherwise the global value, otherwise `null` (unset).
  /// The merged value feeds the same resolved configuration the brackets
  /// configuration reads (`getCustomizedLanguageConfig` → `combineLanguageConfigurations`,
  /// `:140-142,162`).
  List<CharacterPair>? colorizedBracketPairsOverrideFor(String languageId) =>
      _colorizedBracketPairsOverrides[languageId] ??
      _globalColorizedBracketPairsOverride;

  /// Sets the global `editor.language.colorizedBracketPairs` override,
  /// mirroring upstream's `configurationService.onDidChangeConfiguration`
  /// global branch (`languageConfigurationRegistry.ts:80-92`): a change to
  /// either customized key clears every cached resolved configuration and
  /// fires one [LanguageConfigurationServiceChangeEvent] with a null language
  /// id. [pairs] is the already typed replacement list (the port's boundary
  /// for upstream's `validateBracketPairs`, `:166-176`, which drops malformed
  /// entries); `null` means the setting is unset. Same-value writes are
  /// no-ops.
  void setGlobalColorizedBracketPairsOverride(List<CharacterPair>? pairs) {
    if (_disposed) return;
    final List<CharacterPair>? normalized = _normalizePairs(pairs);
    if (_pairsEqual(_globalColorizedBracketPairsOverride, normalized)) return;
    _globalColorizedBracketPairsOverride = normalized;
    _configurations.clear();
    _fire(LanguageConfigurationServiceChangeEvent(null));
  }

  /// Sets the `"[languageId]"`-scoped `editor.language.colorizedBracketPairs`
  /// override (`languageConfigurationRegistry.ts:156-160` with
  /// `overrideIdentifier`), mirroring the local branch of the
  /// configuration-change handler (`:94-99`). `null` removes the local
  /// override so the language falls back to
  /// [globalColorizedBracketPairsOverride] or its registered value. A real
  /// change invalidates only this language's cached configuration and fires
  /// one event naming [languageId] — but only when [isRegisteredLanguageId]
  /// holds. Throws [ArgumentError] for an empty language id.
  void setColorizedBracketPairsOverride(
      String languageId, List<CharacterPair>? pairs) {
    if (_disposed) return;
    if (languageId.isEmpty) {
      throw ArgumentError.value(languageId, 'languageId', 'must not be empty');
    }
    final List<CharacterPair>? normalized = _normalizePairs(pairs);
    final List<CharacterPair>? previous =
        _colorizedBracketPairsOverrides[languageId];
    if (_pairsEqual(previous, normalized)) return;
    if (normalized == null) {
      _colorizedBracketPairsOverrides.remove(languageId);
    } else {
      _colorizedBracketPairsOverrides[languageId] = normalized;
    }
    if (_isRegistered(languageId)) {
      _configurations.remove(languageId);
      _fire(LanguageConfigurationServiceChangeEvent(languageId));
    }
  }

  /// Sets the global `editor.language.brackets` override, mirroring upstream's
  /// `configurationService.onDidChangeConfiguration` global branch
  /// (`:80-92`; key from `customizedLanguageConfigKeys`, `:146-149`).
  ///
  /// [pairs] is the already typed replacement list — the [CharacterPair]
  /// parameter is the port's boundary corresponding to upstream's
  /// `validateBracketPairs` (`:166-176`), which drops malformed JSON entries.
  /// `null` means the setting is unset. Passing the same value is a no-op:
  /// upstream's callback only runs when the configuration actually changed.
  /// A real change clears every cached resolved configuration and fires one
  /// [LanguageConfigurationServiceChangeEvent] with a null language id, so
  /// [LanguageConfigurationServiceChangeEvent.affects] is true for every
  /// language.
  void setGlobalBracketsOverride(List<CharacterPair>? pairs) {
    if (_disposed) return;
    final List<CharacterPair>? normalized = _normalizePairs(pairs);
    if (_pairsEqual(_globalBracketsOverride, normalized)) return;
    _globalBracketsOverride = normalized;
    _configurations.clear();
    _fire(LanguageConfigurationServiceChangeEvent(null));
  }

  /// Sets the `"[languageId]"`-scoped `editor.language.brackets` override,
  /// i.e. upstream `getValue('editor.language.brackets', {overrideIdentifier:
  /// languageId})` (`:151-154`), and mirrors the local branch of the
  /// configuration-change handler (`:94-99`).
  ///
  /// `null` removes the local override so the language falls back to
  /// [globalBracketsOverride] or its registered brackets. The override may be
  /// set before or without a registration and is applied on the next
  /// resolution. A real change invalidates only this language's cached
  /// configuration and fires one event naming [languageId] — but only when
  /// [isRegisteredLanguageId] holds (upstream:
  /// `languageService.isRegisteredLanguageId(languageId)`), because upstream
  /// drops the cache and fires inside that check. With the default predicate
  /// an unregistered language therefore keeps any cached resolution and emits
  /// nothing; pass a predicate backed by the real language registry to model
  /// upstream exactly.
  ///
  /// Throws [ArgumentError] for an empty language id.
  void setBracketsOverride(String languageId, List<CharacterPair>? pairs) {
    if (_disposed) return;
    if (languageId.isEmpty) {
      throw ArgumentError.value(languageId, 'languageId', 'must not be empty');
    }
    final List<CharacterPair>? normalized = _normalizePairs(pairs);
    final List<CharacterPair>? previous = _bracketsOverrides[languageId];
    if (_pairsEqual(previous, normalized)) return;
    if (normalized == null) {
      _bracketsOverrides.remove(languageId);
    } else {
      _bracketsOverrides[languageId] = normalized;
    }
    if (_isRegistered(languageId)) {
      _configurations.remove(languageId);
      _fire(LanguageConfigurationServiceChangeEvent(languageId));
    }
  }

  bool _isRegistered(String languageId) =>
      isRegisteredLanguageId?.call(languageId) ??
      _registry.languageIds.contains(languageId);

  void _handleRegistryChange(LanguageConfigurationChangeEvent event) {
    _configurations.remove(event.languageId);
    _fire(LanguageConfigurationServiceChangeEvent(event.languageId));
  }

  void _fire(LanguageConfigurationServiceChangeEvent event) {
    if (_disposed || _serviceChangeListeners.isEmpty) return;
    // A listener may register/dispose configurations, change overrides or
    // unsubscribe while being notified; work on a snapshot so every listener
    // registered at notification time sees this event exactly once.
    for (final void Function(LanguageConfigurationServiceChangeEvent) listener
        in List<void Function(LanguageConfigurationServiceChangeEvent)>.of(
            _serviceChangeListeners)) {
      listener(event);
    }
  }

  /// Disposes the registry subscription and the service's events — upstream
  /// registers both the configuration listener (`:80`) and the registry
  /// listener (`:103`) with `this._register`, and the emitter (`:64`) is
  /// disposed with the service.
  ///
  /// Idempotent. After disposal no further service events fire, existing
  /// listeners are dropped, [onDidChange] returns an inert disposable, and the
  /// override setters are no-ops. [register] still delegates to [registry] (the
  /// port's registry has no dispose lifecycle), but its changes no longer
  /// reach this service.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _registrySubscription?.call();
    _registrySubscription = null;
    _configurations.clear();
    _serviceChangeListeners.clear();
  }
}

List<CharacterPair>? _normalizePairs(List<CharacterPair>? pairs) =>
    pairs == null ? null : List<CharacterPair>.unmodifiable(pairs);

/// 1:1: `filterValidBrackets` (`languageBracketsConfiguration.ts:103-105`):
/// drops pairs whose open or close text is the empty string, which the
/// bracket maps/regexp could never match meaningfully.
List<CharacterPair> _filterValidBracketPairs(Iterable<CharacterPair> pairs) =>
    <CharacterPair>[
      for (final CharacterPair pair in pairs)
        if (pair.open.isNotEmpty && pair.close.isNotEmpty) pair,
    ];

bool _pairsEqual(List<CharacterPair>? a, List<CharacterPair>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].open != b[i].open || a[i].close != b[i].close) return false;
  }
  return true;
}

const LanguageConfiguration _dartConfiguration = LanguageConfiguration(
  comments: CommentRule(
    lineComment: '//',
    blockComment: BlockCommentConfig(start: '/*', end: '*/'),
  ),
  brackets: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  autoClosingPairs: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
    CharacterPair("'", "'"),
    CharacterPair('"', '"'),
  ],
  indentationRules: IndentationRules(
    increaseIndentPattern: r'^.*\{[^}]*$',
    decreaseIndentPattern: r'^\s*\}',
  ),
);

const LanguageConfiguration _jsonConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
  ],
  autoClosingPairs: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('"', '"'),
  ],
  // `extensions/json/language-configuration.json`.
  indentationRules: IndentationRules(
    increaseIndentPattern:
        r'({+(?=((\\.|[^"\\])*"(\\.|[^"\\])*")*[^"}]*)$)|(\[+(?=((\\.|[^"\\])*"(\\.|[^"\\])*")*[^"\]]*)$)',
    decreaseIndentPattern: r'^\s*[}\]]' r',?\s*$',
  ),
  onEnterRules: <OnEnterRule>[
    OnEnterRule(
      afterPattern: r'^\s*//\s*\S|\s//\s+\S',
      beforePattern: r'^(?!\s*$)',
      action: OnEnterAction.none,
      appendText: '// ',
    ),
  ],
);

const LanguageConfiguration _javascriptConfiguration = LanguageConfiguration(
  comments: CommentRule(
    lineComment: '//',
    blockComment: BlockCommentConfig(start: '/*', end: '*/'),
  ),
  brackets: <CharacterPair>[
    // Upstream `typescript-basics/language-configuration.json` lists the
    // template interpolation pair first (`["${", "}"]`).
    CharacterPair('\${', '}'),
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  autoClosingPairs: <CharacterPair>[
    CharacterPair('\${', '}'),
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
    CharacterPair("'", "'"),
    CharacterPair('"', '"'),
    CharacterPair('`', '`'),
  ],
  // `extensions/typescript-basics/language-configuration.json` (shared with
  // `javascript-language-configuration.json`).
  indentationRules: IndentationRules(
    increaseIndentPattern: r'^.*(\{[^}]*|\([^)]*|\[[^\]]*)$',
    decreaseIndentPattern: r'^\s*[}\]\)].*$',
    indentNextLinePattern:
        r'^((.*=>\s*)|((.*[^\w]+|\s*)((if|while|for)\s*\(.*\)\s*|else\s*)))$',
    unIndentedLinePattern:
        r'^(\t|[ ])*[ ]\*[^/]*\*/\s*$|^(\t|[ ])*[ ]\*/\s*$|^(\t|[ ])*\*([ ]([^\*]|\*(?!/))*)?$',
  ),
);

/// Registry used when a controller is not given one explicitly. Contains the
/// languages the M3 editing commands understand; it can be extended at runtime.
LanguageConfigurationRegistry createDefaultLanguageConfigurations() {
  return LanguageConfigurationRegistry()
    ..register('dart', _dartConfiguration)
    ..register('json', _jsonConfiguration)
    ..register('javascript', _javascriptConfiguration)
    ..register('typescript', _javascriptConfiguration);
}

final LanguageConfigurationRegistry defaultLanguageConfigurations =
    createDefaultLanguageConfigurations();

/// JS `RegExp.prototype.flags` canonical order (`dgimsuvy`).
const String _jsMarkerFlagOrder = 'dgimsuvy';

String _canonicalMarkerFlags(String flags) {
  final StringBuffer canonical = StringBuffer();
  for (int i = 0; i < _jsMarkerFlagOrder.length; i++) {
    final String flag = _jsMarkerFlagOrder[i];
    if (flags.contains(flag)) canonical.write(flag);
  }
  return canonical.toString();
}

/// JS `RegExp.prototype.flags` canonical order (`dgimsuvy`).
const String jsRegExpFlagOrder = 'dgimsuvy';

/// Validates a JavaScript `RegExp` flag string and returns it in canonical
/// `.flags` order (e.g. `ig` becomes `gi`).
///
/// Unknown flags, duplicated flags and the illegal `u`+`v` combination throw
/// [FormatException], mirroring the `SyntaxError` thrown by
/// `new RegExp(source, flags)` upstream (`languageConfigurationExtensionPoint.ts`
/// `_parseRegex` catches it and drops the pattern).
String canonicalJsRegExpFlags(String flags, [String name = 'flags']) {
  for (int i = 0; i < flags.length; i++) {
    final String flag = flags[i];
    if (!jsRegExpFlagOrder.contains(flag)) {
      throw FormatException('$name: invalid regular expression flag "$flag"');
    }
    if (flags.indexOf(flag) != i) {
      throw FormatException('$name: duplicate regular expression flag "$flag"');
    }
  }
  if (flags.contains('u') && flags.contains('v')) {
    throw FormatException('$name: the u and v flags cannot be combined');
  }
  final StringBuffer canonical = StringBuffer();
  for (int i = 0; i < jsRegExpFlagOrder.length; i++) {
    final String flag = jsRegExpFlagOrder[i];
    if (flags.contains(flag)) canonical.write(flag);
  }
  return canonical.toString();
}

/// Compiles a language-configuration regex [source] with its JavaScript
/// [flags], mapping the Dart-compatible subset onto `RegExp` options.
///
/// `i`, `m`, `s` and `u`/`v` map onto Dart's `caseSensitive`, `multiLine`,
/// `dotAll` and `unicode`; `g` and `d` only affect iteration state / match
/// indices and have no effect on a single match. `y` is sticky and is applied
/// by [languageRegexFirstMatch] / [languageRegexAllMatches] (Dart's `RegExp`
/// has no sticky mode).
///
/// Invalid flag strings or sources return `null` instead of throwing: the
/// standalone JSON parser stores regex sources without compiling them and the
/// editing commands treat an invalid configured pattern as "does not match"
/// (upstream `_parseRegex` drops the regex on a compile failure).
RegExp? compileLanguageRegex(String source, [String flags = '']) {
  final String canonical;
  try {
    canonical = canonicalJsRegExpFlags(flags);
  } on FormatException {
    return null;
  }
  try {
    return RegExp(
      source,
      caseSensitive: !canonical.contains('i'),
      multiLine: canonical.contains('m'),
      dotAll: canonical.contains('s'),
      unicode: canonical.contains('u') || canonical.contains('v'),
    );
  } on FormatException {
    return null;
  }
}

/// JS `pattern.lastIndex = 0; pattern.exec(text)` for a language-configuration
/// regex: the first match of [source] under [flags], or `null` when there is
/// no match or the pattern/flags are invalid.
///
/// Sticky `y` requires the match to begin at index 0 (upstream resets
/// `lastIndex` to 0 before every such test, e.g. `onEnter.ts:71` and
/// `StandardAutoClosingPairConditional.shouldAutoCloseBefore`).
RegExpMatch? languageRegexFirstMatch(
  String source,
  String text, [
  String flags = '',
]) {
  final RegExp? pattern = compileLanguageRegex(source, flags);
  if (pattern == null) return null;
  final RegExpMatch? match = pattern.firstMatch(text);
  if (match == null) return null;
  if (flags.contains('y') && match.start != 0) return null;
  return match;
}

/// JS `pattern.lastIndex = 0; pattern.test(text)` semantics (with sticky `y`
/// requiring a match at index 0) for a language-configuration regex.
bool languageRegexHasMatch(String source, String text, [String flags = '']) =>
    languageRegexFirstMatch(source, text, flags) != null;

/// JS global/sticky `exec` iteration for a language-configuration regex:
/// [source] under [flags], returning every match in order (empty when the
/// pattern/flags are invalid).
///
/// Non-sticky patterns use Dart's stateless `allMatches` (`g`/`d` have no
/// effect). For sticky `y`, matches must start at 0 and then at the previous
/// match's end, mirroring a `/.../gy` regex whose `lastIndex` starts at 0.
Iterable<RegExpMatch> languageRegexAllMatches(
  String source,
  String text, [
  String flags = '',
]) {
  final RegExp? pattern = compileLanguageRegex(source, flags);
  if (pattern == null) return const <RegExpMatch>[];
  if (!flags.contains('y')) return pattern.allMatches(text);
  return _stickyAllMatches(pattern, text);
}

Iterable<RegExpMatch> _stickyAllMatches(RegExp pattern, String text) sync* {
  int start = 0;
  while (start <= text.length) {
    final Match? match = pattern.matchAsPrefix(text, start);
    if (match == null) return;
    yield match as RegExpMatch;
    if (match.end == match.start) {
      if (start >= text.length) return;
      start += 1;
    } else {
      start = match.end;
    }
  }
}

/// Upstream `ensureValidWordDefinition` (`common/core/wordHelper.ts:55-77`)
/// flag handling for a word definition.
///
/// If the configured `wordPattern` is `global` (`g` flag), every flag is kept;
/// otherwise upstream recompiles the source with `g` plus only `i`, `m` and
/// `u` — `s`, `d`, `v` and `y` are dropped. Dart's matching helpers are
/// implicitly global, so only the flag filtering is observable here.
///
/// Returns `null` when [flags] is not a valid JavaScript flag string.
String? wordPatternRegexFlags(String flags) {
  final String canonical;
  try {
    canonical = canonicalJsRegExpFlags(flags, 'wordPatternFlags');
  } on FormatException {
    return null;
  }
  if (canonical.contains('g')) return canonical;
  final StringBuffer effective = StringBuffer();
  for (final String flag in const <String>['i', 'm', 'u']) {
    if (canonical.contains(flag)) effective.write(flag);
  }
  return effective.toString();
}
