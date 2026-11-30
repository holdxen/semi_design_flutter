// 1:1 replay of `editor/contrib/comment/test/browser/blockCommentCommand.test.ts`.
// Truth: tool/ts2dart/_batch457_truth.cjs -> batch457_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/range.dart' show IRange, Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/contrib/comment/browser/block_comment_command.dart'
    show
        BlockCommentCommand,
        IEditOperationBuilderForBlockComment,
        ILanguageConfigurationServiceForBlockComment,
        ITextModelForBlockComment;

class _Model implements ITextModelForBlockComment {
  _Model(this.lines);
  final List<String> lines;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'test';

  @override
  Object get tokenization => _Tokenization();
}

class _Tokenization {
  void tokenizeIfCheap(int lineNumber) {}
}

class _Comments {
  const _Comments(this.blockCommentStartToken, this.blockCommentEndToken);
  final String? blockCommentStartToken;
  final String? blockCommentEndToken;
}

class _LangConfig {
  _LangConfig([Object? comments])
      : comments = comments ??
            const _Comments('/*', '*/');
  final Object? comments;
}

class _Service implements ILanguageConfigurationServiceForBlockComment {
  _Service([this.comments]);
  final Object? comments;

  @override
  Object getLanguageConfiguration(String languageId) => _LangConfig(comments);
}

class _Builder implements IEditOperationBuilderForBlockComment {
  final List<List<dynamic>> ops = <List<dynamic>>[];

  @override
  void addTrackedEditOperation(IRange range, String? text) {
    ops.add(<dynamic>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
      text,
    ]);
  }
}

class _InverseOp {
  _InverseOp(this.range);
  final Range range;
}

class _Helper {
  _Helper(this.ranges);
  final List<List<int>> ranges;

  List<Object?> getInverseEditOperations() => ranges
      .map((r) => _InverseOp(Range(r[0], r[1], r[2], r[3])))
      .toList();
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch457_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

Map<String, dynamic> _run(List<String> lines, List<int> sel, bool insertSpace,
    [Object? comments, List<List<int>>? inverseRanges]) {
  final model = _Model(lines);
  final command = BlockCommentCommand(
      Selection(sel[0], sel[1], sel[2], sel[3]),
      insertSpace,
      _Service(comments));
  final builder = _Builder();
  command.getEditOperations(model, builder);
  if (builder.ops.isEmpty) {
    return <String, dynamic>{'ops': <dynamic>[], 'cursor': null};
  }
  final ranges = inverseRanges ??
      builder.ops
          .map((o) => <int>[o[0] as int, o[1] as int, o[2] as int, o[3] as int])
          .toList();
  final Selection cursor = command.computeCursorState(model, _Helper(ranges));
  return <String, dynamic>{
    'ops': builder.ops,
    'cursor': <dynamic>[
      cursor.selectionStartLineNumber,
      cursor.selectionStartColumn,
      cursor.positionLineNumber,
      cursor.positionColumn,
    ],
  };
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};
  void add(String name, Object? value) => actual[name] = value;

  const List<String> lines = <String>[
    'first',
    '\tsecond line',
    'third line',
    'fourth line',
    'fifth',
  ];

  add('emptySelection', _run(lines, <int>[1, 3, 1, 3], true,
      null, <List<int>>[<int>[1, 3, 1, 9]]));
  add('oneLine', _run(lines, <int>[1, 6, 1, 3], true, null,
      <List<int>>[<int>[1, 3, 1, 6], <int>[1, 9, 1, 12]]));
  add('toggleRemove',
      _run(<String>['fi/*rst*/', ...lines.skip(1)], <int>[1, 8, 1, 5], true,
          null, <List<int>>[<int>[1, 3, 1, 5], <int>[1, 8, 1, 10]]));
  add('insertSpaceFalse', _run(lines, <int>[1, 3, 1, 3], false,
      null, <List<int>>[<int>[1, 3, 1, 9]]));
  add('noComments', _run(lines, <int>[1, 3, 1, 3], true, const _Comments(null, null)));

  test('BlockCommentCommand matches the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
