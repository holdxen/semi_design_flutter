import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';

void main() {
  test('probe', () {
    final MonacoEditorController c = MonacoEditorController(text: '');
    final SnippetSession session = SnippetSession(
      controller: c,
      snippet: SnippetParser.parse(r'${1:{}${2:fff}${1/{/}/}'),
    )..start();
    // ignore: avoid_print
    print('after start value=[${c.value}] sels=${c.selections} active=${session.activeStopIndex}');
    // ignore: avoid_print
    print('next=${session.next()} value=[${c.value}] sels=${c.selections} active=${session.activeStopIndex}');
    c.dispose();

    final MonacoEditorController c2 = MonacoEditorController(text: '');
    final SnippetSession session2 = SnippetSession(
      controller: c2,
      snippet: SnippetParser.parse(r'$1 baz ${1/foo/bar/}$0'),
    )..start();
    // ignore: avoid_print
    print('2 after start value=[${c2.value}] sels=${c2.selections}');
    final String v = c2.value;
    final int start = c2.model.getOffsetAt(c2.primarySelection.startLineNumber, c2.primarySelection.startColumn);
    final int end = c2.model.getOffsetAt(c2.primarySelection.endLineNumber, c2.primarySelection.endColumn);
    c2.applyTextInput(v.substring(0, start) + 'foo' + v.substring(end), selectionAnchorOffset: start + 3, selectionExtentOffset: start + 3, closeUndoGroup: true);
    // ignore: avoid_print
    print('2 after type value=[${c2.value}] sels=${c2.selections}');
    // ignore: avoid_print
    print('2 next=${session2.next()} value=[${c2.value}] sels=${c2.selections}');
    c2.dispose();
  });
}
