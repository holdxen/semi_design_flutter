// JSON / JSONC language registration metadata and language configuration.
//
// Sources:
//   * `monaco-editor/src/languages/features/json/register.ts` — language id
//     `json`, Monaco's extension list, aliases, mimetypes, and the
//     `jsonDefaults` diagnostics options.
//   * `monaco-editor/src/languages/features/json/jsonMode.ts` —
//     `richEditConfiguration`: `wordPattern`, comments, brackets and
//     auto-closing pairs that Monaco installs for `json`.
//   * `vscode/extensions/json/package.json` — VS Code's `json` and `jsonc`
//     language contributions (extensions, filenames, filenamePatterns,
//     aliases, mimetypes).
//   * `vscode/extensions/json/language-configuration.json` — VS Code's
//     indentation rules and the `// ` on-enter rule.
//   * `vscode/extensions/json-language-features/server/src/jsonServer.ts` —
//     `jsonc` diagnostics defaults (comments ignored, trailing commas warning).
//
// Documented differences:
//   * Monaco registers only `json`; `jsonc` comes from VS Code's JSON
//     extension. This slice exposes both metadata entries because the task
//     covers JSON and JSONC. `jsonc` shares some extensions with `json`
//     (`.eslintrc`, `.jshintrc`, `.babelrc`); a future language registry must
//     pick a deterministic precedence (this slice does not register or
//     resolve language ids itself).
//   * VS Code's `language-configuration.json` also declares `(`/`'`/`` ` ``
//     auto-closing pairs and `notIn: ["string"]`. Monaco's JSON mode installs
//     only `{}`, `[]`, `""` and this package's `CharacterPair` cannot express
//     `notIn`, so the configuration below follows Monaco's
//     `richEditConfiguration`. VS Code's indentation rules and on-enter rule
//     (which Monaco's JSON mode does not set) are included additionally.
//   * VS Code's folding markers regex (`// region`) is not part of
//     `LanguageConfiguration`; the JSON folding implementation follows
//     `vscode-json-languageservice`'s folding rules (see `json_folding.dart`).
//   * VS Code also contributes `jsonl` and `snippets` languages; they are out
//     of scope for this JSON/JSONC slice.
//
// Pure Dart: depends only on `LanguageConfiguration` (pure data).

import '../../language/language_configuration.dart';
import 'json_diagnostics.dart';

/// Metadata for one JSON-family language id.
class JsonLanguageDefinition {
  const JsonLanguageDefinition({
    required this.id,
    required this.aliases,
    required this.extensions,
    this.filenames = const <String>[],
    this.filenamePatterns = const <String>[],
    this.mimetypes = const <String>[],
    required this.configuration,
    required this.diagnosticsOptions,
  });

  final String id;
  final List<String> aliases;
  final List<String> extensions;
  final List<String> filenames;
  final List<String> filenamePatterns;
  final List<String> mimetypes;
  final LanguageConfiguration configuration;
  final JsonDiagnosticsOptions diagnosticsOptions;

  /// Whether [path] ends with one of [extensions].
  bool matchesExtension(String path) {
    final String lower = path.toLowerCase();
    for (final String extension in extensions) {
      if (lower.endsWith(extension.toLowerCase())) return true;
    }
    return false;
  }

  /// Whether [path]'s basename equals one of [filenames].
  bool matchesFilename(String path) {
    final int slash = path.lastIndexOf('/');
    final String name = slash >= 0 ? path.substring(slash + 1) : path;
    return filenames.contains(name);
  }
}

