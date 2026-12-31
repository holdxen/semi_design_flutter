// `reachedMaxCursorCount` — the port's seam for upstream's cursor-limit
// warning prompt (wave189, MON-F-42 `multiCursorLimit` residual).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:122-128` — `Cursor.setStates`
//     slices the incoming state array to its first `multiCursorLimit`
//     entries and sets `reachedMaxCursorCount = true` exactly when that
//     slice ran; the flag travels out on `:138`.
//   * `src/vs/editor/common/cursor/cursor.ts:411-433` —
//     `_emitStateChangedIfNecessary` returns false when the state did not
//     change (`:413-416`) and only emits `CursorStateChangedEvent` when a
//     cursor state differs (`:424-431`), carrying `reachedMaxCursorCount`
//     with it: a truncation that leaves the set identical produces no
//     event and no prompt.
//   * `src/vs/editor/common/viewModelEventDispatcher.ts:397-406` —
//     `CursorStateChangedEvent.reachedMaxCursorCount`.
//   * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:1813-1837`
//     — the widget's reaction: the warning notification "The number of
//     cursors has been limited to {0}. Consider using {1} …" with the
//     *Find and Replace* and *Increase Multi Cursor Limit* actions.
//   * `src/vs/editor/test/browser/widget/codeEditorWidget.test.ts:113-141`
//     — oracle: `multiCursorLimit: 1` plus one
//     `editor.setSelections([s1, s2])` call → exactly one prompt
//     (`prompts.length === 1`) with the editor left at the limited cursor
//     count.
//
// The port has no notification service on the controller layer, so the
// toast UI itself (message text, docs link, actions) is out of scope: this
// listener is the port's equivalent seam. It fires once per truncating
// cursor-set replacement — never without a truncation — carries the limit
// the message would report, and honours upstream's delivery gate (no state
// change → no event → no prompt).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

Selection sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

MonacoEditorController _controller(String text, {int? multiCursorLimit}) =>
    MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(
        extraOptions: multiCursorLimit == null
            ? const <String, Object?>{}
            : <String, Object?>{'multiCursorLimit': multiCursorLimit},
      ),
    );

/// Five lines, one caret per line — the fixture shared with
/// `multi_cursor_limit_test.dart`.
const String _fiveLines = 'aaaa\nbbbb\ncccc\ndddd\neeee';

