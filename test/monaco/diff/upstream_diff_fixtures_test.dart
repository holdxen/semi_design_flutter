// Upstream diff fixtures 对照测试（MON-CORE-10）。
//
// 语料来源：本地 VS Code checkout `bfbf12b35b9`（2026-11-21）的
// `src/vs/editor/test/node/diffing/fixtures/` 与同目录 `fixtures.test.ts`。
// 每个 fixture 目录包含：
//   * `1.*` / `2.*`：原始 / 修改后的输入（按上游 `readFixture` 将 CRLF/CR 归一为 LF）；
//   * `advanced.expected.diff.json`：上游 `DefaultLinesDiffComputer` 的真实输出；
//   * `legacy.expected.diff.json`：上游 `LegacyLinesDiffComputer` 的真实输出。
//
// 预期均来自 Upstream 运行时产物，不是 Dart 当前输出。测试复刻 `fixtures.test.ts`
// 的序列化格式（行区间 `[start,end)`、字符区间 `[sl,sc -> el,ec]`，行尾加 ` EOL`）
// 并逐字段比对；advanced 且未忽略 trim 空白时额外校验「把 innerChanges 应用到
// 原文可重建 modified」这一不变量。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 与上游一致：`Number.MAX_SAFE_INTEGER`。
const int _maxSafeInteger = 9007199254740991;

const String _fixturesRoot = 'test/monaco/diff/fixtures';

class _Fixture {
  _Fixture({
    required this.name,
    required this.firstFileName,
    required this.secondFileName,
    required this.firstContent,
    required this.secondContent,
    required this.ignoreTrimWhitespace,
  });

  final String name;
  final String firstFileName;
  final String secondFileName;
  final String firstContent;
  final String secondContent;
  final bool ignoreTrimWhitespace;

  List<String> get firstLines => firstContent.split('\n');
  List<String> get secondLines => secondContent.split('\n');
}

_Fixture _readFixture(String folder) {
  final Directory dir = Directory('$_fixturesRoot/$folder');
  final List<FileSystemEntity> files = dir.listSync();
  String? firstFileName;
  String? secondFileName;
  for (final FileSystemEntity entity in files) {
    final String name = entity.uri.pathSegments.last;
    if (name.startsWith('1.')) firstFileName = name;
    if (name.startsWith('2.')) secondFileName = name;
  }
  if (firstFileName == null || secondFileName == null) {
    throw StateError('missing 1.*/2.* in $folder');
  }
  String normalize(String text) =>
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  return _Fixture(
    name: folder,
    firstFileName: firstFileName,
    secondFileName: secondFileName,
    firstContent: normalize(
        File('$_fixturesRoot/$folder/$firstFileName').readAsStringSync()),
    secondContent: normalize(
        File('$_fixturesRoot/$folder/$secondFileName').readAsStringSync()),
    ignoreTrimWhitespace: folder.contains('trimws'),
  );
}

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
                'originalRange':
                    _formatRange(ic.originalRange, originalLines),
                'modifiedRange':
                    _formatRange(ic.modifiedRange, modifiedLines),
              })
          .toList(),
    };
  }).toList();
}

Map<String, Object?> _serialize(
  LinesDiff diff,
  _Fixture fixture,
) {
  final List<Map<String, Object?>> moves = diff.moves
      .map<Map<String, Object?>>((MovedText v) => <String, Object?>{
            'originalRange': v.lineRangeMapping.original.toString(),
            'modifiedRange': v.lineRangeMapping.modified.toString(),
            'changes': _getDiffs(
                v.changes, fixture.firstLines, fixture.secondLines),
          })
      .toList();
  return <String, Object?>{
    'original': <String, Object?>{
      'content': fixture.firstContent,
      'fileName': './${fixture.firstFileName}',
    },
    'modified': <String, Object?>{
      'content': fixture.secondContent,
      'fileName': './${fixture.secondFileName}',
    },
    'diffs':
        _getDiffs(diff.changes, fixture.firstLines, fixture.secondLines),
    if (moves.isNotEmpty) 'moves': moves,
  };
}

int _offsetOf(List<int> lineStarts, Position position) =>
    lineStarts[position.lineNumber - 1] + position.column - 1;

List<int> _lineStarts(String text) {
  final List<int> starts = <int>[0];
  for (int i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
  }
  return starts;
}

/// 对应上游 `assertDiffCorrectness`：把全部 innerChanges 应用到原文，应重建 modified。
String _applyInnerChanges(
  List<DetailedLineRangeMapping> changes,
  String original,
  String modified,
) {
  final ArrayText modifiedText = ArrayText(modified.split('\n'));
  final List<(int start, int end, String text)> edits =
      <(int, int, String)>[];
  for (final DetailedLineRangeMapping c in changes) {
    final List<RangeMapping> inner = c.innerChanges ??
        <RangeMapping>[c.toRangeMapping2(original.split('\n'), modified.split('\n'))];
    for (final RangeMapping m in inner) {
      final String replacement = modifiedText.getValueOfRange(m.modifiedRange);
      edits.add((
        _offsetOf(_lineStarts(original), m.originalRange.getStartPosition()),
        _offsetOf(_lineStarts(original), m.originalRange.getEndPosition()),
        replacement,
      ));
    }
  }
  edits.sort(((int, int, String) a, (int, int, String) b) =>
      a.$1 - b.$1);
  final StringBuffer out = StringBuffer();
  int cursor = 0;
  for (final (int start, int end, String text) in edits) {
    if (start < cursor) {
      throw StateError('overlapping innerChanges');
    }
    out.write(original.substring(cursor, start));
    out.write(text);
    cursor = end;
  }
  out.write(original.substring(cursor));
  return out.toString();
}

void main() {
  final List<String> folders = Directory(_fixturesRoot)
      .listSync()
      .whereType<Directory>()
      .map<String>((Directory d) => d.uri.pathSegments
          .where((String s) => s.isNotEmpty)
          .last)
      .toList()
    ..sort();

  test('fixtures corpus is present', () {
    expect(folders.length, 58);
  });

  for (final String folder in folders) {
    final _Fixture fixture = _readFixture(folder);
    final ILinesDiffComputerOptions options = ILinesDiffComputerOptions(
      ignoreTrimWhitespace: fixture.ignoreTrimWhitespace,
      maxComputationTimeMs: _maxSafeInteger,
      computeMoves: true,
    );

    group('fixture ${fixture.name}', () {
      test('advanced matches upstream expected', () {
        final LinesDiff diff = DefaultLinesDiffComputer()
            .computeDiff(fixture.firstLines, fixture.secondLines, options);
        final Map<String, Object?> expected = jsonDecode(
          File('$_fixturesRoot/${fixture.name}/advanced.expected.diff.json')
              .readAsStringSync(),
        ) as Map<String, Object?>;
        expect(_serialize(diff, fixture), equals(expected));

        if (!fixture.ignoreTrimWhitespace) {
          expect(
            _applyInnerChanges(diff.changes, fixture.firstContent,
                fixture.secondContent),
            fixture.secondContent,
          );
        }
      });

      test('legacy matches upstream expected', () {
        final LinesDiff diff = LegacyLinesDiffComputer()
            .computeDiff(fixture.firstLines, fixture.secondLines, options);
        final Map<String, Object?> expected = jsonDecode(
          File('$_fixturesRoot/${fixture.name}/legacy.expected.diff.json')
              .readAsStringSync(),
        ) as Map<String, Object?>;
        expect(_serialize(diff, fixture), equals(expected));
      });
    });
  }
}
