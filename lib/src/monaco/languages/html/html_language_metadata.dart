// HTML language registration metadata and language configuration.
//
// Sources:
//   * Monaco 0.57 `src/languages/definitions/html/register.ts` — language id
//     `html`, extensions `.html`/`.htm`/`.shtml`/`.xhtml`/`.mdoc`/`.jsp`/
//     `.asp`/`.aspx`/`.jshtm`, aliases `HTML`/`htm`/`html`/`xhtml`, mimetypes
//     `text/html`/`text/x-jshtm`/`text/template`/`text/ng-template`.
//   * VS Code `extensions/html/language-configuration.json` (HEAD
//     bfbf12b35b9) — comments, brackets, auto-closing/surrounding pairs,
//     `wordPattern`, `onEnterRules`, `indentationRules` and the
//     `<!-- #region -->` folding markers. This file is the primary source, as
//     the task asks for the language-configuration; Monaco's
//     `src/languages/definitions/html/html.ts` (`conf`) is a near-duplicate.
//   * Monaco 0.57 `src/languages/features/html/register.ts` — the HTML
//     service defaults (`formatDefaults`, `optionsDefault`); [htmlFormatDefaults]
//     records the formatting defaults consumed by `html_formatter.dart`
//     (`HtmlFormatOptions` mirrors that surface).
//
// Documented differences between VS Code's JSON and Monaco's `conf` (Monaco
// drops a few VS Code fields):
//   * Monaco adds the bracket pair `['<', '>']`; VS Code has
//     `['<!--', '-->']`, `['{', '}']`, `['(', ')']` only. VS Code is used.
//   * Monaco's auto-closing pairs omit the `<!--`/`-->` pair with
//     `"notIn": ["comment", "string"]`. The language configuration here keeps
//     VS Code's pair; the `notIn` restriction is not representable in this
//     package's `CharacterPair` (see `language/language_configuration.dart`),
//     so it is documented instead of modelled.
//   * Monaco's on-enter `beforeText`/`afterText` regexes differ slightly
//     (`([^/>]*(?!/)>)` vs VS Code's quoted-attribute-aware
//     `(?:(?:[^'"/>]|"[^"]*"|'[^']*')*?(?!\/)>)`, and Monaco's `afterText`
//     anchors with `$`). VS Code's patterns are used.
//   * VS Code's regexes carry `flags: "i"`; `LanguageConfiguration` stores
//     pattern source strings only, so consumers must compile the HTML
//     on-enter/indentation patterns case-insensitively. This is documented at
//     [htmlLanguageConfiguration].
//
// Pure Dart: depends only on `LanguageConfiguration` (pure data).

import '../../language/language_configuration.dart';

