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

  test(
    'repeated tab stops select mirrored ranges and command inserts snippets',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{
            'snippet': r'${1:$TM_FILENAME} = $1$0',
            'variables': <String, String>{'TM_FILENAME': 'demo.dart'},
          },
        ),
        isTrue,
      );
      expect(controller.value, 'demo.dart = demo.dart');
      expect(controller.selections, <Selection>[
        Selection(1, 1, 1, 10),
        Selection(1, 13, 1, 22),
      ]);
      expect(controller.executeCommand('tab'), isTrue);
      expect(
        controller.primarySelection,
        Selection.collapsed(
          controller.model.getPositionAt(controller.value.length),
        ),
      );
      expect(controller.executeCommand('outdent'), isTrue);
      expect(controller.selections, <Selection>[
        Selection(1, 1, 1, 10),
        Selection(1, 13, 1, 22),
      ]);
    },
  );

  test(
    'typing in the active tab stop keeps mirrored placeholders synchronized',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession session = SnippetSession.fromSource(
        controller: controller,
        source: r'${1:name} = $1$0',
      )..start();
      expect(session.isActive, isTrue);

      controller.applyTextInput(
        'long = name',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
        closeUndoGroup: true,
      );
      expect(controller.value, 'long = long');
    },
  );
}
