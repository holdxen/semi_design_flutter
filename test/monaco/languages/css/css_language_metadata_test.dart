// CSS language metadata / configuration tests.
//
// Expectations come from VS Code's `extensions/css/language-configuration.json`
// and Monaco 0.57's `src/languages/definitions/css/{register,css}.ts`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';

void main() {
  group('css language definition', () {
    test('id, aliases, extensions and mimetypes', () {
      expect(cssLanguage.id, 'css');
      expect(cssLanguage.aliases, <String>['CSS', 'css']);
      expect(cssLanguage.extensions, <String>['.css']);
      expect(cssLanguage.mimetypes, <String>['text/css']);
      expect(cssLanguageDefinitions, hasLength(1));
      expect(cssLanguageDefinitionFor('css'), same(cssLanguage));
      expect(cssLanguageDefinitionFor('scss'), isNull);
      expect(cssLanguageDefinitionFor('json'), isNull);
    });

    test('matchesExtension is case-insensitive and extension-anchored', () {
      expect(cssLanguage.matchesExtension('styles.css'), isTrue);
      expect(cssLanguage.matchesExtension('/a/b/STYLES.CSS'), isTrue);
      expect(cssLanguage.matchesExtension('styles.scss'), isFalse);
      expect(cssLanguage.matchesExtension('css'), isFalse);
      expect(cssLanguage.matchesExtension('a.css.txt'), isFalse);
    });

    test('matchesMimetype ignores parameters and case', () {
      expect(cssLanguage.matchesMimetype('text/css'), isTrue);
      expect(cssLanguage.matchesMimetype('TEXT/CSS'), isTrue);
      expect(cssLanguage.matchesMimetype('text/css; charset=utf-8'), isTrue);
      expect(cssLanguage.matchesMimetype('text/html'), isFalse);
    });
  });

  group('language configuration (VS Code CSS)', () {
    const LanguageConfiguration config = cssLanguageConfiguration;

    test('comments: block comment only (CSS has no standard line comment)', () {
      expect(config.comments, isNotNull);
      expect(config.comments!.lineComment, isNull);
      expect(config.comments!.blockComment!.start, '/*');
      expect(config.comments!.blockComment!.end, '*/');
    });

    test('brackets and auto-closing pairs', () {
      expect(
        config.brackets.map((CharacterPair p) => '${p.open}${p.close}'),
        <String>['{}', '[]', '()'],
      );
      expect(
        config.autoClosingPairs.map((CharacterPair p) => '${p.open}${p.close}'),
        <String>['{}', '[]', '()', '""', "''"],
      );
      // surroundingPairs are explicit upstream and do not fall back.
      expect(
        config.effectiveSurroundingPairs
            .map((CharacterPair p) => '${p.open}${p.close}'),
        <String>['{}', '[]', '()', '""', "''"],
      );
    });

    test('wordPattern is VS Code\'s CSS pattern', () {
      expect(
        config.wordPattern,
        r'(#?-?\d*\.\d\w*%?)|(::?[\w-]*(?=[^,{;]*[,{]))|(([@#.!])?[\w-?]+%?|[@#!.])',
      );
      final RegExp pattern = RegExp(config.wordPattern!);
      // VS Code matches property names/values/selectors as expected.
      for (final String token in <String>[
        'color',
        '.card',
        '#id',
        ':hover',
        '::before',
        '1.5rem',
      ]) {
        expect(pattern.hasMatch(token), isTrue, reason: token);
      }
    });

    test('indentation rules come from VS Code CSS config', () {
      final IndentationRules rules = config.indentationRules!;
      expect(rules.increaseIndentPattern, r'(^.*\{[^}]*$)');
      expect(rules.decreaseIndentPattern, r'^\s*\}');
      final RegExp increase = RegExp(rules.increaseIndentPattern);
      final RegExp decrease = RegExp(rules.decreaseIndentPattern);
      expect(increase.hasMatch('a {'), isTrue);
      expect(increase.hasMatch('a { color: red;'), isTrue);
      expect(increase.hasMatch('a { color: red; }'), isFalse);
      expect(decrease.hasMatch('}'), isTrue);
      expect(decrease.hasMatch('  }'), isTrue);
      expect(decrease.hasMatch('color: red;'), isFalse);
    });

    test('no onEnter rules (VS Code CSS config declares none)', () {
      expect(config.onEnterRules, isEmpty);
    });

    test('folding region markers match VS Code patterns', () {
      expect(
        cssLanguage.foldingRegionStart,
        r'^\s*\/\*\s*#region\b\s*(?<label>.*?)\s*\*\/',
      );
      expect(
        cssLanguage.foldingRegionEnd,
        r'^\s*\/\*\s*#endregion\b.*\*\/',
      );
      final RegExp start = RegExp(cssLanguage.foldingRegionStart);
      final RegExp end = RegExp(cssLanguage.foldingRegionEnd);
      final RegExpMatch? m = start.firstMatch('/* #region Layout */');
      expect(m, isNotNull);
      expect(m!.namedGroup('label'), 'Layout');
      expect(start.hasMatch('  /* #region */'), isTrue);
      expect(start.hasMatch('/* region */'), isFalse);
      expect(end.hasMatch('/* #endregion */'), isTrue);
      expect(end.hasMatch('  /* #endregion Layout */'), isTrue);
      expect(end.hasMatch('/* #endregionLayout */'), isFalse);
    });

    test('registerCssLanguageConfigurations registers css only', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      registerCssLanguageConfigurations(registry);
      expect(registry.get('css'), same(cssLanguageConfiguration));
      expect(registry.get('scss'), isNull);
      expect(registry.languageIds, <String>['css']);
    });
  });
}