/// Metadata for the HTML language id.
class HtmlLanguageDefinition {
  const HtmlLanguageDefinition({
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

  /// VS Code HTML folding marker regexes (also kept in the language
  /// configuration JSON).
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

/// VS Code HTML folding marker start regex
/// (`^\s*<!--\s*#region\b\s*(?<label>.*?)\s*-->`).
///
/// Monaco's `html.ts` conf uses `^\s*<!--\s*#region\b.*-->` (no `label` group);
/// VS Code's pattern is used here.
const String htmlFoldingRegionStartPattern =
    r'^\s*<!--\s*#region\b\s*(?<label>.*?)\s*-->';

/// VS Code HTML folding marker end regex (`^\s*<!--\s*#endregion\b.*-->`).
const String htmlFoldingRegionEndPattern = r'^\s*<!--\s*#endregion\b.*-->';

/// VS Code `extensions/html/language-configuration.json` `wordPattern`.
///
/// Note the escaped characters (`\``, `\~`, `\!`, ...) are carried verbatim:
/// JavaScript and Dart both accept them as identity escapes inside a character
/// class.
const String htmlWordPattern =
    r'(-?\d*\.\d\w*)|([^`\~\!\@\$\^\&\*\(\)\=\+\[\{\]\}\\\|\;\:'
    r"\'"
    r'\"\,\<\>\/\s]+)';

/// VS Code HTML on-enter `beforeText` pattern (both upstream rules share it).
const String htmlOnEnterBeforePattern =
    "<(?!(?:area|base|br|col|embed|hr|img|input|keygen|link|menuitem|"
    "meta|param|source|track|wbr))([_:\\w][_:\\w-.\\d]*)(?:(?:[^'\"/>]|"
    "\"[^\"]*\"|'[^']*')*?(?!\\/)>)[^<]*\$";

/// VS Code HTML on-enter `afterText` pattern of the indent-outdent rule.
const String htmlOnEnterAfterEndTagPattern =
    r'^<\/([_:\w][_:\w-.\d]*)\s*>';

/// VS Code HTML `indentationRules.increaseIndentPattern`.
const String htmlIncreaseIndentPattern =
    "<(?!\\?|(?:area|base|br|col|frame|hr|html|img|input|keygen|link|"
    "menuitem|meta|param|source|track|wbr)\\b|[^>]*\\/>)([-_\\.A-Za-z0-9]+)"
    "(?=\\s|>)\\b[^>]*>(?!.*<\\/\\1>)|<!--(?!.*-->)|(\\{[^}\"']*\$)";

/// VS Code HTML `indentationRules.decreaseIndentPattern`.
const String htmlDecreaseIndentPattern =
    "^\\s*(<\\/(?!html)[-_\\.A-Za-z0-9]+\\b[^>]*>|-->|\\})";

/// VS Code HTML `language-configuration.json` wrapped in this package's
/// [LanguageConfiguration].
///
/// Upstream declares `{pattern, flags: "i"}` for the on-enter
/// `beforeText`/`afterText` regexes; those flags are carried as
/// [OnEnterRule.afterPatternFlags]/[OnEnterRule.beforePatternFlags] (wave158).
/// The indentation patterns are plain strings upstream (no flags). The second
/// on-enter rule has no `afterText` upstream, which is represented as an empty
/// [OnEnterRule.beforePattern] ("always matches").
const LanguageConfiguration htmlLanguageConfiguration = LanguageConfiguration(
  comments: CommentRule(
    blockComment: BlockCommentConfig(start: '<!--', end: '-->'),
  ),
  brackets: <CharacterPair>[
    CharacterPair('<!--', '-->'),
    CharacterPair('{', '}'),
    CharacterPair('(', ')'),
  ],
  autoClosingPairs: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
    CharacterPair("'", "'"),
    CharacterPair('"', '"'),
    CharacterPair('<!--', '-->'),
  ],
  surroundingPairs: <CharacterPair>[
    CharacterPair("'", "'"),
    CharacterPair('"', '"'),
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
    CharacterPair('<', '>'),
  ],
  indentationRules: IndentationRules(
    increaseIndentPattern: htmlIncreaseIndentPattern,
    decreaseIndentPattern: htmlDecreaseIndentPattern,
  ),
  onEnterRules: <OnEnterRule>[
    OnEnterRule(
      afterPattern: htmlOnEnterBeforePattern,
      afterPatternFlags: 'i',
      beforePattern: htmlOnEnterAfterEndTagPattern,
      beforePatternFlags: 'i',
      action: OnEnterAction.indentOutdent,
    ),
    OnEnterRule(
      afterPattern: htmlOnEnterBeforePattern,
      afterPatternFlags: 'i',
      beforePattern: '',
      action: OnEnterAction.indent,
    ),
  ],
  wordPattern: htmlWordPattern,
);

/// The `html` language definition.
const HtmlLanguageDefinition htmlLanguage = HtmlLanguageDefinition(
  id: 'html',
  aliases: <String>['HTML', 'htm', 'html', 'xhtml'],
  extensions: <String>[
    '.html',
    '.htm',
    '.shtml',
    '.xhtml',
    '.mdoc',
    '.jsp',
    '.asp',
    '.aspx',
    '.jshtm',
  ],
  mimetypes: <String>[
    'text/html',
    'text/x-jshtm',
    'text/template',
    'text/ng-template',
  ],
  configuration: htmlLanguageConfiguration,
  foldingRegionStart: htmlFoldingRegionStartPattern,
  foldingRegionEnd: htmlFoldingRegionEndPattern,
);

/// All HTML definitions (currently just `html`; the Monaco HTML worker also
/// serves `handlebars`/`razor`, which are out of scope for this slice).
const List<HtmlLanguageDefinition> htmlLanguageDefinitions =
    <HtmlLanguageDefinition>[htmlLanguage];

/// Registers the HTML [LanguageConfiguration] in an existing
/// [LanguageConfigurationRegistry] (used by editing commands).
void registerHtmlLanguageConfigurations(LanguageConfigurationRegistry registry) {
  registry.register('html', htmlLanguageConfiguration);
}

/// Looks up an HTML language definition by id; returns `null` for unknown ids.
HtmlLanguageDefinition? htmlLanguageDefinitionFor(String languageId) {
  for (final HtmlLanguageDefinition definition in htmlLanguageDefinitions) {
    if (definition.id == languageId) return definition;
  }
  return null;
}

/// Monaco 0.57 `htmlDefaults.options.format` (Monaco `src/languages/features/
/// html/register.ts` `formatDefaults`).
///
/// `html_formatter.dart#HtmlFormatOptions` mirrors this option surface; the
/// conservative re-indenter honours `tabSize`, `insertSpaces`, `endWithNewline`,
/// `indentEmptyLines`, `unformatted`/`contentUnformatted` and records the
/// remaining fields as accepted-but-ignored (see the formatter file header).
class HtmlFormatDefaults {
  const HtmlFormatDefaults({
    this.tabSize = 4,
    this.insertSpaces = false,
    this.wrapLineLength = 120,
    this.unformatted =
        'default": "a, abbr, acronym, b, bdo, big, br, button, cite, code, '
        'dfn, em, i, img, input, kbd, label, map, object, q, samp, select, '
        'small, span, strong, sub, sup, textarea, tt, var',
    this.contentUnformatted = 'pre',
    this.indentInnerHtml = false,
    this.preserveNewLines = true,
    this.maxPreserveNewLines,
    this.indentHandlebars = false,
    this.endWithNewline = false,
    this.extraLiners = 'head, body, /html',
    this.wrapAttributes = 'auto',
  });

  final int tabSize;
  final bool insertSpaces;
  final int wrapLineLength;
  final String unformatted;
  final String contentUnformatted;
  final bool indentInnerHtml;
  final bool preserveNewLines;
  final int? maxPreserveNewLines;
  final bool indentHandlebars;
  final bool endWithNewline;
  final String extraLiners;
  final String wrapAttributes;
}

/// The HTML format defaults from Monaco 0.57.
const HtmlFormatDefaults htmlFormatDefaults = HtmlFormatDefaults();
