// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/find/test/browser/find.test.ts
// Runtime truth: tool/ts2dart/_batch643_truth.cjs
// `getSelectionSearchString` is inlined 1:1 from findController.ts (pending);
// `withTestCodeEditor` is replaced by a minimal headless editor carrier.
// ---------------------------------------------------------------------------

import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;

const int _searchStringMaxLength = 524288;

/// 1:1: `getSelectionSearchString` (findController.ts).
String? getSelectionSearchString(
  Object editor, [
  String seedSearchStringFromSelection = 'single',
  bool seedSearchStringFromNonEmptySelection = false,
]) {
  final dynamic e = editor;
  if (!e.hasModel() as bool) return null;

  final Range selection = e.getSelection() as Range;
  if ((seedSearchStringFromSelection == 'single' &&
          selection.startLineNumber == selection.endLineNumber) ||
      seedSearchStringFromSelection == 'multiple') {
    if (selection.isEmpty()) {
      final Object? wordAtPosition =
          e.getConfiguredWordAtPosition(selection.getStartPosition());
      if (wordAtPosition != null &&
          false == seedSearchStringFromNonEmptySelection) {
        return (wordAtPosition as dynamic).word as String;
      }
    } else {
      final dynamic model = e.getModel();
      if ((model.getValueLengthInRange(selection) as int) <
          _searchStringMaxLength) {
        return model.getValueInRange(selection) as String;
      }
    }
  }
  return null;
}

const List<String> _lines = <String>['ABC DEF', '0123 456'];

class _Word {
  _Word(this.word);
  final String word;
}

class _Editor {
  _Editor(this._position, this._selection, [this._hasModel = true]);

  final Position _position;
  final Range _selection;
  final bool _hasModel;

  bool hasModel() => _hasModel;
  Range getSelection() => _selection;
  Object? getConfiguredWordAtPosition(Position position) {
    final String line = _lines[position.lineNumber - 1];
    final String before = line.substring(0, position.column - 1);
    final RegExp re = RegExp(r'(\w*)$');
    final Match match = re.firstMatch(before)!;
    final int start = position.column - 1 - match.group(1)!.length;
    final String after = line.substring(position.column - 1);
    final int end = position.column -
        1 +
        RegExp(r'^\w*').firstMatch(after)!.group(0)!.length;
    if (start == end) return null;
    return _Word(line.substring(start, end));
  }

  Object getModel() => _Model();
}

class _Model {
  int getValueLengthInRange(Range range) => range.endLineNumber ==
          range.startLineNumber
      ? range.endColumn - range.startColumn
      : 999;

  String getValueInRange(Range range) => range.endLineNumber ==
          range.startLineNumber
      ? _lines[range.startLineNumber - 1].substring(
          range.startColumn - 1, range.endColumn - 1)
      : '';
}

Range _selectionAt(Position position) =>
    Range(position.lineNumber, position.column,
        position.lineNumber, position.column);

void group(String name, void Function() body) => body();
void test(String name, void Function() body) => body();
void assertStrictEqual(Object? actual, Object? expected, [String? label]) {
  assert(actual == expected, '$label: expected $expected, got $actual');
}

/// 1:1: `search string at position`.
void testSearchStringAtPosition() {
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 1), _selectionAt(Position(1, 1)))),
      'ABC');
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 4), _selectionAt(Position(1, 4)))),
      'ABC');
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 5), _selectionAt(Position(1, 5)))),
      'DEF');
}

/// 1:1: `search string with selection`.
void testSearchStringWithSelection() {
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 1), Range(1, 1, 1, 2))), 'A');
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 1), Range(1, 2, 1, 4))), 'BC');
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 1), Range(1, 2, 1, 7))), 'BC DE');
}

/// 1:1: `search string with multiline selection`.
void testSearchStringWithMultilineSelection() {
  for (final Range range in <Range>[
    Range(1, 1, 2, 1),
    Range(1, 1, 2, 4),
    Range(1, 7, 2, 4),
  ]) {
    assertStrictEqual(
        getSelectionSearchString(_Editor(Position(1, 1), range)), null);
  }
}

void testExtraTruthCases() {
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 1), Range(1, 1, 2, 4)), 'multiple'),
      '');
  assertStrictEqual(
      getSelectionSearchString(_Editor(Position(1, 1), _selectionAt(Position(1, 1)), false)),
      null,
      'noModel');
}

/// Replays a single truth case by name using the same editor carrier.
Object? replay(String name) {
  switch (name) {
    case 'top':
      return getSelectionSearchString(_Editor(Position(1, 1), _selectionAt(Position(1, 1))));
    case 'afterABC':
      return getSelectionSearchString(_Editor(Position(1, 4), _selectionAt(Position(1, 4))));
    case 'insideDEF':
      return getSelectionSearchString(_Editor(Position(1, 5), _selectionAt(Position(1, 5))));
    case 'A':
      return getSelectionSearchString(_Editor(Position(1, 1), Range(1, 1, 1, 2)));
    case 'BC':
      return getSelectionSearchString(_Editor(Position(1, 1), Range(1, 2, 1, 4)));
    case 'BC DE':
      return getSelectionSearchString(_Editor(Position(1, 1), Range(1, 2, 1, 7)));
    case 'wholeLine':
      return getSelectionSearchString(_Editor(Position(1, 1), Range(1, 1, 2, 1)));
    case 'twoLines':
      return getSelectionSearchString(_Editor(Position(1, 1), Range(1, 1, 2, 4)));
    case 'spanLines':
      return getSelectionSearchString(_Editor(Position(1, 1), Range(1, 7, 2, 4)));
    case 'multiple':
      return getSelectionSearchString(_Editor(Position(1, 1), Range(1, 1, 2, 4)), 'multiple');
    case 'noModel':
      return getSelectionSearchString(_Editor(Position(1, 1), _selectionAt(Position(1, 1)), false));
    default:
      throw StateError('unknown case $name');
  }
}

void runAll() {
  testSearchStringAtPosition();
  testSearchStringWithSelection();
  testSearchStringWithMultilineSelection();
  testExtraTruthCases();
}
