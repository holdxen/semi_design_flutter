// 1:1 replay of wordOperations.ts command run behavior.
// Truth: tool/ts2dart/_batch477_truth.cjs -> batch477_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/cursor_common.dart' show ICursorSimpleModel;
import '../lib/src/monaco/editor/common/cursor/cursor_word_operations.dart'
    show ITextModelForWordOperations;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/browser/editor_extensions_contracts.dart'
    show ServicesAccessor;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/languages/language_configuration.dart'
    show AutoClosingPairs, StandardAutoClosingPairConditional;
import '../lib/src/monaco/editor/contrib/word_operations/browser/word_operations.dart'
    show
        CursorWordLeft,
        CursorWordEndRight,
        CursorWordStartLeft,
        DeleteInsideWord,
        DeleteWordLeft;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch477_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _FakeEditor implements ICursorSimpleModel, ITextModelForWordOperations {
  _FakeEditor() : calls = <String>[];

  final List<String> calls;

  Object getModel() => this;
  int getLineCount() => 3;
  int getLineMaxColumn(int n) => 10;
  String getLineContent(int n) => 'abc def';
  String getLanguageId() => 'plaintext';
  @override
  int getLineMinColumn(int n) => 1;
  @override
  int getLineFirstNonWhitespaceColumn(int n) => 1;
  @override
  int getLineLastNonWhitespaceColumn(int n) => 7;
  @override
  Position normalizePosition(Position pos, int affinity) => pos;
  @override
  int getLineIndentColumn(int n) => 1;

  void pushStackElement() => calls.add('pushModel');
  bool hasModel() => true;
  Object getOption(Object key) => (key == EditorOption.wordSeparators ||
              key == EditorOption.autoClosingBrackets ||
              key == EditorOption.autoClosingQuotes ||
              key == EditorOption.autoClosingDelete)
          ? ''
          : <String>[];
  List<Selection> getSelections() => <Selection>[Selection(1, 5, 1, 5)];
  Object getViewModel() => this;
  void setCursorStates(Object? src, int reason, List<Object?> states) {
    calls.add('set:$src:$reason:${states.map((Object? s) {
      final dynamic m = (s as dynamic).modelState;
      return '${m.selection.selectionStartLineNumber},'
          '${m.selection.selectionStartColumn}-'
          '${m.position.lineNumber},${m.position.column}';
    }).join('|')}');
  }

  List<Range> getCursorAutoClosedCharacters() => <Range>[];
  void revealPosition(Object p, int scrollType) => calls.add('reveal');
  @override
  String getValueInRange(Range range) => '';

  void pushUndoStop() => calls.add('undoStop');
  void executeCommands(String id, List<Object?> commands) =>
      calls.add('exec:$id:${commands.length}');
}

class _LangConfig {
  _LanguageConfiguration getLanguageConfiguration(String languageId) =>
      _LanguageConfiguration();
}

class _LanguageConfiguration {
  AutoClosingPairs getAutoClosingPairs() =>
      AutoClosingPairs(const <StandardAutoClosingPairConditional>[]);
}

class _Accessor implements ServicesAccessor {
  @override
  T get<T>(Object serviceId) => _LangConfig() as T;
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('word operation commands match the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{};
    void runMove(String name, Object command) {
      final editor = _FakeEditor();
      (command as dynamic).runEditorCommand(Object(), editor, null);
      actual[name] = editor.calls;
    }

    runMove('move_cursorWordStartLeft', CursorWordStartLeft());
    runMove('move_cursorWordEndRight', CursorWordEndRight());
    runMove('move_cursorWordLeft', CursorWordLeft());

    final deleteEditor = _FakeEditor();
    DeleteWordLeft().runEditorCommand(_Accessor(), deleteEditor, null);
    actual['delete'] = deleteEditor.calls;

    final insideEditor = _FakeEditor();
    DeleteInsideWord().run(Object(), insideEditor, <String, Object?>{'onlyWord': true});
    actual['deleteInsideWord'] = insideEditor.calls;

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
