import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/insert_final_new_line/browser/insert_final_new_line.dart'
    as ifnl;
import 'package:semi_design_flutter/src/monaco/editor/contrib/long_lines_helper/browser/long_lines_helper.dart'
    as llh;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;

void main() {
  group('insertFinalNewLine.ts (1:1)', () {
    test('action id / label / precondition', () {
      final action = ifnl.InsertFinalNewLineAction();
      expect(action.id, 'editor.action.insertFinalNewLine');
      expect(ifnl.InsertFinalNewLineAction.ID, 'editor.action.insertFinalNewLine');
      expect(action.precondition, isNotNull);
    });

    test('run with no selection is a no-op', () {
      final editor = _FakeEditor(null);
      ifnl.InsertFinalNewLineAction().run(Object(), editor);
      expect(editor.undoStops, 0);
      expect(editor.executedCommands, isNull);
    });

    test('run pushes undo stops around a single InsertFinalNewLineCommand', () {
      final editor = _FakeEditor(Selection(1, 1, 1, 1));
      ifnl.InsertFinalNewLineAction().run(Object(), editor);
      expect(editor.undoStops, 2);
      expect(editor.executedSource, 'editor.action.insertFinalNewLine');
      expect(editor.executedCommands?.length, 1);
    });
  });

  group('longLinesHelper.ts (1:1)', () {
    test('contribution id + static get', () {
      expect(llh.LongLinesHelper.ID, 'editor.contrib.longLinesHelper');
    });

    test('mouse down on long content text updates stopRenderingLineAfter to -1', () {
      final editor = _FakeLongLinesEditor(
        stopRenderingLineAfter: 120,
        targetType: llh.MouseTargetTypeForLongLines.CONTENT_TEXT,
        column: 200,
      );
      llh.LongLinesHelper(editor);
      editor.fireMouseDown();
      expect(editor.updatedOptions, isNotNull);
      expect(editor.updatedOptions!['stopRenderingLineAfter'], -1);
    });

    test('mouse down on short column does not update options', () {
      final editor = _FakeLongLinesEditor(
        stopRenderingLineAfter: 120,
        targetType: llh.MouseTargetTypeForLongLines.CONTENT_TEXT,
        column: 50,
      );
      llh.LongLinesHelper(editor);
      editor.fireMouseDown();
      expect(editor.updatedOptions, isNull);
    });

    test('mouse down on gutter (not CONTENT_TEXT) does not update options', () {
      final editor = _FakeLongLinesEditor(
        stopRenderingLineAfter: 120,
        targetType: 10,
        column: 200,
      );
      llh.LongLinesHelper(editor);
      editor.fireMouseDown();
      expect(editor.updatedOptions, isNull);
    });

    test('stopRenderingLineAfter < 0 disables the behaviour', () {
      final editor = _FakeLongLinesEditor(
        stopRenderingLineAfter: -1,
        targetType: llh.MouseTargetTypeForLongLines.CONTENT_TEXT,
        column: 200,
      );
      llh.LongLinesHelper(editor);
      editor.fireMouseDown();
      expect(editor.updatedOptions, isNull);
    });
  });
}

class _FakeEditor implements ifnl.ICodeEditorForInsertFinalNewLine {
  _FakeEditor(this.selection);
  final Object? selection;
  int undoStops = 0;
  List<Object>? executedCommands;
  String? executedSource;
  @override
  Object? getSelection() => selection;
  @override
  void pushUndoStop() => undoStops++;
  @override
  void executeCommands(String source, List<Object> commands) {
    executedSource = source;
    executedCommands = commands;
  }
}

class _FakeLongLinesEditor implements llh.ICodeEditorForLongLines {
  _FakeLongLinesEditor({
    required this.stopRenderingLineAfter,
    required this.targetType,
    required this.column,
  });

  final num stopRenderingLineAfter;
  final int targetType;
  final int column;
  void Function(Object e)? _handler;
  void registerOnMouseDown(void Function(Object e) h) => _handler = h;
  Map<String, Object?>? updatedOptions;

  void fireMouseDown() {
    _handler?.call(<String, Object?>{
      'target': <String, Object?>{
        'type': targetType,
        'position': <String, Object?>{'column': column},
      },
    });
  }

  @override
  Object? getContribution(String id) => null;
  @override
  void Function(void Function(Object e))? get onMouseDown => registerOnMouseDown;
  @override
  Object getOption(Object option) => stopRenderingLineAfter;
  @override
  void updateOptions(Map<String, Object?> options) => updatedOptions = options;
}
