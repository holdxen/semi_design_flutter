// Upstream-derived tests for `editor.action.insertSnippet` merging into an
// active snippet session and for the controller-level last-placeholder cancel.
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetController2.ts:132-228` `_doInsert`:
//     an existing session merges a string template (`this._session.merge(
//     template, opts)`, `:153-160`) instead of being replaced; array edits
//     cancel it first (`:148-151`); `_updateState` (`:230-261`) runs after
//     the insertion and cancels a placeholder-less/at-final-stop session;
//   * `contrib/snippet/browser/snippetSession.ts:728-765` `merge` (nested
//     indices, renumbering, mirrors) and `:215-217` `isAtLastPlaceholder`;
//   * `snippetController2.ts:296-315` `cancel`; `:242-251` `_updateState`
//     cancel conditions; `:348-368` Tab/Shift+Tab preconditions.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('insertSnippet merges a nested template into the active session', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);

    final SnippetSession first = controller.insertSnippet(r'(${1:x})');
    expect(controller.value, '(x)');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);
    expect(first.modeState.inSnippetMode, isTrue);
    expect(controller.activeSnippetSession, same(first));

    // Upstream "merge preserves mirrors in the nested snippet": `(${1:x})`
    // then merge `${1:y}-${1}` gives `(y-y)` and two selections; the session
    // object is kept (not disposed and replaced).
    final SnippetSession merged = controller.insertSnippet(r'${1:y}-${1}');
    expect(merged, same(first));
    expect(controller.value, '(y-y)');
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 3),
      Selection(1, 4, 1, 5),
    ]);
    expect(merged.activeStopIndex, 1);
    expect(merged.activePlaceholderCount, 2);
    expect(merged.modeState.inSnippetMode, isTrue);
    expect(controller.activeSnippetSession, same(merged));

    // The nested final tab stop is an intermediate group; the outer final $0
    // stays last, so Tab reaches it and cancels snippet mode.
    expect(controller.executeCommand('tab'), isTrue);
    expect(controller.selections, <Selection>[
      Selection.collapsed(const Position(1, 5)),
    ]);
    expect(merged.modeState.inSnippetMode, isTrue);
    expect(controller.activeSnippetSession, same(merged));

    expect(controller.executeCommand('tab'), isTrue);
    expect(controller.selections, <Selection>[
      Selection.collapsed(const Position(1, 6)),
    ]);
    expect(merged.modeState.inSnippetMode, isFalse);
    expect(merged.isActive, isFalse);
    expect(controller.activeSnippetSession, isNull);
  });

  test('insertSnippet merge resolves variables for the nested template', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);

    final SnippetSession first = controller.insertSnippet(r'(${1:x})');
    final SnippetSession merged = controller.insertSnippet(
      r'${1:$V}-$1',
      variables: <String, String>{'V': 'v'},
    );
    expect(merged, same(first));
    expect(controller.value, '(v-v)');
    expect(controller.selections, <Selection>[
      Selection(1, 2, 1, 3),
      Selection(1, 4, 1, 5),
    ]);
  });

  test('insertSnippet starts a new session after the previous one reached its '
      'final tab stop (last-placeholder cancel)', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);

    final SnippetSession first = controller.insertSnippet(r'${1:one}$0');
    expect(controller.value, 'one');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
    expect(first.modeState.inSnippetMode, isTrue);

    // Tab arrives at the final $0: upstream `_updateState` cancels snippet
    // mode, so the controller disposes/clears the session.
    expect(controller.executeCommand('tab'), isTrue);
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 4)),
    );
    expect(first.isActive, isFalse);
    expect(controller.activeSnippetSession, isNull);

    // A later insertSnippet is a fresh session, not a merge into `first`.
    final SnippetSession second = controller.insertSnippet(r'${1:two}$0');
    expect(second, isNot(same(first)));
    expect(controller.value, 'onetwo');
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);
    expect(second.modeState.inSnippetMode, isTrue);
    expect(controller.activeSnippetSession, same(second));
  });

  test('insertSnippet does not merge a session whose selection left the '
      'placeholders (modeState is false)', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);

    final SnippetSession first = controller.insertSnippet(r'(${1:x})$0');
    expect(controller.value, '(x)abcdef');
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);
    expect(first.modeState.inSnippetMode, isTrue);

    // Move the cursor out of the placeholder without a key event: upstream
    // `_updateState` on selection change cancels snippet mode
    // (`snippetController2.ts:227,248-251`).
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 10)),
    ]);
    expect(first.modeState.inSnippetMode, isFalse);

    final SnippetSession second = controller.insertSnippet(r'${1:n}$0');
    expect(second, isNot(same(first)));
    expect(first.isActive, isFalse);
    // The new snippet is inserted at the caret, not merged into the old
    // placeholder: value would be `(n)abcdef` if it had merged.
    expect(controller.value, '(x)abcdefn');
    expect(controller.selections, <Selection>[Selection(1, 10, 1, 11)]);
    expect(second.modeState.inSnippetMode, isTrue);
  });

  test(
    'tab after the selection left the placeholders cancels the stale session '
    'and indents instead of re-entering snippet mode',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(r'${1:one}$0');
      expect(controller.value, 'oneabcdef');
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
      expect(session.modeState.inSnippetMode, isTrue);

      // Column 8 is outside the placeholder `one` (columns 1-4).
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 8)),
      ]);
      expect(session.modeState.inSnippetMode, isFalse);

      expect(controller.executeCommand('tab'), isTrue);
      // `_insertTab` disposes the stale session and runs normal indentation:
      // caret column 8 (offset 7) is one space away from the next 4-column
      // tab stop.
      expect(controller.value, 'oneabcd ef');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 9)),
      );
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    },
  );

  test('a placeholder-less insertSnippet leaves no active session', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);

    final SnippetSession plain = controller.insertSnippet('abc');
    expect(controller.value, 'abc');
    expect(plain.isActive, isFalse);
    expect(plain.modeState.inSnippetMode, isFalse);
    expect(controller.activeSnippetSession, isNull);

    // The next insert starts fresh at the caret.
    final SnippetSession snippet = controller.insertSnippet(r'${1:x}$0');
    expect(controller.value, 'abcx');
    expect(controller.selections, <Selection>[Selection(1, 4, 1, 5)]);
    expect(snippet.modeState.inSnippetMode, isTrue);
    expect(controller.activeSnippetSession, same(snippet));
  });

  test(
    'editor.action.insertSnippet command merges into the active session',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'(${1:x})'},
        ),
        isTrue,
      );
      expect(controller.value, '(x)');
      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{
            'snippet': r'${1:$V}-$1',
            'variables': <String, String>{'V': 'v'},
          },
        ),
        isTrue,
      );
      expect(controller.value, '(v-v)');
      expect(controller.selections, <Selection>[
        Selection(1, 2, 1, 3),
        Selection(1, 4, 1, 5),
      ]);
      expect(controller.activeSnippetSession, isNotNull);
    },
  );
}
