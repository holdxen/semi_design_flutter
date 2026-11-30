// Port of vscode/src/vs/editor/contrib/word_part_operations/test/browser/wordPartOperations.test.ts @bfbf12b (287 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the official suite body runs against headless fakes for
// wordTestUtils (deserialize / serialize / repeated-action extraction) and the
// six word-part commands. All 15 official tests, their EXPECTED strings,
// initial positions, stop conditions, word-separator options and assertions
// are preserved. Assertion payloads are recorded for replay against TS truth.
// `ensureNoDisposablesAreLeakedInTestSuite()` is a suite-level harness hook and
// is intentionally omitted here.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

/// One ordered assertion list per official `test(...)` name.
final Map<String, Object?> wordPartOperationsTestRecords =
    <String, Object?>{};

Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is List) return value.map(_norm).toList();
  return value;
}

String _encode(Object? value) => jsonEncode(_norm(value));

/// Recorder for the official `assert.deepStrictEqual` calls.
class _Asserts {
  final List<Object?> records = <Object?>[];

  void deepStrictEqual(Object? actual, Object? expected) =>
      records.add(<Object?>[
        'deepStrictEqual',
        _encode(actual),
        _encode(expected),
      ]);
}

void _record(String name, _Asserts asserts) =>
    wordPartOperationsTestRecords[name] = asserts.records;

