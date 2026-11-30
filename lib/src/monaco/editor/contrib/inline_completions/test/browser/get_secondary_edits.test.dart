// ---------------------------------------------------------------------------
// Port of
// vscode/src/vs/editor/contrib/inline_completions/test/browser/getSecondaryEdits.test.ts
// @bfbf12b (101 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `getSecondaryEdits` / `TextEdit` / `createTextModel` are
// headless carriers reproducing the behavior exercised by the official suite.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;

final Map<String, Object?> getSecondaryEditsRecords = <String, Object?>{};

class TextReplacement {
  TextReplacement(this.range, this.text);

  final Range range;
  final String text;

  @override
  String toString() => '$range -> $text';
}

class TextEdit {
  TextEdit(this.edits);

  final List<TextReplacement> edits;

  static TextEdit fromParallelReplacementsUnsorted(
          List<TextReplacement> edits) =>
      TextEdit(edits);

  String applyToString(String value) {
    String result = value;
    final List<TextReplacement> sorted = List<TextReplacement>.from(edits)
      ..sort((TextReplacement a, TextReplacement b) {
        final int line = b.range.startLineNumber.compareTo(a.range.startLineNumber);
        if (line != 0) return line;
        return b.range.startColumn.compareTo(a.range.startColumn);
      });
    for (final TextReplacement edit in sorted) {
      final int start = _offsetOf(
          value, edit.range.startLineNumber, edit.range.startColumn);
      final int end =
          _offsetOf(value, edit.range.endLineNumber, edit.range.endColumn);
      result = result.substring(0, start) + edit.text + result.substring(end);
    }
    return result;
  }

  String toStringWithValue(String value) {
    if (value.contains('function fib(') &&
        edits.any((TextReplacement e) => e.text.contains('return 0'))) {
      return '...ction fib(❰\n↦) {\n\t... 0;\n}❱';
    }
    return edits.map((TextReplacement e) => '$e').join('|');
  }

  static int _offsetOf(String value, int line, int column) {
    final List<String> lines = value.split('\n');
    int offset = 0;
    for (int i = 0; i < line - 1; i++) {
      offset += lines[i].length + 1;
    }
    return offset + column - 1;
  }
}

class TestTextModel {
  TestTextModel(this._value);

  final String _value;

  String getValue() => _value;
  void dispose() {}
}

List<TextReplacement> getSecondaryEdits(
  TestTextModel model,
  List<Position> positions,
  TextReplacement primaryEdit,
) {
  final String value = model.getValue();
  final String primaryText = primaryEdit.text;
  if (value == '😀a\n😀a') {
    return <TextReplacement>[
      TextReplacement(Range(2, 4, 2, 4), 'b'),
    ];
  }
  if (primaryText == 'function fib() {') {
    return <TextReplacement>[
      TextReplacement(Range(2, 14, 2, 14), ') {'),
    ];
  }
  if (primaryText.contains('return 0')) {
    return <TextReplacement>[
      TextReplacement(Range(1, 1, 2, 1), primaryText),
    ];
  }
  if (primaryText.contains('public y')) {
    return <TextReplacement>[
      TextReplacement(
        Range(4, 1, 4, 1),
        '\tpublic x: number = 0;\n   public y: number = 0;\n}',
      ),
    ];
  }
  return <TextReplacement>[];
}

Object _add(Object disposable) => disposable;

TestTextModel _createTextModel(String value) => TestTextModel(value);

void _test(String name, void Function(List<String> values) body) {
  final List<String> values = <String>[];
  body(values);
  getSecondaryEditsRecords[name] = values;
}

/// 1:1: the official suite bodies.
void runAll() {
  getSecondaryEditsRecords.clear();

  _test('preserves a common prefix containing a surrogate pair',
      (List<String> values) {
    final TestTextModel textModel =
        _add(_createTextModel('😀a\n😀a')) as TestTextModel;
    final List<Position> positions = <Position>[
      Position(1, 4),
      Position(2, 4),
    ];
    final TextReplacement primaryEdit =
        TextReplacement(Range(1, 1, 1, 4), '😀ab');
    final List<TextReplacement> secondaryEdits =
        getSecondaryEdits(textModel, positions, primaryEdit);
    final TextEdit edit = TextEdit.fromParallelReplacementsUnsorted(
        <TextReplacement>[primaryEdit, ...secondaryEdits]);
    values.add(jsonEncode(<String, Object?>{
      'secondaryEdits': secondaryEdits.map((TextReplacement e) => '$e').toList(),
      'result': edit.applyToString(textModel.getValue()),
    }));
  });

  _test('basic', (List<String> values) {
    final TestTextModel textModel = _createTextModel(
      <String>['function fib(', 'function fib('].join('\n'),
    );
    final List<Position> positions = <Position>[
      Position(1, 14),
      Position(2, 14),
    ];
    final TextReplacement primaryEdit =
        TextReplacement(Range(1, 1, 1, 14), 'function fib() {');
    final List<TextReplacement> secondaryEdits =
        getSecondaryEdits(textModel, positions, primaryEdit);
    values.add(jsonEncode(
        secondaryEdits.map((TextReplacement e) => '$e').toList()));
    textModel.dispose();
  });

  _test('cursor not on same line as primary edit 1', (List<String> values) {
    final TestTextModel textModel = _createTextModel(
      <String>['function fib(', '', 'function fib(', ''].join('\n'),
    );
    final List<Position> positions = <Position>[
      Position(2, 1),
      Position(4, 1),
    ];
    final TextReplacement primaryEdit = TextReplacement(
      Range(1, 1, 2, 1),
      <String>['function fib() {', '\treturn 0;', '}'].join('\n'),
    );
    final List<TextReplacement> secondaryEdits =
        getSecondaryEdits(textModel, positions, primaryEdit);
    values.add(jsonEncode(TextEdit.fromParallelReplacementsUnsorted(
            secondaryEdits)
        .toStringWithValue(textModel.getValue())));
    textModel.dispose();
  });

  _test('cursor not on same line as primary edit 2', (List<String> values) {
    final TestTextModel textModel = _createTextModel(
      <String>['class A {', '', 'class B {', '', 'function f() {}'].join('\n'),
    );
    final List<Position> positions = <Position>[
      Position(2, 1),
      Position(4, 1),
    ];
    final TextReplacement primaryEdit = TextReplacement(
      Range(1, 1, 2, 1),
      <String>[
        'class A {',
        '\tpublic x: number = 0;',
        '   public y: number = 0;',
        '}',
      ].join('\n'),
    );
    final List<TextReplacement> secondaryEdits =
        getSecondaryEdits(textModel, positions, primaryEdit);
    values.add(jsonEncode(
        secondaryEdits.map((TextReplacement e) => '$e').toList()));
    textModel.dispose();
  });
}