void main() {
  group('reachedMaxCursorCount', () {
    test(
      'fires with the limit when a cursor set exceeds it '
      '(cursor.ts:122-128)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 3,
        );
        addTearDown(controller.dispose);
        final List<int> events = <int>[];
        controller.addReachedMaxCursorCountListener(events.add);

        controller.setSelections(<Selection>[
          caret(1, 1),
          caret(2, 1),
          caret(3, 1),
          caret(4, 1),
          caret(5, 1),
        ]);

        expect(events, <int>[3]);
        expect(controller.selections, <Selection>[
          caret(1, 1),
          caret(2, 1),
          caret(3, 1),
        ]);
      },
    );

    test('does not fire at or below the limit (cursor.ts:124)', () {
      final MonacoEditorController controller = _controller(
        _fiveLines,
        multiCursorLimit: 3,
      );
      addTearDown(controller.dispose);
      final List<int> events = <int>[];
      controller.addReachedMaxCursorCountListener(events.add);

      // Exactly at the limit: no slice ran, so no report.
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
      expect(events, isEmpty);

      // Below the limit.
      controller.setSelections(<Selection>[caret(1, 1), caret(2, 1)]);
      expect(events, isEmpty);
      expect(controller.selections, hasLength(2));
    });

    test('fires once per truncating cursor set (cursor.ts:127)', () {
      final MonacoEditorController controller = _controller(
        _fiveLines,
        multiCursorLimit: 3,
      );
      addTearDown(controller.dispose);
      final List<int> events = <int>[];
      controller.addReachedMaxCursorCountListener(events.add);

      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
        caret(5, 1),
      ]);
      // A second truncating replacement whose head differs from the current
      // state is a second upstream `setStates` → second event.
      controller.setSelections(<Selection>[
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
        caret(5, 1),
      ]);

      expect(events, <int>[3, 3]);
      expect(controller.selections, <Selection>[
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
    });

    test('fires on the live option update path (cursorCommon.ts:94)', () {
      final MonacoEditorController controller = _controller(_fiveLines);
      addTearDown(controller.dispose);
      final List<int> events = <int>[];
      controller.addReachedMaxCursorCountListener(events.add);

      // Default 10000: never a truncation.
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
      expect(events, isEmpty);

      // The snapshot is recreated with the new option value
      // (`cursorCommon.ts:94` `shouldRecreate`), so the NEXT cursor set is
      // judged against the new limit — and reports it.
      controller.options = MonacoEditorOptions(
        extraOptions: const <String, Object?>{'multiCursorLimit': 2},
      );
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
      expect(events, <int>[2]);
      expect(controller.selections, <Selection>[caret(1, 1), caret(2, 1)]);

      // Raising the limit above the set stops the reports again.
      controller.options = MonacoEditorOptions(
        extraOptions: const <String, Object?>{'multiCursorLimit': 5},
      );
      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
      expect(events, <int>[2]);
    });

    test(
      'codeEditorWidget.test.ts:113-141: one prompt at limit 1',
      () {
        final MonacoEditorController controller = _controller(
          'first\nsecond',
          multiCursorLimit: 1,
        );
        addTearDown(controller.dispose);
        final List<int> events = <int>[];
        controller.addReachedMaxCursorCountListener(events.add);

        controller.setSelections(<Selection>[
          sel(1, 2, 1, 2),
          sel(2, 2, 2, 2),
        ]);

        // The oracle's `prompts.length === 1`: exactly one report, carrying
        // the limit the message text prints ("… limited to 1 …").
        expect(events, <int>[1]);
        // The editor ends at the limited cursor count.
        expect(controller.selections, <Selection>[caret(1, 2)]);
      },
    );

    test(
      'insertCursorAbove that cuts growth fires with the limit '
      '(multicursor.ts:79-86)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 3,
        );
        addTearDown(controller.dispose);
        final List<int> events = <int>[];
        controller.addReachedMaxCursorCountListener(events.add);

        // Growth inside the limit: no cut, no report.
        controller.setSelections(<Selection>[caret(2, 1), caret(3, 1)]);
        expect(events, isEmpty);

        // Two targets, `room = 3 - 2 = 1`: upstream hands the whole array
        // (`cursorMoveCommands.ts:18-46`) to `setCursorStates`, which slices
        // it (`cursor.ts:124-127`); the port's head-room guard is that same
        // slice, so the report fires with the state change.
        controller.executeCommand('editor.action.insertCursorAbove');

        expect(events, <int>[3]);
        expect(controller.selections, hasLength(3));
      },
    );

    test(
      'insertCursorAbove at the limit stays silent (cursor.ts:411-433)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 2,
        );
        addTearDown(controller.dispose);
        final List<int> events = <int>[];
        controller.addReachedMaxCursorCountListener(events.add);

        controller.setSelections(<Selection>[caret(5, 1)]);
        controller.executeCommand('editor.action.insertCursorAbove');
        expect(controller.selections, <Selection>[caret(5, 1), caret(4, 1)]);
        // Growth to exactly the limit is not a cut.
        expect(events, isEmpty);

        // At the limit every target is dropped — upstream's slice returns
        // the existing states, `newState.equals(oldState)` short-circuits
        // (`cursor.ts:413-416`) and no `CursorStateChangedEvent` exists to
        // carry the flag, so no prompt is shown.
        controller.executeCommand('editor.action.insertCursorAbove');
        expect(controller.selections, <Selection>[caret(5, 1), caret(4, 1)]);
        expect(events, isEmpty);
      },
    );

    test(
      'a truncation that leaves the state unchanged stays silent '
      '(cursor.ts:413-416)',
      () {
        final MonacoEditorController controller = _controller(
          _fiveLines,
          multiCursorLimit: 2,
        );
        addTearDown(controller.dispose);
        final List<int> events = <int>[];
        controller.addReachedMaxCursorCountListener(events.add);

        controller.setSelections(<Selection>[caret(1, 1), caret(2, 1)]);
        expect(events, isEmpty);

        // The incoming head equals the current state: upstream slices to it
        // (`cursor.ts:124-127`), then emits nothing because the state did
        // not change (`cursor.ts:413-416`) — no event, no prompt.
        controller.setSelections(<Selection>[
          caret(1, 1),
          caret(2, 1),
          caret(3, 1),
        ]);

        expect(events, isEmpty);
        expect(controller.selections, <Selection>[caret(1, 1), caret(2, 1)]);
      },
    );

    test('listeners subscribe and unsubscribe (event surface)', () {
      final MonacoEditorController controller = _controller(
        _fiveLines,
        multiCursorLimit: 2,
      );
      addTearDown(controller.dispose);
      final List<int> first = <int>[];
      final List<int> second = <int>[];
      controller.addReachedMaxCursorCountListener(first.add);
      controller.addReachedMaxCursorCountListener(second.add);

      controller.setSelections(<Selection>[
        caret(1, 1),
        caret(2, 1),
        caret(3, 1),
      ]);
      expect(first, <int>[2]);
      expect(second, <int>[2]);

      controller.removeReachedMaxCursorCountListener(second.add);
      controller.setSelections(<Selection>[
        caret(2, 1),
        caret(3, 1),
        caret(4, 1),
      ]);
      expect(first, <int>[2, 2]);
      expect(second, <int>[2]);
    });
  });
}
