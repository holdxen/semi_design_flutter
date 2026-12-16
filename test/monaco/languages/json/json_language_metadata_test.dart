// JSON/JSONC registration metadata and language-configuration tests.
//
// Expected metadata/config values are taken from the upstream sources listed in
// `json_language_metadata.dart` (Monaco `features/json/register.ts` +
// `jsonMode.ts`, VS Code `extensions/json/package.json` +
// `extensions/json/language-configuration.json`) and the VS Code JSON server's
// jsonc diagnostics defaults.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

void main() {
  group('json metadata (Monaco + VS Code union)', () {
    test('id, aliases and mimetypes', () {
      expect(jsonLanguage.id, 'json');
      expect(jsonLanguage.aliases, <String>['JSON', 'json']);
      expect(
        jsonLanguage.mimetypes,
        <String>['application/json', 'application/manifest+json'],
      );
    });

    test('extensions include Monaco registration and VS Code additional ones',
        () {
      expect(
        jsonLanguage.extensions,
        containsAll(<String>[
          // monaco-editor/src/languages/features/json/register.ts
          '.json',
          '.bowerrc',
          '.jshintrc',
          '.jscsrc',
          '.eslintrc',
          '.babelrc',
          '.har',
          // vscode/extensions/json/package.json (additional)
          '.webmanifest',
          '.js.map',
          '.css.map',
          '.ts.map',
          '.jslintrc',
          '.jsonld',
          '.geojson',
          '.ipynb',
          '.vuerc',
        ]),
      );
      expect(jsonLanguage.extensions, hasLength(16));
      expect(jsonLanguage.extensions.toSet(), hasLength(16));
    });

    test('VS Code filenames are recorded', () {
      expect(
        jsonLanguage.filenames,
        <String>['composer.lock', '.watchmanconfig'],
      );
      expect(jsonLanguage.matchesFilename('/repo/composer.lock'), isTrue);
      expect(jsonLanguage.matchesFilename('composer.lock'), isTrue);
      expect(jsonLanguage.matchesFilename('/repo/other.lock'), isFalse);
    });

    test('extension matching is case-insensitive suffix matching', () {
      expect(jsonLanguage.matchesExtension('/tmp/a.json'), isTrue);
      expect(jsonLanguage.matchesExtension('/tmp/A.JSON'), isTrue);
      expect(jsonLanguage.matchesExtension('/tmp/settings.jsonc'), isFalse);
      expect(jsonLanguage.matchesExtension('/tmp/a.json.bak'), isFalse);
    });

    test('diagnostics defaults are Monaco jsonDefaults', () {
      expect(jsonLanguage.diagnosticsOptions, JsonDiagnosticsOptions.json);
      expect(jsonLanguage.diagnosticsOptions.comments, JsonSeverity.error);
      expect(
        jsonLanguage.diagnosticsOptions.trailingCommas,
        JsonSeverity.error,
      );
      expect(jsonLanguage.diagnosticsOptions.allowComments, isTrue);
      expect(jsonLanguage.diagnosticsOptions.validate, isTrue);
    });
  });

  group('jsonc metadata (VS Code JSON-with-Comments contribution)', () {
    test('id, aliases, extensions, filenames and filenamePatterns', () {
      expect(jsoncLanguage.id, 'jsonc');
      expect(jsoncLanguage.aliases, <String>['JSON with Comments']);
      expect(
        jsoncLanguage.extensions,
        <String>[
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
      );
      expect(
        jsoncLanguage.filenames,
        <String>[
          'babel.config.json',
          'bun.lock',
          '.babelrc.json',
          '.ember-cli',
          'typedoc.json',
        ],
      );
      expect(
        jsoncLanguage.filenamePatterns,
        <String>['**/.github/hooks/*.json'],
      );
      expect(jsoncLanguage.mimetypes, isEmpty);
    });

    test('diagnostics defaults match the VS Code jsonc server', () {
      expect(jsoncLanguage.diagnosticsOptions, JsonDiagnosticsOptions.jsonc);
      expect(jsoncLanguage.diagnosticsOptions.comments, JsonSeverity.ignore);
      expect(
        jsoncLanguage.diagnosticsOptions.trailingCommas,
        JsonSeverity.warning,
      );
      expect(jsoncLanguage.diagnosticsOptions.allowComments, isTrue);
    });

    test('definitions list orders json before jsonc', () {
      expect(
        jsonLanguageDefinitions.map((JsonLanguageDefinition d) => d.id),
        <String>['json', 'jsonc'],
      );
    });
  });

  group('language configuration', () {
    final LanguageConfiguration config = jsonLanguageConfiguration;

    test('comments match Monaco richEditConfiguration / VS Code config', () {
      expect(config.comments, isNotNull);
      expect(config.comments!.lineComment, '//');
      expect(config.comments!.blockComment!.start, '/*');
      expect(config.comments!.blockComment!.end, '*/');
    });

    test('brackets and auto-closing pairs follow Monaco JSON mode', () {
      expect(
        config.brackets.map((CharacterPair p) => '${p.open}${p.close}'),
        <String>['{}', '[]'],
      );
      expect(
        config.autoClosingPairs
            .map((CharacterPair p) => '${p.open}${p.close}'),
        <String>['{}', '[]', '""'],
      );
      // VS Code additionally declares ()/'/` pairs with notIn:["string"];
      // CharacterPair cannot express notIn, so they are intentionally not
      // registered (see json_language_metadata.dart header).
      expect(config.effectiveSurroundingPairs, config.autoClosingPairs);
    });

    test('wordPattern matches Monaco richEditConfiguration source', () {
      expect(
        config.wordPattern,
        r'(-?\d*\.\d\w*)|([^\[\{\]\}\:\"\,\s]+)',
      );
      final RegExp wordPattern = RegExp(config.wordPattern!);
      expect(
        wordPattern.allMatches('"key"').map((RegExpMatch m) => m.group(0)),
        <String>['key'],
      );
      expect(
        wordPattern.allMatches('-1.5e3').map((RegExpMatch m) => m.group(0)),
        <String>['-1.5e3'],
      );
      expect(
        wordPattern.allMatches('foo-bar').map((RegExpMatch m) => m.group(0)),
        <String>['foo-bar'],
      );
      expect(
        wordPattern
            .allMatches('  "a": 1, ')
            .map((RegExpMatch m) => m.group(0)),
        <String>['a', '1'],
      );
      expect(wordPattern.allMatches('""'), isEmpty);
      expect(wordPattern.allMatches('[]'), isEmpty);
    });

    test('VS Code indentation rules: increase on open, decrease on close', () {
      final IndentationRules rules = config.indentationRules!;
      // The patterns are compiled by the editing commands with Dart RegExp;
      // assert they compile and behave like the decoded VS Code regexes.
      final RegExp increase = RegExp(rules.increaseIndentPattern);
      final RegExp decrease = RegExp(rules.decreaseIndentPattern);

      expect(increase.hasMatch('{'), isTrue);
      expect(increase.hasMatch('{"a": {'), isTrue);
      expect(increase.hasMatch('  "a": 1,'), isFalse);
      // Braces/brackets inside strings do not open an indent.
      expect(increase.hasMatch('{"a": "{"'), isFalse);
      expect(increase.hasMatch('{"a": ["'), isFalse);
      expect(increase.hasMatch('{"a": []}'), isFalse);
      expect(increase.hasMatch('{"a": [1, 2'), isFalse);

      expect(decrease.hasMatch('  }'), isTrue);
      expect(decrease.hasMatch('],'), isTrue);
      expect(decrease.hasMatch('},'), isTrue);
      expect(decrease.hasMatch('  }  '), isTrue);
      expect(decrease.hasMatch('  "a": 1'), isFalse);
      expect(decrease.hasMatch('{\n  "a": 1\n}'), isFalse);
    });

    test('VS Code on-enter rule continues // comments with "// "', () {
      expect(config.onEnterRules, hasLength(1));
      final OnEnterRule rule = config.onEnterRules.single;
      expect(rule.action, OnEnterAction.none);
      expect(rule.appendText, '// ');
      expect(rule.previousLineText, isNull);
      expect(rule.removeText, isNull);

      final RegExp before = RegExp(rule.afterPattern);
      final RegExp after = RegExp(rule.beforePattern);
      // Matching text before the caret starts a line comment with content.
      expect(before.hasMatch('  // note'), isTrue);
      expect(before.hasMatch('  // '), isFalse);
      expect(before.hasMatch('  "a": 1'), isFalse);
      // Only when there is non-blank text after the caret.
      expect(after.hasMatch('next'), isTrue);
      expect(after.hasMatch('  '), isFalse);
      expect(after.hasMatch(''), isFalse);
    });
  });

  group('registration helper', () {
    test('registers json and jsonc into an existing registry', () {
      final LanguageConfigurationRegistry registry =
          createDefaultLanguageConfigurations();
      // Before registration the default registry's json entry is the old
      // minimal one (no comments).
      expect(registry.get('json')!.comments, isNull);
      expect(registry.get('jsonc'), isNull);

      registerJsonLanguageConfigurations(registry);

      expect(registry.get('json'), same(jsonLanguageConfiguration));
      expect(registry.get('jsonc'), same(jsonLanguageConfiguration));
      expect(registry.get('json')!.comments!.lineComment, '//');
      expect(registry.get('json')!.wordPattern, isNotNull);
      // Unrelated registrations are untouched.
      expect(registry.get('dart'), isNotNull);
      expect(registry.get('javascript'), isNotNull);
    });

    test('includeJsonc: false registers only json', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      registerJsonLanguageConfigurations(registry, includeJsonc: false);
      expect(registry.get('json'), same(jsonLanguageConfiguration));
      expect(registry.get('jsonc'), isNull);
    });

    test('default registry is not mutated by the helper (caller owns registry)',
        () {
      final LanguageConfigurationRegistry a = LanguageConfigurationRegistry();
      final LanguageConfigurationRegistry b = LanguageConfigurationRegistry();
      registerJsonLanguageConfigurations(a);
      expect(a.get('json'), isNotNull);
      expect(b.get('json'), isNull);
    });
  });
}