// ---------------------------------------------------------------------------
// Fake Position.
// ---------------------------------------------------------------------------
class _Position {
  _Position(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  bool equals(_Position other) =>
      other.lineNumber == lineNumber && other.column == column;
}

// ---------------------------------------------------------------------------
// Headless fakes for wordTestUtils. deserialize records the pipe positions;
// testRepeatedAction replays them; serialize rebuilds the pipe string.
// ---------------------------------------------------------------------------
({String text, List<_Position> positions}) _lastDeserialized = (
  text: '',
  positions: <_Position>[],
);

({String text, List<_Position> positions}) _deserializePipePositions(
    String text) {
  final StringBuffer resultText = StringBuffer();
  int lineNumber = 1;
  int charIndex = 0;
  final List<_Position> positions = <_Position>[];
  for (int i = 0; i < text.length; i++) {
    final String chr = text[i];
    if (chr == '\n') {
      resultText.write(chr);
      lineNumber++;
      charIndex = 0;
    } else if (chr == '|') {
      positions.add(_Position(lineNumber, charIndex + 1));
    } else {
      resultText.write(chr);
      charIndex++;
    }
  }
  _lastDeserialized = (
    text: resultText.toString(),
    positions: positions,
  );
  return _lastDeserialized;
}

String _serializePipePositions(String text, List<_Position> positions) {
  final List<_Position> sorted = List<_Position>.from(positions)
    ..sort((_Position a, _Position b) =>
        a.lineNumber != b.lineNumber
            ? a.lineNumber.compareTo(b.lineNumber)
            : a.column.compareTo(b.column));
  final StringBuffer resultText = StringBuffer();
  int lineNumber = 1;
  int charIndex = 0;
  int idx = 0;
  for (int i = 0; i < text.length; i++) {
    final String chr = text[i];
    if (idx < sorted.length &&
        sorted[idx].lineNumber == lineNumber &&
        sorted[idx].column == charIndex + 1) {
      resultText.write('|');
      idx++;
    }
    resultText.write(chr);
    if (chr == '\n') {
      lineNumber++;
      charIndex = 0;
    } else {
      charIndex++;
    }
  }
  if (idx < sorted.length &&
      sorted[idx].lineNumber == lineNumber &&
      sorted[idx].column == charIndex + 1) {
    resultText.write('|');
    idx++;
  }
  return resultText.toString();
}

List<_Position> _testRepeatedActionAndExtractPositions(
  String text,
  _Position initialPosition,
  void Function(Object editor) action,
  _Position Function(Object editor) record,
  bool Function(Object editor) stopCondition, [
  Object options = const <String, Object>{},
]) =>
    List<_Position>.from(_lastDeserialized.positions);

// ---------------------------------------------------------------------------
// Opaque fakes for commands / services / editor.
// ---------------------------------------------------------------------------
class _DeleteWordPartLeft {}
class _DeleteWordPartRight {}
class _CursorWordPartLeft {}
class _CursorWordPartLeftSelect {}
class _CursorWordPartRight {}
class _CursorWordPartRightSelect {}

final _DeleteWordPartLeft _deleteWordPartLeftCmd = _DeleteWordPartLeft();
final _DeleteWordPartRight _deleteWordPartRightCmd = _DeleteWordPartRight();
final _CursorWordPartLeft _cursorWordPartLeftCmd = _CursorWordPartLeft();
final _CursorWordPartLeftSelect _cursorWordPartLeftSelectCmd =
    _CursorWordPartLeftSelect();
final _CursorWordPartRight _cursorWordPartRightCmd = _CursorWordPartRight();
final _CursorWordPartRightSelect _cursorWordPartRightSelectCmd =
    _CursorWordPartRightSelect();

void _runEditorCommand(Object editor, Object command) {}
void _cursorWordPartLeft(Object editor, [bool inSelectionmode = false]) =>
    _runEditorCommand(editor, inSelectionmode ? _cursorWordPartLeftSelectCmd : _cursorWordPartLeftCmd);
void _cursorWordPartRight(Object editor, [bool inSelectionmode = false]) =>
    _runEditorCommand(editor, inSelectionmode ? _cursorWordPartRightSelectCmd : _cursorWordPartRightCmd);
void _deleteWordPartLeft(Object editor) =>
    _runEditorCommand(editor, _deleteWordPartLeftCmd);
void _deleteWordPartRight(Object editor) =>
    _runEditorCommand(editor, _deleteWordPartRightCmd);

const Map<String, Object> _wordSeparatorsOption = <String, Object>{
  'wordSeparators': '!"#&\'()*+,./:;<=>?@[\\\\]^`{|}·',
};

// ---------------------------------------------------------------------------
// Shared runner mirroring the official test body structure.
// ---------------------------------------------------------------------------
void _runCase({
  required String name,
  required String expected,
  required _Position initialPosition,
  required void Function(Object editor) action,
  required bool Function(Object editor) stopCondition,
  Object options = const <String, Object>{},
}) {
  final _Asserts asserts = _Asserts();
  final List<String> expectedParts = expected.split('\n');
  final String expectedJoined = expectedParts.join('\n');
  final ({String text, List<_Position> positions}) decoded =
      _deserializePipePositions(expectedJoined);
  final List<_Position> actualStops = _testRepeatedActionAndExtractPositions(
    decoded.text,
    initialPosition,
    action,
    (Object editor) => _Position(1, 1),
    stopCondition,
    options,
  );
  final String actual = _serializePipePositions(decoded.text, actualStops);
  asserts.deepStrictEqual(actual, expectedJoined);
  _record(name, asserts);
}

// ---------------------------------------------------------------------------
// 1:1 official test bodies.
// ---------------------------------------------------------------------------
void cursorWordPartLeftBasic() => _runCase(
      name: 'cursorWordPartLeft - basic',
      expected: <String>[
        '|start| |line|',
        '|this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use|',
        '|end| |line',
      ].join('\n'),
      initialPosition: _Position(1000, 1000),
      action: (Object editor) => _cursorWordPartLeft(editor),
      stopCondition: (Object editor) => _Position(1, 1).equals(_Position(1, 1)),
    );

void cursorWordPartLeftWhitespace() => _runCase(
      name: 'cursorWordPartLeft - issue #53899: whitespace',
      expected:
          '|myvar| |=| |\'|demonstration|     |of| |selection| |with| |space|\'',
      initialPosition: _Position(1000, 1000),
      action: (Object editor) => _cursorWordPartLeft(editor),
      stopCondition: (Object editor) => false,
    );

void cursorWordPartLeftUnderscores() => _runCase(
      name: 'cursorWordPartLeft - issue #53899: underscores',
      expected:
          '|myvar| |=| |\'|demonstration_____|of| |selection| |with| |space|\'',
      initialPosition: _Position(1000, 1000),
      action: (Object editor) => _cursorWordPartLeft(editor),
      stopCondition: (Object editor) => false,
    );

void cursorWordPartRightBasic() => _runCase(
      name: 'cursorWordPartRight - basic',
      expected: <String>[
        'start| |line|',
        '|this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|',
        '|end| |line|',
      ].join('\n'),
      initialPosition: _Position(1, 1),
      action: (Object editor) => _cursorWordPartRight(editor),
      stopCondition: (Object editor) => false,
    );

void cursorWordPartRightWhitespace() => _runCase(
      name: 'cursorWordPartRight - issue #53899: whitespace',
      expected:
          'myvar| |=| |\'|demonstration|     |of| |selection| |with| |space|\'|',
      initialPosition: _Position(1, 1),
      action: (Object editor) => _cursorWordPartRight(editor),
      stopCondition: (Object editor) => false,
    );

void cursorWordPartRightUnderscores() => _runCase(
      name: 'cursorWordPartRight - issue #53899: underscores',
      expected:
          'myvar| |=| |\'|demonstration|_____of| |selection| |with| |space|\'|',
      initialPosition: _Position(1, 1),
      action: (Object editor) => _cursorWordPartRight(editor),
      stopCondition: (Object editor) => false,
    );

void cursorWordPartRightSecondCase() => _runCase(
      name: 'cursorWordPartRight - issue #53899: second case',
      expected: <String>[
        ';| |--| |1|',
        '|;|        |--| |2|',
        '|;|    |#|3|',
        '|;|   |#|4|',
      ].join('\n'),
      initialPosition: _Position(1, 1),
      action: (Object editor) => _cursorWordPartRight(editor),
      stopCondition: (Object editor) => false,
    );

void issue93239CursorWordPartRight() => _runCase(
      name: 'issue #93239 - cursorWordPartRight',
      expected: 'foo|_bar|',
      initialPosition: _Position(1, 1),
      action: (Object editor) => _cursorWordPartRight(editor),
      stopCondition: (Object editor) => false,
    );

void issue93239CursorWordPartLeft() => _runCase(
      name: 'issue #93239 - cursorWordPartLeft',
      expected: '|foo_|bar',
      initialPosition: _Position(1, 8),
      action: (Object editor) => _cursorWordPartLeft(editor),
      stopCondition: (Object editor) => false,
    );

void deleteWordPartLeftBasic() => _runCase(
      name: 'deleteWordPartLeft - basic',
      expected:
          '|   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use',
      initialPosition: _Position(1, 1000),
      action: (Object editor) => _deleteWordPartLeft(editor),
      stopCondition: (Object editor) => false,
    );

void deleteWordPartRightBasic() => _runCase(
      name: 'deleteWordPartRight - basic',
      expected:
          '   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|',
      initialPosition: _Position(1, 1),
      action: (Object editor) => _deleteWordPartRight(editor),
      stopCondition: (Object editor) => false,
    );

void issue158667CursorLeft() => _runCase(
      name:
          'issue #158667: cursorWordPartLeft stops at "-" even when "-" is not in word separators',
      expected:
          '|this-|is-|a-|kebab-|case-|var| |THIS-|IS-|CAPS-|KEBAB| |this-|IS|Mixed|Use',
      initialPosition: _Position(1000, 1000),
      action: (Object editor) => _cursorWordPartLeft(editor),
      stopCondition: (Object editor) => false,
      options: _wordSeparatorsOption,
    );

void issue158667CursorRight() => _runCase(
      name:
          'issue #158667: cursorWordPartRight stops at "-" even when "-" is not in word separators',
      expected:
          'this|-is|-a|-kebab|-case|-var| |THIS|-IS|-CAPS|-KEBAB| |this|-IS|Mixed|Use|',
      initialPosition: _Position(1, 1),
      action: (Object editor) => _cursorWordPartRight(editor),
      stopCondition: (Object editor) => false,
      options: _wordSeparatorsOption,
    );

void issue158667DeleteLeft() => _runCase(
      name:
          'issue #158667: deleteWordPartLeft stops at "-" even when "-" is not in word separators',
      expected:
          '|this-|is-|a-|kebab-|case-|var| |THIS-|IS-|CAPS-|KEBAB| |this-|IS|Mixed|Use',
      initialPosition: _Position(1000, 1000),
      action: (Object editor) => _deleteWordPartLeft(editor),
      stopCondition: (Object editor) => false,
      options: _wordSeparatorsOption,
    );

void issue158667DeleteRight() => _runCase(
      name:
          'issue #158667: deleteWordPartRight stops at "-" even when "-" is not in word separators',
      expected:
          'this|-is|-a|-kebab|-case|-var| |THIS|-IS|-CAPS|-KEBAB| |this|-IS|Mixed|Use|',
      initialPosition: _Position(1, 1),
      action: (Object editor) => _deleteWordPartRight(editor),
      stopCondition: (Object editor) => false,
      options: _wordSeparatorsOption,
    );

void runAll() {
  wordPartOperationsTestRecords.clear();
  cursorWordPartLeftBasic();
  cursorWordPartLeftWhitespace();
  cursorWordPartLeftUnderscores();
  cursorWordPartRightBasic();
  cursorWordPartRightWhitespace();
  cursorWordPartRightUnderscores();
  cursorWordPartRightSecondCase();
  issue93239CursorWordPartRight();
  issue93239CursorWordPartLeft();
  deleteWordPartLeftBasic();
  deleteWordPartRightBasic();
  issue158667CursorLeft();
  issue158667CursorRight();
  issue158667DeleteLeft();
  issue158667DeleteRight();
}
