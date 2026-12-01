// VSCode Myers diff 移植的测试：简单用例 + 「用 diff 重建 modified」不变量。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';

/// 依据 diff 把 original 还原成 modified；同时校验变更区间有序、不重叠。
String _rebuildString(String original, String modified, List<DiffChange> changes) {
  final StringBuffer out = StringBuffer();
  int o = 0;
  for (final DiffChange c in changes) {
    expect(c.originalStart, greaterThanOrEqualTo(o), reason: '变更区间必须有序');
    out.write(original.substring(o, c.originalStart));
    o = c.originalStart + c.originalLength;
    out.write(
        modified.substring(c.modifiedStart, c.modifiedStart + c.modifiedLength));
  }
  out.write(original.substring(o));
  return out.toString();
}

String _rebuildLines(
    List<String> original, List<String> modified, List<DiffChange> changes) {
  final List<String> out = <String>[];
  int o = 0;
  for (final DiffChange c in changes) {
    for (int i = o; i < c.originalStart; i++) {
      out.add(original[i]);
    }
    o = c.originalStart + c.originalLength;
    for (int i = 0; i < c.modifiedLength; i++) {
      out.add(modified[c.modifiedStart + i]);
    }
  }
  for (int i = o; i < original.length; i++) {
    out.add(original[i]);
  }
  return out.join('\n');
}

String _maskBasedSubstring(String str, List<bool> mask) {
  final StringBuffer r = StringBuffer();
  for (int i = 0; i < str.length; i++) {
    if (mask[i]) r.write(str[i]);
  }
  return r.toString();
}

/// 对应 VSCode 测试里的 `assertAnswer`：把变更区间从两侧掩掉后，剩下的应当相等且
/// 等于给定的公共子序列。
void _assertAnswer(
    String originalStr, String modifiedStr, List<DiffChange> changes, String answer) {
  final List<bool> originalMask = List<bool>.filled(originalStr.length, true);
  final List<bool> modifiedMask = List<bool>.filled(modifiedStr.length, true);
  for (final DiffChange change in changes) {
    for (int j = 0; j < change.originalLength; j++) {
      originalMask[change.originalStart + j] = false;
    }
    for (int j = 0; j < change.modifiedLength; j++) {
      modifiedMask[change.modifiedStart + j] = false;
    }
  }
  expect(_maskBasedSubstring(originalStr, originalMask), answer);
  expect(_maskBasedSubstring(modifiedStr, modifiedMask), answer);
}

void _lcsTest(String originalStr, String modifiedStr, String answerStr) {
  final List<DiffChange> changes = LcsDiff(StringDiffSequence(originalStr),
          StringDiffSequence(modifiedStr))
      .computeDiff(false)
      .changes;
  _assertAnswer(originalStr, modifiedStr, changes, answerStr);
}

