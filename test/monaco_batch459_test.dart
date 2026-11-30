// 1:1 replay of `editor/contrib/comment/test/browser/lineCommentCommand.test.ts`.
// Truth: tool/ts2dart/_batch459_truth.cjs -> batch459_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Event;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/languages/language_configuration.dart'
    show CommentRule, LanguageConfiguration;
import '../lib/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry, ResolvedLanguageConfiguration;
import '../lib/src/monaco/editor/contrib/comment/browser/line_comment_command.dart'
    show
        IEditOperationBuilderForLineComment,
        ICursorStateComputerDataForLineComment,
        ITextModelForLineComment,
        LineCommentCommand,
        Type;

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Comments {
  const _Comments({
    this.lineCommentToken,
    this.lineCommentNoIndent,
    this.blockCommentStartToken,
    this.blockCommentEndToken,
  });

  final String? lineCommentToken;
  final bool? lineCommentNoIndent;
  final String? blockCommentStartToken;
  final String? blockCommentEndToken;
}

class _Service implements ILanguageConfigurationServiceForRegistry {
  _Service(this.comments);
  final _Comments comments;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(
          languageId,
          LanguageConfiguration(comments: CommentRule(
        lineComment: comments.lineCommentToken,
        blockComment: comments.blockCommentStartToken == null
            ? null
            : <String>[
                comments.blockCommentStartToken!,
                comments.blockCommentEndToken!,
              ],
      )));

  @override
  Event<Object> get onDidChange => (listener, [thisArgs, disposables]) =>
      const _NoopDisposable();

  @override
  IDisposable registerConfiguration(String languageId, Object configuration,
          [int? priority]) =>
      const _NoopDisposable();
}

class _Tokenization {
  void tokenizeIfCheap(int lineNumber) {}
}

class _Model implements ITextModelForLineComment {
  _Model(this.lines);
  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final String line = lines[lineNumber - 1];
    int i = 0;
    while (i < line.length && (line.codeUnitAt(i) == 32 || line.codeUnitAt(i) == 9)) {
      i++;
    }
    return i + 1;
  }

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'test';

  @override
  Object get tokenization => _Tokenization();
}

class _Builder implements IEditOperationBuilderForLineComment {
  final List<List<dynamic>> ops = <List<dynamic>>[];
  Selection? tracked;

  @override
  void addEditOperation(IRange range, String? text) {
    ops.add(<dynamic>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
      text,
    ]);
  }

  @override
  String trackSelection(Selection selection) {
    tracked = selection;
    return '0';
  }
}

class _Helper implements ICursorStateComputerDataForLineComment {
  _Helper(this.selection);
  final Selection selection;

  @override
  Selection getTrackedSelection(String id) => selection;
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch459_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

Map<String, dynamic> _run(List<String> lines, List<int> sel, int type,
    bool insertSpace, bool ignoreEmptyLines, _Comments comments) {
  final model = _Model(lines);
  final command = LineCommentCommand(
    _Service(comments),
    Selection(sel[0], sel[1], sel[2], sel[3]),
    4,
    type,
    insertSpace,
    ignoreEmptyLines,
  );
  final builder = _Builder();
  command.getEditOperations(model, builder);
  final Selection cursor =
      command.computeCursorState(model, _Helper(builder.tracked!));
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

  const _Comments comments = _Comments(
    lineCommentToken: '//',
    blockCommentStartToken: '/*',
    blockCommentEndToken: '*/',
  );

  add('toggleAdd', _run(<String>['first', 'second'], <int>[1, 1, 1, 1],
      Type.Toggle, true, false, comments));
  add('toggleRemove', _run(<String>['// first', '// second'], <int>[1, 1, 1, 1],
      Type.Toggle, true, false, comments));
  add('forceAddOnCommented', _run(<String>['// first'], <int>[1, 1, 1, 1],
      Type.ForceAdd, true, false, comments));
  add('forceRemove', _run(<String>['// first'], <int>[1, 1, 1, 1],
      Type.ForceRemove, true, false, comments));
  add('noLineCommentFallbackBlock', _run(<String>['first'], <int>[1, 1, 1, 1],
      Type.Toggle, true, false,
      const _Comments(blockCommentStartToken: '/*', blockCommentEndToken: '*/')));
  add('ignoreEmptyLines',
      _run(<String>['first', '   ', 'second'], <int>[1, 1, 3, 1], Type.Toggle,
          true, true, comments));
  add('insertSpaceFalse', _run(<String>['first'], <int>[1, 1, 1, 1],
      Type.Toggle, false, false, comments));

  test('LineCommentCommand matches the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
