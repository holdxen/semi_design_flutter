// Upstream-derived tests for the snippet insertion session.
//
// Expectations come from VS Code's snippet session tests and implementation
// (`src/vs/editor/contrib/snippet/test/browser/snippetSession.test.ts` +
// `browser/snippetSession.ts`, checkout `bfbf12b35b9`, 1.148.0). Upstream
// inserts the same snippets at two cursors; the single-cursor expectations here
// are the same text with the first cursor's offsets (the document is empty, so
// offsets are directly the expanded snippet offsets).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('insert selects the first placeholder, next reaches the final tab stop', () {
    // upstream "text edits & selection": `foo${1:bar}foo$0` -> `foobarfoo`,
    // selection (1,4,1,7), then the final tab stop at (1,10,1,10).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'foo${1:bar}foo$0'),
    );
    expect(session.start(), isTrue);
    expect(controller.value, 'foobarfoo');
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);
    expect(session.activeStopIndex, 1);
    expect(session.isAtFirstPlaceholder, isTrue);
    expect(session.isAtLastPlaceholder, isFalse);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 10, 1, 10)]);
    expect(session.activeStopIndex, 0);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.next(), isFalse);
    expect(session.isActive, isFalse);
  });

  test('next/previous walk the placeholder groups in index order', () {
    // upstream "snippets, selections -> next/prev":
    // `f$1oo${2:bar}foo$0` -> `foobarfoo`; (1,2,1,2) -> (1,4,1,7) ->
    // (1,2,1,2) -> (1,4,1,7) -> (1,10,1,10).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'f$1oo${2:bar}foo$0'),
    )..start();
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 2)]);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);
    expect(session.activeStopIndex, 2);

    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 2)]);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 10, 1, 10)]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('repeated indices select every mirror occurrence', () {
    // upstream "snippets, repeated tabstops":
    // `${1:abc}foo${1:abc}$0` selects (1,1,1,4) and (1,7,1,10); next moves to
    // the final tab stop at (1,10,1,10).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1:abc}foo${1:abc}$0'),
    )..start();
    expect(controller.value, 'abcfooabc');
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 4),
      Selection(1, 7, 1, 10),
    ]);
    expect(session.activePlaceholderCount, 2);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 10, 1, 10)]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('typing into a mirror group updates all occurrences', () {
    // upstream "snippets, repeated tabstops" + typing: replacing both `abc`
    // occurrences with `X` keeps the group and the final tab stop aligned.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1:abc}foo${1:abc}$0'),
    )..start();

    _type(controller, 'X');
    expect(controller.value, 'XfooX');
    // Typing leaves the caret after the typed text; the placeholder ranges
    // still cover it, like upstream "snippets, selections & typing" where
    // `prev()` selects the typed text again.
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 6)]);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 2),
      Selection(1, 5, 1, 6),
    ]);
  });

  test('placeholder transforms run when leaving the tab stop', () {
    // upstream "snippets, transform": `${1/foo/bar/}$0`; typing `foo` then
    // next gives `bar` and the final tab stop at (1,4,1,4).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1/foo/bar/}$0'),
    )..start();
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 1)]);

    _type(controller, 'foo');
    expect(session.next(), isTrue);
    expect(controller.value, 'bar');
    expect(session.isAtLastPlaceholder, isTrue);
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 4)]);
  });

  test('only the transformed occurrence of a mirror group changes', () {
    // upstream "snippets, multi placeholder same index one transform":
    // `$1 baz ${1/foo/bar/}$0`; typing `foo` then next gives `foo baz bar`.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'$1 baz ${1/foo/bar/}$0'),
    )..start();
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 1),
      Selection(1, 6, 1, 6),
    ]);

    _type(controller, 'foo');
    expect(controller.value, 'foo baz foo');
    expect(session.next(), isTrue);
    expect(controller.value, 'foo baz bar');
    expect(session.isAtLastPlaceholder, isTrue);
    expect(controller.selections, <Selection>[Selection(1, 12, 1, 12)]);
  });

  test('transform with format strings runs on the last placeholder', () {
    // upstream "snippets, transform example":
    // `${1:name} : ${2:type}${3/\s:=(.*)/${1:+ :=}${1}/};\n$0`.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(
        r'${1:name} : ${2:type}${3/\s:=(.*)/${1:+ :=}${1}/};' '\n' r'$0',
      ),
    )..start();
    expect(controller.value, 'name : type;\n');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 5)]);

    _type(controller, 'clk');
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 7, 1, 11)]);

    _type(controller, 'std_logic');
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 16, 1, 16)]);

    _type(controller, " := '1'");
    expect(session.next(), isTrue);
    expect(controller.value, "clk : std_logic := '1';\n");
    expect(session.isAtLastPlaceholder, isTrue);
    expect(controller.primarySelection, Selection(2, 1, 2, 1));
  });

  test('transform adjacent to a previous placeholder (#96545)', () {
    // upstream "Snippet tab stop selection issue #96545, snippets, transform
    // adjacent to previous placeholder": `${1:{}${2:fff}${1/{/}/}` inserts
    // `{fff{`, selects (1,1,1,2) and (1,5,1,6), next transforms the mirror to
    // `}` giving `{fff}` and selects `fff` at (1,2,1,5).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1:{}${2:fff}${1/{/}/}'),
    )..start();
    expect(controller.value, '{fff{');
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 2),
      Selection(1, 5, 1, 6),
    ]);

    expect(session.next(), isTrue);
    expect(controller.value, '{fff}');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 5)]);

    _type(controller, 'ggg');
    expect(controller.value, '{ggg}');
    expect(session.next(), isTrue);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 6)]);
  });

  test('explicit final tab stop after a transform (#96545)', () {
    // upstream "Snippet tab stop selection issue #96545":
    // `${1:{}${2:fff}${1/[{]/}/}$0` inserts `{fff{` and selects (1,1,1,2) and
    // (1,5,1,6); next selects `fff` at (1,2,1,5).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1:{}${2:fff}${1/[{]/}/}$0'),
    )..start();
    expect(controller.value, '{fff{');
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 2),
      Selection(1, 5, 1, 6),
    ]);

    expect(session.next(), isTrue);
    // `${1/[{]/}/}` parses as regex `[{]` with format `}`, so the mirror
    // occurrence's `{` becomes `}` exactly like in the previous test.
    expect(controller.value, '{fff}');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 5)]);
  });

  test('transforms also run when moving backwards', () {
    // upstream `OneSnippet.move` applies the current group's transforms before
    // moving in both directions (`this._placeholderGroups[_placeholderGroupsIdx]`).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${2/x/y/}${1:z}$0'),
    )..start();
    // Group 1 (`z`) comes before group 2 (the transformed empty placeholder).
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 2)]);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 1)]);

    _type(controller, 'x');
    expect(controller.value, 'xz');
    expect(session.previous(), isTrue);
    expect(controller.value, 'yz');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);
  });

  test('a final tab stop is appended when the snippet has none', () {
    // upstream insertion parses the template with `insertFinalTabstop: true`.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'test ${1:replaceme}'),
    )..start();
    expect(controller.value, 'test replaceme');
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 15)]);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 15, 1, 15)]);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.next(), isFalse);
    expect(session.isActive, isFalse);
  });

  test('choices expose their options and accept a chosen value', () {
    // upstream `OneSnippet.hasChoice` / `activeChoice`; accepting a choice
    // replaces the placeholder range with the option text (the choice
    // completion item uses `range: activeChoice.range`).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1|one,two,three|}'),
    )..start();
    expect(session.hasChoice, isTrue);
    expect(controller.value, 'one');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
    expect(session.activeChoices, <String>['one', 'two', 'three']);
    expect(session.activeChoiceRange, Range(1, 1, 1, 4));

    expect(session.chooseOption('two'), isTrue);
    expect(controller.value, 'two');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);

    expect(session.chooseOption('nope'), isFalse);
    expect(controller.value, 'two');

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 4)]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('variables are resolved before insertion and mirrors stay aligned', () {
    // upstream "snippets, snippet with variables" resolves variables before the
    // edit; `$1` mirrors repeat the resolved text.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession.fromSource(
      controller: controller,
      source: r'${1:$TM_FILENAME} = $1$0',
      variables: const <String, String>{'TM_FILENAME': 'demo.dart'},
    )..start();
    expect(controller.value, 'demo.dart = demo.dart');
    expect(session.activePlaceholderCount, 2);
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 10),
      Selection(1, 13, 1, 22),
    ]);
  });

  test('typing in the active tab stop keeps mirrored placeholders in sync', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession.fromSource(
      controller: controller,
      source: r'${1:name} = $1$0',
    )..start();
    expect(session.isActive, isTrue);
    expect(controller.value, 'name = name');
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 5),
      Selection(1, 8, 1, 12),
    ]);

    _type(controller, 'long');
    expect(controller.value, 'long = long');
    // The placeholder ranges grew with the typed text (upstream "snippets,
    // selections & typing"): navigating back selects `long` in every mirror.
    expect(session.next(), isTrue);
    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 5),
      Selection(1, 8, 1, 12),
    ]);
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
}

/// Types [text] like the platform text input client does: the primary selection
/// is replaced, and the controller mirrors the same edit to the other cursors.
void _type(MonacoEditorController controller, String text) {
  final Selection primary = controller.primarySelection;
  final int start = controller.model.getOffsetAt(
    primary.startLineNumber,
    primary.startColumn,
  );
  final int end = controller.model.getOffsetAt(
    primary.endLineNumber,
    primary.endColumn,
  );
  final String value = controller.value;
  final String next =
      value.substring(0, start) + text + value.substring(end);
  final int caret = start + text.length;
  controller.applyTextInput(
    next,
    selectionAnchorOffset: caret,
    selectionExtentOffset: caret,
    closeUndoGroup: true,
  );
}
