// Upstream-derived tests for the wave139 MON-F-54 residual: multiline
// `$SELECTION` / `$TM_SELECTED_TEXT` indentation adjustment
// (`src/vs/editor/contrib/snippet/browser/snippetVariables.ts:107-137`).
//
// Upstream reference (checkout bfbf12b35b9 = 1.148.0):
//   * `snippetVariables.ts:95-137` `SelectionBasedVariableResolver`: for a
//     multiline selection value, walk `variable.snippet` from the root to the
//     variable collecting the leading whitespace of the last line of every
//     preceding `Text` marker (`:119-131`), compute
//     `commonPrefixLength(varLeadingWhitespace, lineLeadingWhitespace)` and add
//     the unmatched suffix of the template whitespace to every newline that
//     does not start the first line of the value (`:132-136`).
//   * `snippetSession.test.ts:700-727` ("Snippet variable text isn't whitespace
//     normalised, #31124") is the oracle: `adjustWhitespace` runs *before*
//     `resolveVariables` (`snippetSession.ts:554-575`), so the resolver sees
//     the adjusted template indentation (the template's `\t` already has the
//     insertion line's `\t` prepended), not the raw template.
//   * `snippetVariables.ts:103-105` overtyped values use `info.multiline`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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

void main() {
  group('upstream #31124: multiline selection indentation', () {
    test(
      'a selected multiline block keeps its own indentation and gets the '
      'template tab added to each value line',
      () {
        // `snippetSession.test.ts:700-727`: model `\t\t-one\n\t\t-two`,
        // selection (2,2)-(3,7), template `<div>\n\t$TM_SELECTED_TEXT\n</div>$0`.
        final MonacoEditorController controller = _tabController(
          'start\n\t\t-one\n\t\t-two\nend',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[Selection(2, 2, 3, 7)]);

        controller.insertSnippet('<div>\n\t\$TM_SELECTED_TEXT\n</div>\$0');

        expect(
          controller.value,
          'start\n\t<div>\n\t\t\t-one\n\t\t\t-two\n\t</div>\nend',
        );
      },
    );

    test(
      'the second upstream case: a less-indented second line gets only the '
      'unmatched template indentation added',
      () {
        // `snippetSession.test.ts:717-727` second variant: selection value
        // `\t-one\n\t-two`; the template's adjusted `\t\t` vs the line's `\t`
        // leaves one extra tab for the second value line (2 tabs, not 3).
        final MonacoEditorController controller = _tabController(
          'start\n\t\t-one\n\t-two\nend',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[Selection(2, 2, 3, 7)]);

        controller.insertSnippet('<div>\n\t\$TM_SELECTED_TEXT\n</div>\$0');

        expect(
          controller.value,
          'start\n\t<div>\n\t\t\t-one\n\t\t-two\n\t</div>\nend',
        );
      },
    );

    test(
      'a single-line selection is not indentation-adjusted (only the '
      'template text is normalized)',
      () {
        final MonacoEditorController controller = _tabController(
          'start\nfoo bar\nend',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[Selection(2, 1, 2, 4)]);

        controller.insertSnippet('<div>\n\t\$SELECTION\n</div>');

        expect(
          controller.value,
          'start\n<div>\n\tfoo\n</div> bar\nend',
        );
      },
    );
  });

  group('overtyped multiline selection', () {
    test(
      'a captured multiline overtyped value is adjusted with the same '
      'algorithm when the resolver receives the explicit capturer',
      () {
        // Snapshot the pre-type selection `\t-one\n\t-two` from
        // `snippetVariables.ts:103-105` (`info.multiline`).
        final SnippetOvertypingCapturer capturer = SnippetOvertypingCapturer();
        capturer.onWillType(
          Document.create('start\n\t\t-one\n\t-two\nend'),
          <Selection>[Selection(2, 2, 3, 6)],
        );
        final SnippetOvertypedInfo? info = capturer.getLastOvertypedInfo(0);
        expect(info?.value, '\t-one\n\t-two');
        expect(info?.multiline, isTrue);

        // The editor state after typing `X` over the selection: caret at
        // (2,3) on `\tX`. The accept path's resolver selection is the
        // collapsed editor selection (as in the widget test).
        final MonacoEditorController controller = _tabController(
          'start\n\tX\nend',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
        ]);
        final SnippetVariableContext context = SnippetVariableContext(
          controller: controller,
          index: 0,
          count: 1,
          template: '',
          selection: controller.primarySelection,
        );
        final Snippet parsed = SnippetParser.parse(
          '<div>\n\t\$SELECTION\n</div>\$0',
          resolver: snippetVariableResolverForContext(
            context,
            overtypingCapturer: capturer,
          ),
          whitespaceAdjustment: const SnippetWhitespaceAdjustment(
            lineLeadingWhitespace: '\t',
            tabSize: 4,
            insertSpaces: false,
            eol: '\n',
          ),
        );
        // Adjusted template prefix `<div>\n\t\t` (line's `\t` + template `\t`)
        // gives 3 tabs before the first value line; the unmatched template tab
        // gives 2 tabs before the second; `</div>` is indented by the line.
        expect(
          parsed.text,
          '<div>\n\t\t\t-one\n\t\t-two\n\t</div>',
        );
      },
    );

    test(
      'the same overtyped value without an explicit capturer stays unresolved '
      '(manual/drop resolver semantics)',
      () {
        final SnippetOvertypingCapturer capturer = SnippetOvertypingCapturer();
        capturer.onWillType(
          Document.create('start\n\t\t-one\n\t-two\nend'),
          <Selection>[Selection(2, 2, 3, 6)],
        );
        final MonacoEditorController controller = _tabController(
          'start\n\tX\nend',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
        ]);
        final SnippetVariableContext context = SnippetVariableContext(
          controller: controller,
          index: 0,
          count: 1,
          template: '',
          selection: controller.primarySelection,
        );
        expect(
          snippetVariableResolverForContext(context).resolve('SELECTION'),
          isNull,
        );
      },
    );
  });
}
