// 大文档 Upstream 参照测试（MON-CORE-10）。
//
// 场景：900+ 行的确定性代码文本，原/改两侧合并行数 1800（>1700），因此上游
// `DefaultLinesDiffComputer` 会走 Myers 行对齐分支（小文件走 DP 分支）；两侧合计
// 字符数也超过 500，字符级细化同样走 Myers 分支；同时含插入/删除/替换/移动块。
//
// 输入见 `test/monaco/diff/reference/large-myers/{1,2}.txt`；
// 预期 `advanced.expected.diff.json` 由本地 VS Code checkout `bfbf12b35b9` 的
// 真实实现（esbuild 打包后 Node 运行）生成，不是 Dart 输出。生成步骤见
// `test/monaco/diff/reference/README.md`。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _root = 'test/monaco/diff/reference/large-myers';

String _normalize(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

String _formatRange(Range range, List<String> lines) {
  final bool toLastChar =
      range.endColumn == lines[range.endLineNumber - 1].length + 1;
  return '[${range.startLineNumber},${range.startColumn} -> '
      '${range.endLineNumber},${range.endColumn}${toLastChar ? ' EOL' : ''}]';
}

List<Map<String, Object?>> _getDiffs(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
) {
  for (final DetailedLineRangeMapping c in changes) {
    RangeMapping.assertSorted(c.innerChanges ?? const <RangeMapping>[]);
  }
  return changes.map<Map<String, Object?>>((DetailedLineRangeMapping c) {
    return <String, Object?>{
      'originalRange': c.original.toString(),
      'modifiedRange': c.modified.toString(),
      'innerChanges': c.innerChanges
          ?.map<Map<String, Object?>>((RangeMapping ic) => <String, Object?>{
                'originalRange': _formatRange(ic.originalRange, originalLines),
                'modifiedRange':
                    _formatRange(ic.modifiedRange, modifiedLines),
              })
          .toList(),
    };
  }).toList();
}

Map<String, Object?> _serialize(
  LinesDiff diff,
  List<String> originalLines,
  List<String> modifiedLines,
) =>
    <String, Object?>{
      'diffs': _getDiffs(diff.changes, originalLines, modifiedLines),
      'moves': diff.moves.map<Map<String, Object?>>((MovedText v) {
        return <String, Object?>{
          'originalRange': v.lineRangeMapping.original.toString(),
          'modifiedRange': v.lineRangeMapping.modified.toString(),
          'changes': _getDiffs(v.changes, originalLines, modifiedLines),
        };
      }).toList(),
    };

int _offsetOf(List<int> lineStarts, Position position) =>
    lineStarts[position.lineNumber - 1] + position.column - 1;

List<int> _lineStarts(String text) {
  final List<int> starts = <int>[0];
  for (int i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
  }
  return starts;
}

/// 上游 `assertDiffCorrectness`：把 innerChanges 应用到原文应能重建 modified。
String _applyInnerChanges(
  List<DetailedLineRangeMapping> changes,
  List<String> originalLines,
  List<String> modifiedLines,
) {
  final String original = originalLines.join('\n');
  final ArrayText modifiedText = ArrayText(modifiedLines);
  final List<(int, int, String)> edits = <(int, int, String)>[];
  for (final DetailedLineRangeMapping c in changes) {
    for (final RangeMapping m in c.innerChanges ?? const <RangeMapping>[]) {
      edits.add((
        _offsetOf(
            _lineStarts(original), m.originalRange.getStartPosition()),
        _offsetOf(_lineStarts(original), m.originalRange.getEndPosition()),
        modifiedText.getValueOfRange(m.modifiedRange),
      ));
    }
  }
  edits.sort(((int, int, String) a, (int, int, String) b) => a.$1 - b.$1);
  final StringBuffer out = StringBuffer();
  int cursor = 0;
  for (final (int start, int end, String text) in edits) {
    if (start < cursor) throw StateError('overlapping innerChanges');
    out.write(original.substring(cursor, start));
    out.write(text);
    cursor = end;
  }
  out.write(original.substring(cursor));
  return out.toString();
}

void main() {
  late final List<String> originalLines;
  late final List<String> modifiedLines;
  late final Map<String, Object?> expected;

  setUpAll(() {
    originalLines = _normalize(File('$_root/1.txt').readAsStringSync())
        .split('\n');
    modifiedLines = _normalize(File('$_root/2.txt').readAsStringSync())
        .split('\n');
    expected = jsonDecode(
      File('$_root/advanced.expected.diff.json').readAsStringSync(),
    ) as Map<String, Object?>;
  });

  test('corpus forces the >1700-line Myers alignment branch', () {
    // 上游条件：sequence1.length + sequence2.length < 1700 才走 DP。
    expect(originalLines.length + modifiedLines.length, greaterThan(1700));
  });

  test('large document matches upstream reference (maxComputationTimeMs: 0)',
      () {
    final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
      originalLines,
      modifiedLines,
      const ILinesDiffComputerOptions(
        ignoreTrimWhitespace: false,
        maxComputationTimeMs: 0,
        computeMoves: true,
      ),
    );
    expect(diff.hitTimeout, isFalse);
    expect(_serialize(diff, originalLines, modifiedLines), equals(expected));
    expect(
      _applyInnerChanges(diff.changes, originalLines, modifiedLines),
      modifiedLines.join('\n'),
    );
  });

  test('large document matches upstream reference (MAX_SAFE_INTEGER timeout)',
      () {
    final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
      originalLines,
      modifiedLines,
      const ILinesDiffComputerOptions(
        ignoreTrimWhitespace: false,
        maxComputationTimeMs: 9007199254740991,
        computeMoves: true,
      ),
    );
    expect(diff.hitTimeout, isFalse);
    expect(_serialize(diff, originalLines, modifiedLines), equals(expected));
  });
}
