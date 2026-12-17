// `contrib/wordOperations` command ids added on top of the existing word /
// word-part commands.
//
// Expectations are direct ports from
// `src/vs/editor/contrib/wordOperations/test/browser/wordOperations.test.ts`
// (VS Code `bfbf12b35b9`, via `wordTestUtils.ts` pipe positions) plus the
// `kbOpts` / `DeleteInsideWord` contract in
// `src/vs/editor/contrib/wordOperations/browser/wordOperations.ts`:
//
//  * `cursorWordStartLeft`, `cursorWordEndLeft` (incl. issue #51119),
//  * `cursorWordStartRight` (issues #51119, #64810),
//  * `cursorWordEndRight` (incl. the selection test of `cursorWordRight`),
//  * `cursorWordAccessibilityLeft/Right` (default word separators),
//  * `deleteWordStartLeft`, `deleteWordEndLeft` (incl. issue #24947),
//  * `deleteWordStartRight`, `deleteWordEndRight` (issue #3882),
//  * `deleteInsideWord` (all upstream cases including `onlyWord`).
//
// Multi-cursor behaviour, read-only suppression and the undo-group break are
// covered from `MoveWordCommand.runEditorCommand` / `DeleteWordCommand` and
// issue #51275.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// 1:1: `deserializePipePositions` from `wordTestUtils.ts`.
(String, List<Position>) deserializePipePositions(String text) {
  String resultText = '';
  int lineNumber = 1;
  int charIndex = 0;
  final List<Position> positions = <Position>[];
  for (int i = 0; i < text.length; i++) {
    final String chr = text[i];
    if (chr == '\n') {
      resultText += chr;
      lineNumber++;
      charIndex = 0;
      continue;
    }
    if (chr == '|') {
      positions.add(Position(lineNumber, charIndex + 1));
    } else {
      resultText += chr;
      charIndex++;
    }
  }
  return (resultText, positions);
}

/// 1:1: `serializePipePositions` from `wordTestUtils.ts`.
String serializePipePositions(String text, List<Position> positions) {
  positions.sort(Position.compare);
  String resultText = '';
  int lineNumber = 1;
  int charIndex = 0;
  for (int i = 0; i < text.length; i++) {
    final String chr = text[i];
    if (positions.isNotEmpty &&
        positions[0].lineNumber == lineNumber &&
        positions[0].column == charIndex + 1) {
      resultText += '|';
      positions.removeAt(0);
    }
    resultText += chr;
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
    resultText += '|';
    positions.removeAt(0);
  }
  if (positions.isNotEmpty) {
    throw StateError('Unexpected left over positions: $positions');
  }
  return resultText;
}

/// 1:1: `testRepeatedActionAndExtractPositions` from `wordTestUtils.ts`.
List<Position> repeatedStops(
  String text, {
  required Position initialPosition,
  required String command,
  required Position Function(MonacoEditorController controller) record,
  required bool Function(MonacoEditorController controller) stopCondition,
  String? wordSeparators,
}) {
  final List<Position> actualStops = <Position>[];
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: wordSeparators == null
        ? null
        : MonacoEditorOptions(wordSeparators: wordSeparators),
  );
  addTearDown(controller.dispose);
  final int lineCount = controller.model.getLineCount();
  final int line = initialPosition.lineNumber.clamp(1, lineCount);
  final int column = initialPosition.column.clamp(
    1,
    controller.model.getLineMaxColumn(line),
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(line, column)),
  ]);
  while (true) {
    expect(controller.executeCommand(command), isTrue);
    actualStops.add(record(controller));
    if (stopCondition(controller)) break;
    if (actualStops.length > 1000) {
      throw StateError(
        'Endless loop detected involving position '
        '${controller.primarySelection.getPosition()}',
      );
    }
  }
  return actualStops;
}

