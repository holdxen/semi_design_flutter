// Upstream `defaultLinesDiffComputer.test.ts` 的 Dart 移植（MON-CORE-10）。
//
// 来源：本地 VS Code checkout `bfbf12b35b9` 的
// `src/vs/editor/test/node/diffing/defaultLinesDiffComputer.test.ts`。
// 其中 `sinon.stub(DateTimeout.prototype, 'isValid')` 在 Dart 里通过
// `DefaultLinesDiffComputer(timeoutFactory: ...)` 注入等价实现；其余输入/预期照搬上游。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 与上游一致：`Number.MAX_SAFE_INTEGER`。
const int _maxSafeInteger = 9007199254740991;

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

Map<String, Object?> _serializeLinesDiff(
  LinesDiff diff,
  List<String> originalLines,
  List<String> modifiedLines,
) =>
    <String, Object?>{
      'changes': _getDiffs(diff.changes, originalLines, modifiedLines),
      'moves': diff.moves.map<Map<String, Object?>>((MovedText m) {
        return <String, Object?>{
          'originalRange': m.lineRangeMapping.original.toString(),
          'modifiedRange': m.lineRangeMapping.modified.toString(),
          'changes': _getDiffs(m.changes, originalLines, modifiedLines),
        };
      }).toList(),
      'hitTimeout': diff.hitTimeout,
    };

/// 对应上游 `new TextEdit(rawChanges.map(change => change.toTextEdit(modified))).apply(original)`。
String _applyTextEdit(
  List<RangeMapping> rawChanges,
  ArrayText original,
  ArrayText modified,
) {
  for (int i = 1; i < rawChanges.length; i++) {
    expect(
      rawChanges[i - 1]
          .originalRange
          .getEndPosition()
          .isBeforeOrEqualPosition(
              rawChanges[i].originalRange.getStartPosition()),
      isTrue,
      reason: 'rawChanges 必须有序且不重叠',
    );
  }
  final StringBuffer out = StringBuffer();
  Position lastEditEnd = const Position(1, 1);
  for (final RangeMapping change in rawChanges) {
    final Position editStart = change.originalRange.getStartPosition();
    final Position editEnd = change.originalRange.getEndPosition();
    if (!lastEditEnd.equalsPosition(editStart)) {
      out.write(original
          .getValueOfRange(Range.fromPositions(lastEditEnd, editStart)));
    }
    out.write(modified.getValueOfRange(change.modifiedRange));
    lastEditEnd = editEnd;
  }
  final Position end = Position(
      original.lineCount, original.getLineLength(original.lineCount) + 1);
  if (!lastEditEnd.equalsPosition(end)) {
    out.write(
        original.getValueOfRange(Range.fromPositions(lastEditEnd, end)));
  }
  return out.toString();
}

class _NeverValidTimeout implements ITimeout {
  @override
  bool isValid() => false;
}

ILinesDiffComputerOptions _opts({
  bool ignoreTrimWhitespace = false,
  int maxComputationTimeMs = 0,
  bool computeMoves = false,
  bool extendToSubwords = false,
}) =>
    ILinesDiffComputerOptions(
      ignoreTrimWhitespace: ignoreTrimWhitespace,
      maxComputationTimeMs: maxComputationTimeMs,
      computeMoves: computeMoves,
      extendToSubwords: extendToSubwords,
    );

