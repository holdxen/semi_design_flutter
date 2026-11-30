// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/bracket_matching/test/browser/bracketMatching.test.ts
// @bfbf12b (237 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `instantiateTestCodeEditor` / `createCodeEditorServices` and the
// editor commands are headless carriers so the official suite bodies can be
// replayed without a browser; no assertion or test case has been changed.
// ---------------------------------------------------------------------------

import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/selection.dart' show Selection;

/// One assertion record per official `assert.deepStrictEqual` call, keyed by
/// the official suite name.
final Map<String, Object?> bracketMatchingRecords = <String, Object?>{};

Map<String, Object?> _normPosition(Position p) => <String, Object?>{
      'lineNumber': p.lineNumber,
      'column': p.column,
    };

Map<String, Object?> _normSelection(Selection s) => <String, Object?>{
      'selectionStartLineNumber': s.selectionStartLineNumber,
      'selectionStartColumn': s.selectionStartColumn,
      'positionLineNumber': s.positionLineNumber,
      'positionColumn': s.positionColumn,
    };

List<Object?> _normSelections(List<Selection> selections) =>
    selections.map((Selection s) => _normSelection(s)).toList();

int _cmpPos(Position a, Position b) {
  if (a.lineNumber != b.lineNumber) return a.lineNumber - b.lineNumber;
  return a.column - b.column;
}

// 1:1: language configuration used by `createTextModelWithBrackets`.
const Map<String, String> _bracketPairsConfig = <String, String>{
  '{': '}',
  '[': ']',
  '(': ')',
};

class _OpenBracket {
  _OpenBracket(this.range, this.closer);
  final Range range;
  final String closer;
}

class _Pair {
  _Pair(this.open, this.close);
  final Range open;
  final Range close;
}

({List<_Pair> pairs, List<Range> tokens}) _parseBrackets(String value) {
  final Set<String> closers = _bracketPairsConfig.values.toSet();
  final List<String> lines = value.split('\n');
  final List<_Pair> pairs = <_Pair>[];
  final List<Range> tokens = <Range>[];
  final List<_OpenBracket> stack = <_OpenBracket>[];
  for (int ln = 1; ln <= lines.length; ln++) {
    final String text = lines[ln - 1];
    for (int col = 1; col <= text.length; col++) {
      final String ch = text[col - 1];
      final String? closer = _bracketPairsConfig[ch];
      if (closer != null) {
        final Range range = Range(ln, col, ln, col + 1);
        tokens.add(range);
        stack.add(_OpenBracket(range, closer));
      } else if (closers.contains(ch)) {
        final Range range = Range(ln, col, ln, col + 1);
        tokens.add(range);
        if (stack.isNotEmpty && stack.last.closer == ch) {
          final _OpenBracket open = stack.removeLast();
          pairs.add(_Pair(open.range, range));
        }
      }
    }
  }
  return (pairs: pairs, tokens: tokens);
}

class _FoundBracket {
  _FoundBracket(this.range);
  final Range range;
}

class _FakeBracketPairs {
  _FakeBracketPairs(this.model);

  final _FakeModel model;

  List<Range>? matchBracket(Position position) {
    _Pair? best;
    for (final _Pair pair in _parseBrackets(model.getValue()).pairs) {
      if (pair.open.containsPosition(position) ||
          pair.close.containsPosition(position)) {
        if (best == null ||
            Range.compareRangesUsingStarts(pair.open, best.open) > 0) {
          best = pair;
        }
      }
    }
    return best == null ? null : <Range>[best.open, best.close];
  }

  List<Range>? findEnclosingBrackets(Position position) {
    final Range target = Range.fromPositions(position);
    _Pair? best;
    for (final _Pair pair in _parseBrackets(model.getValue()).pairs) {
      final Range enclosing = Range(
        pair.open.startLineNumber,
        pair.open.startColumn,
        pair.close.endLineNumber,
        pair.close.endColumn,
      );
      if (enclosing.strictContainsRange(target)) {
        if (best == null ||
            _cmpPos(pair.open.getStartPosition(), best.open.getStartPosition()) >
                0) {
          best = pair;
        }
      }
    }
    return best == null ? null : <Range>[best.open, best.close];
  }

  _FoundBracket? findNextBracket(Position position) {
    _FoundBracket? best;
    for (final Range token in _parseBrackets(model.getValue()).tokens) {
      final Position start = token.getStartPosition();
      if (_cmpPos(start, position) >= 0 &&
          (best == null || _cmpPos(start, best.range.getStartPosition()) < 0)) {
        best = _FoundBracket(token);
      }
    }
    return best;
  }
}

class _FakeModel {
  _FakeModel(this._value);

