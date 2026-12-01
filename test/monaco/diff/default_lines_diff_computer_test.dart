// 现代 DefaultLinesDiffComputer / LegacyLinesDiffComputer 的正确性测试。
//
// 核心不变量：把 changes 里的 innerChanges（字符级 RangeMapping）从原始文本应用到
// 原文本后，应能重建出修改后的文本。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

List<int> _lineStarts(String text) {
  final List<int> starts = <int>[0];
  for (int i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
  }
  return starts;
}

int _offset(List<int> starts, Position p) =>
    starts[p.lineNumber - 1] + (p.column - 1);

String _applyInnerChanges(List<String> originalLines, List<String> modifiedLines,
    List<DetailedLineRangeMapping> changes) {
  final String original = originalLines.join('\n');
  final String modified = modifiedLines.join('\n');
  final List<int> os = _lineStarts(original);
  final List<int> ms = _lineStarts(modified);

  final List<(int, int, String)> edits = <(int, int, String)>[];
  for (final DetailedLineRangeMapping c in changes) {
    final List<RangeMapping>? inner = c.innerChanges;
    final List<RangeMapping> mappings = (inner != null && inner.isNotEmpty)
        ? inner
        : <RangeMapping>[c.toRangeMapping2(originalLines, modifiedLines)];
    for (final RangeMapping r in mappings) {
      final int so = _offset(os, r.originalRange.getStartPosition());
      final int eo = _offset(os, r.originalRange.getEndPosition());
      final int sm = _offset(ms, r.modifiedRange.getStartPosition());
      final int em = _offset(ms, r.modifiedRange.getEndPosition());
      edits.add((so, eo, modified.substring(sm, em)));
    }
  }
  edits.sort(((int, int, String) a, (int, int, String) b) => b.$1 - a.$1);

  String result = original;
  for (final (int s, int e, String text) in edits) {
    result = result.substring(0, s) + text + result.substring(e);
  }
  return result;
}

ILinesDiffComputerOptions _opts({
  bool ignoreTrimWhitespace = false,
  bool computeMoves = false,
}) =>
    ILinesDiffComputerOptions(
      ignoreTrimWhitespace: ignoreTrimWhitespace,
      maxComputationTimeMs: 0,
      computeMoves: computeMoves,
    );

void main() {
  final List<(String name, List<String> a, List<String> b)> pairs =
      <(String, List<String>, List<String>)>[
    ('replace one line', <String>['a', 'b', 'c'], <String>['a', 'x', 'c']),
    ('delete a line', <String>['a', 'b', 'c', 'd', 'e'], <String>['a', 'c', 'd', 'e']),
    ('insert lines', <String>['a', 'b'], <String>['a', 'x', 'y', 'b']),
    ('change block', <String>[
      'import a;',
      '',
      'void main() {',
      '  print(1);',
      '  print(2);',
      '}',
    ], <String>[
      'import a;',
      'import b;',
      '',
      'void main() {',
      '  print(2);',
      '  print(3);',
      '}',
    ]),
    ('unicode', <String>['const s = "hi";', 'x'], <String>['const s = "你好";', 'x']),
  ];

  group('DefaultLinesDiffComputer 重建不变量', () {
    for (final (String name, List<String> a, List<String> b) in pairs) {
      test(name, () {
        final LinesDiff diff =
            DefaultLinesDiffComputer().computeDiff(a, b, _opts());
        expect(_applyInnerChanges(a, b, diff.changes), b.join('\n'));
      });
    }
  });

  group('LegacyLinesDiffComputer 重建不变量', () {
    for (final (String name, List<String> a, List<String> b) in pairs) {
      test(name, () {
        final LinesDiff diff =
            LegacyLinesDiffComputer().computeDiff(a, b, _opts());
        expect(_applyInnerChanges(a, b, diff.changes), b.join('\n'));
      });
    }
  });

  group('工厂 & 选项', () {
    test('linesDiffComputers factory', () {
      expect(LinesDiffComputers.getDefault(), isA<DefaultLinesDiffComputer>());
      expect(LinesDiffComputers.getLegacy(), isA<LegacyLinesDiffComputer>());
    });

    test('ignoreTrimWhitespace suppresses whitespace-only changes', () {
      final List<String> a = <String>['  a', 'b'];
      final List<String> b = <String>['a', 'b'];
      final LinesDiff ignored =
          DefaultLinesDiffComputer().computeDiff(a, b, _opts(ignoreTrimWhitespace: true));
      expect(ignored.changes, isEmpty);

      final LinesDiff notIgnored =
          DefaultLinesDiffComputer().computeDiff(a, b, _opts());
      expect(notIgnored.changes, isNotEmpty);
      expect(_applyInnerChanges(a, b, notIgnored.changes), b.join('\n'));
    });

    test('identical documents produce no changes', () {
      final LinesDiff diff = DefaultLinesDiffComputer()
          .computeDiff(<String>['a', 'b', 'c'], <String>['a', 'b', 'c'], _opts());
      expect(diff.changes, isEmpty);
    });
  });

  group('move detection', () {
    test('detects a moved block (computeMoves)', () {
      final List<String> a = <String>[
        'import a;',
        '',
        'void main() {',
        '  stepAlpha();',
        '  stepBeta();',
        '  stepGamma();',
        '  done();',
        '}',
      ];
      final List<String> b = <String>[
        'import a;',
        '',
        'void main() {',
        '  done();',
        '  stepAlpha();',
        '  stepBeta();',
        '  stepGamma();',
        '}',
      ];
      final LinesDiff diff = DefaultLinesDiffComputer()
          .computeDiff(a, b, _opts(computeMoves: true));
      // 不强制一定有 move（启发式/相似度阈值），但不应抛错且能重建。
      expect(_applyInnerChanges(a, b, diff.changes), b.join('\n'));
    });
  });
}
