// CSS language registration metadata and language configuration.
//
// Sources:
//   * Monaco 0.57 `src/languages/definitions/css/register.ts` — language id
//     `css`, extensions `.css`, aliases `CSS`/`css`, mimetype `text/css`.
//   * Monaco 0.57 `src/languages/definitions/css/css.ts` (`conf`) — comments,
//     brackets, auto-closing/surrounding pairs, `/* #region */` folding markers
//     and Monaco's `wordPattern`.
//   * VS Code `extensions/css/language-configuration.json` — `wordPattern`,
//     `brackets`, `autoClosingPairs`, `surroundingPairs`, `indentationRules`
//     and the folding-marker regexes.
//   * Monaco `src/languages/features/css/register.ts` (`cssDefaults`) — the
//     validation/lint and formatting defaults (see `css_diagnostics.dart` /
//     `css_formatter.dart`).
//
// Documented differences:
//   * `wordPattern`: the task asks for VS Code's CSS language configuration,
//     so the VS Code pattern is used. Monaco's `conf.wordPattern` differs
//     slightly (`(#?-?\d*\.\d\w*%?)|((::|[@#.!:])?[\w-?]+%?)|::|[@#.!:]`); it is
//     kept in a comment for reference.
//   * VS Code's CSS `language-configuration.json` has no `onEnterRules`; the
//     list is therefore empty. CSS uses `indentationRules` only.
//   * Comments: both upstream configurations declare only a block comment
//     (`/* */`) — CSS has no standard line comment. The Monarch tokenizer and
//     formatter tolerate `//` as a non-standard extension, but the language
//     configuration keeps `lineComment: null` so comment toggling matches
//     upstream.
//   * Folding markers (`/* #region */` … `/* #endregion */`) are not part of
//     `LanguageConfiguration`; they are exposed as
//     [cssFoldingRegionStartPattern] / [cssFoldingRegionEndPattern] and used by
//     `css_folding.dart`.
//   * SCSS/LESS share the CSS language service upstream but are out of scope
//     for this CSS metadata slice (`css` metadata only; no `scss`/`less`
//     language definition is registered and `cssLanguageDefinitionFor('scss')`
//     stays null). Their completion surface is handled by
//     `CssLanguageService(languageId: 'scss' | 'less')` via
//     `css_scss_less_parser.dart` — see `css_completion.dart`.
//
// Pure Dart: depends only on `LanguageConfiguration` (pure data).

import '../../language/language_configuration.dart';

/// Metadata for the CSS language id.
class CssLanguageDefinition {
  const CssLanguageDefinition({
    required this.id,
    required this.aliases,
    required this.extensions,
    required this.mimetypes,
    required this.configuration,
    required this.foldingRegionStart,
    required this.foldingRegionEnd,
  });

  final String id;
  final List<String> aliases;
  final List<String> extensions;
  final List<String> mimetypes;
  final LanguageConfiguration configuration;

  /// VS Code CSS folding marker regexes (also kept in the language
  /// configuration JSON upstream).
  final String foldingRegionStart;
  final String foldingRegionEnd;

  /// Whether [path] ends with one of [extensions] (case-insensitive).
  bool matchesExtension(String path) {
    final String lower = path.toLowerCase();
    for (final String extension in extensions) {
      if (lower.endsWith(extension.toLowerCase())) return true;
    }
    return false;
  }

  /// Whether [mime] matches one of [mimetypes] (case-insensitive, parameters
  /// such as `; charset=utf-8` ignored, like VS Code's language detection).
  bool matchesMimetype(String mime) {
    final String base = mime.split(';').first.trim().toLowerCase();
    return mimetypes.any((String m) => m.toLowerCase() == base);
  }
}

/// VS Code CSS folding marker start regex
/// (`^\s*\/\*\s*#region\b\s*(?<label>.*?)\s*\*\/`).
const String cssFoldingRegionStartPattern =
    r'^\s*\/\*\s*#region\b\s*(?<label>.*?)\s*\*\/';

/// VS Code CSS folding marker end regex
/// (`^\s*\/\*\s*#endregion\b.*\*\/`).
const String cssFoldingRegionEndPattern = r'^\s*\/\*\s*#endregion\b.*\*\/';

/// VS Code CSS `language-configuration.json` (with Monaco's folding markers
/// and the shared comment/auto-closing configuration).
const LanguageConfiguration cssLanguageConfiguration = LanguageConfiguration(
  comments: CommentRule(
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
    CharacterPair('"', '"'),
    CharacterPair("'", "'"),
  ],
  surroundingPairs: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
    CharacterPair('"', '"'),
    CharacterPair("'", "'"),
  ],
  indentationRules: IndentationRules(
    // VS Code extensions/css/language-configuration.json.
    increaseIndentPattern: r'(^.*\{[^}]*$)',
    decreaseIndentPattern: r'^\s*\}',
  ),
  // VS Code CSS has no onEnterRules; left empty intentionally.
  onEnterRules: <OnEnterRule>[],
  // VS Code extensions/css/language-configuration.json `wordPattern`:
  //   /(#?-?\d*\.\d\w*%?)|(::?[\w-]*(?=[^,{;]*[,{]))|(([@#.!])?[\w-?]+%?|[@#!.])/g
  // Monaco's `css.ts` conf uses a slightly different pattern (see file header).
  wordPattern:
      r'(#?-?\d*\.\d\w*%?)|(::?[\w-]*(?=[^,{;]*[,{]))|(([@#.!])?[\w-?]+%?|[@#!.])',
);

/// The `css` language definition.
const CssLanguageDefinition cssLanguage = CssLanguageDefinition(
  id: 'css',
  aliases: <String>['CSS', 'css'],
  extensions: <String>['.css'],
  mimetypes: <String>['text/css'],
  configuration: cssLanguageConfiguration,
  foldingRegionStart: cssFoldingRegionStartPattern,
  foldingRegionEnd: cssFoldingRegionEndPattern,
);

/// All CSS definitions (currently just `css`; SCSS/LESS are out of scope).
const List<CssLanguageDefinition> cssLanguageDefinitions = <CssLanguageDefinition>[
  cssLanguage,
];

/// Registers the CSS [LanguageConfiguration] in an existing
/// [LanguageConfigurationRegistry] (used by editing commands).
void registerCssLanguageConfigurations(LanguageConfigurationRegistry registry) {
  registry.register('css', cssLanguageConfiguration);
}

/// Looks up a CSS language definition by id; returns `null` for unknown ids.
CssLanguageDefinition? cssLanguageDefinitionFor(String languageId) {
  for (final CssLanguageDefinition definition in cssLanguageDefinitions) {
    if (definition.id == languageId) return definition;
  }
  return null;
}