/// Repeats a delete command and records the caret after each step; the caller
/// stops when the document became empty (`ed.getValue().length === 0`).
List<Position> repeatedDeleteStops(
  String text, {
  required Position initialPosition,
  required String command,
  required Position Function(MonacoEditorController controller) record,
}) {
  final List<Position> actualStops = <Position>[];
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  final int lineCount = controller.model.getLineCount();
  final int line = initialPosition.lineNumber.clamp(1, lineCount);
  final int column = initialPosition.column.clamp(
    1,
    controller.model.getLineMaxColumn(line),
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(line, column)),
  ]);
  while (true) {
    expect(controller.executeCommand(command), isTrue);
    actualStops.add(record(controller));
    if (controller.value.isEmpty) break;
    if (actualStops.length > 1000) {
      throw StateError('Endless loop detected');
    }
  }
  return actualStops;
}

List<Position> _cursorStops(
  String expected, {
  required String command,
  required Position initialPosition,
  required Position stopPosition,
}) {
  final (String text, List<Position> _) = deserializePipePositions(expected);
  return repeatedStops(
    text,
    initialPosition: initialPosition,
    command: command,
    record: (MonacoEditorController controller) =>
        controller.primarySelection.getPosition(),
    stopCondition: (MonacoEditorController controller) =>
        controller.primarySelection.getPosition() == stopPosition,
  );
}

