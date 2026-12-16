// Grapheme cluster boundary helpers (E9). Upstream uses `GraphemeIterator`;
// this port uses `package:characters`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/strings.dart';

void main() {
  test('nextCharLength / prevCharLength cover combining marks', () {
    const String text = 'e\u0301x'; // e + combining acute, then x
    expect(nextCharLength(text, 0), 2);
    expect(nextCharLength(text, 2), 1);
    expect(prevCharLength(text, 2), 2);
    expect(prevCharLength(text, 3), 1);
  });

  test('nextCharLength / prevCharLength cover ZWJ emoji sequences', () {
    const String family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}';
    expect(family.length, 8);
    expect(nextCharLength(family, 0), 8);
    expect(prevCharLength(family, family.length), 8);
  });

  test('variation selectors stay attached to their base character', () {
    const String heart = '\u2764\uFE0F';
    expect(nextCharLength(heart, 0), 2);
    expect(prevCharLength(heart, 2), 2);
  });

  test('cursor movement and deletion operate on one grapheme cluster', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'e\u0301x',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 3)),
    ]);
    controller.executeCommand('cursorLeft');
    expect(controller.primarySelection.getPosition(), const Position(1, 1));
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection.getPosition(), const Position(1, 3));
    controller.executeCommand('deleteLeft');
    expect(controller.value, 'x');
    expect(controller.primarySelection.getPosition(), const Position(1, 1));
  });

  test('deleteRight deletes a whole ZWJ emoji cluster', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}x',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    controller.executeCommand('deleteRight');
    expect(controller.value, 'x');
  });
}
