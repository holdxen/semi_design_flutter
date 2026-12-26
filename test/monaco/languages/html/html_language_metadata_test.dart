// HTML language registration metadata and language-configuration tests.
//
// Expected values are transcribed from VS Code HEAD bfbf12b35b9
// `extensions/html/language-configuration.json` and Monaco 0.57
// `src/languages/definitions/html/register.ts` + `src/languages/features/html/
// register.ts`; the comments record the upstream source of each assertion.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';

void main() {
  group('HTML language definition', () {
    test('id, aliases, extensions and mimetypes match Monaco register.ts', () {
      expect(htmlLanguage.id, 'html');
      expect(htmlLanguage.aliases, <String>['HTML', 'htm', 'html', 'xhtml']);
      expect(htmlLanguage.extensions, <String>[
        '.html',
        '.htm',
        '.shtml',
        '.xhtml',
        '.mdoc',
        '.jsp',
        '.asp',
        '.aspx',
        '.jshtm',
      ]);
      expect(htmlLanguage.mimetypes, <String>[
        'text/html',
        'text/x-jshtm',
        'text/template',
        'text/ng-template',
      ]);
    });

    test('matchesExtension is case-insensitive', () {
      expect(htmlLanguage.matchesExtension('index.html'), isTrue);
      expect(htmlLanguage.matchesExtension('INDEX.HTM'), isTrue);
      expect(htmlLanguage.matchesExtension('page.aspx'), isTrue);
      expect(htmlLanguage.matchesExtension('page.css'), isFalse);
    });

    test('matchesMimetype ignores parameters', () {
      expect(htmlLanguage.matchesMimetype('text/html'), isTrue);
      expect(htmlLanguage.matchesMimetype('text/html; charset=utf-8'), isTrue);
      expect(htmlLanguage.matchesMimetype('TEXT/TEMPLATE'), isTrue);
      expect(htmlLanguage.matchesMimetype('text/css'), isFalse);
    });

    test('definition lookup and registry registration', () {
      expect(htmlLanguageDefinitionFor('html'), same(htmlLanguage));
      expect(htmlLanguageDefinitionFor('css'), isNull);
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      registerHtmlLanguageConfigurations(registry);
      expect(registry.get('html'), same(htmlLanguageConfiguration));
    });
  });

  group('HTML language configuration (VS Code JSON)', () {
    final LanguageConfiguration configuration = htmlLanguageConfiguration;

    test('block comment pair is <!-- -->', () {
      expect(configuration.comments?.blockComment?.start, '<!--');
      expect(configuration.comments?.blockComment?.end, '-->');
      expect(configuration.comments?.lineComment, isNull);
    });

    test('brackets follow the VS Code JSON (no < > pair)', () {
      expect(configuration.brackets, <CharacterPair>[
        const CharacterPair('<!--', '-->'),
        const CharacterPair('{', '}'),
        const CharacterPair('(', ')'),
      ]);
    });

    test('auto closing pairs include the conditional <!-- pair', () {
      expect(configuration.autoClosingPairs, <CharacterPair>[
        const CharacterPair('{', '}'),
        const CharacterPair('[', ']'),
        const CharacterPair('(', ')'),
        const CharacterPair("'", "'"),
        const CharacterPair('"', '"'),
        const CharacterPair('<!--', '-->'),
      ]);
    });

    test('surrounding pairs follow the VS Code JSON', () {
      expect(configuration.effectiveSurroundingPairs, <CharacterPair>[
        const CharacterPair("'", "'"),
        const CharacterPair('"', '"'),
        const CharacterPair('{', '}'),
        const CharacterPair('[', ']'),
        const CharacterPair('(', ')'),
        const CharacterPair('<', '>'),
      ]);
    });

    test('indentation rules are the VS Code JSON patterns', () {
      expect(
        configuration.indentationRules?.increaseIndentPattern,
        htmlIncreaseIndentPattern,
      );
      expect(
        configuration.indentationRules?.decreaseIndentPattern,
        htmlDecreaseIndentPattern,
      );
      // Exact upstream source (JSON-decoded), recorded so a drift is visible.
      expect(
        configuration.indentationRules?.increaseIndentPattern,
        '<(?!\\?|(?:area|base|br|col|frame|hr|html|img|input|keygen|link|'
        'menuitem|meta|param|source|track|wbr)\\b|[^>]*\\/>)'
        '([-_\\.A-Za-z0-9]+)(?=\\s|>)\\b[^>]*>(?!.*<\\/\\1>)|'
        '<!--(?!.*-->)|(\\{[^}"\']*\$)',
      );
      expect(
        configuration.indentationRules?.decreaseIndentPattern,
        '^\\s*(<\\/(?!html)[-_\\.A-Za-z0-9]+\\b[^>]*>|-->|\\})',
      );
    });

    test('on-enter rules are the two VS Code JSON rules', () {
      expect(configuration.onEnterRules, hasLength(2));
      expect(
        configuration.onEnterRules[0].action,
        OnEnterAction.indentOutdent,
      );
      expect(
        configuration.onEnterRules[0].afterPattern,
        htmlOnEnterBeforePattern,
      );
      // Upstream declares `{pattern, flags: "i"}` for the on-enter regexes
      // (wave158 carries them on the port rule).
      expect(configuration.onEnterRules[0].afterPatternFlags, 'i');
      expect(
        configuration.onEnterRules[0].beforePattern,
        htmlOnEnterAfterEndTagPattern,
      );
      expect(configuration.onEnterRules[0].beforePatternFlags, 'i');
      expect(configuration.onEnterRules[1].action, OnEnterAction.indent);
      expect(
        configuration.onEnterRules[1].afterPattern,
        htmlOnEnterBeforePattern,
      );
      expect(configuration.onEnterRules[1].afterPatternFlags, 'i');
      // Upstream rule 2 has no `afterText`: represented as "always matches".
      expect(configuration.onEnterRules[1].beforePattern, '');
      expect(configuration.onEnterRules[1].beforePatternFlags, '');
    });

    test('beforeText pattern matches the upstream source exactly', () {
      expect(
        htmlOnEnterBeforePattern,
        '<(?!(?:area|base|br|col|embed|hr|img|input|keygen|link|menuitem|'
        'meta|param|source|track|wbr))([_:\\w][_:\\w-.\\d]*)'
        '(?:(?:[^\'"/>]|"[^"]*"|\'[^\']*\')*?(?!\\/)>)[^<]*\$',
      );
    });

    test('afterText pattern matches the upstream source exactly', () {
      expect(htmlOnEnterAfterEndTagPattern, '^<\\/([_:\\w][_:\\w-.\\d]*)\\s*>');
    });

    test('word pattern matches the upstream source exactly', () {
      expect(
        configuration.wordPattern,
        '(-?\\d*\\.\\d\\w*)|([^`\\~\\!\\@\\\$\\^\\&\\*\\(\\)\\=\\+'
        '\\[\\{\\]\\}\\\\\\|\\;\\:\\\'\\"\\,\\<\\>\\/\\s]+)',
      );
    });

    test('folding markers are the VS Code regexes', () {
      expect(htmlLanguage.foldingRegionStart, htmlFoldingRegionStartPattern);
      expect(htmlLanguage.foldingRegionEnd, htmlFoldingRegionEndPattern);
      expect(
        RegExp(htmlFoldingRegionStartPattern).hasMatch('<!-- #region A -->'),
        isTrue,
      );
      expect(
        RegExp(htmlFoldingRegionStartPattern).hasMatch('<!-- a comment -->'),
        isFalse,
      );
      expect(
        RegExp(htmlFoldingRegionEndPattern).hasMatch('<!-- #endregion -->'),
        isTrue,
      );
      expect(
        RegExp(htmlFoldingRegionEndPattern).hasMatch('<!-- #region A -->'),
        isFalse,
      );
    });

    test('all patterns compile with Dart RegExp, case-insensitively like '
        'upstream flags: "i"', () {
      // Upstream declares `flags: "i"` for the on-enter `beforeText`/`afterText`
      // regexes; wave158 carries them as
      // `OnEnterRule.afterPatternFlags`/`beforePatternFlags` (asserted above).
      // The indentation patterns are plain strings upstream (no flags).
      for (final String pattern in <String>[
        htmlOnEnterBeforePattern,
        htmlOnEnterAfterEndTagPattern,
        htmlIncreaseIndentPattern,
        htmlDecreaseIndentPattern,
      ]) {
        expect(
          () => RegExp(pattern, caseSensitive: false),
          returnsNormally,
          reason: pattern,
        );
        expect(
          () => RegExp(pattern, caseSensitive: false, multiLine: true),
          returnsNormally,
          reason: pattern,
        );
      }
      // The word pattern is used without the `i` flag by language services.
      expect(() => RegExp(htmlWordPattern), returnsNormally);
      final RegExp onEnter = RegExp(
        htmlOnEnterBeforePattern,
        caseSensitive: false,
      );
      expect(onEnter.hasMatch('<div class="x">'), isTrue);
      expect(
        onEnter.hasMatch('<br>'),
        isFalse,
        reason: 'empty elements are excluded by the upstream negative lookahead',
      );
      // The `i` flag is what makes the negative lookahead exclude the
      // upper-case empty element; without it `<BR>` is treated as a start tag.
      expect(
        languageRegexHasMatch(htmlOnEnterBeforePattern, '<BR>', 'i'),
        isFalse,
      );
      expect(languageRegexHasMatch(htmlOnEnterBeforePattern, '<BR>'), isTrue);
      expect(
        languageRegexHasMatch(htmlOnEnterAfterEndTagPattern, '</DIV>', 'i'),
        isTrue,
      );
    });
  });

  group('HTML format defaults (Monaco, formatting not implemented)', () {
    test('record Monaco register.ts formatDefaults', () {
      expect(htmlFormatDefaults.tabSize, 4);
      expect(htmlFormatDefaults.insertSpaces, isFalse);
      expect(htmlFormatDefaults.wrapLineLength, 120);
      expect(htmlFormatDefaults.contentUnformatted, 'pre');
      expect(htmlFormatDefaults.preserveNewLines, isTrue);
      expect(htmlFormatDefaults.endWithNewline, isFalse);
      expect(htmlFormatDefaults.extraLiners, 'head, body, /html');
      expect(htmlFormatDefaults.wrapAttributes, 'auto');
      expect(
        htmlFormatDefaults.unformatted,
        startsWith('default": "a, abbr, acronym, b, bdo, big, br, button'),
      );
    });
  });
}