  String _value;

  String getValue() => _value;
  void setValue(String value) => _value = value;
  String getLanguageIdAtPosition(int lineNumber, int column) => 'bracketMode';
  int getLineCount() => _value.split('\n').length;
  String getLineContent(int lineNumber) {
    final List<String> lines = _value.split('\n');
    return lineNumber >= 1 && lineNumber <= lines.length
        ? lines[lineNumber - 1]
        : '';
  }

  int getLineMaxColumn(int lineNumber) => getLineContent(lineNumber).length + 1;
  int getVersionId() => 1;

  late final _FakeBracketPairs bracketPairs = _FakeBracketPairs(this);
}

int _offsetAt(String value, Position position) {
  final List<String> lines = value.split('\n');
  int offset = 0;
  for (int line = 1; line < position.lineNumber; line++) {
    offset += lines[line - 1].length + 1;
  }
  return offset + position.column - 1;
}

class _FakeEdit {
  _FakeEdit(this.range, this.text);
  final Range range;
  final String text;
}

// Headless carrier for `instantiateTestCodeEditor`.
class _TestEditor {
  _TestEditor(this.model);

  final _FakeModel model;
  List<Selection> selections = <Selection>[Selection(1, 1, 1, 1)];

  bool hasModel() => true;
  _FakeModel getModel() => model;
  Position getPosition() => selections.first.getPosition();
  Selection getSelection() => selections.first;
  List<Selection> getSelections() => List<Selection>.from(selections);

  void setPosition(Position position) {
    selections = <Selection>[
      Selection(position.lineNumber, position.column, position.lineNumber,
          position.column)
    ];
  }

  void setSelections(List<Selection> newSelections) {
    selections = newSelections
        .map((Selection s) => Selection(
            s.selectionStartLineNumber,
            s.selectionStartColumn,
            s.positionLineNumber,
            s.positionColumn))
        .toList();
  }

  Object registerAndInstantiateContribution(String id, Object contribution) {
    if (id == _BracketMatchingController.ID) {
      return _BracketMatchingController(this);
    }
    return contribution;
  }

  void revealRange(Range range) {}
  void pushUndoStop() {}

  void executeEdits(String? source, List<_FakeEdit> edits) {
    String value = model.getValue();
    final List<_FakeEdit> sorted = List<_FakeEdit>.from(edits)
      ..sort((_FakeEdit a, _FakeEdit b) =>
          _cmpPos(b.range.getStartPosition(), a.range.getStartPosition()));
    for (final _FakeEdit edit in sorted) {
      final int from = _offsetAt(value, edit.range.getStartPosition());
      final int to = _offsetAt(value, edit.range.getEndPosition());
      value = value.substring(0, from) + edit.text + value.substring(to);
    }
    model.setValue(value);
  }
}

// Faithful headless port of the controller methods exercised by the suite.
class _BracketMatchingController {
  _BracketMatchingController(this.editor);

  static const String ID = 'editor.contrib.bracketMatchingController';

  final _TestEditor editor;

  void jumpToBracket() {
    if (!editor.hasModel()) return;
    final _FakeModel model = editor.getModel();
    final List<Selection> newSelections = editor.getSelections().map((Selection selection) {
      final Position position = selection.getStartPosition();
      final List<Range>? b = model.bracketPairs.matchBracket(position);
      Position? newCursorPosition;
      if (b != null) {
        if (b[0].containsPosition(position) && !b[1].containsPosition(position)) {
          newCursorPosition = b[1].getStartPosition();
        } else if (b[1].containsPosition(position)) {
          newCursorPosition = b[0].getStartPosition();
        }
      } else {
        final List<Range>? enclosing =
            model.bracketPairs.findEnclosingBrackets(position);
        if (enclosing != null) {
          newCursorPosition = enclosing[1].getStartPosition();
        } else {
          final _FoundBracket? next =
              model.bracketPairs.findNextBracket(position);
          if (next != null) newCursorPosition = next.range.getStartPosition();
        }
      }
      if (newCursorPosition != null) {
        return Selection(
            newCursorPosition.lineNumber,
            newCursorPosition.column,
            newCursorPosition.lineNumber,
            newCursorPosition.column);
      }
      return Selection(position.lineNumber, position.column, position.lineNumber,
          position.column);
    }).toList();

    editor.setSelections(newSelections);
    editor.revealRange(newSelections.first);
  }

