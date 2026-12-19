// Language configuration understood by the editing commands.
//
// This is the small, pure-data part of Monaco's `LanguageConfiguration`
// (src/vs/editor/common/languages.ts) that the M3 comment/indentation work
// needs: comment tokens, brackets, auto-closing pairs and indentation rules.
// Providers/grammars are a later layer; a language is configured here by id.
//
// Dart differences: TypeScript string unions become plain nullable fields and
// `RegExp` is carried as source text (`indentationRules` patterns) so a config
// can be declared const and compiled lazily by the consumer.

class BlockCommentConfig {
  const BlockCommentConfig({required this.start, required this.end});

  final String start;
  final String end;
}

class CommentRule {
  const CommentRule({this.lineComment, this.blockComment});

  final String? lineComment;
  final BlockCommentConfig? blockComment;
}

class CharacterPair {
  const CharacterPair(this.open, this.close);

  final String open;
  final String close;
}

class IndentationRules {
  const IndentationRules({
    required this.increaseIndentPattern,
    required this.decreaseIndentPattern,
    this.indentNextLinePattern,
    this.unIndentedLinePattern,
  });

  final String increaseIndentPattern;
  final String decreaseIndentPattern;

  /// Upstream `IndentationRule.indentNextLinePattern`: if a line matches, only
  /// the next line is indented once.
  final String? indentNextLinePattern;

  /// Upstream `IndentationRule.unIndentedLinePattern`: matching lines keep
  /// their indentation and are skipped when looking for the inherited indent.
  final String? unIndentedLinePattern;
}

class OnEnterRule {
  const OnEnterRule({
    required this.afterPattern,
    required this.beforePattern,
    required this.action,
    this.previousLineText,
    this.appendText,
    this.removeText,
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

/// `FoldingMarkers` (`languageConfiguration.ts`): the start/end regexes that
/// open/close a foldable region (`#region` / `#endregion`). Both must start
/// with `^` for efficient line-by-line matching.
class FoldingMarkers {
  const FoldingMarkers({required this.start, required this.end});

  /// Regex matched against the line to open a region.
  final String start;

  /// Regex matched against the line to close a region.
  final String end;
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
    this.brackets = const <CharacterPair>[],
    List<CharacterPair>? autoClosingPairs,
    this.surroundingPairs,
    this.indentationRules,
    this.onEnterRules = const <OnEnterRule>[],
    this.wordPattern,
    this.foldingRules,
  }) : _configuredAutoClosingPairs = autoClosingPairs;

  final CommentRule? comments;
  final List<CharacterPair> brackets;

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

  /// Upstream `CharacterPairSupport.getAutoClosingPairs()`: the explicitly
  /// configured list, else pairs derived from [brackets] (the
  /// `else if (config.brackets)` branch), else empty.
  List<CharacterPair> get effectiveAutoClosingPairs {
    final List<CharacterPair>? configured = _configuredAutoClosingPairs;
    if (configured != null) return configured;
    if (brackets.isNotEmpty) return brackets;
    return const <CharacterPair>[];
  }

  /// Upstream `CharacterPairSupport.getSurroundingPairs()`:
  /// `surroundingPairs ?? effectiveAutoClosingPairs` (an explicit empty
  /// surrounding-pairs list is kept, unlike the previous Dart fallback).
  List<CharacterPair> get effectiveSurroundingPairs =>
      surroundingPairs ?? effectiveAutoClosingPairs;
  final IndentationRules? indentationRules;
  final List<OnEnterRule> onEnterRules;
  final String? wordPattern;
}

class LanguageConfigurationRegistry {
  LanguageConfigurationRegistry();

  final Map<String, LanguageConfiguration> _configurations =
      <String, LanguageConfiguration>{};

  LanguageConfiguration? get(String languageId) => _configurations[languageId];

  void register(String languageId, LanguageConfiguration configuration) {
    _configurations[languageId] = configuration;
  }

  Iterable<String> get languageIds => _configurations.keys;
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