void main() {
  group('cursorWordStartLeft', () {
    test('matches the Visual Studio stops (word start)', () {
      const String expected =
          '|   |/* |Just |some   |more   |text |a|+= |3 |+|5|-|3 |+ |7 |*/  ';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordStartLeft',
        initialPosition: const Position(1000, 1000),
        stopPosition: const Position(1, 1),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #51119: does not skip separators like WordStartFast', () {
      const String expected = '|this|.|is|.|a|.|test';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordStartLeft',
        initialPosition: const Position(1000, 1000),
        stopPosition: const Position(1, 1),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });
  });

  group('cursorWordEndLeft', () {
    test('stops at the end of the previous word', () {
      const String expected =
          '|   /*| Just| some|   more|   text| a|+=| 3| +|5|-|3| +| 7| */|  ';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordEndLeft',
        initialPosition: const Position(1000, 1000),
        stopPosition: const Position(1, 1),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });
  });

  group('cursorWordStartRight', () {
    test('matches the Visual Studio stops (word start)', () {
      const String expected =
          '   |/* |Just |some   |more   |text |a|+= |3 |+|5|-|3 |+ |7 |*/  |';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordStartRight',
        initialPosition: const Position(1, 1),
        stopPosition: const Position(1, 50),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #51119: stops before and after separators', () {
      const String expected = 'this|.|is|.|a|.|test|';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordStartRight',
        initialPosition: const Position(1, 1),
        stopPosition: const Position(1, 15),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #64810: does not skip the first word after a newline', () {
      const String expected = 'Hello |World|\n|Hei |mailman|';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordStartRight',
        initialPosition: const Position(1, 1),
        stopPosition: const Position(2, 12),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });
  });

  group('cursorWordEndRight', () {
    test('stops at the end of the next word', () {
      const String expected =
          '   /*| Just| some|   more|   text| a|+=| 3| +5|-3| +| 7| */|  |';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordEndRight',
        initialPosition: const Position(1, 1),
        stopPosition: const Position(1, 50),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test(
      'selection mode keeps the anchor (upstream cursorWordRight selection)',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text:
              '    \tMy First Line\t \n\tMy Second Line\n    Third Line🐶\n\n1',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 1)]);
        controller.executeCommand('cursorWordEndRightSelect');
        expect(controller.selections, <Selection>[Selection(1, 1, 1, 8)]);
      },
    );

    test(
      'is what Ctrl/Cmd+Right resolves to (kbOpts of CursorWordEndRight)',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 1)]);
        controller.executeCommand('cursorWordRight');
        // `cursorWordRight` is `CursorWordRight` = WordEnd navigation upstream.
        expect(controller.primarySelection.getPosition(), const Position(1, 4));
      },
    );
  });

  group('cursorWordAccessibility', () {
    test('left skips separator-only words', () {
      const String expected =
          '|   /* |Just |some   |more   |text |a+= |3 +|5-|3 + |7 */  ';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordAccessibilityLeft',
        initialPosition: const Position(1000, 1000),
        stopPosition: const Position(1, 1),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('right skips separator-only words', () {
      const String expected =
          '   /* |Just |some   |more   |text |a+= |3 +|5-|3 + |7 */  |';
      final List<Position> stops = _cursorStops(
        expected,
        command: 'cursorWordAccessibilityRight',
        initialPosition: const Position(1, 1),
        stopPosition: const Position(1, 50),
      );
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('uses the default word separators, not the configured ones', () {
      // With `-` configured as regular (wordSeparators without `-`), the
      // accessibility commands still use the default separators upstream
      // (`CursorWordAccessibilityLeft._move` overrides the classifier).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo-bar',
        options: MonacoEditorOptions(wordSeparators: ' '),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 8)]);
      controller.executeCommand('cursorWordAccessibilityLeft');
      expect(controller.primarySelection.getPosition(), const Position(1, 5));
      // The configured-separator command treats `-` as a regular character.
      controller.setSelections(<Selection>[caret(1, 8)]);
      controller.executeCommand('cursorWordStartLeft');
      expect(controller.primarySelection.getPosition(), const Position(1, 1));
    });
  });

  group('selection mode', () {
    test('cursorWordStartLeftSelect keeps the anchor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar baz',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 8)]);
      expect(controller.executeCommand('cursorWordStartLeftSelect'), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 8, 1, 5)]);
    });

    test('cursorWordAccessibilityLeftSelect keeps the anchor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 8)]);
      expect(
        controller.executeCommand('cursorWordAccessibilityLeftSelect'),
        isTrue,
      );
      expect(controller.selections, <Selection>[Selection(1, 8, 1, 5)]);
    });
  });

  group('multi-cursor / read-only', () {
    test('moves every cursor independently', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar baz',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 8), caret(1, 11)]);
      controller.executeCommand('cursorWordStartLeft');
      expect(controller.selections, <Selection>[caret(1, 5), caret(1, 9)]);
    });

    test('word commands are allowed on a read-only model', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 8)]);
      expect(controller.executeCommand('cursorWordStartLeft'), isTrue);
      expect(controller.primarySelection.getPosition(), const Position(1, 5));
      expect(controller.executeCommand('cursorWordAccessibilityLeft'), isTrue);
      expect(controller.primarySelection.getPosition(), const Position(1, 1));
    });

    test('delete commands are blocked on a read-only model', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 8)]);
      for (final String id in <String>[
        'deleteWordStartLeft',
        'deleteWordEndLeft',
        'deleteWordStartRight',
        'deleteWordEndRight',
        'deleteInsideWord',
      ]) {
        expect(controller.executeCommand(id), isFalse, reason: id);
      }
      expect(controller.value, 'foo bar');
    });

    test('issue #51275: a word move closes the typing undo group', () {
      final MonacoEditorController controller = MonacoEditorController();
      addTearDown(controller.dispose);
      // Type "foo bar baz" as one typing group.
      String value = '';
      for (final String ch in 'foo bar baz'.split('')) {
        final String next = value + ch;
        controller.applyTextInput(
          next,
          selectionAnchorOffset: next.length,
          selectionExtentOffset: next.length,
        );
        value = next;
      }
      expect(controller.value, 'foo bar baz');
      expect(controller.executeCommand('cursorWordStartLeft'), isTrue);
      expect(controller.executeCommand('cursorWordStartLeft'), isTrue);
      final String typed = controller.value;
      final int caretOffset = controller.model.getOffsetAt(
        controller.primarySelection.positionLineNumber,
        controller.primarySelection.positionColumn,
      );
      controller.applyTextInput(
        '${typed.substring(0, caretOffset)}q${typed.substring(caretOffset)}',
        selectionAnchorOffset: caretOffset + 1,
        selectionExtentOffset: caretOffset + 1,
      );
      expect(controller.value, 'foo qbar baz');
      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'foo bar baz');
    });
  });
  group('deleteWordStartLeft', () {
    test('repeated deletes leave the expected caret stops', () {
      const String expected = '|   |/* |Just |some |text |a|+= |3 |+|5 |*/  ';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedDeleteStops(
        text,
        initialPosition: const Position(1000, 10000),
        command: 'deleteWordStartLeft',
        record: (MonacoEditorController controller) =>
            controller.primarySelection.getPosition(),
      );
      expect(serializePipePositions(text, stops), expected);
    });
  });

  group(
    'deleteWordStartLeft/EndLeft delete across line breaks (issue #24947)',
    () {
      for (final String command in <String>[
        'deleteWordStartLeft',
        'deleteWordEndLeft',
      ]) {
        test('$command joins lines at the line start', () {
          final MonacoEditorController controller = MonacoEditorController(
            text: '{\n}',
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(2, 1)]);
          controller.executeCommand(command);
          expect(controller.value, '{}');
        });
      }
    },
  );

  group('deleteWordEndLeft', () {
    test('repeated deletes leave the expected caret stops', () {
      const String expected = '|   /*| Just| some| text| a|+=| 3| +|5| */|  ';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedDeleteStops(
        text,
        initialPosition: const Position(1000, 10000),
        command: 'deleteWordEndLeft',
        record: (MonacoEditorController controller) =>
            controller.primarySelection.getPosition(),
      );
      expect(serializePipePositions(text, stops), expected);
    });
  });

  group('deleteWordStartRight', () {
    test('repeated deletes leave the expected caret stops', () {
      const String expected =
          '   |/* |Just |some |text |a|+= |3 |+|5|-|3 |*/  |';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedDeleteStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'deleteWordStartRight',
        // Upstream records `new Position(1, text.length - value.length + 1)`:
        // for a right delete the remaining text is a suffix of the original,
        // so the recorded stop is expressed in original coordinates.
        record: (MonacoEditorController controller) =>
            Position(1, text.length - controller.value.length + 1),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #3882', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'public void Add( int x,\n                 int y )',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 24)]);
      controller.executeCommand('deleteWordStartRight');
      expect(
        controller.model.getLineContent(1),
        'public void Add( int x,int y )',
      );
    });
  });

  group('deleteWordEndRight', () {
    test('repeated deletes leave the expected caret stops', () {
      const String expected =
          '   /*| Just| some| text| a|+=| 3| +|5|-|3| */|  |';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedDeleteStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'deleteWordEndRight',
        // Upstream records `new Position(1, text.length - value.length + 1)`:
        // for a right delete the remaining text is a suffix of the original,
        // so the recorded stop is expressed in original coordinates.
        record: (MonacoEditorController controller) =>
            Position(1, text.length - controller.value.length + 1),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #3882', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'public void Add( int x,\n                 int y )',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 24)]);
      controller.executeCommand('deleteWordEndRight');
      expect(
        controller.model.getLineContent(1),
        'public void Add( int x,int y )',
      );
    });
  });

  group('deleteInsideWord', () {
    MonacoEditorController controllerWith(String text, Position position) {
      final MonacoEditorController controller = MonacoEditorController(
        text: text,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection.collapsed(position)]);
      return controller;
    }

    test('empty line joins the surrounding lines', () {
      final MonacoEditorController controller = controllerWith(
        'Line1\n\nLine2',
        const Position(2, 1),
      );
      controller.executeCommand('deleteInsideWord');
      expect(controller.value, 'Line1\nLine2');
    });

    test('in whitespace 1', () {
      final MonacoEditorController controller = controllerWith(
        'Just  some text.',
        const Position(1, 6),
      );
      controller.executeCommand('deleteInsideWord');
      expect(controller.value, 'Justsome text.');
    });

    test('in whitespace 2', () {
      final MonacoEditorController controller = controllerWith(
        'Just     some text.',
        const Position(1, 6),
      );
      controller.executeCommand('deleteInsideWord');
      expect(controller.value, 'Justsome text.');
    });

    test('in whitespace 3: repeated deletes', () {
      final MonacoEditorController controller = controllerWith(
        'Just     "some text.',
        const Position(1, 6),
      );
      const List<String> expected = <String>[
        'Just"some text.',
        '"some text.',
        'some text.',
        'text.',
        '.',
        '',
        '',
      ];
      for (final String value in expected) {
        expect(controller.executeCommand('deleteInsideWord'), isTrue);
        expect(controller.value, value);
      }
    });

    test('in non-words: repeated deletes', () {
      final MonacoEditorController controller = controllerWith(
        'x=3+4+5+6',
        const Position(1, 7),
      );
      const List<String> expected = <String>[
        'x=3+45+6',
        'x=3++6',
        'x=36',
        'x=',
        'x',
        '',
        '',
      ];
      for (final String value in expected) {
        expect(controller.executeCommand('deleteInsideWord'), isTrue);
        expect(controller.value, value);
      }
    });

    test('in words 1: repeated deletes', () {
      final MonacoEditorController controller = controllerWith(
        'This is interesting',
        const Position(1, 7),
      );
      const List<String> expected = <String>[
        'This interesting',
        'This',
        '',
        '',
      ];
      for (final String value in expected) {
        expect(controller.executeCommand('deleteInsideWord'), isTrue);
        expect(controller.value, value);
      }
    });

    test('in words 2: repeated deletes', () {
      final MonacoEditorController controller = controllerWith(
        'This  is  interesting',
        const Position(1, 7),
      );
      const List<String> expected = <String>[
        'This  interesting',
        'This',
        '',
        '',
      ];
      for (final String value in expected) {
        expect(controller.executeCommand('deleteInsideWord'), isTrue);
        expect(controller.value, value);
      }
    });

    test('onlyWord: does not delete whitespace before the last word', () {
      final MonacoEditorController controller = controllerWith(
        'hello world',
        const Position(1, 9),
      );
      controller.executeCommand('deleteInsideWord', <String, Object?>{
        'onlyWord': true,
      });
      expect(controller.value, 'hello ');
    });

    test('onlyWord: deletes just the word (leaves double spaces)', () {
      final MonacoEditorController controller = controllerWith(
        'This is interesting',
        const Position(1, 7),
      );
      controller.executeCommand('deleteInsideWord', <String, Object?>{
        'onlyWord': true,
      });
      expect(controller.value, 'This  interesting');
    });

    test('non-empty selection is deleted outright', () {
      final MonacoEditorController controller = controllerWith(
        'foo bar baz',
        const Position(1, 5),
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.executeCommand('deleteInsideWord');
      expect(controller.value, ' bar baz');
    });

    test('onlyWord accepts the bare boolean argument too', () {
      final MonacoEditorController controller = controllerWith(
        'hello world',
        const Position(1, 9),
      );
      controller.executeCommand('deleteInsideWord', true);
      expect(controller.value, 'hello ');
    });
  });

  test('the new ids are exposed through command metadata', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    for (final String id in <String>[
      'cursorWordStartLeft',
      'cursorWordStartLeftSelect',
      'cursorWordEndLeft',
      'cursorWordEndLeftSelect',
      'cursorWordStartRight',
      'cursorWordStartRightSelect',
      'cursorWordEndRight',
      'cursorWordEndRightSelect',
      'cursorWordAccessibilityLeft',
      'cursorWordAccessibilityLeftSelect',
      'cursorWordAccessibilityRight',
      'cursorWordAccessibilityRightSelect',
      'deleteWordStartLeft',
      'deleteWordEndLeft',
      'deleteWordStartRight',
      'deleteWordEndRight',
      'deleteInsideWord',
    ]) {
      expect(controller.isCommandRegistered(id), isTrue, reason: id);
      expect(
        controller.commandMetadata.any((MonacoCommandMetadata d) => d.id == id),
        isTrue,
        reason: id,
      );
    }
  });
}
