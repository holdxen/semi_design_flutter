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
  });

  final String increaseIndentPattern;
  final String decreaseIndentPattern;
}

class OnEnterRule {
  const OnEnterRule({
    required this.afterPattern,
    required this.beforePattern,
    required this.action,
  });

  final String afterPattern;
  final String beforePattern;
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
    this.surroundingPairs = const <CharacterPair>[],
    this.indentationRules,
    this.onEnterRules = const <OnEnterRule>[],
    this.wordPattern,
  });

  final CommentRule? comments;
  final List<CharacterPair> brackets;
  final List<CharacterPair> autoClosingPairs;
  final List<CharacterPair> surroundingPairs;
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
);

const LanguageConfiguration _javascriptConfiguration = LanguageConfiguration(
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
    CharacterPair('`', '`'),
  ],
  indentationRules: IndentationRules(
    increaseIndentPattern: r'^.*\{[^}]*$',
    decreaseIndentPattern: r'^\s*\}',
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
