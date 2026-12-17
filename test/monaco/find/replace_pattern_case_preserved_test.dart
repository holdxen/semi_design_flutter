// Upstream-derived tests for the `preserveCase` half of the replacement
// pattern: a port of the `replacePattern.test.ts` cases
// (`buildReplaceStringWithCasePreserved test` and `preserve case`) at upstream
// commit `bfbf12b35b9`. The function itself is
// `buildReplaceStringWithCasePreserved` in `src/vs/base/common/search.ts`,
// which `ReplacePattern.buildReplaceString(matches, preserveCase)` calls for a
// static replacement.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/find/replace_pattern.dart';

void main() {
  group('buildReplaceStringWithCasePreserved (base/common/search.ts)', () {
    void assertReplace(
      List<String> target,
      String replaceString,
      String expected,
    ) {
      expect(
        ReplacePattern.buildReplaceStringWithCasePreserved(
          target,
          replaceString,
        ),
        expected,
        reason: '$target with "$replaceString"',
      );
    }

    test('upstream `buildReplaceStringWithCasePreserved test`', () {
      assertReplace(<String>['abc'], 'Def', 'def');
      assertReplace(<String>['Abc'], 'Def', 'Def');
      assertReplace(<String>['ABC'], 'Def', 'DEF');
      assertReplace(<String>['abc', 'Abc'], 'Def', 'def');
      assertReplace(<String>['Abc', 'abc'], 'Def', 'Def');
      assertReplace(<String>['ABC', 'abc'], 'Def', 'DEF');
      assertReplace(<String>['aBc', 'abc'], 'Def', 'def');
      assertReplace(<String>['AbC'], 'Def', 'Def');
      assertReplace(<String>['aBC'], 'Def', 'def');
      assertReplace(<String>['aBc'], 'DeF', 'deF');
      assertReplace(<String>['Foo-Bar'], 'newfoo-newbar', 'Newfoo-Newbar');
      assertReplace(
        <String>['Foo-Bar-Abc'],
        'newfoo-newbar-newabc',
        'Newfoo-Newbar-Newabc',
      );
      assertReplace(<String>['Foo-Bar-abc'], 'newfoo-newbar', 'Newfoo-newbar');
      assertReplace(<String>['foo-Bar'], 'newfoo-newbar', 'newfoo-Newbar');
      assertReplace(<String>['foo-BAR'], 'newfoo-newbar', 'newfoo-NEWBAR');
      assertReplace(<String>['foO-BAR'], 'NewFoo-NewBar', 'newFoo-NEWBAR');
      assertReplace(<String>['Foo_Bar'], 'newfoo_newbar', 'Newfoo_Newbar');
      assertReplace(
        <String>['Foo_Bar_Abc'],
        'newfoo_newbar_newabc',
        'Newfoo_Newbar_Newabc',
      );
      assertReplace(<String>['Foo_Bar_abc'], 'newfoo_newbar', 'Newfoo_newbar');
      assertReplace(
        <String>['Foo_Bar-abc'],
        'newfoo_newbar-abc',
        'Newfoo_newbar-abc',
      );
      assertReplace(<String>['foo_Bar'], 'newfoo_newbar', 'newfoo_Newbar');
      assertReplace(<String>['Foo_BAR'], 'newfoo_newbar', 'Newfoo_NEWBAR');
    });
  });

  group('ReplacePattern.buildReplaceString(matches, preserveCase)', () {
    void assertReplace(
      List<String> target,
      String replaceString,
      String expected,
    ) {
      expect(
        parseReplaceString(replaceString).buildReplaceString(target, true),
        expected,
        reason: '$target with "$replaceString"',
      );
    }

    test('upstream `preserve case`', () {
      assertReplace(<String>['abc'], 'Def', 'def');
      assertReplace(<String>['Abc'], 'Def', 'Def');
      assertReplace(<String>['ABC'], 'Def', 'DEF');
      assertReplace(<String>['abc', 'Abc'], 'Def', 'def');
      assertReplace(<String>['Abc', 'abc'], 'Def', 'Def');
      assertReplace(<String>['ABC', 'abc'], 'Def', 'DEF');
      assertReplace(<String>['aBc', 'abc'], 'Def', 'def');
      assertReplace(<String>['AbC'], 'Def', 'Def');
      assertReplace(<String>['aBC'], 'Def', 'def');
      assertReplace(<String>['aBc'], 'DeF', 'deF');
      assertReplace(<String>['Foo-Bar'], 'newfoo-newbar', 'Newfoo-Newbar');
      assertReplace(
        <String>['Foo-Bar-Abc'],
        'newfoo-newbar-newabc',
        'Newfoo-Newbar-Newabc',
      );
      assertReplace(<String>['Foo-Bar-abc'], 'newfoo-newbar', 'Newfoo-newbar');
      assertReplace(<String>['foo-Bar'], 'newfoo-newbar', 'newfoo-Newbar');
      assertReplace(<String>['foo-BAR'], 'newfoo-newbar', 'newfoo-NEWBAR');
      assertReplace(<String>['foO-BAR'], 'NewFoo-NewBar', 'newFoo-NEWBAR');
      assertReplace(<String>['Foo_Bar'], 'newfoo_newbar', 'Newfoo_Newbar');
      assertReplace(
        <String>['Foo_Bar_Abc'],
        'newfoo_newbar_newabc',
        'Newfoo_Newbar_Newabc',
      );
      assertReplace(<String>['Foo_Bar_abc'], 'newfoo_newbar', 'Newfoo_newbar');
      assertReplace(
        <String>['Foo_Bar-abc'],
        'newfoo_newbar-abc',
        'Newfoo_newbar-abc',
      );
      assertReplace(<String>['foo_Bar'], 'newfoo_newbar', 'newfoo_Newbar');
      assertReplace(<String>['Foo_BAR'], 'newfoo_newbar', 'Newfoo_NEWBAR');
    });

    test('preserveCase only re-cases static replacements', () {
      // A dynamic replacement (`$1`) keeps its own casing rules.
      expect(
        parseReplaceString(r'X$1')
            .buildReplaceString(<String>['abc', 'Abc'], true),
        'XAbc',
      );
      // Without captures the static value is returned unchanged.
      expect(parseReplaceString('Def').buildReplaceString(null, true), 'Def');
      // Without preserveCase the static value is returned unchanged.
      expect(
        parseReplaceString('Def').buildReplaceString(<String>['abc']),
        'Def',
      );
    });
  });

  group('upstream parser scope (replacePattern.ts)', () {
    test('named group references are not supported and stay literal', () {
      // `parseReplaceString` only handles `$` + `$`, `0`, `&` or a one/two
      // digit number; a `${name}` reference has no branch in upstream, so the
      // dollars and braces are copied through unchanged.
      expect(
        parseReplaceString(r'a${name}b').buildReplaceString(<String>['x', 'y']),
        r'a${name}b',
      );
    });
  });
}