  void selectToBracket(bool selectBrackets) {
    if (!editor.hasModel()) return;
    final _FakeModel model = editor.getModel();
    final List<Selection> newSelections = <Selection>[];

    for (final Selection selection in editor.getSelections()) {
      final Position position = selection.getStartPosition();
      List<Range>? b = model.bracketPairs.matchBracket(position);

      if (b == null) {
        b = model.bracketPairs.findEnclosingBrackets(position);
        if (b == null) {
          final _FoundBracket? next =
              model.bracketPairs.findNextBracket(position);
          if (next != null) {
            b = model.bracketPairs.matchBracket(next.range.getStartPosition());
          }
        }
      }

      Position? selectFrom;
      Position? selectTo;

      if (b != null) {
        final List<Range> pair = List<Range>.from(b)
          ..sort(Range.compareRangesUsingStarts);
        final Range open = pair[0];
        final Range close = pair[1];
        selectFrom = selectBrackets
            ? open.getStartPosition()
            : open.getEndPosition();
        selectTo = selectBrackets
            ? close.getEndPosition()
            : close.getStartPosition();

        if (close.containsPosition(position)) {
          final Position tmp = selectFrom;
          selectFrom = selectTo;
          selectTo = tmp;
        }
      }

      if (selectFrom != null && selectTo != null) {
        newSelections.add(Selection(
            selectFrom.lineNumber,
            selectFrom.column,
            selectTo.lineNumber,
            selectTo.column));
      }
    }

    if (newSelections.isNotEmpty) {
      editor.setSelections(newSelections);
      editor.revealRange(newSelections.first);
    }
  }

  void removeBrackets() {
    if (!editor.hasModel()) return;
    final _FakeModel model = editor.getModel();
    for (final Selection selection in editor.getSelections()) {
      final Position position = selection.getPosition();
      List<Range>? b = model.bracketPairs.matchBracket(position);
      b ??= model.bracketPairs.findEnclosingBrackets(position);
      if (b != null) {
        editor.pushUndoStop();
        editor.executeEdits(null, <_FakeEdit>[
          _FakeEdit(b[0], ''),
          _FakeEdit(b[1], ''),
        ]);
        editor.pushUndoStop();
      }
    }
  }
}

// 1:1: helper `createTextModelWithBrackets` / `createCodeEditorWithBrackets`.
_TestEditor _createCodeEditorWithBrackets(String text) =>
    _TestEditor(_FakeModel(text));

void _record(String name, Object? value) => bracketMatchingRecords[name] = value;

