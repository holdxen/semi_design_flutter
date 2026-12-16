// Word-part movement and deletion.
//
// The pipe-position tests are direct ports of
// `src/vs/editor/contrib/wordPartOperations/test/browser/
// wordPartOperations.test.ts` (VS Code commit bfbf12b35b9). Extra cases cover
// what the upstream command layer does outside those single-cursor tests:
// multiple cursors, empty documents, line boundaries, read-only models and
// undo stops (from `MoveWordCommand` / `DeleteWordCommand` and
// `CommandExecutor.executeCommands`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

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
  controller.setSelections(<Selection>[caret(1000, 1000)]);
  controller.setSelections(<Selection>[
    Selection.collapsed(
      Position(
        initialPosition.lineNumber.clamp(1, controller.model.getLineCount()),
        initialPosition.column.clamp(
          1,
          controller.model.getLineMaxColumn(
            initialPosition.lineNumber.clamp(
              1,
              controller.model.getLineCount(),
            ),
          ),
        ),
      ),
    ),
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

void main() {
  group('cursorWordPartLeft', () {
    test('basic', () {
      final String expected = <String>[
        '|start| |line|',
        '|this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use|',
        '|end| |line',
      ].join('\n');
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1000, 1000),
        command: 'cursorWordPartLeft',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(1, 1),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #53899: whitespace', () {
      const String expected =
          "|myvar| |=| |'|demonstration|     |of| |selection| |with| |space|'";
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1000, 1000),
        command: 'cursorWordPartLeft',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(1, 1),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #53899: underscores', () {
      const String expected =
          "|myvar| |=| |'|demonstration_____|of| |selection| |with| |space|'";
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1000, 1000),
        command: 'cursorWordPartLeft',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(1, 1),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #93239', () {
      const String expected = '|foo_|bar';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 8),
        command: 'cursorWordPartLeft',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(1, 1),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test(
      'issue #158667: stops at "-" even when "-" is not a word separator',
      () {
        final String expected = <String>[
          '|this-|is-|a-|kebab-|case-|var| |THIS-|IS-|CAPS-|KEBAB| |this-|IS|Mixed|Use',
        ].join('\n');
        final (String text, List<Position> _) = deserializePipePositions(
          expected,
        );
        final List<Position> stops = repeatedStops(
          text,
          initialPosition: const Position(1000, 1000),
          command: 'cursorWordPartLeft',
          record: (MonacoEditorController c) =>
              c.primarySelection.getPosition(),
          stopCondition: (MonacoEditorController c) =>
              c.primarySelection.getPosition() == const Position(1, 1),
          wordSeparators: r"""!"#&'()*+,./:;<=>?@[\]^`{|}·""",
        );
        expect(serializePipePositions(text, stops), expected);
      },
    );
  });

  group('cursorWordPartRight', () {
    test('basic', () {
      final String expected = <String>[
        'start| |line|',
        '|this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|',
        '|end| |line|',
      ].join('\n');
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'cursorWordPartRight',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(3, 9),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #53899: whitespace', () {
      const String expected =
          "myvar| |=| |'|demonstration|     |of| |selection| |with| |space|'|";
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'cursorWordPartRight',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(1, 52),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #53899: underscores', () {
      const String expected =
          "myvar| |=| |'|demonstration|_____of| |selection| |with| |space|'|";
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'cursorWordPartRight',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(1, 52),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #53899: second case', () {
      final String expected = <String>[
        ';| |--| |1|',
        '|;|        |--| |2|',
        '|;|    |#|3|',
        '|;|   |#|4|',
      ].join('\n');
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'cursorWordPartRight',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(4, 7),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test('issue #93239', () {
      const String expected = 'foo|_bar|';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'cursorWordPartRight',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) =>
            c.primarySelection.getPosition() == const Position(1, 8),
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test(
      'issue #158667: stops at "-" even when "-" is not a word separator',
      () {
        final String expected = <String>[
          'this|-is|-a|-kebab|-case|-var| |THIS|-IS|-CAPS|-KEBAB| |this|-IS|Mixed|Use|',
        ].join('\n');
        final (String text, List<Position> _) = deserializePipePositions(
          expected,
        );
        final List<Position> stops = repeatedStops(
          text,
          initialPosition: const Position(1, 1),
          command: 'cursorWordPartRight',
          record: (MonacoEditorController c) =>
              c.primarySelection.getPosition(),
          stopCondition: (MonacoEditorController c) =>
              c.primarySelection.getPosition() == const Position(1, 60),
          wordSeparators: r"""!"#&'()*+,./:;<=>?@[\]^`{|}·""",
        );
        expect(serializePipePositions(text, stops), expected);
      },
    );
  });

  group('deleteWordPartLeft', () {
    test('basic', () {
      const String expected =
          '|   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 1000),
        command: 'deleteWordPartLeft',
        record: (MonacoEditorController c) => c.primarySelection.getPosition(),
        stopCondition: (MonacoEditorController c) => c.value.isEmpty,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test(
      'issue #158667: stops at "-" even when "-" is not a word separator',
      () {
        final String expected = <String>[
          '|this-|is-|a-|kebab-|case-|var| |THIS-|IS-|CAPS-|KEBAB| |this-|IS|Mixed|Use',
        ].join(' ');
        final (String text, List<Position> _) = deserializePipePositions(
          expected,
        );
        final List<Position> stops = repeatedStops(
          text,
          initialPosition: const Position(1000, 1000),
          command: 'deleteWordPartLeft',
          record: (MonacoEditorController c) =>
              c.primarySelection.getPosition(),
          stopCondition: (MonacoEditorController c) => c.value.isEmpty,
          wordSeparators: r"""!"#&'()*+,./:;<=>?@[\]^`{|}·""",
        );
        expect(serializePipePositions(text, stops), expected);
      },
    );
  });

  group('deleteWordPartRight', () {
    test('basic', () {
      const String expected =
          '   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|';
      final (String text, List<Position> _) = deserializePipePositions(
        expected,
      );
      final List<Position> stops = repeatedStops(
        text,
        initialPosition: const Position(1, 1),
        command: 'deleteWordPartRight',
        record: (MonacoEditorController c) =>
            Position(1, text.length - c.value.length + 1),
        stopCondition: (MonacoEditorController c) => c.value.isEmpty,
      );
      expect(serializePipePositions(text, stops), expected);
    });

    test(
      'issue #158667: stops at "-" even when "-" is not a word separator',
      () {
        final String expected = <String>[
          'this|-is|-a|-kebab|-case|-var| |THIS|-IS|-CAPS|-KEBAB| |this|-IS|Mixed|Use|',
        ].join(' ');
        final (String text, List<Position> _) = deserializePipePositions(
          expected,
        );
        final List<Position> stops = repeatedStops(
          text,
          initialPosition: const Position(1, 1),
          command: 'deleteWordPartRight',
          record: (MonacoEditorController c) =>
              Position(1, text.length - c.value.length + 1),
          stopCondition: (MonacoEditorController c) => c.value.isEmpty,
          wordSeparators: r"""!"#&'()*+,./:;<=>?@[\]^`{|}·""",
        );
        expect(serializePipePositions(text, stops), expected);
      },
    );
  });

  group('selection mode', () {
    test(
      'left keeps the anchor and moves the active end to the part boundary',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'fooBar',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[sel(1, 4, 1, 7)]);
        controller.executeCommand('cursorWordPartLeftSelect');
        expect(controller.primarySelection, sel(1, 4, 1, 4));
      },
    );

    test('preserves a reversed anchor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 7, 1, 4)]);
      controller.executeCommand('cursorWordPartLeftSelect');
      // The anchor stays at column 7; the active end at column 4 is not a
      // part boundary when moving left, so it moves to the start of the word.
      expect(controller.primarySelection, sel(1, 7, 1, 1));
    });

    test('right extends from the active end and keeps the anchor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar baz',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 2, 1, 2)]);
      controller.executeCommand('cursorWordPartRightSelect');
      expect(controller.primarySelection, sel(1, 2, 1, 4));
      controller.executeCommand('cursorWordPartRightSelect');
      expect(controller.primarySelection, sel(1, 2, 1, 7));
    });

    test('a non-select command collapses onto the active-end target', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 7, 1, 4)]);
      controller.executeCommand('cursorWordPartLeft');
      // Starts from the active end (column 4) and collapses at the word start.
      expect(controller.primarySelection, caret(1, 1));
    });

    test('legacy cursorWordPartStartLeft alias runs the same command', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 7)]);
      expect(controller.executeCommand('cursorWordPartStartLeft'), isTrue);
      expect(controller.primarySelection, caret(1, 4));
    });

    test('legacy cursorWordPartStartLeftSelect alias extends the same way', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 2, 1, 7)]);
      expect(
        controller.executeCommand('cursorWordPartStartLeftSelect'),
        isTrue,
      );
      expect(controller.primarySelection, sel(1, 2, 1, 4));
    });
  });

  group('multiple cursors', () {
    test('cursorWordPartLeft moves each cursor independently', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar\nsnake_case',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 7), caret(2, 11)]);
      controller.executeCommand('cursorWordPartLeft');
      expect(controller.selections, <Selection>[caret(1, 4), caret(2, 7)]);
    });

    test('cursorWordPartRight moves each cursor independently', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar\nsnake_case',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 1), caret(2, 1)]);
      controller.executeCommand('cursorWordPartRight');
      // First stops are the `snake|_case` boundary, i.e. before the underscore.
      expect(controller.selections, <Selection>[caret(1, 4), caret(2, 6)]);
    });

    test('select variants keep each cursor anchor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar\nsnake_case',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 7), caret(2, 11)]);
      controller.executeCommand('cursorWordPartLeftSelect');
      expect(controller.selections, <Selection>[
        sel(1, 7, 1, 4),
        sel(2, 11, 2, 7),
      ]);
    });

    test('deleteWordPartLeft deletes each cursor range', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar\nbazQux',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 7), caret(2, 7)]);
      controller.executeCommand('deleteWordPartLeft');
      expect(controller.value, 'foo\nbaz');
      expect(controller.selections, <Selection>[caret(1, 4), caret(2, 4)]);
    });

    test('deleteWordPartRight deletes each cursor range', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar\nbazQux',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 4), caret(2, 4)]);
      controller.executeCommand('deleteWordPartRight');
      expect(controller.value, 'foo\nbaz');
      expect(controller.selections, <Selection>[caret(1, 4), caret(2, 4)]);
    });

    test('an overlap lets the lower-index cursor win and keeps the other', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      addTearDown(controller.dispose);
      // Both cursors delete leftwards into the same word: cursor 0's range is
      // (1,1)-(1,2), cursor 1's is (1,1)-(1,3). Upstream `CommandExecutor`
      // drops the higher-indexed cursor's overlapping operations and leaves
      // its selection untouched.
      controller.setSelections(<Selection>[caret(1, 2), caret(1, 3)]);
      controller.executeCommand('deleteWordPartLeft');
      expect(controller.value, 'bcdef');
      expect(controller.selections, <Selection>[caret(1, 1), caret(1, 3)]);
    });

    test('a loser whose selection is still valid survives normalization', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 1), caret(1, 3)]);
      controller.executeCommand('deleteWordPartLeft');
      // Cursor 0 is at the beginning of the file (no operation), cursor 1
      // deletes the first two characters and collapses onto column 1, where
      // it merges with cursor 0 during normalization.
      expect(controller.value, 'cdef');
      expect(controller.selections, <Selection>[caret(1, 1)]);
    });
  });

  group('auto-closing pair delete', () {
    test('deleteWordPartLeft removes an auto-closed pair when allowed', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '()',
        languageId: 'dart',
        options: MonacoEditorOptions(
          detectIndentation: false,
          extraOptions: const <String, Object?>{'autoClosingDelete': 'always'},
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('deleteWordPartLeft');
      expect(controller.value, '');
      expect(controller.primarySelection, caret(1, 1));
    });

    test('deleteWordPartRight does not use the auto-closing-pair path', () {
      // Upstream `WordOperations.deleteWordRight` has no auto-closing-pair
      // check (only `deleteWordLeft` does), so the right part delete removes
      // the closing separator alone.
      final MonacoEditorController controller = MonacoEditorController(
        text: '()',
        languageId: 'dart',
        options: MonacoEditorOptions(
          detectIndentation: false,
          extraOptions: const <String, Object?>{'autoClosingDelete': 'always'},
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('deleteWordPartRight');
      expect(controller.value, '(');
      expect(controller.primarySelection, caret(1, 2));
    });

    test('autoClosingDelete: never leaves the closing character', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '()',
        languageId: 'dart',
        options: MonacoEditorOptions(
          detectIndentation: false,
          extraOptions: const <String, Object?>{'autoClosingDelete': 'never'},
        ),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('deleteWordPartLeft');
      // Without the auto-pair path only the opening separator is deleted.
      expect(controller.value, ')');
      expect(controller.primarySelection, caret(1, 1));
    });
  });

  group('boundaries, empty document, read-only and undo', () {
    test('movement clamps at document boundaries', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 1)]);
      controller.executeCommand('cursorWordPartLeft');
      expect(controller.primarySelection, caret(1, 1));
      controller.executeCommand('cursorWordPartRight');
      expect(controller.primarySelection, caret(1, 1));
    });

    test('deletion on an empty document is a no-op', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(controller.executeCommand('deleteWordPartLeft'), isTrue);
      expect(controller.executeCommand('deleteWordPartRight'), isTrue);
      expect(controller.value, '');
      expect(controller.primarySelection, caret(1, 1));
      expect(controller.canUndo, isFalse);
    });

    test('movement wraps across line boundaries', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nbar',
      );
      addTearDown(controller.dispose);
      // From the start of line 2, `_moveWordPartLeft` wraps to the end of line
      // 1 and wins the max comparison.
      controller.setSelections(<Selection>[caret(2, 1)]);
      controller.executeCommand('cursorWordPartLeft');
      expect(controller.primarySelection, caret(1, 4));

      // At the end of a line, moving right wraps to column 1 of the next line.
      controller.setSelections(<Selection>[caret(1, 4)]);
      controller.executeCommand('cursorWordPartRight');
      expect(controller.primarySelection, caret(2, 1));
    });

    test(
      'deletion consumes a whitespace run without crossing the line break',
      () {
        for (final String command in <String>[
          'deleteWordPartLeft',
          'deleteWordPartRight',
        ]) {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'foo   ',
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[
            command == 'deleteWordPartLeft' ? caret(1, 7) : caret(1, 4),
          ]);
          controller.executeCommand(command);
          expect(controller.value, 'foo', reason: command);
          expect(controller.primarySelection, caret(1, 4), reason: command);
        }
      },
    );

    test('deletion crosses a line boundary', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nbar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(2, 1)]);
      controller.executeCommand('deleteWordPartLeft');
      // `_moveWordPartLeft` wraps to the previous line's max column, so the
      // part delete removes only the line break.
      expect(controller.value, 'foobar');
      expect(controller.primarySelection, caret(1, 4));
    });

    test('read-only blocks deletion but allows movement', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'fooBar',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 7)]);
      expect(controller.executeCommand('deleteWordPartLeft'), isFalse);
      expect(controller.value, 'fooBar');
      expect(controller.primarySelection, caret(1, 7));

      expect(controller.executeCommand('cursorWordPartLeft'), isTrue);
      expect(controller.primarySelection, caret(1, 4));
    });

    test('each delete is its own undo step', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo Bar Baz',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 12)]);
      controller.executeCommand('deleteWordPartLeft');
      expect(controller.value, 'foo Bar ');
      controller.executeCommand('deleteWordPartLeft');
      // The whole-word WordEnd candidate deletes the trailing space.
      expect(controller.value, 'foo Bar');

      controller.undo();
      expect(controller.value, 'foo Bar ');
      expect(controller.primarySelection, caret(1, 9));
      controller.undo();
      expect(controller.value, 'foo Bar Baz');
      expect(controller.primarySelection, caret(1, 12));
    });

    test('a deletion after typing closes the typing group first', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 8)]);
      controller.applyTextInput(
        'foo barX',
        selectionAnchorOffset: 8,
        selectionExtentOffset: 8,
      );
      controller.executeCommand('deleteWordPartLeft');
      // "barX" has a camel boundary, so only the typed "X" is removed.
      expect(controller.value, 'foo bar');
      expect(controller.primarySelection, caret(1, 8));
      controller.undo();
      expect(controller.value, 'foo barX');
      expect(controller.primarySelection, caret(1, 9));
      controller.undo();
      expect(controller.value, 'foo bar');
      expect(controller.primarySelection, caret(1, 8));
    });
  });
}