void main() {
  group('stringDiff simple cases', () {
    test('identical strings produce no changes', () {
      expect(stringDiff('abcdef', 'abcdef', true), isEmpty);
    });

    test('pure insertion', () {
      final List<DiffChange> changes = stringDiff('abc', 'abcd', true);
      expect(changes, <DiffChange>[DiffChange(3, 0, 3, 1)]);
    });

    test('pure deletion', () {
      final List<DiffChange> changes = stringDiff('abcd', 'abc', true);
      expect(changes, <DiffChange>[DiffChange(3, 1, 3, 0)]);
    });

    test('replacement in the middle', () {
      final List<DiffChange> changes = stringDiff('abc', 'axc', true);
      expect(changes, <DiffChange>[DiffChange(1, 1, 1, 1)]);
    });

    test('empty original / empty modified', () {
      expect(stringDiff('', 'abc', true), <DiffChange>[DiffChange(0, 0, 0, 3)]);
      expect(stringDiff('abc', '', true), <DiffChange>[DiffChange(0, 3, 0, 0)]);
    });
  });

  group('stringDiff rebuild invariant', () {
    final List<(String, String)> pairs = <(String, String)>[
      ('', ''),
      ('a', 'b'),
      ('hello world', 'hello brave new world'),
      ('the quick brown fox', 'the slow red fox'),
      ('line1\nline2\nline3', 'line1\nlineX\nline3'),
      ('abcabcabc', 'abcabdabc'),
      ('aaaaa', 'aaa'),
      ('x y z', 'z y x'),
      ('a😀b', 'a😁b'), // surrogate pairs
      ('😀😀😀', '😀x😀'),
    ];

    for (final (String original, String modified) in pairs) {
      test('rebuilds: ${original.replaceAll('\n', r'\n')} -> '
          '${modified.replaceAll('\n', r'\n')}', () {
        final List<DiffChange> changes = stringDiff(original, modified, true);
        expect(_rebuildString(original, modified, changes), modified);
      });
    }
  });

  group('stringDiff pretty vs non-pretty both rebuild', () {
    final List<(String, String)> pairs = <(String, String)>[
      ('a\nb\nc', 'a\nc'),
      ('function a() {\n  return 1;\n}', 'function a() {\n  return 2;\n}'),
      ('kitten', 'sitting'),
    ];
    for (final bool pretty in <bool>[true, false]) {
      for (final (String original, String modified) in pairs) {
        test('pretty=$pretty ${original.replaceAll('\n', r'\n')}', () {
          final List<DiffChange> changes = stringDiff(original, modified, pretty);
          expect(_rebuildString(original, modified, changes), modified);
        });
      }
    }
  });

  group('linesDiff', () {
    test('rebuilds modified line list', () {
      final List<String> original = <String>[
        'import a;',
        '',
        'void main() {',
        '  print(1);',
        '}',
      ];
      final List<String> modified = <String>[
        'import a;',
        'import b;',
        '',
        'void main() {',
        '  print(2);',
        '}',
      ];
      final List<DiffChange> changes = linesDiff(original, modified);
      expect(_rebuildLines(original, modified, changes), modified.join('\n'));
    });

    test('identical line lists produce no changes', () {
      expect(linesDiff(<String>['a', 'b'], <String>['a', 'b']), isEmpty);
    });
  });

  group('VSCode 参考用例（diff.test.ts）', () {
    test('LcsDiff - different strings tests', () {
      _lcsTest('heLLo world', 'hello orlando', 'heo orld');
      _lcsTest('abcde', 'acd', 'acd'); // simple
      _lcsTest('abcdbce', 'bcede', 'bcde'); // skip
      _lcsTest('abcdefgabcdefg', 'bcehafg', 'bceafg'); // long
      _lcsTest('abcde', 'fgh', ''); // no match
      _lcsTest('abcfabc', 'fabc', 'fabc');
      _lcsTest('0azby0', '9axbzby9', 'azby');
      _lcsTest('0abc00000', '9a1b2c399999', 'abc');
      _lcsTest('fooBar', 'myfooBar', 'fooBar'); // all insertions
      _lcsTest('fooBar', 'fooMyBar', 'fooBar'); // all insertions
      _lcsTest('fooBar', 'fooBar', 'fooBar'); // identical sequences
    });

    test('stringDiff does not split surrogate pairs', () {
      for (final bool pretty in <bool>[false, true]) {
        expect(stringDiff('𫟹', '𫔍', pretty),
            <DiffChange>[DiffChange(0, 2, 0, 2)]);
        expect(stringDiff('a😀b', 'a😃b', pretty),
            <DiffChange>[DiffChange(1, 2, 1, 2)]);
        expect(stringDiff('😀a', '😀b', pretty),
            <DiffChange>[DiffChange(2, 1, 2, 1)]);
      }
    });

    test('stringDiff maps insertions/deletions at surrogate boundaries', () {
      expect(stringDiff('a', 'a😀', false),
          <DiffChange>[DiffChange(1, 0, 1, 2)]);
      expect(stringDiff('😀a', 'a', false),
          <DiffChange>[DiffChange(0, 2, 0, 0)]);
    });

    test('continue-processing predicate quit early', () {
      const String left = 'abcdef';
      const String right = 'abxxcyyydzzzzezzzzzzzzzzzzzzzzzzzzf';

      for (final (int limit, String answer) in <(int, String)>[
        (0, 'abf'),
        (1, 'abcf'),
        (2, 'abcdf'),
        (3, 'abcdef'),
      ]) {
        final LcsDiff diff = LcsDiff(
          StringDiffSequence(left),
          StringDiffSequence(right),
          (int leftIndex, int longestMatchSoFar) =>
              longestMatchSoFar < limit,
        );
        _assertAnswer(left, right, diff.computeDiff(true).changes, answer);
      }
    });
  });
}