/// Monaco's `richEditConfiguration` for JSON, extended with VS Code's
/// indentation/on-enter rules (see the file header).
const LanguageConfiguration jsonLanguageConfiguration = LanguageConfiguration(
  comments: CommentRule(
    lineComment: '//',
    blockComment: BlockCommentConfig(start: '/*', end: '*/'),
  ),
  brackets: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
  ],
  autoClosingPairs: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('"', '"'),
  ],
  indentationRules: IndentationRules(
    // Decoded from vscode/extensions/json/language-configuration.json:
    // opens an object/array when the rest of the line has no closing brace /
    // bracket outside strings.
    increaseIndentPattern:
        r'({+(?=((\\.|[^"\\])*"(\\.|[^"\\])*")*[^"}]*)$)|(\[+(?=((\\.|[^"\\])*"(\\.|[^"\\])*")*[^"\]]*)$)',
    // `[}\]]` = `}` or `]`, followed by an optional comma.
    decreaseIndentPattern: r'^\s*[}\]]' r',?\s*$',
  ),
  onEnterRules: <OnEnterRule>[
    // VS Code: pressing Enter inside a `//` line comment continues it with
    // `// ` and no extra indent.
    OnEnterRule(
      afterPattern: r'^\s*//\s*\S|\s//\s+\S',
      beforePattern: r'^(?!\s*$)',
      action: OnEnterAction.none,
      appendText: '// ',
    ),
  ],
  // Monaco `richEditConfiguration.wordPattern`:
  //   /(-?\d*\.\d\w*)|([^\[\{\]\}\:\"\,\s]+)/g
  wordPattern: r'(-?\d*\.\d\w*)|([^\[\{\]\}\:\"\,\s]+)',
);

/// `json` metadata: Monaco's registration (extensions, aliases, mimetypes)
/// unioned with VS Code's `json` contribution (filenames, map/JSONC-ish
/// extensions, `application/manifest+json`).
const JsonLanguageDefinition jsonLanguage = JsonLanguageDefinition(
  id: 'json',
  aliases: <String>['JSON', 'json'],
  extensions: <String>[
    // Monaco register.ts
    '.json',
    '.bowerrc',
    '.jshintrc',
    '.jscsrc',
    '.eslintrc',
    '.babelrc',
    '.har',
    // VS Code extensions/json/package.json (additional entries)
    '.webmanifest',
    '.js.map',
    '.css.map',
    '.ts.map',
    '.jslintrc',
    '.jsonld',
    '.geojson',
    '.ipynb',
    '.vuerc',
  ],
  filenames: <String>['composer.lock', '.watchmanconfig'],
  mimetypes: <String>['application/json', 'application/manifest+json'],
  configuration: jsonLanguageConfiguration,
  diagnosticsOptions: JsonDiagnosticsOptions.json,
);

/// `jsonc` metadata: VS Code's JSON-with-Comments contribution. Diagnostics
/// follow the VS Code JSON server's `jsonc` defaults (comments ignored,
/// trailing commas warnings).
const JsonLanguageDefinition jsoncLanguage = JsonLanguageDefinition(
  id: 'jsonc',
  aliases: <String>['JSON with Comments'],
  extensions: <String>[
    '.jsonc',
    '.eslintrc',
    '.eslintrc.json',
    '.jsfmtrc',
    '.jshintrc',
    '.swcrc',
    '.hintrc',
    '.babelrc',
    '.toolset.jsonc',
  ],
  filenames: <String>[
    'babel.config.json',
    'bun.lock',
    '.babelrc.json',
    '.ember-cli',
    'typedoc.json',
  ],
  filenamePatterns: <String>['**/.github/hooks/*.json'],
  configuration: jsonLanguageConfiguration,
  diagnosticsOptions: JsonDiagnosticsOptions.jsonc,
);

/// Both definitions, `json` first (matching VS Code's contribution order).
const List<JsonLanguageDefinition> jsonLanguageDefinitions =
    <JsonLanguageDefinition>[jsonLanguage, jsoncLanguage];

/// Registers the JSON/JSONC [LanguageConfiguration]s in an existing
/// [LanguageConfigurationRegistry] (used by the controller's editing commands).
///
/// This does not modify the registry's default JSON entry until called; the
/// caller decides whether to register `jsonc` as well.
void registerJsonLanguageConfigurations(
  LanguageConfigurationRegistry registry, {
  bool includeJsonc = true,
}) {
  registry.register('json', jsonLanguageConfiguration);
  if (includeJsonc) {
    registry.register('jsonc', jsonLanguageConfiguration);
  }
}