void main() {
  group('DefaultLinesDiffComputer raw changes', () {
    test('captures short matches without changing display ranges', () {
      final DefaultLinesDiffComputer computer = DefaultLinesDiffComputer();
      const ILinesDiffComputerOptions options = ILinesDiffComputerOptions(
        ignoreTrimWhitespace: false,
        maxComputationTimeMs: 0,
        computeMoves: false,
      );
      final List<String> before = <String>['a a a a'];
      final List<String> after = <String>['b b b b'];
      final ComputeDiffResult result =
          computer.computeDiffWithRawChanges(before, after, options);

      // 上游预期：rawChanges = [0, 2, 4, 6].map(offset => RangeMapping(
      //   Range(1, offset+1, 1, offset+2), Range(1, offset+1, 1, offset+2)))
      expect(
        result.rawChanges
            .map<Map<String, Object?>>((RangeMapping change) => <String, Object?>{
                  'originalRange': change.originalRange.toString(),
                  'modifiedRange': change.modifiedRange.toString(),
                })
            .toList(),
        <Map<String, Object?>>[
          for (final int offset in <int>[0, 2, 4, 6])
            <String, Object?>{
              'originalRange': Range(1, offset + 1, 1, offset + 2).toString(),
              'modifiedRange': Range(1, offset + 1, 1, offset + 2).toString(),
            },
        ],
      );
      expect(
        _serializeLinesDiff(result.diff, before, after),
        equals(_serializeLinesDiff(
            computer.computeDiff(before, after, options), before, after)),
      );
    });

    test('preserves the timeout signal for raw character changes', () {
      final DefaultLinesDiffComputer computer = DefaultLinesDiffComputer(
        // 对应上游 stub(DateTimeout.prototype, 'isValid').returns(false)
        timeoutFactory: (int timeoutMs) => _NeverValidTimeout(),
      );
      final ArrayText original = ArrayText(<String>['a a a a']);
      final ArrayText modified = ArrayText(<String>['b b b b']);
      final ComputeDiffResult result = computer.computeDiffWithRawChanges(
        <String>['a a a a'],
        <String>['b b b b'],
        _opts(ignoreTrimWhitespace: false, maxComputationTimeMs: 5000),
      );
      final String reconstructed =
          _applyTextEdit(result.rawChanges, original, modified);
      expect(
        <String, Object?>{
          'hitTimeout': result.diff.hitTimeout,
          'reconstructed': reconstructed,
        },
        <String, Object?>{'hitTimeout': true, 'reconstructed': 'b b b b'},
      );
    });

    final List<(String, String)> pairs = <(String, String)>[
      ('same', 'same'),
      ('', 'new\nfile\n'),
      ('old\nfile\n', ''),
      ('a\nb\nc', '\ta\nb\n\tc'),
      ('first\n\nlast', 'FIRST\n\nLAST'),
      ('a a\nunchanged\nz z', 'b b\nunchanged\ny y'),
      ('\u{1f600}a\u{1f600}a', '\u{1f600}b\u{1f600}b'),
      ('one\ntwo\nthree\nfour', 'three\nfour\none\ntwo'),
    ];

    for (final (String before, String after) in pairs) {
      test('raw changes reconstruct ${_jsonLike(before)} to ${_jsonLike(after)}',
          () {
        final DefaultLinesDiffComputer computer = DefaultLinesDiffComputer();
        final ILinesDiffComputerOptions options = _opts(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 0,
          computeMoves: true,
          extendToSubwords: true,
        );
        final ArrayText original = ArrayText(before.split('\n'));
        final ArrayText modified = ArrayText(after.split('\n'));
        final ComputeDiffResult result = computer.computeDiffWithRawChanges(
            before.split('\n'), after.split('\n'), options);
        final String reconstructed =
            _applyTextEdit(result.rawChanges, original, modified);
        expect(
          <String, Object?>{
            'diff':
                _serializeLinesDiff(result.diff, before.split('\n'), after.split('\n')),
            'reconstructed': reconstructed,
          },
          <String, Object?>{
            'diff': _serializeLinesDiff(
                computer.computeDiff(
                    before.split('\n'), after.split('\n'), options),
                before.split('\n'),
                after.split('\n')),
            'reconstructed': after,
          },
        );
      });
    }

    test(
        'move detection does not throw when a move starts in the first line of only one side',
        () {
      final List<String> original = <String>[
        '\t\t\t\t// ignore',
        '\t\t\t}',
        '\t}',
        '\t\tthis._recommendations = [];',
        '\t\tthis._ignoredRecommendations = [];',
        '\t\t\t\t\t}',
      ];
      final List<String> modified = <String>[
        '\t\tthis._recommendations = [];',
        '\t\tthis._ignoredRecommendations = [];',
        '',
        '\t\t\t\t// ignore',
        '\t\t\t}',
        '\t\t}',
      ];
      final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
        original,
        modified,
        _opts(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 0,
          computeMoves: true,
        ),
      );
      expect(diff.moves, isEmpty);
    });
  });

  group('myers', () {
    test('1', () {
      final LinesSliceCharSequence s1 = LinesSliceCharSequence(
          <String>['hello world'], Range(1, 1, 1, _maxSafeInteger), true);
      final LinesSliceCharSequence s2 = LinesSliceCharSequence(
          <String>['hallo welt'], Range(1, 1, 1, _maxSafeInteger), true);

      final MyersDiffAlgorithm a = MyersDiffAlgorithm();
      a.compute(s1, s2);
    });
  });

  group('lineRangeMapping', () {
    test('Simple', () {
      final DetailedLineRangeMapping mapping =
          lineRangeMappingFromRangeMappings(
        <RangeMapping>[
          RangeMapping(Range(2, 1, 3, 1), Range(2, 1, 2, 1)),
        ],
        ArrayText(<String>[
          'const abc = "helloworld".split("");',
          '',
          '',
        ]),
        ArrayText(<String>[
          'const asciiLower = "helloworld".split("");',
          '',
        ]),
      ).single;
      expect(mapping.toString(), '{[2,3)->[2,2)}');
    });

    test('Empty Lines', () {
      final DetailedLineRangeMapping mapping =
          lineRangeMappingFromRangeMappings(
        <RangeMapping>[
          RangeMapping(Range(2, 1, 2, 1), Range(2, 1, 4, 1)),
        ],
        ArrayText(<String>['', '']),
        ArrayText(<String>['', '', '', '']),
      ).single;
      expect(mapping.toString(), '{[2,2)->[2,4)}');
    });
  });

  group('LinesSliceCharSequence', () {
    final LinesSliceCharSequence sequence = LinesSliceCharSequence(
      <String>[
        'line1: foo',
        'line2: fizzbuzz',
        'line3: barr',
        'line4: hello world',
        'line5: bazz',
      ],
      Range(2, 1, 5, 1),
      true,
    );

    test('translateOffset', () {
      expect(
        OffsetRange.ofLength(sequence.length)
            .map<String>((int offset) => sequence.translateOffset(offset).toString()),
        <String>[
          '(2,1)', '(2,2)', '(2,3)', '(2,4)', '(2,5)', '(2,6)', '(2,7)',
          '(2,8)', '(2,9)', '(2,10)', '(2,11)', '(2,12)', '(2,13)', '(2,14)',
          '(2,15)', '(2,16)',
          '(3,1)', '(3,2)', '(3,3)', '(3,4)', '(3,5)', '(3,6)', '(3,7)',
          '(3,8)', '(3,9)', '(3,10)', '(3,11)', '(3,12)',
          '(4,1)', '(4,2)', '(4,3)', '(4,4)', '(4,5)', '(4,6)', '(4,7)',
          '(4,8)', '(4,9)', '(4,10)', '(4,11)', '(4,12)', '(4,13)', '(4,14)',
          '(4,15)', '(4,16)', '(4,17)', '(4,18)', '(4,19)',
        ],
      );
    });

    test('extendToFullLines', () {
      expect(
        sequence.getText(sequence.extendToFullLines(OffsetRange(20, 25))),
        'line3: barr\n',
      );
      expect(
        sequence.getText(sequence.extendToFullLines(OffsetRange(20, 45))),
        'line3: barr\nline4: hello world\n',
      );
    });
  });
}

/// 复刻上游测试标题里 `JSON.stringify(before)` 的可读性（转义换行与制表符）。
String _jsonLike(String value) => '"${value.replaceAll('\t', r'\t').replaceAll('\n', r'\n').replaceAll('"', r'\"')}"';
