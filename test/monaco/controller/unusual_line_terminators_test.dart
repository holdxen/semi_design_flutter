// `contrib/unusualLineTerminators`: detection, prompt/auto/off, removal, undo
// and selection tracking.
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/base/common/strings.ts` — `UNUSUAL_LINE_TERMINATORS =
//     /[\u2028\u2029]/` (LINE SEPARATOR / PARAGRAPH SEPARATOR);
//     `containsUnusualLineTerminators`.
//   * `src/vs/editor/contrib/unusualLineTerminators/browser/
//     unusualLineTerminators.ts` — detector checks on creation, option change
//     and non-undo content changes; ignores `off`, skips read-only editors and
//     already-ignored models, removes immediately for `auto`, and otherwise
//     asks `IDialogService.confirm`, remembering "Ignore" per model.
//   * `src/vs/editor/common/model/textModel.ts` `removeUnusualLineTerminators`
//     — finds all matches and deletes them (`text: null`); since commit
//     `74bc00fd6c4` (#99166) the configured EOL is NOT substituted. The
//     original 2020 commit `344f5c0e674` did substitute EOL; this port follows
//     upstream HEAD and the tests assert deletion.
//
// UI gap: the controller has no built-in dialog. A host supplies an
// `UnusualLineTerminatorsConfirmationService` (equivalent to
// `IDialogService.confirm`) or listens to `onUnusualLineTerminatorsPrompt` /
// reads `unusualLineTerminatorsPrompt` and calls
// `confirmUnusualLineTerminators()` / `ignoreUnusualLineTerminators()`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/unusual_line_terminators.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

class _FakeConfirmationService
    implements UnusualLineTerminatorsConfirmationService {
  _FakeConfirmationService(this.result);

  final bool result;
  final List<UnusualLineTerminatorsPrompt> prompts =
      <UnusualLineTerminatorsPrompt>[];
  Completer<bool>? pending;

  @override
  Future<bool> confirm(UnusualLineTerminatorsPrompt prompt) {
    prompts.add(prompt);
    final Completer<bool>? completer = pending;
    if (completer != null) return completer.future;
    return Future<bool>.value(result);
  }
}

