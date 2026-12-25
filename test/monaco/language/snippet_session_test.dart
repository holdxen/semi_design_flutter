// Upstream-derived tests for the snippet insertion session.
//
// Expectations come from VS Code's snippet session tests and implementation
// (`src/vs/editor/contrib/snippet/test/browser/snippetSession.test.ts` +
// `browser/snippetSession.ts`, checkout `bfbf12b35b9`, 1.148.0). Upstream
// inserts the same snippets at two cursors; the single-cursor expectations here
// are the same text with the first cursor's offsets (the document is empty, so
// offsets are directly the expanded snippet offsets).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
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

  test('placeholder transforms apply y/d/v flagged regexps', () {
    // upstream `OneSnippet.move` calls `placeholder.transform.resolve(...)`
    // (`snippetSession.ts:108-113`); the parsed transform's RegExp flags flow
    // through the session unchanged.
    final MonacoEditorController stickyController = MonacoEditorController(
      text: '',
    );
    addTearDown(stickyController.dispose);
    final SnippetSession sticky = SnippetSession(
      controller: stickyController,
      snippet: SnippetParser.parse(r'${1/b?/x/gy}$0'),
    )..start();
    _type(stickyController, 'abc');
    expect(sticky.next(), isTrue);
    expect(stickyController.value, 'xaxxcx');
    expect(sticky.isAtLastPlaceholder, isTrue);
    expect(stickyController.selections, <Selection>[Selection(1, 7, 1, 7)]);

    // `v` flag on a unicode property escape (compiled as u-equivalent v).
    final MonacoEditorController setsController = MonacoEditorController(
      text: '',
    );
    addTearDown(setsController.dispose);
    final SnippetSession sets = SnippetSession(
      controller: setsController,
      snippet: SnippetParser.parse(r'${1/\p{L}+/x/v}$0'),
    )..start();
    _type(setsController, 'abcé');
    expect(sets.next(), isTrue);
    expect(setsController.value, 'x');
    expect(sets.isAtLastPlaceholder, isTrue);
    expect(setsController.selections, <Selection>[Selection(1, 2, 1, 2)]);

    // A sticky variable transform is applied once, after the session's
    // adjustWhitespace replay (upstream parse -> adjust -> resolveVariables):
    // FOO "ab" with `/a/y` matches at index 0 and becomes "xb".
    final MonacoEditorController variableController = MonacoEditorController(
      text: '',
    );
    addTearDown(variableController.dispose);
    final SnippetSession variable = SnippetSession.fromSource(
      controller: variableController,
      source: r'${FOO/a/x/y}',
      variables: const <String, String>{'FOO': 'ab'},
    )..start();
    expect(variableController.value, 'xb');
    expect(variable.isActive, isFalse);
  });

  test('applyEdits keeps transform regexp flags when merging templates', () {
    // upstream `createEditsAndSnippetsFromEdits` parses every fragment into
    // the same TextmateSnippet (`snippetSession.ts:605-680`) and never
    // serializes it, so transform flags other than i/g survive. The port's
    // fragment merge round-trips snippet text and uses the all-flags
    // transport serialization there.
    final MonacoEditorController stickyController = MonacoEditorController(
      text: '',
    );
    addTearDown(stickyController.dispose);
    final SnippetSession? sticky = SnippetSession.applyEdits(
      stickyController,
      <SnippetEdit>[
        SnippetEdit(range: Range(1, 1, 1, 1), template: r'${1/b?/x/gy}$0'),
      ],
    );
    expect(sticky, isNotNull);
    expect(stickyController.selections, <Selection>[Selection(1, 1, 1, 1)]);
    _type(stickyController, 'abc');
    expect(sticky!.next(), isTrue);
    expect(stickyController.value, 'xaxxcx');

    final MonacoEditorController setsController = MonacoEditorController(
      text: '',
    );
    addTearDown(setsController.dispose);
    final SnippetSession? sets = SnippetSession.applyEdits(
      setsController,
      <SnippetEdit>[
        SnippetEdit(range: Range(1, 1, 1, 1), template: r'${1/\p{L}+/x/v}$0'),
      ],
    );
    expect(sets, isNotNull);
    _type(setsController, 'abcé');
    expect(sets!.next(), isTrue);
    expect(setsController.value, 'x');
    expect(setsController.selections, <Selection>[Selection(1, 2, 1, 2)]);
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
      // Upstream `_updateState` cancels snippet mode as soon as the last
      // placeholder is reached (`snippetController2.ts:248-251`), so Tab no
      // longer keeps the session alive: outdent falls through to the normal
      // indentation command instead of `jumpToPrevSnippetPlaceholder`
      // (`snippetController2.ts:359-368`). The line has no leading whitespace,
      // so outdent is a no-op and the selection stays on the final tab stop.
      // (Before last-placeholder mode was wired this asserted the old
      // controller-`isActive` behavior that navigated back to the mirror.)
      expect(controller.executeCommand('outdent'), isTrue);
      expect(controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 22)),
      ]);
    },
  );

  // `SnippetSession.adjustWhitespace` (`snippetSession.ts:427-478`) normalizes
  // the snippet's multiline text before insertion.

  test('adjustWhitespace normalizes multiline indentation like upstream', () {
    // upstream snippetSession.test.ts "normalize whitespace": model
    // `function foo() {\n    console.log(a);\n}` with default tabSize 4 and
    // insertSpaces true; each expectation is the upstream
    // `snippet.toTextmateString()` after `SnippetSession.adjustWhitespace`.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'function foo() {\n    console.log(a);\n}',
    );
    addTearDown(controller.dispose);
    expect(controller.tabSize, 4);
    expect(controller.insertSpaces, isTrue);

    String normalized(int line, int column, String input) {
      return SnippetSession.adjustWhitespace(
        controller,
        Position(line, column),
        true,
        SnippetParser.parse(input),
      ).toTextmateString();
    }

    expect(normalized(1, 1, 'foo'), 'foo');
    expect(normalized(1, 1, 'foo\rbar'), 'foo\nbar');
    expect(normalized(2, 5, 'foo\r\tbar'), 'foo\n        bar');
    expect(normalized(2, 3, 'foo\r\tbar'), 'foo\n    bar');
    expect(normalized(2, 5, 'foo\r\tbar\nfoo'), 'foo\n        bar\n    foo');
    // Indentation issue with choice elements that span multiple lines #46266:
    // choice options are not normalized.
    expect(
      normalized(2, 5, 'a\nb\${1|foo,\nbar|}'),
      'a\n    b\${1|foo,\nbar|}',
    );
  });

  test('start adjusts multiline snippet text and its tab stop offsets', () {
    // upstream "snippets, selections and new text with newlines":
    // `foo\n\t${1:bar}\n$0` with the first cursor (1,1) and no leading
    // whitespace. The tab is normalized to four spaces and the placeholder
    // ranges move with the adjusted text.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('foo\n\t\${1:bar}\n\$0'),
    );
    session.start();
    expect(controller.value, 'foo\n    bar\n');
    expect(controller.selections, <Selection>[Selection(2, 5, 2, 8)]);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(3, 1, 3, 1)]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('start re-indents snippet lines to the insertion line whitespace', () {
    // The same upstream test with the second cursor (2,5): the model's four
    // leading spaces stay before `foo`; the snippet's `\t` becomes eight
    // spaces; and the trailing newline text node keeps the four leading
    // spaces before `console.log(a);` because its empty second line is
    // normalized with the insertion line's leading whitespace.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'function foo() {\n    console.log(a);\n}',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(2, 5, 2, 5)]);
    final SnippetSession session = SnippetSession.fromSource(
      controller: controller,
      source: 'foo\n\t\${1:bar}\n\$0',
    );
    session.start();
    expect(
      controller.value,
      'function foo() {\n    foo\n        bar\n    console.log(a);\n}',
    );
    expect(controller.selections, <Selection>[Selection(3, 9, 3, 12)]);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(4, 5, 4, 5)]);
  });

  test('adjustWhitespace can be disabled like the upstream option', () {
    // upstream "snippets, newline NO whitespace adjust": the snippet
    // `abc\n    foo\n        bar\n$0` with `adjustWhitespace: false` is
    // inserted verbatim (no tab normalization, no re-indentation).
    final MonacoEditorController controller = MonacoEditorController(
      text: 'function foo() {\n    console.log(a);\n}',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(2, 5, 2, 5)]);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('abc\n    foo\n        bar\n\$0'),
      adjustWhitespace: false,
    );
    session.start();
    expect(
      controller.value,
      'function foo() {\n    abc\n    foo\n        bar\nconsole.log(a);\n}',
    );
  });

  test('adjustWhitespace follows the model tabSize and insertSpaces options', () {
    // Upstream `model.normalizeIndentation` uses the model's `tabSize` /
    // `insertSpaces`; with insertSpaces false indentation is emitted as tabs.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\n        b',
      options: MonacoEditorOptions(
        detectIndentation: false,
        tabSize: 2,
        insertSpaces: false,
      ),
    );
    addTearDown(controller.dispose);
    expect(controller.tabSize, 2);
    expect(controller.insertSpaces, isFalse);
    // Position (2,9) has the eight spaces before it as lineLeadingWhitespace.
    // `x\n\t\ty` becomes `x\n` + six tabs + `y`: eight leading spaces plus
    // two tabs that advance to columns 10 and 12 (tabSize 2) = 6 tabs.
    final Snippet adjusted = SnippetSession.adjustWhitespace(
      controller,
      Position(2, 9),
      true,
      SnippetParser.parse('x\n\t\ty'),
    );
    expect(adjusted.text, 'x\n\t\t\t\t\t\ty');
    expect(adjusted.toTextmateString(), 'x\n\t\t\t\t\t\ty');
  });

  // `OneSnippet.move` re-indents multiline placeholder transform output with
  // the insertion line's leading whitespace stored at `OneSnippet` creation
  // (`snippetSession.ts:43-47, 105-121`), normalizing each line after the
  // first (`model.normalizeIndentation`) and joining with `model.getEOL()`.

  test('multiline transform output is re-indented for the caret line (#103818)', () {
    // Upstream "Tabs don't get replaced with spaces in snippet transformations
    // #103818": the snippet is inserted at cursors (1,1) and (3,3) of
    // `\n{\n  \n}` with `insertSpaces: true, indentSize: 2`. This is the
    // single-cursor expectation for the indented caret at (3,3): the two
    // spaces before it are `_snippetLineLeadingWhitespace`, so the
    // `${1/(.*)/\n\t\t$1\n\t/}` output `\n\t\tbbb\n\t` becomes
    // `\n      bbb\n    ` (2 leading spaces + two tabs expanded to 4 spaces on
    // line 1; 2 leading spaces + one tab expanded to 2 spaces on line 2).
    final MonacoEditorController controller = MonacoEditorController(
      text: '\n{\n  \n}',
      options: MonacoEditorOptions(
        detectIndentation: false,
        tabSize: 2,
        insertSpaces: true,
      ),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(3, 3, 3, 3)]);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(
        <String>[
          'function animate () {',
          '\tvar \${1:a} = 12;',
          '\tconsole.log(\${1/(.*)/\n\t\t\$1\n\t/})',
          '}',
        ].join('\n'),
      ),
    )..start();

    expect(
      controller.value,
      <String>[
        '',
        '{',
        '  function animate () {',
        '    var a = 12;',
        '    console.log(a)',
        '  }',
        '}',
      ].join('\n'),
    );

    _type(controller, 'bbb');
    expect(
      controller.value,
      <String>[
        '',
        '{',
        '  function animate () {',
        '    var bbb = 12;',
        '    console.log(bbb)',
        '  }',
        '}',
      ].join('\n'),
    );
    expect(session.next(), isTrue);
    expect(
      controller.value,
      <String>[
        '',
        '{',
        '  function animate () {',
        '    var bbb = 12;',
        '    console.log(',
        '      bbb',
        '    )',
        '  }',
        '}',
      ].join('\n'),
    );
  });

  test('transform re-indentation normalizes with tab indentation', () {
    // `model.normalizeIndentation` uses the model's `insertSpaces`/`tabSize`:
    // with `insertSpaces: false` and `tabSize: 4` the leading tab of the
    // caret line plus the format's four spaces become two tabs.
    final MonacoEditorController controller = MonacoEditorController(
      text: '{\n\t\n}',
      options: MonacoEditorOptions(
        detectIndentation: false,
        tabSize: 4,
        insertSpaces: false,
      ),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(2, 2, 2, 2)]);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('abc\${1/(.*)/\n    \$1/}'),
    )..start();
    expect(controller.value, '{\n\tabc\n}');

    _type(controller, 'y');
    expect(controller.value, '{\n\tabcy\n}');
    expect(session.next(), isTrue);
    expect(controller.value, '{\n\tabc\n\t\ty\n}');
  });

  test('transform re-indentation uses line whitespace when adjust is off', () {
    // Upstream `createEditsAndSnippetsFromSelections` always receives the
    // leading whitespace from `SnippetSession.adjustWhitespace`, even when
    // `adjustWhitespace` is false (the flag only skips normalizing the
    // snippet's own text). `OneSnippet.move` still re-indents the transform
    // output with it (`snippetSession.ts:561-565, 113-118`).
    final MonacoEditorController controller = MonacoEditorController(
      text: '{\n    \n}',
      options: MonacoEditorOptions(
        detectIndentation: false,
        tabSize: 4,
        insertSpaces: true,
      ),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(2, 5, 2, 5)]);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('abc\${1/(.*)/\n\$1/}'),
      adjustWhitespace: false,
    )..start();
    expect(controller.value, '{\n    abc\n}');

    _type(controller, 'y');
    expect(controller.value, '{\n    abcy\n}');
    expect(session.next(), isTrue);
    expect(controller.value, '{\n    abc\n    y\n}');
  });

  // `SnippetSession.merge` + `OneSnippet.merge` (`snippetSession.ts:306-386,
  // 728-765`): inserting a snippet while a session is active merges its
  // placeholders into the active placeholder occurrence, renumbers indices and
  // keeps the active group ordinal.

  test('merge nests placeholders and renumbers the following groups', () {
    // Upstream "snippets, merge" (single primary cursor): insert
    // `This ${1:is ${2:nested}}.$0`, next to (1,9,1,15), then merge
    // `really ${1:nested}$0`. The nested snippet's placeholder 1 becomes the
    // renumbered group 2 at (1,16,1,22); the nested final tab stop is now an
    // ordinary group (1,22,1,22) and the outer final tab stop remains last at
    // (1,23,1,23).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'This ${1:is ${2:nested}}.$0'),
    )..start();
    expect(controller.value, 'This is nested.');
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 15)]);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 9, 1, 15)]);

    expect(session.merge(r'really ${1:nested}$0'), isTrue);
    expect(controller.value, 'This is really nested.');
    expect(controller.selections, <Selection>[Selection(1, 16, 1, 22)]);
    expect(session.activeStopIndex, 2);
    expect(session.isAtLastPlaceholder, isFalse);

    // Nested final tab stop: an intermediate group, not the session's last
    // placeholder yet (upstream `isAtLastPlaceholder` is false here).
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 22, 1, 22)]);
    expect(session.isAtLastPlaceholder, isFalse);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 23, 1, 23)]);
    expect(session.isAtLastPlaceholder, isTrue);

    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 22, 1, 22)]);
    _type(controller, 'AAA');
    expect(controller.value, 'This is really nestedAAA.');

    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 16, 1, 22)]);
    // Back to the outer placeholder, which grew with the nested content.
    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 25)]);
  });

  test('merge preserves mirrors in the nested snippet', () {
    // Upstream "snippets, merge preserves mirrors in nested snippet":
    // `(${1:x})` then merge `${1:y}-${1}` gives `(y-y)` and two selections.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'(${1:x})'),
    )..start();
    expect(controller.value, '(x)');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);

    expect(session.merge(r'${1:y}-${1}'), isTrue);
    expect(controller.value, '(y-y)');
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 3),
      // The second `${1}` is an incomplete placeholder and gets the first
      // placeholder's default `y` (`fillInIncompletePlaceholder`), so both
      // mirrors select the `y` text.
      Selection(1, 4, 1, 5),
    ]);
    expect(session.activeStopIndex, 1);
    expect(session.activePlaceholderCount, 2);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 5, 1, 5)]);
    // The nested final tab stop is an intermediate group; the outer final tab
    // stop appended after `)` stays last.
    expect(session.isAtLastPlaceholder, isFalse);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 6)]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('deep merge does not produce phantom cursors (#279349)', () {
    // Upstream "snippets, deep merge does not produce phantom cursors":
    // 25 recursive merges must keep one selection. Fractional indices are
    // renormalized after every merge, so distinct placeholders never collapse
    // onto the same index.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'\sin\left(${1:x}\right) '),
    )..start();
    for (int i = 0; i < 25; i++) {
      expect(session.merge(r'\sin\left(${1:x}\right) '), isTrue);
      expect(controller.selections, hasLength(1));
    }
  });

  test('merge inserts without merging when active occurrences collapse', () {
    // Upstream "snippets, merge does not throw when placeholder occurrences
    // collapse to same position": `$1$1$0` has two active placeholder
    // occurrences at one offset; the editor's cursor normalization collapses
    // them into one selection, so the one nested snippet cannot be merged into
    // both occurrences and only its text is inserted.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'$1$1$0'),
    )..start();
    expect(session.activePlaceholderCount, 2);
    expect(controller.selections, hasLength(1));

    expect(() => session.merge(r'${1:nested}$0'), returnsNormally);
    expect(controller.value, 'nested');
  });

  test('repeated merges at a placeholder keep index order (#30769)', () {
    // Upstream "Snippet placeholder index incorrect after using 2+ snippets in
    // a row that each end with a placeholder": type the placeholder value and
    // a newline, merge `test ${1:replaceme}` at that caret, and repeat. Each
    // nested placeholders gets the next renumbered index and the caret stays
    // on the new placeholder.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('test \${1:replaceme}'),
    )..start();
    _type(controller, '1');
    _type(controller, '\n');
    expect(controller.value, 'test 1\n');

    for (final String digit in <String>['2', '3', '4']) {
      expect(session.merge('test \${1:replaceme}'), isTrue);
      _type(controller, digit);
      _type(controller, '\n');
    }
    expect(
      controller.value,
      'test 1\ntest 2\ntest 3\ntest 4\n',
    );
  });

  test('typing inside a nested placeholder grows its enclosing placeholder', () {
    // Upstream "snippets, typing with nested placeholder": insert
    // `This ${1:is ${2:nested}}.$0`, next to `nested` (1,9,1,15), cut it, type
    // `XXX` and prev. The outer placeholder is enclosing the active one, so
    // upstream `OneSnippet.move` switches its decoration to active
    // (AlwaysGrowsWhenTypingAtEdges) and the selection becomes (1,6,1,12).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'This ${1:is ${2:nested}}.$0'),
    )..start();
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 9, 1, 15)]);

    _type(controller, '');
    expect(controller.value, 'This is .');
    expect(controller.selections, <Selection>[Selection(1, 9, 1, 9)]);

    _type(controller, 'XXX');
    expect(controller.value, 'This is XXX.');
    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 12)]);
  });

  test('merge at an enclosing placeholder drops its former nested groups', () {
    // Upstream `OneSnippet.merge` replaces the active placeholder node with the
    // nested snippet's children (`this._snippet.replace(placeholder, ...)`), so
    // placeholders nested inside it are removed with it and rebuilt from the
    // nested snippet only. Insert `This ${1:is ${2:nested}}.$0`, merge
    // `really ${1:nested}$0` at the first group while it still encloses group 2:
    // the old inner placeholder must not survive as a stale second group.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'This ${1:is ${2:nested}}.$0'),
    )..start();
    expect(controller.selections, <Selection>[Selection(1, 6, 1, 15)]);
    expect(session.merge(r'really ${1:nested}$0'), isTrue);
    expect(controller.value, 'This really nested.');
    expect(controller.selections, <Selection>[Selection(1, 13, 1, 19)]);
    expect(session.activeStopIndex, 1);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 19, 1, 19)]);
    expect(session.isAtLastPlaceholder, isFalse);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 20, 1, 20)]);
    expect(session.isAtLastPlaceholder, isTrue);

    expect(session.previous(), isTrue);
    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 13, 1, 19)]);
  });

  test('merge inserts one nested snippet per active mirror occurrence', () {
    // Upstream `SnippetSession.merge` -> `createEditsAndSnippetsFromSelections`
    // creates one nested snippet per selection; `OneSnippet.merge` shifts one
    // for each active placeholder occurrence and assigns the same fractional
    // indices, so the nested placeholders of both mirrors stay grouped. The
    // second insertion's new position is shifted by the first edit's length.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'$1 baz $1'),
    )..start();
    expect(controller.value, ' baz ');
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 1),
      Selection(1, 6, 1, 6),
    ]);
    expect(session.activePlaceholderCount, 2);

    expect(session.merge(r'${1:X}'), isTrue);
    expect(controller.value, 'X baz X');
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 2),
      Selection(1, 7, 1, 8),
    ]);
    expect(session.activePlaceholderCount, 2);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 2),
      Selection(1, 8, 1, 8),
    ]);
    // The nested final tab stops are an intermediate group; the outer final
    // tab stop appended at the snippet's end is still the last group.
    expect(session.isAtLastPlaceholder, isFalse);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 8, 1, 8)]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('merge resolves variables and accepts adjustWhitespace', () {
    // Upstream `SnippetSession.merge` forwards its options to
    // `createEditsAndSnippetsFromSelections`: the nested template is adjusted
    // at the selection start (unless `adjustWhitespace` is false) and its
    // variables are resolved before insertion.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'a${1:x}b$0'),
    )..start();
    expect(session.merge(r'${1:$V}$0', variables: <String, String>{'V': 'v'}), isTrue);
    expect(controller.value, 'avb');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 3, 1, 3)]);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 4)]);
    expect(session.isAtLastPlaceholder, isTrue);

    final MonacoEditorController indented = MonacoEditorController(
      text: '  ',
      options: MonacoEditorOptions(
        detectIndentation: false,
        tabSize: 4,
        insertSpaces: true,
      ),
    );
    addTearDown(indented.dispose);
    indented.setSelections(<Selection>[Selection(1, 3, 1, 3)]);
    final SnippetSession noAdjust = SnippetSession(
      controller: indented,
      snippet: SnippetParser.parse(r'${1:x}$0'),
    )..start();
    expect(
      noAdjust.merge('A\n\t\${1:y}\nB', adjustWhitespace: false),
      isTrue,
    );
    expect(indented.value, '  A\n\ty\nB');
  });

  test('fromSource resolves host-injected variables through a resolver', () {
    // Upstream `createEditsAndSnippetsFromSelections` resolves each snippet
    // with a composite resolver (`snippetSession.ts:554-575`); the port
    // accepts the host composite directly. Explicit `variables` win over the
    // resolver, like an explicit map layer above host-injected values.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    const String expected = 'demo.dart:Europe/Berlin:29:explicit';
    final SnippetSession session = SnippetSession.fromSource(
      controller: controller,
      source:
          r'${1:$TM_FILENAME:$CURRENT_TIMEZONE_NAME:$CURRENT_DATE:$SELECTION}$0',
      variables: const <String, String>{'SELECTION': 'explicit'},
      resolver: CompositeSnippetVariableResolver(<SnippetVariableResolver>[
        const MapSnippetVariableResolver(<String, String>{
          'TM_FILENAME': 'demo.dart',
          'SELECTION': 'resolver',
        }),
        SnippetTimeVariableResolver(
          DateTime(2024, 2, 29, 23, 5, 6, 7),
          timezoneName: 'Europe/Berlin',
        ),
      ]),
    )..start();
    expect(controller.value, expected);
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, expected.length + 1),
    ]);
    expect(session.activeStopIndex, 1);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[
      Selection(1, expected.length + 1, 1, expected.length + 1),
    ]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('merge resolves nested variables through the host resolver', () {
    // Upstream `SnippetSession.merge` builds nested snippets with
    // `createEditsAndSnippetsFromSelections`, i.e. the same per-selection
    // composite resolver as insertion (`snippetSession.ts:728-765,554-575`).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'a${1:x}b$0'),
    )..start();
    expect(
      session.merge(
        r'${1:$TM_FILENAME@$CURRENT_TIMEZONE_NAME}$0',
        resolver: CompositeSnippetVariableResolver(<SnippetVariableResolver>[
          const MapSnippetVariableResolver(<String, String>{
            'TM_FILENAME': 'demo.dart',
            'CURRENT_TIMEZONE_NAME': 'Europe/Berlin',
          }),
          SnippetTimeVariableResolver(
            DateTime(2024, 2, 29, 23, 5, 6, 7),
            timezoneName: 'Asia/Shanghai',
          ),
        ]),
      ),
      isTrue,
    );
    // The host map's timezone wins over the later time delegate; the
    // placeholder is 23 characters long (`demo.dart@Europe/Berlin`).
    expect(controller.value, 'ademo.dart@Europe/Berlinb');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 25)]);
    // The nested final tab stop is an intermediate group (upstream
    // `OneSnippet.merge` turns it into `activeIndex + 2/10` before
    // renormalization); the outer final tab stop comes after it.
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 25, 1, 25)]);
    expect(session.isAtLastPlaceholder, isFalse);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 26, 1, 26)]);
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('a host resolver is queried once and snapshotted across adjustment', () {
    final _SessionCountingResolver resolver = _SessionCountingResolver(
      <String, String>{'TM_FILENAME': 'demo.dart'},
    );
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession.fromSource(
      controller: controller,
      source: 'a\n\${1:\$TM_FILENAME}\$0',
      resolver: resolver,
      adjustWhitespace: true,
    )..start();
    expect(controller.value, 'a\ndemo.dart');
    expect(session.isActive, isTrue);
    // Parse asked once; `start()`'s `adjustWhitespace` replay uses the
    // snapshot stored on the snippet and does not ask the resolver again.
    expect(resolver.calls, <String>['TM_FILENAME']);
  });

  // -------------------------------------------------------------------------
  // Per-edit / per-selection composite resolvers:
  // `createEditsAndSnippetsFromEdits` builds a composite resolver for every
  // edit (`snippetSession.ts:636-647`) and `merge` ->
  // `createEditsAndSnippetsFromSelections` builds one for every selection
  // (`snippetSession.ts:554-575,728-765`). The port exposes the same context
  // through `SnippetVariableResolverFactory`: original input index (`idx`),
  // batch size, template and the edit/selection range.
  // -------------------------------------------------------------------------

  test('applyEdits resolves \$SELECTION per edit through the edit context', () {
    // upstream "with $SELECTION variable" and
    // "$TM_SELECTED_TEXT resolves per edit, not the primary selection #206121":
    // the primary selection covers line 1 while the edits target lines 2 and 3.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaa\nbbb\nccc',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    final SnippetSession? session = SnippetSession.applyEdits(
      controller,
      <SnippetEdit>[
        SnippetEdit(
          range: Range(2, 1, 2, 4),
          template: r'[$TM_SELECTED_TEXT]',
        ),
        SnippetEdit(range: Range(3, 1, 3, 4), template: r'[$SELECTION]'),
      ],
      resolverFactory: (SnippetVariableContext context) {
        final String selected = context.model.getValueInRange(context.range);
        return MapSnippetVariableResolver(<String, String>{
          'TM_SELECTED_TEXT': selected,
          'SELECTION': selected,
        });
      },
    );
    expect(session, isNotNull);
    expect(controller.value, 'aaa\n[bbb]\n[ccc]');
  });

  test(
    'applyEdits resolves \$TM_LINE_NUMBER per edit with differing widths',
    () {
      // upstream "$TM_LINE_NUMBER resolves per edit" and "per-edit resolution
      // does not corrupt earlier edits when value lengths differ" (100 lines
      // so line 1 yields "1" and line 100 yields "100").
      final List<String> lines = <String>[
        for (int i = 1; i <= 100; i++) 'line$i',
      ];
      final MonacoEditorController controller = MonacoEditorController(
        text: lines.join('\n'),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
      final List<SnippetVariableContext> contexts =
          <SnippetVariableContext>[];
      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(range: Range(1, 2, 1, 2), template: r'$TM_LINE_NUMBER'),
          SnippetEdit(
            range: Range(100, 2, 100, 2),
            template: r'$TM_LINE_NUMBER',
          ),
        ],
        resolverFactory: (SnippetVariableContext context) {
          contexts.add(context);
          return MapSnippetVariableResolver(<String, String>{
            'TM_LINE_NUMBER': '${context.selection.positionLineNumber}',
          });
        },
      );
      expect(session, isNotNull);
      expect(controller.model.getLineContent(1), 'l1ine1');
      expect(controller.model.getLineContent(100), 'l100ine100');
      // One call per edit, in range-sorted processing order, with the
      // caller-supplied input index and the batch count as the context.
      expect(contexts.length, 2);
      expect(contexts[0].index, 0);
      expect(contexts[1].index, 1);
      expect(contexts.map((SnippetVariableContext c) => c.count), <int>[
        2,
        2,
      ]);
      expect(contexts[0].template, r'$TM_LINE_NUMBER');
      expect(contexts[0].range, Range(1, 2, 1, 2));
    },
  );

  test(
    'applyEdits \$CURSOR_NUMBER uses caller-supplied edit order, not range order',
    () {
      // upstream "$CURSOR_NUMBER uses caller-supplied edit order, not
      // range-sorted order": the edit at (1,3) was supplied second but is
      // processed first, so it gets CURSOR_NUMBER 2 / CURSOR_INDEX 1.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'xx\nyy',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(
            range: Range(2, 3, 2, 3),
            template: r'$CURSOR_INDEX/$CURSOR_NUMBER',
          ),
          SnippetEdit(
            range: Range(1, 3, 1, 3),
            template: r'$CURSOR_INDEX/$CURSOR_NUMBER',
          ),
        ],
        resolverFactory: (SnippetVariableContext context) =>
            MapSnippetVariableResolver(<String, String>{
              'CURSOR_INDEX': '${context.index}',
              'CURSOR_NUMBER': '${context.index + 1}',
            }),
      );
      expect(session, isNotNull);
      expect(controller.value, 'xx1/2\nyy0/1');
    },
  );

  test(
    'applyEdits resolves a variable backfilled into an earlier edit',
    () {
      // upstream "cross-edit placeholder backfill resolves variables in
      // earlier edit": `parseFragment` backfills the earlier `$1` with a clone
      // of the later default. Upstream's `preExistingVariables` guard still
      // lets that new clone resolve with the later edit's resolver
      // (`snippetSession.ts:636-657`); the later edit is on line 2, so
      // `$TM_LINE_NUMBER` is 2 for both placeholders.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aaa\nbbb',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(range: Range(1, 2, 1, 2), template: r'$1'),
          SnippetEdit(
            range: Range(2, 2, 2, 2),
            template: r'${1:$TM_LINE_NUMBER}',
          ),
        ],
        resolverFactory: (SnippetVariableContext context) =>
            MapSnippetVariableResolver(<String, String>{
              'TM_LINE_NUMBER': '${context.selection.positionLineNumber}',
            }),
      );
      expect(session, isNotNull);
      // Like upstream's test, assert that the backfilled earlier placeholder
      // no longer holds an unresolved variable: both its clone and the later
      // default carry the later edit's line number in the merged snippet text.
      // The edit fragments themselves are the suffix of each iteration's
      // `snippetText.slice(offset)` (upstream `snippetSession.ts:654-660`):
      // edit 0 inserts '', edit 1 inserts 'b2', so the document text is the
      // same 'aaa\nbb2bb' upstream's edits produce for this input.
      expect(session!.snippet.text, '2aa\nb2');
      expect(controller.value, 'aaa\nbb2bb');
    },
  );

  test('applyEdits keeps an earlier resolved variable fixed for a mirror', () {
    // Upstream walks only variables outside `preExistingVariables`
    // (`snippetSession.ts:636-647`): edit 0's `${1:$TM_LINE_NUMBER}` resolves
    // with edit 0's context (line 1), then edit 1's `$1` is backfilled from
    // that resolved default and keeps the value 1.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaa\nbbb',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
    final SnippetSession? session = SnippetSession.applyEdits(
      controller,
      <SnippetEdit>[
        SnippetEdit(
          range: Range(1, 2, 1, 2),
          template: r'${1:$TM_LINE_NUMBER}',
        ),
        SnippetEdit(range: Range(2, 2, 2, 2), template: r'$1'),
      ],
      resolverFactory: (SnippetVariableContext context) =>
          MapSnippetVariableResolver(<String, String>{
            'TM_LINE_NUMBER': '${context.selection.positionLineNumber}',
          }),
    );
    expect(session, isNotNull);
    expect(controller.value, 'a1aa\nb1bb');
  });

  test(
    'applyEdits resolves explicit variables, factory and shared resolver in order',
    () {
      // Upstream composes the per-edit resolver over shared delegates; in the
      // port the explicit `variables` map wins over the factory's resolver,
      // which wins over the shared `resolver` fallback.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final _SessionCountingResolver shared = _SessionCountingResolver(
        <String, String>{'BAR': 'shared', 'SHARED_ONLY': 'shared'},
      );
      final List<String> factoryCalls = <String>[];
      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(
            range: Range(1, 1, 1, 1),
            template: r'$FOO/$BAR/$BAZ/$SHARED_ONLY',
          ),
        ],
        variables: const <String, String>{'FOO': 'map'},
        resolver: shared,
        resolverFactory: (SnippetVariableContext context) {
          factoryCalls.add('${context.index}/${context.count}');
          return const MapSnippetVariableResolver(<String, String>{
            'FOO': 'factory',
            'BAR': 'factory',
            'BAZ': 'factory',
          });
        },
      );
      expect(session, isNotNull);
      expect(controller.value, 'map/factory/factory/shared');
      expect(factoryCalls, <String>['0/1']);
      expect(shared.calls, <String>['SHARED_ONLY']);
      expect(session!.isActive, isFalse);
    },
  );

  test('applyEdits resolves variables through an explicit map and resolver', () {
    // Without a factory, `applyEdits` forwards the explicit `variables` map
    // and the shared host resolver to `SnippetParser.parse`, so the same
    // host-injectable values used by `fromSource`/`merge` also work for
    // `ISnippetEdit[]` (the pre-existing `variables` map wins).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession? session = SnippetSession.applyEdits(
      controller,
      <SnippetEdit>[
        SnippetEdit(
          range: Range(1, 1, 1, 1),
          template: r'$TM_FILENAME@$CURRENT_YEAR@$TM_FILENAME_BASE',
        ),
      ],
      variables: const <String, String>{'CURRENT_YEAR': '2024'},
      resolver: const MapSnippetVariableResolver(<String, String>{
        'TM_FILENAME': 'demo.dart',
        'TM_FILENAME_BASE': 'resolver-base',
      }),
    );
    expect(session, isNotNull);
    expect(controller.value, 'demo.dart@2024@resolver-base');
  });

  test('applyEdits resolves variable transforms per edit', () {
    // upstream "Variable Snippet Transform" (`snippetVariables.test.ts:203`):
    // a variable is resolved before its marker tree is rendered, so a
    // transform on a resolved variable runs once and its result becomes the
    // edit text (the resolved variable is not serialized as `${NAME:value}`
    // and re-resolved by a later edit).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession? session = SnippetSession.applyEdits(
      controller,
      <SnippetEdit>[
        SnippetEdit(
          range: Range(1, 1, 1, 1),
          template: r'name=${TM_FILENAME/(.*)\..+$/$1/}',
        ),
      ],
      variables: const <String, String>{'TM_FILENAME': 'text.txt'},
    );
    expect(session, isNotNull);
    expect(controller.value, 'name=text');
  });

  test('applyEdits factory composes time and per-edit selection resolvers', () {
    // Upstream's per-edit composite mixes the shared TimeBasedVariableResolver
    // with per-edit selection variables (`snippetSession.ts:636-647`); the
    // factory seam lets the host compose the same delegates from each edit's
    // context (here the caller-supplied order for CURSOR_NUMBER).
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
    final SnippetSession? session = SnippetSession.applyEdits(
      controller,
      <SnippetEdit>[
        SnippetEdit(
          range: Range(2, 2, 2, 2),
          template: r'$CURRENT_YEAR/$CURSOR_NUMBER',
        ),
        SnippetEdit(
          range: Range(1, 2, 1, 2),
          template: r'$CURRENT_YEAR/$CURSOR_NUMBER',
        ),
      ],
      resolverFactory: (SnippetVariableContext context) =>
          CompositeSnippetVariableResolver(<SnippetVariableResolver>[
            MapSnippetVariableResolver(<String, String>{
              'CURSOR_NUMBER': '${context.index + 1}',
            }),
            SnippetTimeVariableResolver(DateTime(2024, 2, 29, 23, 5, 6, 7)),
          ]),
    );
    expect(session, isNotNull);
    expect(controller.value, 'a2024/2\nb2024/1');
  });

  group('applyEdits insertion-line leading whitespace (wave153)', () {
    // Upstream `SnippetSession.createEditsAndSnippetsFromSelections` stores the
    // insertion line's leading whitespace on each `OneSnippet`
    // (`snippetSession.ts:561-565,583`), and `OneSnippet.move` re-indents the
    // lines after the first of a multiline transform result with it
    // (`snippetSession.ts:105-121`). An additions-based snippet suggestion
    // accept runs the additional edits first and then `snippetController.insert`
    // (`suggestController.ts:337-377,436-451`), so the snippet edit sees the
    // post-addition line. The port's semi accept reaches the snippet layer as
    // one `SnippetSession.applyEdits` batch with the main edits plus escaped
    // addition edits (`semi_code_editor.dart _acceptSuggestion`); these tests
    // pin that each fragment's own insertion line leading whitespace (including
    // text added by earlier edits of the batch) drives transform reindentation.

    test(
      'additions-based accept re-indents multiline transform output '
      '(upstream #86984 + #103818)',
      () {
        // Upstream `suggestController.test.ts:89-128` (#86984): the line is
        // `    foo.le`, the synchronous additional edit removes `foo.` and the
        // snippet replaces `le`. The snippet has a multiline transformer
        // placeholder; when Tab leaves it, `OneSnippet.move` normalizes the
        // transformed lines with the insertion line's four-space leading
        // whitespace (`tabSize: 4, insertSpaces: true`), so `\tbbb` becomes
        // eight spaces.
        final MonacoEditorController controller = MonacoEditorController(
          text: '    foo.le',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 4,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 11)),
        ]);
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            // Main edit in caller order 0: replace `le`.
            SnippetEdit(
              range: Range(1, 9, 1, 11),
              template: r'foo ${1:a}-${1/(.*)/' '\n\t' r'$1/}$0',
            ),
            // Synchronous additional edit: remove `foo.`.
            SnippetEdit(range: Range(1, 5, 1, 9), template: ''),
          ],
        );
        expect(session, isNotNull);
        // The transform placeholder is backfilled from `${1:a}` (upstream
        // `fillInIncompletePlaceholder`), so the snippet renders `a-a`.
        expect(controller.value, '    foo a-a');
        expect(controller.selections, <Selection>[
          Selection(1, 9, 1, 10),
          Selection(1, 11, 1, 12),
        ]);
        expect(session!.isActive, isTrue);

        _type(controller, 'bbb');
        expect(controller.value, '    foo bbb-bbb');
        expect(session.next(), isTrue);
        expect(controller.value, '    foo bbb-\n        bbb');
        expect(
          controller.selections,
          <Selection>[Selection.collapsed(const Position(2, 12))],
        );
      },
    );

    test(
      'applyEdits single edit keeps the upstream empty leading whitespace '
      '(unchanged) while a fromSource insertion still re-indents',
      () {
        // Upstream `createEditsAndSnippetsFromEdits` builds its `OneSnippet`
        // with `''` (`snippetSession.ts:677-679`), so the direct one-edit
        // `applyEdits` path keeps the pre-wave behavior: the transform runs but
        // its later lines normalize from empty leading whitespace (`\t\t` ->
        // four spaces, `\t` -> two spaces with `tabSize: 2, insertSpaces:
        // true`). A `fromSource` insertion stores the `  ` insertion-line
        // whitespace (`snippetSession.ts:561-565,583`, upstream #103818) and is
        // unchanged. Initial text and placeholder selections are identical, so
        // the single-edit text/selection behavior is unchanged too.
        final String template = <String>[
          'function animate () {',
          '\tvar \${1:a} = 12;',
          '\tconsole.log(\${1/(.*)/\n\t\t\$1\n\t/})',
          '}',
        ].join('\n');
        MonacoEditorOptions options() => MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 2,
          insertSpaces: true,
        );
        final String applyExpected = <String>[
          '',
          '{',
          '  function animate () {',
          '    var bbb = 12;',
          '    console.log(',
          '    bbb',
          '  )',
          '  }',
          '}',
        ].join('\n');
        final String fromSourceExpected = <String>[
          '',
          '{',
          '  function animate () {',
          '    var bbb = 12;',
          '    console.log(',
          '      bbb',
          '    )',
          '  }',
          '}',
        ].join('\n');

        final MonacoEditorController viaApplyEdits = MonacoEditorController(
          text: '\n{\n  \n}',
          options: options(),
        );
        addTearDown(viaApplyEdits.dispose);
        viaApplyEdits.setSelections(<Selection>[
          Selection.collapsed(const Position(3, 3)),
        ]);
        final SnippetSession? applySession = SnippetSession.applyEdits(
          viaApplyEdits,
          <SnippetEdit>[
            SnippetEdit(range: Range(3, 3, 3, 3), template: template),
          ],
        );
        expect(applySession, isNotNull);
        // Same initial text and placeholder selections as `fromSource`: the
        // transform placeholder is backfilled with `a` and both occurrences of
        // group 1 are selected.
        expect(
          viaApplyEdits.value,
          '\n{\n  function animate () {\n    var a = 12;\n'
          '    console.log(a)\n  }\n}',
        );
        expect(viaApplyEdits.selections, <Selection>[
          Selection(4, 9, 4, 10),
          Selection(5, 17, 5, 18),
        ]);

        final MonacoEditorController viaFromSource = MonacoEditorController(
          text: '\n{\n  \n}',
          options: options(),
        );
        addTearDown(viaFromSource.dispose);
        viaFromSource.setSelections(<Selection>[
          Selection.collapsed(const Position(3, 3)),
        ]);
        final SnippetSession fromSourceSession = SnippetSession.fromSource(
          controller: viaFromSource,
          source: template,
        )..start();
        expect(
          viaFromSource.value,
          '\n{\n  function animate () {\n    var a = 12;\n'
          '    console.log(a)\n  }\n}',
        );
        expect(viaFromSource.selections, viaApplyEdits.selections);
        expect(viaFromSource.value, viaApplyEdits.value);

        _type(viaApplyEdits, 'bbb');
        expect(applySession!.next(), isTrue);
        _type(viaFromSource, 'bbb');
        expect(fromSourceSession.next(), isTrue);

        expect(viaApplyEdits.value, applyExpected);
        expect(viaFromSource.value, fromSourceExpected);
        expect(viaApplyEdits.value, isNot(viaFromSource.value));
        // Both land on the appended final `$0` after the snippet's closing
        // `}` (line 8, before the untouched line 9 `}` of the document).
        expect(viaApplyEdits.selections, <Selection>[
          Selection.collapsed(const Position(8, 4)),
        ]);
        expect(viaApplyEdits.selections, viaFromSource.selections);
      },
    );

    test(
      'multi-cursor additions accept re-indents each transform with its own '
      'insertion line whitespace and keeps caller index/count context',
      () {
        // Upstream `createEditsAndSnippetsFromSelections`
        // (`snippetSession.ts:561-565,583`) gives each selection's `OneSnippet`
        // its own leading whitespace; the primary (caller index 0) is on the
        // four-space line 2, the secondary (caller index 1) on the two-space
        // line 1. `applyEdits` sorts edits by range but keeps the caller index
        // (`snippetSession.ts:620-624,636-647`), so `$X` (the per-edit resolver
        // context) resolves `1/3` on line 1 and `0/3` on line 2 while the
        // exit-transform output is re-indented with `  ` and `    `
        // respectively (`tabSize: 2, insertSpaces: true`). The escaped
        // additional edit on line 3 stays part of the same batch.
        final MonacoEditorController controller = MonacoEditorController(
          text: '  foo\n    foo\nend',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 8)),
          Selection.collapsed(const Position(1, 6)),
        ]);
        final List<int> indices = <int>[];
        final List<int> counts = <int>[];
        final List<Range> ranges = <Range>[];
        const String template =
            r'a$X${1:x}-${1/(.*)/' '\n\t\t' r'$1/}$0';
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            // Primary (caller index 0) on the later line.
            SnippetEdit(range: Range(2, 5, 2, 8), template: template),
            // Secondary (caller index 1) on the earlier line.
            SnippetEdit(range: Range(1, 3, 1, 6), template: template),
            // Escaped additional text edit in caller index 2.
            SnippetEdit(range: Range(3, 1, 3, 1), template: '!'),
          ],
          resolverFactory: (SnippetVariableContext context) {
            indices.add(context.index);
            counts.add(context.count);
            ranges.add(context.range);
            return MapSnippetVariableResolver(<String, String>{
              'X': '${context.index}/${context.count}',
            });
          },
        );
        expect(session, isNotNull);
        // Range-sorted iteration order: line 1 (input index 1), line 2 (input
        // index 0), line 3 addition (input index 2); count stays the edits count.
        expect(indices, <int>[1, 0, 2]);
        expect(counts, <int>[3, 3, 3]);
        expect(ranges, <Range>[
          Range(1, 3, 1, 6),
          Range(2, 5, 2, 8),
          Range(3, 1, 3, 1),
        ]);
        expect(controller.value, '  a1/3x-x\n    a0/3x-x\n!end');
        expect(controller.selections, <Selection>[
          Selection(1, 7, 1, 8),
          Selection(1, 9, 1, 10),
          Selection(2, 9, 2, 10),
          Selection(2, 11, 2, 12),
        ]);

        _type(controller, 'bbb');
        expect(
          controller.value,
          '  a1/3bbb-bbb\n    a0/3bbb-bbb\n!end',
        );
        expect(session!.next(), isTrue);
        expect(
          controller.value,
          '  a1/3bbb-\n'
          '      bbb\n'
          '    a0/3bbb-\n'
          '        bbb\n'
          '!end',
        );
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(2, 10)),
          Selection.collapsed(const Position(4, 12)),
        ]);
      },
    );

    test(
      'leading whitespace added by an earlier edit of the batch counts as '
      'the insertion line whitespace',
      () {
        // Upstream applies the additional edits before
        // `snippetController.insert` (`suggestController.ts:337-377,436-451`),
        // so `SnippetSession.adjustWhitespace` at the selection start sees the
        // post-addition line: an additional edit inserting `  ` at line start
        // makes the snippet's exit-transform re-indent `\tbbb` as four spaces
        // (`tabSize: 2, insertSpaces: true`) instead of two.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 4)),
        ]);
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            // Main edit caller order 0: replace `oo`, leaving the old `f`.
            SnippetEdit(
              range: Range(1, 2, 1, 4),
              template: r'a${1:x}-${1/(.*)/' '\n\t' r'$1/}$0',
            ),
            // Additional edit caller order 1: add indentation before `f`.
            SnippetEdit(range: Range(1, 1, 1, 1), template: '  '),
          ],
        );
        expect(session, isNotNull);
        expect(controller.value, '  fax-x');
        expect(controller.selections, <Selection>[
          Selection(1, 5, 1, 6),
          Selection(1, 7, 1, 8),
        ]);

        _type(controller, 'bbb');
        expect(controller.value, '  fabbb-bbb');
        expect(session!.next(), isTrue);
        expect(controller.value, '  fabbb-\n    bbb');
        expect(
          controller.selections,
          <Selection>[Selection.collapsed(const Position(2, 8))],
        );
      },
    );

    test(
      'fromSource and merge keep their session-level leading whitespace '
      '(unchanged)',
      () {
        // Regression for the unchanged paths: `start()` stores the insertion
        // line's leading whitespace (`snippetSession.ts:561-565,583`) and
        // `OneSnippet.move` re-indents transform output with it
        // (`snippetSession.ts:105-121`). `merge` inserts into that same
        // `OneSnippet` (`snippetSession.ts:306-386`), so a nested transform
        // also re-indents with the outer session's two-space insertion line.
        MonacoEditorOptions options() => MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 2,
          insertSpaces: true,
        );

        final MonacoEditorController fromSourceController =
            MonacoEditorController(text: '{\n  \n}', options: options());
        addTearDown(fromSourceController.dispose);
        fromSourceController.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
        ]);
        final SnippetSession fromSource = SnippetSession.fromSource(
          controller: fromSourceController,
          source: r'x${1/(.*)/' '\n\t\t' r'$1/}$0',
        )..start();
        expect(fromSourceController.value, '{\n  x\n}');
        expect(fromSourceController.selections, <Selection>[
          Selection.collapsed(const Position(2, 4)),
        ]);
        _type(fromSourceController, 'bbb');
        expect(fromSource.next(), isTrue);
        expect(fromSourceController.value, '{\n  x\n      bbb\n}');

        final MonacoEditorController mergeController =
            MonacoEditorController(text: '  \n', options: options());
        addTearDown(mergeController.dispose);
        mergeController.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 3)),
        ]);
        final SnippetSession merged = SnippetSession.fromSource(
          controller: mergeController,
          source: r'x${1:a}$0',
        )..start();
        expect(mergeController.value, '  xa\n');
        expect(mergeController.selections, <Selection>[Selection(1, 4, 1, 5)]);
        expect(
          merged.merge(r'y${1:b}${2/(.*)/' '\n\t\t' r'$1/}$0'),
          isTrue,
        );
        expect(mergeController.value, '  xyb\n');
        expect(mergeController.selections, <Selection>[Selection(1, 5, 1, 6)]);

        _type(mergeController, 'zz');
        expect(mergeController.value, '  xyzz\n');
        expect(merged.next(), isTrue);
        expect(mergeController.value, '  xyzz\n');
        expect(mergeController.selections, <Selection>[
          Selection.collapsed(const Position(1, 7)),
        ]);
        _type(mergeController, 'ccc');
        expect(mergeController.value, '  xyzzccc\n');
        expect(merged.next(), isTrue);
        expect(mergeController.value, '  xyzz\n      ccc\n');
        expect(mergeController.selections, <Selection>[
          Selection.collapsed(const Position(2, 10)),
        ]);
      },
    );
  });

  group('insertion-line leading whitespace per occurrence (wave154)', () {
    // Upstream `SnippetSession.createEditsAndSnippetsFromSelections` builds one
    // `OneSnippet` per editor selection and stores the
    // `SnippetSession.adjustWhitespace` result of that selection's start
    // position (`snippetSession.ts:561-565,583`); `OneSnippet.move` re-indents
    // every line after the first of a multiline transform result with that
    // `OneSnippet`'s own `_snippetLineLeadingWhitespace` (`:105-121`). The port
    // merges all selections into one session, so each fragment's occurrences
    // carry their own value instead of the primary's.

    test(
      'two-cursor #103818: tabs in snippet transformations re-indent with '
      'each cursor insertion line (upstream snippetSession.test.ts:769-812)',
      () {
        // Upstream `snippetSession.test.ts:769-812`: model `'\n{\n  \n}'`,
        // `insertSpaces: true, tabSize: 2`, cursor 1 at (1,1) (empty line
        // leading whitespace) and cursor 2 at (3,6) (validated to the end of
        // the two-space line 3). `createEditsAndSnippetsFromSelections` gives
        // the first selection's `OneSnippet` `''` and the second's `'  '`; on
        // `next()` the multiline transform output re-indents to 4 spaces for
        // the first cursor and 6 for the second.
        final MonacoEditorController controller = MonacoEditorController(
          text: '\n{\n  \n}',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
          Selection.collapsed(const Position(3, 6)),
        ]);
        final String template = <String>[
          'function animate () {',
          '\tvar \${1:a} = 12;',
          '\tconsole.log(\${1/(.*)/\n\t\t\$1\n\t/})',
          '}',
        ].join('\n');
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: template,
        )..start();
        expect(
          controller.value,
          <String>[
            'function animate () {',
            '  var a = 12;',
            '  console.log(a)',
            '}',
            '{',
            '  function animate () {',
            '    var a = 12;',
            '    console.log(a)',
            '  }',
            '}',
          ].join('\n'),
        );

        _type(controller, 'bbb');
        expect(session.next(), isTrue);
        expect(
          controller.value,
          <String>[
            'function animate () {',
            '  var bbb = 12;',
            '  console.log(',
            '    bbb',
            '  )',
            '}',
            '{',
            '  function animate () {',
            '    var bbb = 12;',
            '    console.log(',
            '      bbb',
            '    )',
            '  }',
            '}',
          ].join('\n'),
        );
      },
    );

    test(
      'fromSource multi-cursor gives each selection occurrence its own '
      'insertion-line leading whitespace',
      () {
        // Primary (caller index 0) on the four-space line 2, secondary
        // (caller index 1) on the two-space line 1. On Tab, the backfilled
        // transform placeholder is re-indented with 4+4 spaces for the
        // primary and 2+4 spaces for the secondary (tabSize 2, insertSpaces).
        final MonacoEditorController controller = MonacoEditorController(
          text: '  foo\n    foo',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 8)),
          Selection.collapsed(const Position(1, 6)),
        ]);
        const String template =
            r'a${1:x}-${1/(.*)/' '\n\t\t' r'$1/}$0';
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: template,
        )..start();
        expect(controller.value, '  fooax-x\n    fooax-x');
        // Group 1 occurrences in caller order (primary first); within a
        // selection, the `${1:x}` and transform occurrences.
        expect(controller.selections, <Selection>[
          Selection(2, 9, 2, 10),
          Selection(2, 11, 2, 12),
          Selection(1, 7, 1, 8),
          Selection(1, 9, 1, 10),
        ]);

        _type(controller, 'bbb');
        expect(controller.value, '  fooabbb-bbb\n    fooabbb-bbb');
        expect(session.next(), isTrue);
        expect(
          controller.value,
          '  fooabbb-\n'
          '      bbb\n'
          '    fooabbb-\n'
          '        bbb',
        );
        // Final tab stops in caller order: the primary's `$0` follows its
        // transform output on line 4, the secondary's on line 2.
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(4, 12)),
          Selection.collapsed(const Position(2, 10)),
        ]);
      },
    );

    test(
      'fromSource multi-cursor + merge: nested transforms inherit each '
      'enclosing occurrence insertion-line leading whitespace',
      () {
        // Upstream `OneSnippet.merge` replaces the active placeholder in the
        // outer `OneSnippet` with the nested children
        // (`snippetSession.ts:306-386`); the nested placeholders then belong
        // to the outer `OneSnippet` and `move` re-indents them with the
        // OUTER insertion line (`:105-121`). With the primary on the
        // four-space line 2 and the secondary on the two-space line 1, the
        // merged nested transforms re-indent with 4+4 and 2+4 spaces.
        final MonacoEditorController controller = MonacoEditorController(
          text: '  a\n    a',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 6)),
          Selection.collapsed(const Position(1, 4)),
        ]);
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: r'x${1:a}$0',
        )..start();
        expect(controller.value, '  axa\n    axa');
        expect(controller.selections, <Selection>[
          Selection(2, 7, 2, 8),
          Selection(1, 5, 1, 6),
        ]);

        expect(
          session.merge(r'y${1:b}${2/(.*)/' '\n\t\t' r'$1/}$0'),
          isTrue,
        );
        expect(controller.value, '  axyb\n    axyb');
        // The merge rebuilds the groups in range order (line 1 first).
        expect(controller.selections, <Selection>[
          Selection(1, 6, 1, 7),
          Selection(2, 8, 2, 9),
        ]);

        _type(controller, 'zz');
        expect(controller.value, '  axyzz\n    axyzz');
        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 8)),
          Selection.collapsed(const Position(2, 10)),
        ]);
        _type(controller, 'ccc');
        expect(controller.value, '  axyzzccc\n    axyzzccc');
        expect(session.next(), isTrue);
        expect(
          controller.value,
          '  axyzz\n'
          '      ccc\n'
          '    axyzz\n'
          '        ccc',
        );
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(2, 10)),
          Selection.collapsed(const Position(4, 12)),
        ]);
      },
    );

    test(
      'fromSource multi-cursor stores each selection line whitespace even '
      'when adjustWhitespace is false',
      () {
        // Upstream `SnippetSession.adjustWhitespace` returns the insertion
        // line's leading whitespace no matter whether `adjustIndentation` is
        // set (`snippetSession.ts:427-478`); `createEditsAndSnippetsFromSelections`
        // stores it on every `OneSnippet` (`:561-565,583`). With
        // `adjustWhitespace: false`, the primary fragment on the four-space
        // line 2 is inserted verbatim while the differently-indented secondary
        // gets the indentation rule; on Tab the transform output re-indents
        // with 4+2 and 2+2 spaces (`'\n\t$1'`, tabSize 2, insertSpaces).
        final MonacoEditorController controller = MonacoEditorController(
          text: '  a\n    a',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 6)),
          Selection.collapsed(const Position(1, 4)),
        ]);
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: r'x${1:a}${2/(.*)/' '\n\t' r'$1/}$0',
          adjustWhitespace: false,
        )..start();
        expect(controller.value, '  axa\n    axa');
        expect(controller.selections, <Selection>[
          Selection(2, 7, 2, 8),
          Selection(1, 5, 1, 6),
        ]);

        _type(controller, 'bbb');
        expect(controller.value, '  axbbb\n    axbbb');
        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(2, 10)),
          Selection.collapsed(const Position(1, 8)),
        ]);
        _type(controller, 'ccc');
        expect(controller.value, '  axbbbccc\n    axbbbccc');
        expect(session.next(), isTrue);
        expect(
          controller.value,
          '  axbbb\n'
          '    ccc\n'
          '    axbbb\n'
          '      ccc',
        );
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(4, 10)),
          Selection.collapsed(const Position(2, 8)),
        ]);
      },
    );

    test(
      'applyEdits perEditLineLeadingWhitespace: false keeps upstream empty '
      'leading whitespace for a multi-edit batch',
      () {
        // Literal upstream `createEditsAndSnippetsFromEdits` builds its single
        // `OneSnippet` with `''` (`snippetSession.ts:677-679`), the behavior
        // for a plain multi-edit `SnippetController2.apply(ISnippetEdit[])`
        // batch (drop/paste, workspace edit). The port's default `true` is the
        // additions-based accept extension; `false` restores upstream's empty
        // leading whitespace, so both transforms normalize from '' (four
        // spaces at tabSize 2) rather than from their own insertion lines
        // (which the default gives: 6 and 8 spaces).
        final MonacoEditorController controller = MonacoEditorController(
          text: '  foo\n    foo',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        const String template =
            r'a${1:x}-${1/(.*)/' '\n\t\t' r'$1/}$0';
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            // Primary (caller index 0) on the four-space line 2.
            SnippetEdit(range: Range(2, 5, 2, 8), template: template),
            // Secondary (caller index 1) on the two-space line 1.
            SnippetEdit(range: Range(1, 3, 1, 6), template: template),
          ],
          perEditLineLeadingWhitespace: false,
        );
        expect(session, isNotNull);
        expect(controller.value, '  ax-x\n    ax-x');
        // `applyEdits` emits group 1 occurrences in range order (line 1 first).
        expect(controller.selections, <Selection>[
          Selection(1, 4, 1, 5),
          Selection(1, 6, 1, 7),
          Selection(2, 6, 2, 7),
          Selection(2, 8, 2, 9),
        ]);

        _type(controller, 'bbb');
        expect(controller.value, '  abbb-bbb\n    abbb-bbb');
        expect(session!.next(), isTrue);
        expect(
          controller.value,
          '  abbb-\n'
          '    bbb\n'
          '    abbb-\n'
          '    bbb',
        );
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(2, 8)),
          Selection.collapsed(const Position(4, 8)),
        ]);
      },
    );

    test(
      'applyEdits same-line main edits each read the pre-main insertion line, '
      'not an earlier main edit inserted text',
      () {
        // Two main snippet edits on the same original line (`'    a'`, four
        // spaces then `a`): edit A inserts `'  x-x'` at column 1 and edit B
        // inserts the same at the line end. Upstream computes every
        // selection's `snippetLineLeadingWhitespace` before the main edits run
        // (`snippetSession.ts:561-565,583`), so A reads '' (column 1) and B
        // reads the original line's four spaces; A's inserted leading spaces
        // must not become B's leading whitespace. On Tab the transforms
        // re-indent with 0+4 spaces for A and 4+4 for B (tabSize 2,
        // insertSpaces); reading the post-batch document at B's shifted offset
        // would have given B A's two spaces (2+4) instead.
        final MonacoEditorController controller = MonacoEditorController(
          text: '    a',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 2,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        const String template =
            r'  ${1:x}-${1/(.*)/' '\n\t\t' r'$1/}$0';
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            SnippetEdit(range: Range(1, 1, 1, 1), template: template),
            SnippetEdit(range: Range(1, 6, 1, 6), template: template),
          ],
        );
        expect(session, isNotNull);
        expect(controller.value, '  x-x    a  x-x');
        expect(controller.selections, <Selection>[
          Selection(1, 3, 1, 4),
          Selection(1, 5, 1, 6),
          Selection(1, 13, 1, 14),
          Selection(1, 15, 1, 16),
        ]);

        _type(controller, 'bbb');
        expect(controller.value, '  bbb-bbb    a  bbb-bbb');
        expect(session!.next(), isTrue);
        expect(
          controller.value,
          '  bbb-\n'
          '    bbb    a  bbb-\n'
          '        bbb',
        );
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(2, 8)),
          Selection.collapsed(const Position(3, 12)),
        ]);
      },
    );
  });

  test('merge resolves \$CURSOR_INDEX/\$CURSOR_NUMBER per selection', () {
    // Upstream `merge` -> `createEditsAndSnippetsFromSelections` builds one
    // composite resolver per selection (`snippetSession.ts:554-575,728-765`):
    // CURSOR_INDEX/CURSOR_NUMBER use each selection's caller-supplied order.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'x${1:a}y${1:a}z$0'),
    )..start();
    expect(controller.value, 'xayaz');
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 3),
      Selection(1, 4, 1, 5),
    ]);
    final List<SnippetVariableContext> contexts =
        <SnippetVariableContext>[];
    expect(
      session.merge(
        r'$CURSOR_INDEX:$CURSOR_NUMBER',
        resolverFactory: (SnippetVariableContext context) {
          contexts.add(context);
          return MapSnippetVariableResolver(<String, String>{
            'CURSOR_INDEX': '${context.index}',
            'CURSOR_NUMBER': '${context.index + 1}',
          });
        },
      ),
      isTrue,
    );
    expect(controller.value, 'x0:1y1:2z');
    expect(contexts.length, 2);
    expect(contexts[0].index, 0);
    expect(contexts[1].index, 1);
    expect(contexts[0].count, 2);
    expect(contexts[1].template, r'$CURSOR_INDEX:$CURSOR_NUMBER');
    expect(contexts[0].selection, Selection(1, 2, 1, 3));
    expect(contexts[1].selection, Selection(1, 4, 1, 5));
  });

  test('merge resolves selection variables with each selection range', () {
    // Upstream's per-selection resolver
    // `SelectionBasedVariableResolver(model, selection, idx, ...)`
    // (`snippetVariables.ts:79-140`) uses the selection's active position for
    // `TM_CURRENT_LINE`/`TM_LINE_NUMBER`; here the active mirrored placeholder
    // spans two lines, so the two nested snippets resolve different lines.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse('a\$1\nb\$1\$0'),
    )..start();
    expect(controller.value, 'a\nb');
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 2),
      Selection(2, 2, 2, 2),
    ]);
    expect(
      session.merge(
        r'$TM_LINE_NUMBER',
        resolverFactory: (SnippetVariableContext context) =>
            MapSnippetVariableResolver(<String, String>{
              'TM_LINE_NUMBER': '${context.selection.positionLineNumber}',
            }),
      ),
      isTrue,
    );
    expect(controller.value, 'a1\nb2');
  });

  // -------------------------------------------------------------------------
  // Last-placeholder mode: the session-derived context keys of upstream
  // `SnippetController2._updateState` (`snippetController2.ts:230-261`) and
  // `SnippetSession.isSelectionWithinPlaceholders` (`snippetSession.ts:812-884`).
  // Upstream inserts at several cursors; the single-cursor / mirror assertions
  // below decode the same expectations for the ranges this session tracks.
  // -------------------------------------------------------------------------

  test('modeState follows upstream _updateState: insert, tab, tab, done', () {
    // upstream snippetController2.test.ts "insert, insert -> tab, tab, done":
    // `${1:one}${2:two}$0` has (inSnippet, hasPrev, hasNext) equal to
    // (true,false,true) -> (true,true,true) -> all false at the final tab stop
    // (`snippetController2.ts:248-256`).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1:one}${2:two}$0'),
    )..start();
    expect(controller.value, 'onetwo');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
    expect(session.hasPlaceholder, isTrue);
    expect(
      session.modeState,
      const SnippetModeState(
        inSnippetMode: true,
        hasPrevTabstop: false,
        hasNextTabstop: true,
        inSnippetChoice: false,
      ),
    );

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);
    expect(
      session.modeState,
      const SnippetModeState(
        inSnippetMode: true,
        hasPrevTabstop: true,
        hasNextTabstop: true,
        inSnippetChoice: false,
      ),
    );

    // Going back to the first group clears hasPrevTabstop again.
    expect(session.previous(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
    expect(session.modeState.hasPrevTabstop, isFalse);
    expect(session.modeState.hasNextTabstop, isTrue);

    expect(session.next(), isTrue);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 7, 1, 7)]);
    expect(session.isAtLastPlaceholder, isTrue);
    // Upstream `_updateState` calls `cancel()` here: the final tab stop is
    // never an in-snippet state and every context key is reset.
    expect(session.modeState, SnippetModeState.none);
    // The Dart session keeps its existing contract (upstream keeps the last
    // group active and the controller cancels): `next()` from the last group
    // finishes the session and returns false.
    expect(session.next(), isFalse);
    expect(session.isActive, isFalse);
    expect(session.modeState, SnippetModeState.none);
  });

  test('selections leaving the placeholder groups reset every context key', () {
    // upstream snippetController2.test.ts "insert, insert -> cursor moves out
    // (left/right)" and "(up/down)": `foo${1:bar}foo$0`, then a selection
    // outside the placeholder cancels snippet mode. Typing at the *start* of
    // the placeholder is still within (`snippets, typing at beginning`).
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'foo${1:bar}foo$0'),
    )..start();
    expect(controller.value, 'foobarfoo');
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);
    expect(session.modeState.inSnippetMode, isTrue);
    expect(session.modeState.hasPrevTabstop, isFalse);
    expect(session.modeState.hasNextTabstop, isTrue);

    // A collapsed caret inside the active placeholder range stays in snippet
    // mode (#68512).
    controller.setSelections(<Selection>[Selection(1, 5, 1, 5)]);
    expect(session.modeState.inSnippetMode, isTrue);

    // Inside the snippet text after the placeholder: not a placeholder range
    // (upstream sets a caret at (1,12) in its two-line model).
    controller.setSelections(<Selection>[Selection(1, 9, 1, 9)]);
    expect(session.isSelectionWithinPlaceholders(), isFalse);
    expect(session.modeState, SnippetModeState.none);

    // Before the placeholder: same.
    controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
    expect(session.isSelectionWithinPlaceholders(), isFalse);
    expect(session.modeState, SnippetModeState.none);

    // Reading the state is pure: moving back onto the placeholder makes the
    // session-derived keys true again. (A real controller cancels and
    // disposes the session at the first outside selection; see `modeState`.)
    controller.setSelections(<Selection>[Selection(1, 4, 1, 7)]);
    expect(session.modeState.inSnippetMode, isTrue);
  });

  test(
    'isSelectionWithinPlaceholders checks placeholder ranges like upstream',
    () {
      // upstream snippetSession.test.ts "snippets, selections and snippet
      // ranges": `${1:foo}farboo${2:bar}$0` -> `foofarboobar`, ranges
      // (1,1,1,4), (1,10,1,13) and the final tab stop at (1,13,1,13).
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession session = SnippetSession(
        controller: controller,
        snippet: SnippetParser.parse(r'${1:foo}farboo${2:bar}$0'),
      )..start();
      expect(controller.value, 'foofarboobar');
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
      expect(session.isSelectionWithinPlaceholders(), isTrue);

      // A collapsed caret inside the active range is still a contained range
      // (`Range.containsRange` uses inclusive positions, #68512).
      controller.setSelections(<Selection>[Selection(1, 2, 1, 2)]);
      expect(session.isSelectionWithinPlaceholders(), isTrue);

      // Inside the snippet but between placeholders (`farboo`): not within
      // (upstream sets a caret at (1,6) and gets false).
      controller.setSelections(<Selection>[Selection(1, 6, 1, 6)]);
      expect(session.isSelectionWithinPlaceholders(), isFalse);
      expect(session.modeState, SnippetModeState.none);

      // A selection that extends past its placeholder range is not contained.
      controller.setSelections(<Selection>[Selection(1, 1, 1, 5)]);
      expect(session.isSelectionWithinPlaceholders(), isFalse);

      // A selection in another (non-active) placeholder group is still within
      // the placeholders: upstream scans all non-final groups. The context keys
      // keep following the active group (`_placeholderGroupsIdx` is still 0).
      controller.setSelections(<Selection>[Selection(1, 10, 1, 13)]);
      expect(session.isSelectionWithinPlaceholders(), isTrue);
      expect(session.isAtFirstPlaceholder, isTrue);
      expect(session.modeState.inSnippetMode, isTrue);
      expect(session.modeState.hasPrevTabstop, isFalse);
      expect(session.modeState.hasNextTabstop, isTrue);

      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 10, 1, 13)]);
      expect(session.isSelectionWithinPlaceholders(), isTrue);
      expect(session.modeState.hasPrevTabstop, isTrue);
      expect(session.modeState.hasNextTabstop, isTrue);

      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 13, 1, 13)]);
      expect(session.isAtLastPlaceholder, isTrue);
      // The caret sits at the inclusive end of `${2:bar}`, so upstream's
      // `isSelectionWithinPlaceholders()` is still true here; the controller
      // cancels anyway because it checks `isAtLastPlaceholder` first
      // (`snippetController2.ts:248`).
      expect(session.isSelectionWithinPlaceholders(), isTrue);
      expect(session.modeState, SnippetModeState.none);
    },
  );

  test('the final tab stop alone never counts as within placeholders', () {
    // upstream snippetSession.test.ts "snippets, typing at final tabstop":
    // `farboo$0` starts on the final tab stop, reports
    // `isSelectionWithinPlaceholders() === false` before and after typing.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'farboo$0'),
    )..start();
    expect(controller.value, 'farboo');
    expect(controller.selections, <Selection>[Selection(1, 7, 1, 7)]);
    expect(session.hasPlaceholder, isTrue);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.isSelectionWithinPlaceholders(), isFalse);
    expect(session.modeState, SnippetModeState.none);

    _type(controller, 'XXX');
    expect(controller.value, 'farbooXXX');
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.isSelectionWithinPlaceholders(), isFalse);
    expect(session.modeState, SnippetModeState.none);

    // upstream snippetController2.test.ts "insert, insert plain text -> no
    // snippet mode": no placeholder means no snippet mode and no session.
    final MonacoEditorController plainController = MonacoEditorController(
      text: '',
    );
    addTearDown(plainController.dispose);
    final SnippetSession plain = SnippetSession(
      controller: plainController,
      snippet: SnippetParser.parse(r'foobar'),
    )..start();
    expect(plainController.value, 'foobar');
    expect(plain.hasPlaceholder, isFalse);
    expect(plain.isActive, isFalse);
    expect(plain.isSelectionWithinPlaceholders(), isFalse);
    expect(plain.modeState, SnippetModeState.none);
  });

  test('mirrored groups stay in snippet mode only while every occurrence is selected', () {
    // upstream snippetController2.test.ts "Cancelling snippet mode should
    // discard added cursors #68512 (soft cancel)" and "insert, insert ->
    // cursors collapse": a placeholder group with several occurrences needs
    // one selection per occurrence; collapsing or moving one out cancels.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1:abc}xx${1:abc}$0'),
    )..start();
    expect(controller.value, 'abcxxabc');
    expect(controller.selections, <Selection>[
      Selection(1, 1, 1, 4),
      Selection(1, 6, 1, 9),
    ]);
    expect(session.isSelectionWithinPlaceholders(), isTrue);
    expect(
      session.modeState,
      const SnippetModeState(
        inSnippetMode: true,
        hasPrevTabstop: false,
        hasNextTabstop: true,
        inSnippetChoice: false,
      ),
    );

    // Collapsed carets inside both ranges are still within (#68512).
    controller.setSelections(<Selection>[
      Selection(1, 2, 1, 2),
      Selection(1, 7, 1, 7),
    ]);
    expect(session.isSelectionWithinPlaceholders(), isTrue);
    expect(session.modeState.inSnippetMode, isTrue);

    // Falling back to one selection for two placeholder ranges cancels.
    controller.setSelections(<Selection>[Selection(1, 2, 1, 2)]);
    expect(session.isSelectionWithinPlaceholders(), isFalse);
    expect(session.modeState, SnippetModeState.none);

    // Same count, but the second caret is in the `xx` gap between the
    // occurrences, so it is outside every placeholder range.
    controller.setSelections(<Selection>[
      Selection(1, 2, 1, 2),
      Selection(1, 5, 1, 5),
    ]);
    expect(session.isSelectionWithinPlaceholders(), isFalse);
    expect(session.modeState, SnippetModeState.none);

    // A selection that extends past the placeholder range is not contained.
    controller.setSelections(<Selection>[
      Selection(1, 1, 1, 5),
      Selection(1, 6, 1, 9),
    ]);
    expect(session.isSelectionWithinPlaceholders(), isFalse);
    expect(session.modeState, SnippetModeState.none);

    // The full mirror selection is back within; next moves to the final tab
    // stop, which ends snippet mode.
    controller.setSelections(<Selection>[
      Selection(1, 1, 1, 4),
      Selection(1, 6, 1, 9),
    ]);
    expect(session.isSelectionWithinPlaceholders(), isTrue);
    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 9, 1, 9)]);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.modeState, SnippetModeState.none);
  });

  test('a choice tab stop sets the inSnippetChoice context key', () {
    // upstream `_handleChoice` (`snippetController2.ts:261-288`): the
    // `inSnippetChoice` key is true while `SnippetSession.activeChoice` exists
    // (the active group's first placeholder is a choice) and reset otherwise.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(r'${1|a,b|}$0'),
    )..start();
    expect(controller.value, 'a');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 2)]);
    expect(session.activeChoices, <String>['a', 'b']);
    expect(
      session.modeState,
      const SnippetModeState(
        inSnippetMode: true,
        hasPrevTabstop: false,
        hasNextTabstop: true,
        inSnippetChoice: true,
      ),
    );

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 2)]);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.modeState, SnippetModeState.none);
  });

  test('nested snippet without a final placeholder keeps outer last-placeholder semantics (#27898)', () {
    // upstream snippetController2.test.ts "Nested snippets without final
    // placeholder jumps to next outer placeholder, #27898": inserting
    // `for(const ${1:element} of ${2:array}) {$0}` then a plain `document`
    // keeps (true,true,true); the next tab reaches the outer `$0` and cancels.
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: SnippetParser.parse(
        r'for(const ${1:element} of ${2:array}) {$0}',
      ),
    )..start();
    expect(controller.value, 'for(const element of array) {}');
    expect(controller.selections, <Selection>[Selection(1, 11, 1, 18)]);
    expect(session.modeState.inSnippetMode, isTrue);
    expect(session.modeState.hasPrevTabstop, isFalse);
    expect(session.modeState.hasNextTabstop, isTrue);

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 22, 1, 27)]);
    expect(session.modeState.hasPrevTabstop, isTrue);
    expect(session.modeState.hasNextTabstop, isTrue);

    // Plain text (trivial) nested insertion: no merge, caret at its end, still
    // inside the active `${2:array}` placeholder range.
    expect(session.merge('document'), isTrue);
    expect(controller.value, 'for(const element of document) {}');
    expect(controller.selections, <Selection>[Selection(1, 30, 1, 30)]);
    expect(session.isSelectionWithinPlaceholders(), isTrue);
    expect(
      session.modeState,
      const SnippetModeState(
        inSnippetMode: true,
        hasPrevTabstop: true,
        hasNextTabstop: true,
        inSnippetChoice: false,
      ),
    );

    expect(session.next(), isTrue);
    expect(controller.selections, <Selection>[Selection(1, 33, 1, 33)]);
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.modeState, SnippetModeState.none);
  });

  test(
    'modeState is a pure getter and is all-false before start and after finish',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession session = SnippetSession(
        controller: controller,
        snippet: SnippetParser.parse(r'a${1:b}c$0'),
      );
      expect(session.modeState, SnippetModeState.none);
      expect(session.isSelectionWithinPlaceholders(), isFalse);
      // Before `start()` the parsed snippet describes the placeholders; the
      // context keys themselves are still all false.
      expect(session.hasPlaceholder, isTrue);

      session.start();
      expect(controller.value, 'abc');
      expect(session.modeState.inSnippetMode, isTrue);
      expect(session.modeState, session.modeState);
      expect(session.isActive, isTrue);

      // The getter observes the current selection immediately but does not
      // dispose the session itself (the controller cancels).
      controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
      expect(session.modeState, SnippetModeState.none);
      expect(session.isActive, isTrue);
      controller.setSelections(<Selection>[Selection(1, 2, 1, 3)]);
      expect(session.modeState.inSnippetMode, isTrue);

      session.finish();
      expect(session.isActive, isFalse);
      expect(session.hasPlaceholder, isFalse);
      expect(session.isSelectionWithinPlaceholders(), isFalse);
      expect(session.modeState, SnippetModeState.none);
      session.dispose(); // idempotent after finish
      expect(session.modeState, SnippetModeState.none);
    },
  );

  test(
    'applyEdits sessions expose the same mode state for their merged snippet',
    () {
      // upstream `SnippetSession.createEditsAndSnippetsFromEdits` returns one
      // `OneSnippet` for all edited ranges (`snippetSession.ts:673-679`), so
      // `_updateState` runs against the merged placeholder groups. Two edits
      // `${2:B}$0` (offset 3) and `${1:A}$0` (offset 1) give `aAbcBd` with
      // ranges (1,2,1,3), (1,5,1,6) and two final tab stops at (1,3) and
      // (1,6).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcd',
      );
      addTearDown(controller.dispose);
      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(range: Range(1, 4, 1, 4), template: r'${2:B}$0'),
          SnippetEdit(range: Range(1, 2, 1, 2), template: r'${1:A}$0'),
        ],
      );
      expect(session, isNotNull);
      expect(controller.value, 'aAbcBd');
      expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);
      expect(session!.hasPlaceholder, isTrue);
      expect(
        session.modeState,
        const SnippetModeState(
          inSnippetMode: true,
          hasPrevTabstop: false,
          hasNextTabstop: true,
          inSnippetChoice: false,
        ),
      );

      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 5, 1, 6)]);
      expect(session.modeState.hasPrevTabstop, isTrue);
      expect(session.modeState.hasNextTabstop, isTrue);

      expect(session.next(), isTrue);
      expect(session.isAtLastPlaceholder, isTrue);
      expect(controller.selections, <Selection>[
        Selection(1, 3, 1, 3),
        Selection(1, 6, 1, 6),
      ]);
      expect(session.isSelectionWithinPlaceholders(), isFalse);
      expect(session.modeState, SnippetModeState.none);
    },
  );

  // -------------------------------------------------------------------------
  // Direct pre-parsed `SnippetSession` replay and multi-cursor fresh insert.
  // -------------------------------------------------------------------------

  group('direct SnippetSession from a pre-parsed snippet', () {
    test(
      'start() replay keeps each occurrence resolver answer, not the last '
      'name value',
      () {
        // `SnippetParser.parse` resolves an occurrence-aware resolver once per
        // `Variable` marker (upstream `VariableResolver.resolve(variable)`,
        // `snippetVariables.ts:79-159`). The multiline `$SELECTION` indentation
        // adjustment reads the occurrence's template indentation, so two
        // occurrences of one name can resolve differently. A direct
        // `SnippetSession(snippet: parsed)` re-runs `adjustWhitespace` on the
        // retained unresolved tree (`snippetSession.ts:554-575`); the replay
        // must keep both original answers. Name-keyed replay would use the
        // last answer (`second`) for both.
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);
        final _OccurrenceSequenceResolver resolver =
            _OccurrenceSequenceResolver(<String>['first', 'second']);
        final Snippet parsed = SnippetParser.parse(
          r'$V/$V',
          resolver: resolver,
        );
        expect(parsed.text, 'first/second');

        final SnippetSession session = SnippetSession(
          controller: controller,
          snippet: parsed,
        )..start();
        expect(controller.value, 'first/second');
        expect(session.isActive, isFalse); // no placeholder
      },
    );

    test(
      'a pre-parsed snippet at multiple cursors is inserted at every cursor '
      'and keeps the primary selection first',
      () {
        // Upstream `createEditsAndSnippetsFromSelections` creates one
        // `OneSnippet` per selection and keeps the caller order
        // (`indexedSelections`' `idx`, `snippetSession.ts:540-545`); the port's
        // merged snippet adds occurrences in caller-selection order.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a\nb',
        );
        addTearDown(controller.dispose);
        // The primary cursor is on the later line, so caller order and
        // document order differ.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 2)),
          Selection.collapsed(const Position(1, 2)),
        ]);
        final Snippet parsed = SnippetParser.parse(r'${1:x}-$0');
        final SnippetSession session = SnippetSession(
          controller: controller,
          snippet: parsed,
        )..start();
        expect(controller.value, 'ax-\nbx-');
        expect(controller.selections, <Selection>[
          Selection(2, 2, 2, 3),
          Selection(1, 2, 1, 3),
        ]);
        expect(session.activePlaceholderCount, 2);

        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection(2, 4, 2, 4),
          Selection(1, 4, 1, 4),
        ]);
        expect(session.isAtLastPlaceholder, isTrue);
      },
    );

    test(
      'adjustWhitespace: false still normalizes line endings to the model EOL',
      () {
        // Upstream `SnippetSession.adjustWhitespace` is always called: the
        // `adjustWhitespace` option only feeds `adjustIndentation`
        // (`snippetSession.ts:427-478,561-565,700-705`). Even with
        // `adjustWhitespace: false`, each text marker is split and rejoined
        // with `model.getEOL()`. The model below detects CRLF from its text.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a\r\nb',
        );
        addTearDown(controller.dispose);
        expect(controller.model.getEOL(), '\r\n');
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        final SnippetSession session = SnippetSession(
          controller: controller,
          snippet: SnippetParser.parse('x\ny\$0'),
          adjustWhitespace: false,
        )..start();
        expect(controller.value, 'ax\r\ny\r\nb');
        expect(session.isAtLastPlaceholder, isTrue); // only the final tab stop
      },
    );
  });

  group('multi-cursor fresh insertion (createEditsAndSnippetsFromSelections)', () {
    test(
      'controller.insertSnippet inserts at every cursor (upstream "insert, '
      'insert -> abort")',
      () {
        // `snippetController2.test.ts:75-88`: model `if\n    $state\nfi`,
        // cursors (1,1) and (2,5), insert `foo${1:bar}foo$0` ->
        // `foobarfooif` / `    foobarfoo$state`, both `bar` occurrences
        // selected, then cancel keeps those selections.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'if\n    \$state\nfi',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
          Selection.collapsed(const Position(2, 5)),
        ]);
        final SnippetSession session = controller.insertSnippet(
          r'foo${1:bar}foo$0',
        );
        expect(controller.value, 'foobarfooif\n    foobarfoo\$state\nfi');
        expect(controller.selections, <Selection>[
          Selection(1, 4, 1, 7),
          Selection(2, 8, 2, 11),
        ]);
        expect(session.modeState.inSnippetMode, isTrue);
        expect(controller.activeSnippetSession, same(session));

        session.finish();
        expect(session.isActive, isFalse);
        expect(controller.selections, <Selection>[
          Selection(1, 4, 1, 7),
          Selection(2, 8, 2, 11),
        ]);
      },
    );

    test(
      'controller.insertSnippet walks tab stops at every cursor (upstream '
      '"insert, insert -> tab, tab, done")',
      () {
        // `snippetController2.test.ts:90-104`: `${1:one}${2:two}$0` at
        // (1,1) and (2,5) selects `one` at both cursors, then `two` at both,
        // then the two final tab stops.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'if\n    \$state\nfi',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
          Selection.collapsed(const Position(2, 5)),
        ]);
        final SnippetSession session = controller.insertSnippet(
          r'${1:one}${2:two}$0',
        );
        expect(controller.value, 'onetwoif\n    onetwo\$state\nfi');
        expect(controller.selections, <Selection>[
          Selection(1, 1, 1, 4),
          Selection(2, 5, 2, 8),
        ]);
        expect(session.modeState.inSnippetMode, isTrue);

        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection(1, 4, 1, 7),
          Selection(2, 8, 2, 11),
        ]);
        expect(session.activePlaceholderCount, 2);

        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 7)),
          Selection.collapsed(const Position(2, 11)),
        ]);
        expect(session.isAtLastPlaceholder, isTrue);
        expect(session.modeState, SnippetModeState.none);
      },
    );

    test(
      'fromSource derives \$CURSOR_NUMBER per selection through the built-in '
      'resolver',
      () {
        // Upstream `createEditsAndSnippetsFromSelections` builds a composite
        // resolver per selection with `idx` (`snippetSession.ts:554-575`);
        // with no host resolver supplied, `fromSource` derives the editor
        // state built-ins for each selection instead of sharing the primary's
        // resolver.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'aa\nbb\ncc',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 3)),
          Selection.collapsed(const Position(2, 3)),
          Selection.collapsed(const Position(3, 3)),
        ]);
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: r':$CURSOR_NUMBER',
        )..start();
        expect(controller.value, 'aa:1\nbb:2\ncc:3');
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 5)),
          Selection.collapsed(const Position(2, 5)),
          Selection.collapsed(const Position(3, 5)),
        ]);
        expect(session.isActive, isFalse);
      },
    );

    test(
      'fromSource resolves the multiline \$SELECTION indentation per selection '
      '(upstream #31124 with two cursors)',
      () {
        // Upstream `snippetSession.test.ts:717-727` for one cursor: a
        // selected block `\t-one\n\t-two` inside the adjusted template
        // `<div>\n\t$TM_SELECTED_TEXT\n</div>$0` yields
        // `\t<div>\n\t\t\t-one\n\t\t-two\n\t</div>`. With two cursors,
        // `createEditsAndSnippetsFromSelections` parses/adjusts/resolves each
        // selection with its own `SelectionBasedVariableResolver`
        // (`snippetSession.ts:554-575`; `snippetVariables.ts:107-137`): both
        // blocks keep their own indentation and unmatched template tab.
        final MonacoEditorController controller = _tabController(
          'start\n\t\t-one\n\t-two\nmid\n\t\t-three\n\t-four\nend',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection(2, 2, 3, 7),
          Selection(5, 2, 6, 7),
        ]);
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: '<div>\n\t\$SELECTION\n</div>\$0',
        );
        session.start();
        expect(
          controller.value,
          'start\n\t<div>\n\t\t\t-one\n\t\t-two\n\t</div>\nmid\n'
          '\t<div>\n\t\t\t-three\n\t\t-four\n\t</div>\nend',
        );
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(5, 8)),
          Selection.collapsed(const Position(10, 8)),
        ]);
        expect(session.isAtLastPlaceholder, isTrue);
      },
    );

    test(
      'fromSource resolverFactory also drives a single-selection insertion',
      () {
        // The same per-selection seam applies to the one-cursor case: the
        // context is caller order 0 of a batch of 1
        // (`createEditsAndSnippetsFromSelections`, `snippetSession.ts:554-575`).
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        final List<int> indices = <int>[];
        final List<int> counts = <int>[];
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: r'$X',
          resolverFactory: (SnippetVariableContext context) {
            indices.add(context.index);
            counts.add(context.count);
            return MapSnippetVariableResolver(<String, String>{
              'X': 'i${context.index}',
            });
          },
        )..start();
        expect(controller.value, 'ai0');
        expect(indices, <int>[0]);
        expect(counts, <int>[1]);
        expect(session.isActive, isFalse);
      },
    );

    test(
      'fromSource calls resolverFactory once per selection with its caller '
      'index, batch count and selection',
      () {
        // Upstream builds one `CompositeSnippetVariableResolver` per selection
        // with `idx` and `indexedSelections.length`
        // (`snippetSession.ts:554-575`); this is the fresh-insertion
        // counterpart of the `merge` per-selection factory.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a\nb',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 2)),
        ]);
        final List<int> indices = <int>[];
        final List<int> counts = <int>[];
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: r'$X',
          resolverFactory: (SnippetVariableContext context) {
            indices.add(context.index);
            counts.add(context.count);
            return MapSnippetVariableResolver(<String, String>{
              'X': 'i${context.index}',
            });
          },
        )..start();
        expect(controller.value, 'ai0\nbi1');
        expect(indices, <int>[0, 1]);
        expect(counts, <int>[2, 2]);
        expect(session.isActive, isFalse);
      },
    );

    test(
      'a secondary selection with different leading whitespace is '
      'indentation-adjusted when adjustWhitespace is false',
      () {
        // Upstream `createEditsAndSnippetsFromSelections`
        // (`snippetSession.ts:516-518,561-563`): `adjustWhitespace || (idx >
        // 0 && firstLineFirstNonWhitespace !== getLineFirstNonWhitespaceColumn(
        // selection.positionLineNumber))`. Primary is on line 1 (`  a`, first
        // non-whitespace column 3), secondary on line 2 (`    b`, column 5):
        // the primary's fragment stays `x\n\ty`, the secondary's becomes
        // `x\n        y` (tabSize 4, insertSpaces) at its 4-space line.
        final MonacoEditorController controller = MonacoEditorController(
          text: '  a\n    b\n',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 4,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 4)),
          Selection.collapsed(const Position(2, 6)),
        ]);
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: 'x\n\ty\$0',
          adjustWhitespace: false,
        )..start();
        expect(controller.value, '  ax\n\ty\n    bx\n        y\n');
        expect(session.isAtLastPlaceholder, isTrue);
      },
    );

    test(
      'merge also applies the secondary-selection indentation rule with '
      'adjustWhitespace false',
      () {
        // `SnippetSession.merge` calls `createEditsAndSnippetsFromSelections`
        // (`snippetSession.ts:728-765` -> `:561-563`), so the same secondary
        // override applies to a nested template: primary caret on line 1
        // (`  a`, first non-whitespace column 3) keeps `x\n\ty` verbatim,
        // secondary on line 2 (`    b`, column 5) gets `x\n        y`.
        final MonacoEditorController controller = MonacoEditorController(
          text: '  a\n    b',
          options: MonacoEditorOptions(
            detectIndentation: false,
            tabSize: 4,
            insertSpaces: true,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 4)),
          Selection.collapsed(const Position(2, 6)),
        ]);
        final SnippetSession session = SnippetSession.fromSource(
          controller: controller,
          source: r'$1',
        )..start();
        expect(controller.value, '  a\n    b');
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 4)),
          Selection.collapsed(const Position(2, 6)),
        ]);
        expect(session.activePlaceholderCount, 2);

        expect(
          session.merge('x\n\ty\$0', adjustWhitespace: false),
          isTrue,
        );
        expect(controller.value, '  ax\n\ty\n    bx\n        y');
        // The nested `$0` is trivial: the selections end at the inserted text
        // (primary line 2 after `\ty`, secondary line 4 after `        y`).
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(2, 3)),
          Selection.collapsed(const Position(4, 10)),
        ]);
      },
    );
  });

  group('session APIs derive the controller built-ins without a host resolver', () {
    test('fromSource derives built-ins for a single selection', () {
      // Upstream's per-selection composite always mixes the built-in
      // `ModelBased`/`SelectionBased` resolvers (`snippetSession.ts:554-575`);
      // the language-layer `fromSource` therefore falls back to the
      // controller's built-ins when the host passes neither resolver nor
      // factory. Explicit `variables` still win over them.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a',
        documentUri: 'file:///work/lib/main.dart',
        workspaceFolder: '/work',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      final SnippetSession session = SnippetSession.fromSource(
        controller: controller,
        source: r' [$TM_FILENAME|$WORKSPACE_NAME|$CURSOR_NUMBER]',
      )..start();
      expect(controller.value, 'a [main.dart|work|1]');
      expect(session.isActive, isFalse);
    });

    test('applyEdits derives per-edit built-ins in caller order', () {
      // Upstream `createEditsAndSnippetsFromEdits` builds one composite per
      // edit (`snippetSession.ts:636-647`); with no host resolver/factory the
      // controller built-ins are derived per edit, including
      // `$CURSOR_INDEX/$CURSOR_NUMBER` by caller order and `$TM_SELECTED_TEXT`
      // from the edit's own range (`Selection.fromRange(range, LTR)`).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aa\nbb',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(
            range: Range(2, 1, 2, 3),
            template: r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_SELECTED_TEXT',
          ),
          SnippetEdit(
            range: Range(1, 1, 1, 3),
            template: r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_SELECTED_TEXT',
          ),
        ],
      );
      expect(session, isNotNull);
      expect(controller.value, '1/2/aa\n0/1/bb');
    });

    test('merge derives per-selection built-ins', () {
      // Upstream `merge` calls `createEditsAndSnippetsFromSelections`
      // (`snippetSession.ts:728-765`); with no host resolver/factory the
      // nested template gets the controller built-ins per selection.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession session = SnippetSession(
        controller: controller,
        snippet: SnippetParser.parse(r'a${1:x}b$0'),
      )..start();
      expect(session.merge(r'$CURSOR_NUMBER:$TM_LINE_NUMBER'), isTrue);
      expect(controller.value, 'a1:1b');
    });
  });
}

/// A fresh-insertion controller with tabs kept as tabs, like upstream #31124's
/// `insertSpaces: false`.
MonacoEditorController _tabController(String text) {
  return MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      detectIndentation: false,
      insertSpaces: false,
      tabSize: 4,
    ),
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


class _OccurrenceSequenceResolver
    implements SnippetVariableOccurrenceResolver {
  _OccurrenceSequenceResolver(this.answers);

  final List<String> answers;
  int _next = 0;

  @override
  String? resolveOccurrence(SnippetVariableInfo variable) =>
      _next < answers.length ? answers[_next++] : null;

  @override
  String? resolve(String name) => null;
}

class _SessionCountingResolver implements SnippetVariableResolver {
  _SessionCountingResolver(this.values);

  final Map<String, String> values;
  final List<String> calls = <String>[];

  @override
  String? resolve(String name) {
    calls.add(name);
    return values[name];
  }
}
