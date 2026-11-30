// 1:1 replay of comment.ts.
// Truth: tool/ts2dart/_batch499_truth.cjs -> batch499_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange, Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/languages/language_configuration.dart'
    show CommentRule, LanguageConfiguration;
import '../lib/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        ResolvedLanguageConfiguration;
import '../lib/src/monaco/editor/contrib/comment/browser/block_comment_command.dart'
    show IEditOperationBuilderForBlockComment, ITextModelForBlockComment;
import '../lib/src/monaco/editor/contrib/comment/browser/line_comment_command.dart'
    show IEditOperationBuilderForLineComment, ITextModelForLineComment;
import '../lib/src/monaco/editor/contrib/comment/browser/comment.dart'
    show
        AddLineCommentAction,
        BlockCommentAction,
        RemoveLineCommentAction,
        ToggleCommentLineAction;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch499_truth.json').readAsStringSync())
        as Map<String, dynamic>);

List<int> _r(IRange range) => <int>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    ];

class _Disposable implements IDisposable {
  const _Disposable();
  @override
  void dispose() {}
}

class _LangService implements ILanguageConfigurationServiceForRegistry {
  final ResolvedLanguageConfiguration _resolved = ResolvedLanguageConfiguration(
    'plaintext',
    LanguageConfiguration(
      comments: CommentRule(
        lineComment: '//',
        blockComment: <String>['/*', '*/'],
      ),
    ),
  );

  @override
  IDisposable Function(dynamic, [dynamic, dynamic]) get onDidChange =>
      (dynamic listener, [dynamic a, dynamic b]) =>
      const _Disposable();

  @override
  IDisposable registerConfiguration(
      String languageId, Object configuration, [int? priority]) {
    return const _Disposable();
  }

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _resolved;
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.service);
  final Object service;
  @override
  Object? get(Object id) => service;
}

class _Tokenization {
  void tokenizeIfCheap(int lineNumber) {}
}

class _ModelOptions {
  final int indentSize = 4;
}

class _CommentsOptions {
  final bool insertSpace = true;
  final bool ignoreEmptyLines = true;
}

class _Model
    implements ITextModelForLineComment, ITextModelForBlockComment {
  _Model(this.lines);

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      lines[lineNumber - 1].indexOf(RegExp(r'\S')) + 1;

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'plaintext';

  @override
  Object get tokenization => _Tokenization();

  Object getOptions() => _ModelOptions();

  String getValueInRange(Range range, int eol) => lines[range.startLineNumber - 1]
      .substring(range.startColumn - 1, range.endColumn - 1);

  int getValueLengthInRange(Range range, int eol) =>
      range.endColumn - range.startColumn;

  Position modifyPosition(Position position, int offset) =>
      Position(position.lineNumber, position.column + offset);
}

class _Builder
    implements IEditOperationBuilderForLineComment, IEditOperationBuilderForBlockComment {
  final List<Map<String, Object?>> edits = <Map<String, Object?>>[];

  @override
  void addEditOperation(IRange range, String? text) {
    edits.add(<String, Object?>{'range': _r(range), 'text': text});
  }

  @override
  void addTrackedEditOperation(IRange range, String? text) {
    addEditOperation(range, text);
  }

  @override
  String trackSelection(Selection selection) => 'id';
}

class _Editor {
  _Editor(this.lines, this.selections);

  final List<String> lines;
  final List<Selection> selections;
  final List<Object?> calls = <Object?>[];

  bool hasModel() => true;
  Object getModel() => model;
  late final _Model model;

  Object getOption(Object option) => _CommentsOptions();

  List<Selection> getSelections() => selections;

  void pushUndoStop() => calls.add('undoStop');

  void executeCommands(String id, List<Object> commands) {
    final _Model m = model;
    final _Builder builder = _Builder();
    for (final Object command in commands) {
      (command as dynamic).getEditOperations(m, builder);
    }
    calls.add(<String, Object?>{'id': id, 'edits': builder.edits});
  }
}

_Editor _editor(List<String> lines, List<Selection> selections) {
  final _Editor editor = _Editor(lines, selections);
  editor.model = _Model(lines);
  return editor;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  void check(String name, Object action, List<String> lines,
      List<Selection> selections) {
    final _Editor editor = _editor(lines, selections);
    (action as dynamic).run(_Accessor(_LangService()), editor, null);
    expect(editor.calls, expected[name], reason: name);
  }

  test('comment actions match real TS truth', () {
    check('toggle', ToggleCommentLineAction(), <String>['abc'],
        <Selection>[Selection(1, 1, 1, 1)]);
    check('add', AddLineCommentAction(), <String>['abc'],
        <Selection>[Selection(1, 1, 1, 1)]);
    check('remove', RemoveLineCommentAction(), <String>['// abc'],
        <Selection>[Selection(1, 1, 1, 1)]);
    check('block', BlockCommentAction(), <String>['abc'],
        <Selection>[Selection(1, 1, 1, 4)]);
    check('multi', AddLineCommentAction(), <String>['abc', 'def'], <Selection>[
      Selection(2, 1, 2, 1),
      Selection(1, 1, 1, 1),
    ]);
  });
}