MonacoEditorController _controller({
  String text = '',
  MonacoUnusualLineTerminators mode = MonacoUnusualLineTerminators.prompt,
  bool readOnly = false,
  UnusualLineTerminatorsConfirmationService? service,
  void Function(UnusualLineTerminatorsPrompt prompt)? onPrompt,
  String? documentName,
  Document? model,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: model == null ? text : null,
    model: model,
    options: MonacoEditorOptions(
      readOnly: readOnly,
      unusualLineTerminators: mode,
    ),
    unusualLineTerminatorsConfirmationService: service,
    onUnusualLineTerminatorsPrompt: onPrompt,
    documentName: documentName,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  setUp(resetUnusualLineTerminatorsIgnoreStateForTesting);
  tearDown(resetUnusualLineTerminatorsIgnoreStateForTesting);

  group('detection', () {
    test(
      'the typed option defaults to prompt and round-trips upstream values',
      () {
        final MonacoEditorOptions defaults = MonacoEditorOptions();
        expect(
          defaults.unusualLineTerminators,
          MonacoUnusualLineTerminators.prompt,
        );
        expect(defaults.optionValue('unusualLineTerminators'), 'prompt');

        final MonacoEditorOptions auto = defaults.copyWith(
          unusualLineTerminators: MonacoUnusualLineTerminators.auto,
        );
        expect(auto.optionValue('unusualLineTerminators'), 'auto');
        expect(auto, isNot(defaults));

        final MonacoEditorOptions off = defaults.copyWith(
          unusualLineTerminators: MonacoUnusualLineTerminators.off,
        );
        expect(off.optionValue('unusualLineTerminators'), 'off');
        expect(
          off.copyWith(
            unusualLineTerminators: MonacoUnusualLineTerminators.prompt,
          ),
          defaults,
        );
      },
    );

    test('finds U+2028 and U+2029 with exact single-character ranges', () {
      final MonacoEditorController controller = _controller(
        text: 'a\u2028b\u2029c\nd',
        mode: MonacoUnusualLineTerminators.off,
      );

      expect(controller.hasUnusualLineTerminators, isTrue);
      final List<UnusualLineTerminatorMatch> matches =
          controller.unusualLineTerminatorMatches;
      expect(matches, hasLength(2));

      expect(matches[0].range.startLineNumber, 1);
      expect(matches[0].range.startColumn, 2);
      expect(matches[0].range.endLineNumber, 1);
      expect(matches[0].range.endColumn, 3);
      expect(matches[0].offset, 1);
      expect(matches[0].isLineSeparator, isTrue);
      expect(matches[0].isParagraphSeparator, isFalse);

      expect(matches[1].range.startLineNumber, 1);
      expect(matches[1].range.startColumn, 4);
      expect(matches[1].range.endColumn, 5);
      expect(matches[1].offset, 3);
      expect(matches[1].isParagraphSeparator, isTrue);
      expect(matches[1].isLineSeparator, isFalse);

      // LS/PS are not model line breaks (only CR/LF split lines).
      expect(controller.model.getLineCount(), 2);
    });

    test('matches the pure helper and handles U+2028 on later lines', () {
      final Document document = Document.create('ab\ncd\u2028ef\n\u2029');
      addTearDown(document.dispose);
      final List<UnusualLineTerminatorMatch> matches =
          findUnusualLineTerminators(document);
      expect(matches, hasLength(2));
      expect(matches[0].range.startLineNumber, 2);
      expect(matches[0].range.startColumn, 3);
      expect(matches[1].range.startLineNumber, 3);
      expect(matches[1].range.startColumn, 1);
      expect(documentContainsUnusualLineTerminators(document), isTrue);
    });

    test('does not flag other invisible or unusual characters', () {
      // U+2027 HYPHENATION POINT, U+0085 NEXT LINE, U+000B LINE TABULATION,
      // U+000C FORM FEED and a plain NBSP are not LS/PS.
      final MonacoEditorController controller = _controller(
        text: 'a\u2027b\u0085c\u000Bd\u000Ce\u00A0f',
        mode: MonacoUnusualLineTerminators.off,
      );
      expect(controller.hasUnusualLineTerminators, isFalse);
      expect(controller.unusualLineTerminatorMatches, isEmpty);
    });

    test('reports no markers for ordinary text and no undo entry', () async {
      final MonacoEditorController controller = _controller(
        text: 'hello\nworld',
        mode: MonacoUnusualLineTerminators.auto,
      );
      await controller.unusualLineTerminatorsSettled;

      expect(controller.hasUnusualLineTerminators, isFalse);
      expect(controller.unusualLineTerminatorMatches, isEmpty);
      expect(controller.removeUnusualLineTerminators(), isFalse);
      expect(controller.value, 'hello\nworld');
      expect(controller.canUndo, isFalse);
    });
  });

  group('off mode', () {
    test('never removes or prompts, even with a confirming service', () async {
      final _FakeConfirmationService service = _FakeConfirmationService(true);
      final MonacoEditorController controller = _controller(
        text: 'a\u2028b\u2029c',
        mode: MonacoUnusualLineTerminators.off,
        service: service,
      );
      await controller.unusualLineTerminatorsSettled;

      expect(service.prompts, isEmpty);
      expect(controller.unusualLineTerminatorsPrompt, isNull);
      expect(controller.value, 'a\u2028b\u2029c');
      expect(controller.hasUnusualLineTerminators, isTrue);
      expect(controller.canUndo, isFalse);
    });

    test('content changes and option toggles do not trigger removal in off '
        'mode', () async {
      final MonacoEditorController controller = _controller(
        text: 'abc',
        mode: MonacoUnusualLineTerminators.off,
        service: _FakeConfirmationService(true),
      );
      await controller.unusualLineTerminatorsSettled;

      controller.value = 'a\u2028bc';
      await controller.unusualLineTerminatorsSettled;
      expect(controller.value, 'a\u2028bc');

      // Turning the mode to auto re-checks the existing content.
      controller.options = controller.options.copyWith(
        unusualLineTerminators: MonacoUnusualLineTerminators.auto,
      );
      await controller.unusualLineTerminatorsSettled;
      expect(controller.value, 'abc');
    });

    test('an explicit remove call still works while the option is off', () {
      final MonacoEditorController controller = _controller(
        text: 'a\u2028b',
        mode: MonacoUnusualLineTerminators.off,
      );
      expect(controller.removeUnusualLineTerminators(), isTrue);
      expect(controller.value, 'ab');
      expect(controller.hasUnusualLineTerminators, isFalse);
    });
  });

  group('auto mode', () {
    test(
      'removes terminators on load and keeps ordinary EOLs and undo',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'a\u2028b\r\nc\u2029d',
          mode: MonacoUnusualLineTerminators.auto,
        );
        // The detector is scheduled like upstream's post-render contribution.
        expect(controller.hasUnusualLineTerminators, isTrue);
        await controller.unusualLineTerminatorsSettled;

        expect(controller.value, 'ab\r\ncd');
        expect(controller.model.getEOL(), '\r\n');
        expect(controller.hasUnusualLineTerminators, isFalse);
        expect(controller.canUndo, isTrue);

        controller.undo();
        expect(controller.value, 'a\u2028b\r\nc\u2029d');
        // Upstream skips the check on undo: the restored terminators stay.
        await controller.unusualLineTerminatorsSettled;
        expect(controller.value, 'a\u2028b\r\nc\u2029d');
        expect(controller.unusualLineTerminatorsPrompt, isNull);

        controller.redo();
        expect(controller.value, 'ab\r\ncd');
        await controller.unusualLineTerminatorsSettled;
        expect(controller.value, 'ab\r\ncd');
      },
    );

    test('removes terminators typed or pasted later', () async {
      final MonacoEditorController controller = _controller(
        text: 'ab',
        mode: MonacoUnusualLineTerminators.auto,
      );
      await controller.unusualLineTerminatorsSettled;
      controller.setSelections(<Selection>[caret(1, 3)]);

      expect(
        controller.applyTextInput(
          'a\u2028b',
          selectionAnchorOffset: 2,
          selectionExtentOffset: 2,
        ),
        isTrue,
      );
      expect(controller.hasUnusualLineTerminators, isTrue);
      await controller.unusualLineTerminatorsSettled;

      expect(controller.value, 'ab');
      // The caret that followed the removed separator now sits between a/b.
      expect(controller.primarySelection, caret(1, 2));
      expect(controller.canUndo, isTrue);
    });

    test(
      'removes every match, including multiple terminators on one line',
      () async {
        final MonacoEditorController controller = _controller(
          text: '\u2028a\u2028\u2028b\u2029',
          mode: MonacoUnusualLineTerminators.auto,
        );
        await controller.unusualLineTerminatorsSettled;
        expect(controller.value, 'ab');
        expect(controller.hasUnusualLineTerminators, isFalse);
      },
    );
  });

  group('prompt mode', () {
    test(
      'raises a prompt with upstream strings and document basename',
      () async {
        final _FakeConfirmationService service = _FakeConfirmationService(true);
        final MonacoEditorController controller = _controller(
          text: 'a\u2028b\u2029c',
          service: service,
          documentName: 'some/dir/notes.txt',
        );
        await controller.unusualLineTerminatorsSettled;

        expect(service.prompts, hasLength(1));
        final UnusualLineTerminatorsPrompt prompt = service.prompts.single;
        expect(prompt.title, 'Unusual Line Terminators');
        expect(prompt.message, 'Detected unusual line terminators');
        expect(prompt.documentName, 'notes.txt');
        expect(prompt.matchCount, 2);
        expect(prompt.primaryButton, 'Remove Unusual Line Terminators');
        expect(prompt.cancelButton, 'Ignore');
        expect(
          prompt.detail,
          contains(
            "The file 'notes.txt' contains one or more unusual line terminator "
            'characters, like Line Separator (LS) or Paragraph Separator (PS).',
          ),
        );
        expect(prompt.detail, contains('`editor.unusualLineTerminators`'));

        // Confirmed: every match is deleted.
        expect(controller.value, 'abc');
        expect(controller.unusualLineTerminatorsPrompt, isNull);
        expect(controller.canUndo, isTrue);
      },
    );

    test(
      'defaults the document name to Untitled when none was supplied',
      () async {
        final MonacoEditorController controller = _controller(text: 'a\u2028b');
        await controller.unusualLineTerminatorsSettled;
        final UnusualLineTerminatorsPrompt? prompt =
            controller.unusualLineTerminatorsPrompt;
        expect(prompt, isNotNull);
        expect(prompt!.documentName, 'Untitled');
        expect(prompt.matchCount, 1);
        expect(prompt.detail, contains("The file 'Untitled'"));
      },
    );

    test(
      'without a service the prompt stays pending until the host answers',
      () async {
        final List<UnusualLineTerminatorsPrompt> prompts =
            <UnusualLineTerminatorsPrompt>[];
        final MonacoEditorController controller = _controller(
          text: 'a\u2028b',
          onPrompt: prompts.add,
        );
        await controller.unusualLineTerminatorsSettled;

        expect(prompts, hasLength(1));
        expect(controller.unusualLineTerminatorsPrompt, isNotNull);
        expect(controller.value, 'a\u2028b');
        expect(controller.canUndo, isFalse);

        expect(await controller.confirmUnusualLineTerminators(), isTrue);
        expect(controller.value, 'ab');
        expect(controller.unusualLineTerminatorsPrompt, isNull);
        expect(controller.canUndo, isTrue);

        controller.undo();
        expect(controller.value, 'a\u2028b');
      },
    );

    test(
      'a pending prompt can be ignored and the model is remembered',
      () async {
        final List<UnusualLineTerminatorsPrompt> prompts =
            <UnusualLineTerminatorsPrompt>[];
        final MonacoEditorController controller = _controller(
          text: 'a\u2028b',
          onPrompt: prompts.add,
        );
        await controller.unusualLineTerminatorsSettled;
        expect(prompts, hasLength(1));

        controller.ignoreUnusualLineTerminators();
        expect(controller.unusualLineTerminatorsPrompt, isNull);
        expect(isUnusualLineTerminatorsIgnored(controller.model), isTrue);
        expect(controller.value, 'a\u2028b');
        expect(controller.canUndo, isFalse);

        controller.value = 'a\u2028b\u2029c';
        await controller.unusualLineTerminatorsSettled;
        expect(
          prompts,
          hasLength(1),
          reason: 'ignored model must not re-prompt',
        );
        expect(controller.value, 'a\u2028b\u2029c');
      },
    );

    test('a rejecting service records Ignore without editing', () async {
      final _FakeConfirmationService service = _FakeConfirmationService(false);
      final MonacoEditorController controller = _controller(
        text: 'a\u2028b',
        service: service,
      );
      await controller.unusualLineTerminatorsSettled;

      expect(service.prompts, hasLength(1));
      expect(controller.value, 'a\u2028b');
      expect(controller.unusualLineTerminatorsPrompt, isNull);
      expect(isUnusualLineTerminatorsIgnored(controller.model), isTrue);
      expect(controller.canUndo, isFalse);

      // Later edits on the ignored model are not prompted again.
      controller.value = 'a\u2028b\u2029c';
      await controller.unusualLineTerminatorsSettled;
      expect(service.prompts, hasLength(1));
      expect(controller.value, 'a\u2028b\u2029c');
    });

    test(
      'the ignore decision is per model and shared across controllers',
      () async {
        final Document document = Document.create('a\u2028b');
        addTearDown(document.dispose);
        final _FakeConfirmationService service = _FakeConfirmationService(
          false,
        );
        final MonacoEditorController first = _controller(
          model: document,
          service: service,
        );
        await first.unusualLineTerminatorsSettled;
        expect(service.prompts, hasLength(1));
        expect(isUnusualLineTerminatorsIgnored(document), isTrue);

        final _FakeConfirmationService secondService = _FakeConfirmationService(
          true,
        );
        final MonacoEditorController second = _controller(
          model: document,
          service: secondService,
        );
        await second.unusualLineTerminatorsSettled;
        expect(
          secondService.prompts,
          isEmpty,
          reason: 'ignoreUnusualLineTerminators is a model property upstream',
        );
        expect(second.value, 'a\u2028b');
      },
    );

    test('does not prompt again while a confirmation is in flight', () async {
      final _FakeConfirmationService service = _FakeConfirmationService(true)
        ..pending = Completer<bool>();
      final MonacoEditorController controller = _controller(
        text: 'a\u2028b',
        service: service,
      );
      await Future<void>.delayed(Duration.zero);
      expect(service.prompts, hasLength(1));

      // Editing while the dialog is open must not raise another prompt.
      controller.value = 'a\u2028b\u2029c';
      await Future<void>.delayed(Duration.zero);
      expect(service.prompts, hasLength(1));
      expect(controller.value, 'a\u2028b\u2029c');

      service.pending!.complete(true);
      await controller.unusualLineTerminatorsSettled;
      expect(controller.value, 'abc');
      expect(service.prompts, hasLength(1));
    });

    test('editing while a prompt is pending keeps a single prompt and removal '
        'covers the latest matches', () async {
      final List<UnusualLineTerminatorsPrompt> prompts =
          <UnusualLineTerminatorsPrompt>[];
      final MonacoEditorController controller = _controller(
        text: 'a\u2028b',
        onPrompt: prompts.add,
      );
      await controller.unusualLineTerminatorsSettled;
      expect(prompts, hasLength(1));
      expect(prompts.single.matchCount, 1);

      controller.value = 'a\u2028b\u2029c';
      await controller.unusualLineTerminatorsSettled;
      expect(prompts, hasLength(1), reason: 'pending prompt already covers it');
      expect(controller.unusualLineTerminatorsPrompt, isNotNull);

      expect(await controller.confirmUnusualLineTerminators(), isTrue);
      expect(controller.value, 'abc');
    });

    test(
      'switching prompt to auto while pending removes without waiting',
      () async {
        final List<UnusualLineTerminatorsPrompt> prompts =
            <UnusualLineTerminatorsPrompt>[];
        final MonacoEditorController controller = _controller(
          text: 'a\u2028b',
          onPrompt: prompts.add,
        );
        await controller.unusualLineTerminatorsSettled;
        expect(prompts, hasLength(1));

        controller.options = controller.options.copyWith(
          unusualLineTerminators: MonacoUnusualLineTerminators.auto,
        );
        await controller.unusualLineTerminatorsSettled;
        expect(controller.value, 'ab');
        expect(controller.unusualLineTerminatorsPrompt, isNull);
      },
    );

    test('a failing confirmation service does not remove text and exposes '
        'the prompt', () async {
      final _ThrowingConfirmationService service =
          _ThrowingConfirmationService();
      final List<UnusualLineTerminatorsPrompt> prompts =
          <UnusualLineTerminatorsPrompt>[];
      final MonacoEditorController controller = _controller(
        text: 'a\u2028b',
        service: service,
        onPrompt: prompts.add,
      );
      await controller.unusualLineTerminatorsSettled;

      expect(service.calls, 1);
      expect(controller.value, 'a\u2028b');
      expect(controller.unusualLineTerminatorsPrompt, isNotNull);
      expect(prompts, hasLength(1));
    });
  });

  group('read-only', () {
    test(
      'auto mode does not remove and never edits a read-only model',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'a\u2028b',
          mode: MonacoUnusualLineTerminators.auto,
          readOnly: true,
        );
        await controller.unusualLineTerminatorsSettled;

        expect(controller.value, 'a\u2028b');
        expect(controller.hasUnusualLineTerminators, isTrue);
        expect(controller.unusualLineTerminatorsPrompt, isNull);
        expect(controller.canUndo, isFalse);
        expect(controller.removeUnusualLineTerminators(), isFalse);
        expect(controller.value, 'a\u2028b');
      },
    );

    test(
      'prompt mode does not ask and content changes do not remove',
      () async {
        final _FakeConfirmationService service = _FakeConfirmationService(true);
        final MonacoEditorController controller = _controller(
          text: 'a\u2028b',
          readOnly: true,
          service: service,
        );
        await controller.unusualLineTerminatorsSettled;
        expect(service.prompts, isEmpty);
        expect(controller.unusualLineTerminatorsPrompt, isNull);

        controller.value = 'a\u2028b\u2029c';
        await controller.unusualLineTerminatorsSettled;
        expect(service.prompts, isEmpty);
        expect(controller.value, 'a\u2028b\u2029c');
        expect(isUnusualLineTerminatorsIgnored(controller.model), isFalse);
      },
    );
  });

  group('selection and undo tracking', () {
    test('a reversed selection is mapped through the deletions and restored '
        'on undo', () async {
      final List<UnusualLineTerminatorsPrompt> prompts =
          <UnusualLineTerminatorsPrompt>[];
      final MonacoEditorController controller = _controller(
        text: 'a\u2028bcd',
        onPrompt: prompts.add,
      );
      await controller.unusualLineTerminatorsSettled;
      expect(prompts, hasLength(1));

      // Select "bcd" backwards: anchor after 'd' (col 6), extent before 'b'
      // (col 3). 'a' is col 1, LS col 2.
      final List<Selection> before = <Selection>[sel(1, 6, 1, 3)];
      controller.setSelections(before);
      expect(controller.primarySelection, sel(1, 6, 1, 3));

      expect(await controller.confirmUnusualLineTerminators(), isTrue);
      expect(controller.value, 'abcd');
      expect(
        controller.primarySelection,
        sel(1, 5, 1, 2),
        reason: 'offsets shift left by one and the reversed direction stays',
      );
      final List<Selection> after = controller.selections;

      controller.undo();
      expect(controller.value, 'a\u2028bcd');
      expect(
        controller.primarySelection,
        before.single,
        reason: 'undo restores the pre-removal selection',
      );
      await controller.unusualLineTerminatorsSettled;
      expect(
        controller.value,
        'a\u2028bcd',
        reason: 'undo must not immediately re-run the detector',
      );

      controller.redo();
      expect(controller.value, 'abcd');
      expect(controller.selections, after);
      await controller.unusualLineTerminatorsSettled;
      expect(controller.value, 'abcd');
    });

    test('multiple selections: carets and ranges shift, a range covering LS '
        'collapses', () async {
      final MonacoEditorController controller = _controller(
        text: 'a\u2028bc\u2029d',
        mode: MonacoUnusualLineTerminators.off,
      );
      // Offsets: a=0, LS=1, b=2, c=3, PS=4, d=5. After removal: "abcd".
      controller.setSelections(<Selection>[
        caret(1, 3), // after LS, offset 2 -> 1
        sel(1, 6, 1, 7), // "d", offsets 5..6 -> 3..4
      ]);
      expect(controller.removeUnusualLineTerminators(), isTrue);
      expect(controller.value, 'abcd');
      expect(controller.selections, <Selection>[caret(1, 2), sel(1, 4, 1, 5)]);

      // A selection covering exactly the LS collapses after the deletion.
      final MonacoEditorController collapsed = _controller(
        text: 'a\u2028b',
        mode: MonacoUnusualLineTerminators.off,
      );
      collapsed.setSelections(<Selection>[sel(1, 2, 1, 3)]);
      expect(collapsed.removeUnusualLineTerminators(), isTrue);
      expect(collapsed.value, 'ab');
      expect(collapsed.selections, <Selection>[caret(1, 2)]);
    });

    test(
      'a caret before LS and one after LS both land between the neighbours',
      () async {
        final MonacoEditorController before = _controller(
          text: 'a\u2028b',
          mode: MonacoUnusualLineTerminators.off,
        );
        before.setSelections(<Selection>[caret(1, 2)]);
        expect(before.removeUnusualLineTerminators(), isTrue);
        expect(before.value, 'ab');
        expect(before.primarySelection, caret(1, 2));

        final MonacoEditorController after = _controller(
          text: 'a\u2028b',
          mode: MonacoUnusualLineTerminators.off,
        );
        after.setSelections(<Selection>[caret(1, 3)]);
        expect(after.removeUnusualLineTerminators(), isTrue);
        expect(after.value, 'ab');
        expect(after.primarySelection, caret(1, 2));
      },
    );

    test(
      'consecutive removals are separate undo steps from adjacent typing',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'ab',
          mode: MonacoUnusualLineTerminators.off,
        );
        // Type an unusual separator through the input API...
        controller.setSelections(<Selection>[caret(1, 3)]);
        controller.applyTextInput(
          'a\u2028b',
          selectionAnchorOffset: 2,
          selectionExtentOffset: 2,
        );
        expect(controller.hasUnusualLineTerminators, isTrue);
        // ...then explicitly remove it.
        expect(controller.removeUnusualLineTerminators(), isTrue);
        expect(controller.value, 'ab');

        controller.undo();
        expect(controller.value, 'a\u2028b');
        controller.undo();
        expect(controller.value, 'ab');
      },
    );
  });
}

class _ThrowingConfirmationService
    implements UnusualLineTerminatorsConfirmationService {
  int calls = 0;

  @override
  Future<bool> confirm(UnusualLineTerminatorsPrompt prompt) async {
    calls++;
    throw StateError('dialog failed');
  }
}