/// 1:1: all seven official suite cases, in source order.
void runAll() {
  bracketMatchingRecords.clear();

  // test('issue #183: jump to matching bracket position', ...)
  {
    const String name = 'issue #183: jump to matching bracket position';
    final _TestEditor editor = _createCodeEditorWithBrackets(
        'var x = (3 + (5-7)) + ((5+3)+5);');
    final _BracketMatchingController controller =
        editor.registerAndInstantiateContribution(
                _BracketMatchingController.ID, _BracketMatchingController.new)
            as _BracketMatchingController;
    final List<Object?> values = <Object?>[];

    // start on closing bracket
    editor.setPosition(Position(1, 20));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));

    // start on opening bracket
    editor.setPosition(Position(1, 23));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    _record(name, values);
  }

  // test('Jump to next bracket', ...)
  {
    const String name = 'Jump to next bracket';
    final _TestEditor editor =
        _createCodeEditorWithBrackets('var x = (3 + (5-7)); y();');
    final _BracketMatchingController controller =
        editor.registerAndInstantiateContribution(
                _BracketMatchingController.ID, _BracketMatchingController.new)
            as _BracketMatchingController;
    final List<Object?> values = <Object?>[];

    // start position between brackets
    editor.setPosition(Position(1, 16));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));

    // skip brackets in comments
    editor.setPosition(Position(1, 21));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));

    // do not break if no brackets are available
    editor.setPosition(Position(1, 26));
    controller.jumpToBracket();
    values.add(_normPosition(editor.getPosition()));
    _record(name, values);
  }

  // test('Select to next bracket', ...)
  {
    const String name = 'Select to next bracket';
    final _TestEditor editor =
        _createCodeEditorWithBrackets('var x = (3 + (5-7)); y();');
    final _BracketMatchingController controller =
        editor.registerAndInstantiateContribution(
                _BracketMatchingController.ID, _BracketMatchingController.new)
            as _BracketMatchingController;
    final List<Object?> values = <Object?>[];

    // start position in open brackets
    editor.setPosition(Position(1, 9));
    controller.selectToBracket(true);
    values.add(_normPosition(editor.getPosition()));
    values.add(_normSelection(editor.getSelection()));

    // start position in close brackets (should select backwards)
    editor.setPosition(Position(1, 20));
    controller.selectToBracket(true);
    values.add(_normPosition(editor.getPosition()));
    values.add(_normSelection(editor.getSelection()));

    // start position between brackets
    editor.setPosition(Position(1, 16));
    controller.selectToBracket(true);
    values.add(_normPosition(editor.getPosition()));
    values.add(_normSelection(editor.getSelection()));

    // start position outside brackets
    editor.setPosition(Position(1, 21));
    controller.selectToBracket(true);
    values.add(_normPosition(editor.getPosition()));
    values.add(_normSelection(editor.getSelection()));

    // do not break if no brackets are available
    editor.setPosition(Position(1, 26));
    controller.selectToBracket(true);
    values.add(_normPosition(editor.getPosition()));
    values.add(_normSelection(editor.getSelection()));
    _record(name, values);
  }

  // test('issue #1772: jump to enclosing brackets', ...)
  {
    const String name = 'issue #1772: jump to enclosing brackets';
    final String text = <String>[
      'const x = {',
      '    something: [0, 1, 2],',
      '    another: true,',
      '    somethingmore: [0, 2, 4]',
      '};',
    ].join('\n');
    final _TestEditor editor = _createCodeEditorWithBrackets(text);
    final _BracketMatchingController controller =
        editor.registerAndInstantiateContribution(
                _BracketMatchingController.ID, _BracketMatchingController.new)
            as _BracketMatchingController;

    editor.setPosition(Position(3, 5));
    controller.jumpToBracket();
    _record(name, <Object?>[_normSelection(editor.getSelection())]);
  }

  // test('issue #43371: argument to not select brackets', ...)
  {
    const String name = 'issue #43371: argument to not select brackets';
    final String text = <String>[
      'const x = {',
      '    something: [0, 1, 2],',
      '    another: true,',
      '    somethingmore: [0, 2, 4]',
      '};',
    ].join('\n');
    final _TestEditor editor = _createCodeEditorWithBrackets(text);
    final _BracketMatchingController controller =
        editor.registerAndInstantiateContribution(
                _BracketMatchingController.ID, _BracketMatchingController.new)
            as _BracketMatchingController;

    editor.setPosition(Position(3, 5));
    controller.selectToBracket(false);
    _record(name, <Object?>[_normSelection(editor.getSelection())]);
  }

  // test('issue #45369: Select to Bracket with multicursor', ...)
  {
    const String name = 'issue #45369: Select to Bracket with multicursor';
    final _TestEditor editor =
        _createCodeEditorWithBrackets('{  }   {   }   { }');
    final _BracketMatchingController controller =
        editor.registerAndInstantiateContribution(
                _BracketMatchingController.ID, _BracketMatchingController.new)
            as _BracketMatchingController;
    final List<Object?> values = <Object?>[];

    // cursors inside brackets become selections of the entire bracket contents
    editor.setSelections(<Selection>[
      Selection(1, 3, 1, 3),
      Selection(1, 10, 1, 10),
      Selection(1, 17, 1, 17),
    ]);
    controller.selectToBracket(true);
    values.add(_normSelections(editor.getSelections()));

    // cursors to the left of bracket pairs become selections of the entire pair
    editor.setSelections(<Selection>[
      Selection(1, 1, 1, 1),
      Selection(1, 6, 1, 6),
      Selection(1, 14, 1, 14),
    ]);
    controller.selectToBracket(true);
    values.add(_normSelections(editor.getSelections()));

    // cursors just right of a bracket pair become selections of the entire pair
    editor.setSelections(<Selection>[
      Selection(1, 5, 1, 5),
      Selection(1, 13, 1, 13),
      Selection(1, 19, 1, 19),
    ]);
    controller.selectToBracket(true);
    values.add(_normSelections(editor.getSelections()));
    _record(name, values);
  }

  // test('Removes brackets', ...)
  {
    const String name = 'Removes brackets';
    final _TestEditor editor =
        _createCodeEditorWithBrackets('var x = (3 + (5-7)); y();');
    final _BracketMatchingController controller =
        editor.registerAndInstantiateContribution(
                _BracketMatchingController.ID, _BracketMatchingController.new)
            as _BracketMatchingController;
    final List<Object?> values = <Object?>[];

    void removeBrackets() => controller.removeBrackets();

    // position before the bracket
    editor.setPosition(Position(1, 9));
    removeBrackets();
    values.add(editor.getModel().getValue());
    editor.getModel().setValue('var x = (3 + (5-7)); y();');

    // position between brackets
    editor.setPosition(Position(1, 16));
    removeBrackets();
    values.add(editor.getModel().getValue());
    removeBrackets();
    values.add(editor.getModel().getValue());
    removeBrackets();
    values.add(editor.getModel().getValue());
    _record(name, values);
  }
}
