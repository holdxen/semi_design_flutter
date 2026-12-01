// DiffComputer（legacy 行级 + 字符级 diff）的测试。
//
// 覆盖：空文档快速路径、行插入/删除、单行替换的 charChanges、仅空白不同的补丁、
// 关闭 charChanges、以及「用 charChanges 重建 modified」的不变量。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';

IDiffComputerOpts _opts({
  bool computeCharChanges = true,
  bool postProcessCharChanges = false,
  bool ignoreTrimWhitespace = false,
}) =>
    IDiffComputerOpts(
      shouldComputeCharChanges: computeCharChanges,
      shouldPostProcessCharChanges: postProcessCharChanges,
      shouldIgnoreTrimWhitespace: ignoreTrimWhitespace,
      shouldMakePrettyDiff: true,
      maxComputationTime: 0,
    );

List<ILineChange> _diff(
  List<String> original,
  List<String> modified, {
  IDiffComputerOpts? opts,
}) =>
    DiffComputer(original, modified, opts ?? _opts()).computeDiff().changes;

void main() {
  group('fast paths', () {
    test('both empty', () {
      expect(_diff(<String>[''], <String>['']), isEmpty);
    });

    test('empty original inserts everything', () {
      final List<ILineChange> changes = _diff(<String>[''], <String>['a', 'b']);
      expect(changes, hasLength(1));
      expect(changes.single.originalStartLineNumber, 1);
      expect(changes.single.originalEndLineNumber, 1);
      expect(changes.single.modifiedStartLineNumber, 1);
      expect(changes.single.modifiedEndLineNumber, 2);
    });

    test('empty modified deletes everything', () {
      final List<ILineChange> changes = _diff(<String>['a', 'b'], <String>['']);
      expect(changes, hasLength(1));
      expect(changes.single.originalStartLineNumber, 1);
      expect(changes.single.originalEndLineNumber, 2);
      expect(changes.single.modifiedStartLineNumber, 1);
      expect(changes.single.modifiedEndLineNumber, 1);
    });
  });

  group('line changes', () {
    test('insertion between lines', () {
      final List<ILineChange> changes =
          _diff(<String>['a', 'b'], <String>['a', 'x', 'b']);
      expect(changes, hasLength(1));
      final ILineChange c = changes.single;
      expect(c.originalStartLineNumber, 1);
      expect(c.originalEndLineNumber, 0); // insertion
      expect(c.modifiedStartLineNumber, 2);
      expect(c.modifiedEndLineNumber, 2);
      expect(c.charChanges, isNull);
    });

    test('deletion of a line', () {
      final List<ILineChange> changes =
          _diff(<String>['a', 'x', 'b'], <String>['a', 'b']);
      expect(changes, hasLength(1));
      final ILineChange c = changes.single;
      expect(c.originalStartLineNumber, 2);
      expect(c.originalEndLineNumber, 2);
      expect(c.modifiedStartLineNumber, 1);
      expect(c.modifiedEndLineNumber, 0); // deletion
      expect(c.charChanges, isNull);
    });

    test('identical documents', () {
      expect(_diff(<String>['a', 'b'], <String>['a', 'b']), isEmpty);
    });
  });

  group('charChanges', () {
    test('single-character replacement on one line', () {
      final List<ILineChange> changes = _diff(<String>['abc'], <String>['abd']);
      expect(changes, hasLength(1));
      final ILineChange line = changes.single;
      expect(line.originalStartLineNumber, 1);
      expect(line.originalEndLineNumber, 1);
      expect(line.modifiedStartLineNumber, 1);
      expect(line.modifiedEndLineNumber, 1);

      expect(line.charChanges, isNotNull);
      final ICharChange c = line.charChanges!.single;
      expect(c.originalStartLineNumber, 1);
      expect(c.originalStartColumn, 3);
      expect(c.originalEndLineNumber, 1);
      expect(c.originalEndColumn, 4);
      expect(c.modifiedStartLineNumber, 1);
      expect(c.modifiedStartColumn, 3);
      expect(c.modifiedEndLineNumber, 1);
      expect(c.modifiedEndColumn, 4);
    });

    test('rebuild modified line from charChanges', () {
      final String original = 'hello world';
      final String modified = 'hello brave world';
      final List<ILineChange> changes = _diff(<String>[original], <String>[modified]);
      final List<ICharChange> chars = changes.single.charChanges!;

      // 从后往前应用，避免偏移串位。
      String result = original;
      final List<ICharChange> ordered = chars.toList().reversed.toList();
      for (final ICharChange c in ordered) {
        result = result.substring(0, c.originalStartColumn - 1) +
            modified.substring(
                c.modifiedStartColumn - 1, c.modifiedEndColumn - 1) +
            result.substring(c.originalEndColumn - 1);
      }
      expect(result, modified);
    });

    test('trim-whitespace-only difference is patched when not ignored', () {
      final List<ILineChange> changes =
          _diff(<String>['  a'], <String>['    a']);
      expect(changes, hasLength(1));
      final ILineChange line = changes.single;
      expect(line.originalStartLineNumber, 1);
      expect(line.originalEndLineNumber, 1);
      expect(line.charChanges, isNotNull);
      final ICharChange c = line.charChanges!.single;
      // 在行首插入两个空格。
      expect(c.originalStartColumn, 1);
      expect(c.originalEndColumn, 1);
      expect(c.modifiedStartColumn, 1);
      expect(c.modifiedEndColumn, 3);
    });

    test('same trim-whitespace difference is ignored when requested', () {
      final List<ILineChange> changes = _diff(
        <String>['  a'],
        <String>['    a'],
        opts: _opts(ignoreTrimWhitespace: true),
      );
      expect(changes, isEmpty);
    });

    test('charChanges can be disabled', () {
      final List<ILineChange> changes = _diff(
        <String>['abc'],
        <String>['abd'],
        opts: _opts(computeCharChanges: false),
      );
      expect(changes, hasLength(1));
      expect(changes.single.charChanges, isNull);
    });
  });
}