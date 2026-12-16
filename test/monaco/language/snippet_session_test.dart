import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('snippet session selects placeholders in order', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('\${1:name} = \${2:value}\$0'),
    );
    session.start();
    expect(controller.value, 'name = value');
    expect(controller.primarySelection, Selection(1, 1, 1, 5));
    expect(session.activeStopIndex, 1);

    expect(session.next(), isTrue);
    expect(controller.primarySelection, Selection(1, 8, 1, 13));
    expect(session.activeStopIndex, 2);

    expect(session.next(), isTrue);
    expect(controller.primarySelection, Selection(1, 13, 1, 13));
    expect(session.activeStopIndex, 0);
    expect(session.next(), isFalse);
    expect(session.isActive, isFalse);
    controller.dispose();
  });

  test('tracked ranges keep later placeholders aligned after typing', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('\${1:name} = \${2:value}\$0'),
    );
    session.start();
    controller.applyTextInput(
      'longname = value',
      selectionAnchorOffset: 8,
      selectionExtentOffset: 8,
      closeUndoGroup: true,
    );
    expect(session.next(), isTrue);
    expect(controller.primarySelection, Selection(1, 12, 1, 17));
    controller.dispose();
  });
}
