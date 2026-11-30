import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/supports/language_brackets_configuration.dart'
    show LanguageBracketsConfiguration;

void main() {
  group('languageBracketsConfiguration.ts (1:1)', () {
    LanguageConfiguration config({
      List<List<String>>? brackets,
      List<List<String>>? colorized,
    }) =>
        LanguageConfiguration(
          brackets: brackets,
          colorizedBracketPairs: colorized,
        );

    test('empty config has no brackets', () {
      final c = LanguageBracketsConfiguration('test', config());
      expect(c.openingBrackets, isEmpty);
      expect(c.closingBrackets, isEmpty);
      expect(c.getBracketInfo('{'), isNull);
      expect(c.getBracketRegExp().pattern, '()');
    });

    test('opening/closing kinds and closes()', () {
      final c = LanguageBracketsConfiguration('test', config(
        brackets: <List<String>>[
          <String>['{', '}'],
          <String>['(', ')'],
        ],
      ));
      expect(c.openingBrackets.length, 2);
      expect(c.closingBrackets.length, 2);
      final openBrace = c.getOpeningBracketInfo('{')!;
      final closeBrace = c.getClosingBracketInfo('}')!;
      expect(openBrace.isOpeningBracket, isTrue);
      expect(closeBrace.isOpeningBracket, isFalse);
      expect(closeBrace.closes(openBrace), isTrue);
      final openParen = c.getOpeningBracketInfo('(')!;
      expect(closeBrace.closes(openParen), isFalse);
      expect(openBrace.languageId, 'test');
      expect(identical(openBrace.openedBrackets.first, closeBrace), isTrue);
    });

    test('getBracketInfo resolves both directions', () {
      final c = LanguageBracketsConfiguration('test', config(
        brackets: <List<String>>[<String>['{', '}']],
      ));
      expect(c.getBracketInfo('{'), c.getOpeningBracketInfo('{'));
      expect(c.getBracketInfo('}'), c.getClosingBracketInfo('}'));
      expect(c.getBracketInfo('x'), isNull);
    });

    test('invalid empty brackets are filtered', () {
      final c = LanguageBracketsConfiguration('test', config(
        brackets: <List<String>>[
          <String>['', '}'],
          <String>['{', ''],
          <String>['[', ']'],
        ],
      ));
      expect(c.openingBrackets.length, 1);
      expect(c.closingBrackets.length, 1);
      expect(c.getOpeningBracketInfo('['), isNotNull);
    });

    test('colorized brackets share the group and mark colorized', () {
      final c = LanguageBracketsConfiguration('test', config(
        brackets: <List<String>>[<String>['{', '}']],
        colorized: <List<String>>[<String>['<', '>']],
      ));
      expect(c.openingBrackets.length, 2);
      final closeAngle = c.getClosingBracketInfo('>')!;
      final openAngle = c.getOpeningBracketInfo('<')!;
      expect(closeAngle.closes(openAngle), isTrue);
      expect(closeAngle.closesColorized(openAngle), isTrue);
      expect(closeAngle.getOpeningBrackets(), contains(openAngle));
      // non-colorized close must not be colorized
      final closeBrace = c.getClosingBracketInfo('}')!;
      expect(closeBrace.closesColorized(openAngle), isFalse);
    });

    test('default colorized excludes < > pairs', () {
      final c = LanguageBracketsConfiguration('test', config(
        brackets: <List<String>>[
          <String>['{', '}'],
          <String>['<', '>'],
        ],
      ));
      // '<','>' still registered as normal brackets (from `brackets`)
      expect(c.getOpeningBracketInfo('<'), isNotNull);
      final closeAngle = c.getClosingBracketInfo('>')!;
      final openAngle = c.getOpeningBracketInfo('<')!;
      expect(closeAngle.closesColorized(openAngle), isFalse);
    });

    test('getBracketRegExp covers all bracket texts', () {
      final c = LanguageBracketsConfiguration('test', config(
        brackets: <List<String>>[
          <String>['{', '}'],
          <String>['BEGIN', 'END'],
        ],
      ));
      final pattern = c.getBracketRegExp().pattern;
      expect(pattern, contains('\\{'));
      expect(pattern, contains('BEGIN'));
      expect(pattern, contains('END'));
    });
  });
}
