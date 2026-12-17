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

class LanguageConfiguration {
  const LanguageConfiguration({
    this.comments,
    this.brackets = const <CharacterPair>[],
    this.autoClosingPairs = const <CharacterPair>[],
    this.surroundingPairs,
    this.indentationRules,
    this.onEnterRules = const <OnEnterRule>[],
    this.wordPattern,
  });

  final CommentRule? comments;
  final List<CharacterPair> brackets;
  final List<CharacterPair> autoClosingPairs;

  /// Upstream `LanguageConfiguration.surroundingPairs`. `null` (or an empty
  /// list) falls back to [autoClosingPairs], like `CharacterPairSupport` does
  /// when a language does not declare surrounding pairs.
  final List<CharacterPair>? surroundingPairs;

  /// Effective surrounding pairs: explicit configuration when non-empty,
  /// otherwise [autoClosingPairs].
  List<CharacterPair> get effectiveSurroundingPairs {
    final List<CharacterPair>? configured = surroundingPairs;
    if (configured == null || configured.isEmpty) return autoClosingPairs;
    return configured;
  }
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
