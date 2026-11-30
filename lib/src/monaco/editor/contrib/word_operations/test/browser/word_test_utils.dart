// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/word_operations/test/browser/wordTestUtils.ts
// (78 lines). Translated 1:1. Do not refactor.
//
// Adaptations: test-code-editor helpers are opaque carriers and injectable
// because testCodeEditor.dart is not ported yet.
// ---------------------------------------------------------------------------

import '../../../../common/core/position.dart' show IPosition, Position;

/// 1:1: test editor carrier (`ITestCodeEditor` subset).
abstract class ITestCodeEditor {
  void setPosition(IPosition position);
  IPosition getPosition();
}

/// 1:1: `withTestCodeEditor` seam.
typedef WithTestCodeEditor = void Function(
  String text,
  Object options,
  void Function(ITestCodeEditor editor) callback,
);

/// 1:1: `deserializePipePositions(text)`.
({String text, List<Position> positions}) deserializePipePositions(String text) {
  final StringBuffer resultText = StringBuffer();
  int lineNumber = 1;
  int charIndex = 0;
  final List<Position> positions = <Position>[];
  for (int i = 0, len = text.length; i < len; i++) {
    final String chr = text[i];
    if (chr == '\n') {
      resultText.write(chr);
      lineNumber++;
      charIndex = 0;
      continue;
    }
    if (chr == '|') {
      positions.add(Position(lineNumber, charIndex + 1));
    } else {
      resultText.write(chr);
      charIndex++;
    }
  }
  return (text: resultText.toString(), positions: positions);
}

/// 1:1: `serializePipePositions(text, positions)`.
String serializePipePositions(String text, List<Position> positions) {
  positions.sort(Position.compare);
  final StringBuffer resultText = StringBuffer();
  int lineNumber = 1;
  int charIndex = 0;
  for (int i = 0, len = text.length; i < len; i++) {
    final String chr = text[i];
    if (positions.isNotEmpty &&
        positions[0].lineNumber == lineNumber &&
        positions[0].column == charIndex + 1) {
      resultText.write('|');
      positions.removeAt(0);
    }
    resultText.write(chr);
    if (chr == '\n') {
      lineNumber++;
      charIndex = 0;
    } else {
      charIndex++;
    }
  }
  if (positions.isNotEmpty &&
      positions[0].lineNumber == lineNumber &&
      positions[0].column == charIndex + 1) {
    resultText.write('|');
    positions.removeAt(0);
  }
  if (positions.isNotEmpty) {
    throw StateError('Unexpected left over positions!!!');
  }
  return resultText.toString();
}

/// 1:1: `testRepeatedActionAndExtractPositions(...)`.
List<Position> testRepeatedActionAndExtractPositions(
  String text,
  Position initialPosition,
  void Function(ITestCodeEditor editor) action,
  Position Function(ITestCodeEditor editor) record,
  bool Function(ITestCodeEditor editor) stopCondition, [
  Object options = const <String, Object>{},
]) {
  final List<Position> actualStops = <Position>[];
  withTestCodeEditor(text, options, (ITestCodeEditor editor) {
    editor.setPosition(initialPosition);
    while (true) {
      action(editor);
      actualStops.add(record(editor));
      if (stopCondition(editor)) {
        break;
      }
      if (actualStops.length > 1000) {
        throw StateError(
            'Endless loop detected involving position ${editor.getPosition()}!');
      }
    }
  });
  return actualStops;
}

/// Test seam for the unported test-code-editor helper.
WithTestCodeEditor withTestCodeEditor = (
  String text,
  Object options,
  void Function(ITestCodeEditor editor) callback,
) {
  throw UnimplementedError('withTestCodeEditor must be supplied by the host');
};
