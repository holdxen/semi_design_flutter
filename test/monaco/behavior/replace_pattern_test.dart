// Unit coverage for lib/src/monaco/find/replace_pattern.dart, a 1:1 port of
// vscode `src/vs/editor/contrib/find/browser/replacePattern.ts`.
//
// The upstream-derived behavior scenarios in reference/find.json exercise the
// common paths (\n/\t/\\, $$, $n, $&, $0 and \U); these tests pin the remaining
// parser rules documented on parseReplaceString().
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/find/replace_pattern.dart';

void main() {
  group('parseReplaceString', () {
    test('static text is returned unchanged', () {
      expect(parseReplaceString('plain').buildReplaceString(null), 'plain');
    });

    test(r'\n, \t and \\ become LF, TAB and a backslash', () {
      expect(
        parseReplaceString(r'a\nb\t\\c').buildReplaceString(<String>['foo']),
        'a\nb\t\\c',
      );
    });

    test(r'unknown escapes and trailing \ or $ stay untouched', () {
      expect(
        parseReplaceString(r'\q x\').buildReplaceString(<String>['foo']),
        r'\q x\',
      );
      expect(
        parseReplaceString(r'x$').buildReplaceString(<String>['foo']),
        r'x$',
      );
    });

    test(r'$$, $&, $0, $n and $nn substitute captures', () {
      expect(
        parseReplaceString(r'[$1][$2][$&][$$][$0]')
            .buildReplaceString(<String>['a1', 'A', '']),
        '[A][][a1][\$][a1]',
      );
      // With fewer than 10 captures, $10 is capture 1 followed by "0".
      expect(
        parseReplaceString(r'$10').buildReplaceString(<String>['a1', 'A', 'B']),
        'A0',
      );
      // A reference past the capture list stays literal.
      expect(
        parseReplaceString(r'$9').buildReplaceString(<String>['a1', 'A']),
        r'$9',
      );
    });

    test(r'\u, \U, \l and \L modify the following capture reference', () {
      expect(
        parseReplaceString(r'\u$1').buildReplaceString(<String>['foo', 'foo']),
        'Foo',
      );
      expect(
        parseReplaceString(r'\U$1').buildReplaceString(<String>['foo', 'foo']),
        'FOO',
      );
      expect(
        parseReplaceString(r'\l$1').buildReplaceString(<String>['FOO', 'FOO']),
        'fOO',
      );
      expect(
        parseReplaceString(r'\L$1').buildReplaceString(<String>['FOO', 'FOO']),
        'foo',
      );
      // Operators apply in order, each u/l consuming one character.
      expect(
        parseReplaceString(r'\u\l$1')
            .buildReplaceString(<String>['FOO', 'FOO']),
        'FoO',
      );
      // Operators only apply to the replacement text, not the next literal.
      expect(
        parseReplaceString(r'\U$1x').buildReplaceString(<String>['foo', 'foo']),
        'FOOx',
      );
    });

    test('case operators not followed by a capture reference disappear', () {
      expect(parseReplaceString(r'\U').buildReplaceString(<String>['foo']), '');
    });
  });
}
