// Smart-select state machine (`SmartSelectController.run` in
// `src/vs/editor/contrib/smartSelect/browser/smartSelect.ts`).
//
// The expected steps are derived from the upstream provider chain (verified
// verbatim against `smartSelect.test.ts` in
// `test/monaco/language/smart_select_provider_chain_test.dart`): the first
// call prepends the current selection to every range chain, later calls move
// through that stack (equal consecutive ranges are skipped), and a cursor move
// forgets the stack.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String mockJSWordPattern =
    r'''(-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\=\+\[\{\]\}\\\;\:\'\"\,\.\<\>\/\?\s]+)''';

const LanguageConfiguration mockJSLanguageConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[
    CharacterPair('(', ')'),
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
  ],
  wordPattern: mockJSWordPattern,
);

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  test(
    'expand grows from word to line to full document, shrink reverses it',
    () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar\nbaz',
      );
      controller.setSelections(<Selection>[caret(1, 2)]);

      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 1, 1, 4));
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 1, 1, 8));
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 1, 2, 4));
      // No further level: stays put.
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 1, 2, 4));

      await controller.smartSelect(expand: false);
      expect(controller.primarySelection, sel(1, 1, 1, 8));
      await controller.smartSelect(expand: false);
      expect(controller.primarySelection, sel(1, 1, 1, 4));
      await controller.smartSelect(expand: false);
      expect(controller.primarySelection, caret(1, 2));
      await controller.smartSelect(expand: false);
      expect(controller.primarySelection, caret(1, 2));
      controller.dispose();
    },
  );

  test('the command handler runs the same state machine', () async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    expect(
      controller.executeCommand('editor.action.smartSelect.expand'),
      isTrue,
    );
    await Future<void>.delayed(Duration.zero);
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    expect(
      controller.executeCommand('editor.action.smartSelect.shrink'),
      isTrue,
    );
    await Future<void>.delayed(Duration.zero);
    expect(controller.primarySelection, caret(1, 2));
    controller.dispose();
  });

  test(
    'the renamed id editor.action.smartSelect.grow is an alias of expand '
    '(smartSelect.ts:176)',
    () async {
      // `CommandsRegistry.registerCommandAlias('editor.action.smartSelect.grow',
      // 'editor.action.smartSelect.expand')`: the old command id invokes the
      // same grow state machine with the same precondition (read-only allowed).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      controller.setSelections(<Selection>[caret(1,2)]);
      expect(
        controller.isCommandRegistered('editor.action.smartSelect.grow'),
        isTrue,
      );
      expect(
        controller.executeCommand('editor.action.smartSelect.grow'),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.primarySelection, sel(1, 1, 1, 4));
      controller.dispose();

      // Read-only model: same precondition as expand (`allowReadOnly: true`).
      final MonacoEditorController readOnly = MonacoEditorController(
        text: 'foo bar',
        options: MonacoEditorOptions(readOnly: true),
      );
      readOnly.setSelections(<Selection>[caret(1,2)]);
      expect(
        readOnly.executeCommand('editor.action.smartSelect.grow'),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(readOnly.primarySelection, sel(1, 1, 1, 4));
      readOnly.dispose();
    },
  );

  test('expand walks the whole upstream chain (smartSelect.test.ts #1)', () async {
    // The chain for position (3,20) is the verbatim upstream expectation of
    // `getRangesToPosition #1` (see the provider-chain test file), plus the
    // current selection at index 0.
    final MonacoEditorController controller = MonacoEditorController(
      text: <String>[
        'function a(bar, foo){',
        '\tif (bar) {',
        '\t\treturn (bar + (2 * foo))',
        '\t}',
        '}',
      ].join('\n'),
      languageId: 'mockJSMode',
      languageConfigurations: LanguageConfigurationRegistry()
        ..register('mockJSMode', mockJSLanguageConfiguration),
    );
    controller.setSelections(<Selection>[caret(3, 20)]);

    // One step per entry; the provider chain contains the same range twice
    // ((2,1 -> 4,3)), which `mov` skips, so that entry is not a separate step.
    final List<(int, int, int, int)> steps = <(int, int, int, int)>[
      (3, 18, 3, 25),
      (3, 17, 3, 26),
      (3, 11, 3, 26),
      (3, 10, 3, 27),
      (3, 3, 3, 27),
      (3, 1, 3, 27),
      (2, 12, 4, 2),
      (2, 11, 4, 3),
      (2, 2, 4, 3),
      (2, 1, 4, 3),
      // (2,1 -> 4,3) appears twice in the chain: equal consecutive ranges are
      // skipped, so the next visible step is the outer block.
      (1, 22, 5, 1),
      (1, 21, 5, 2),
      (1, 1, 5, 2),
    ];
    for (final (int sl, int sc, int el, int ec) in steps) {
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(sl, sc, el, ec));
    }
    // Top of the chain: more expanding is a no-op.
    await controller.smartSelect(expand: true);
    expect(controller.primarySelection, sel(1, 1, 5, 2));

    for (int i = 0; i < steps.length; i++) {
      await controller.smartSelect(expand: false);
    }
    expect(controller.primarySelection, caret(3, 20));
    controller.dispose();
  });

  test('multi-cursor cursors expand and shrink independently', () async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar\nbaz qux',
    );
    controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);

    await controller.smartSelect(expand: true);
    expect(controller.selections, <Selection>[
      sel(1, 1, 1, 4),
      sel(2, 1, 2, 4),
    ]);
    await controller.smartSelect(expand: true);
    expect(controller.selections, <Selection>[
      sel(1, 1, 1, 8),
      sel(2, 1, 2, 8),
    ]);
    // A third step would make both cursors the whole document, and touching/
    // overlapping selections merge (`CursorCollection.setSelections`
    // normalisation), so the test stops while they still differ.

    await controller.smartSelect(expand: false);
    expect(controller.selections, <Selection>[
      sel(1, 1, 1, 4),
      sel(2, 1, 2, 4),
    ]);
    await controller.smartSelect(expand: false);
    expect(controller.selections, <Selection>[caret(1, 2), caret(2, 2)]);
    controller.dispose();
  });

  test('shrinking back restores the selection direction', () async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
    );
    // Reversed selection: the anchor is at (1,4), the active end at (1,1).
    controller.setSelections(<Selection>[sel(1, 4, 1, 1)]);

    // The reversed selection normalises to the word range, so `mov` skips the
    // equal entry on the way out (same rule as upstream).
    await controller.smartSelect(expand: true);
    expect(controller.primarySelection, sel(1, 1, 1, 8));
    await controller.smartSelect(expand: false);
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    await controller.smartSelect(expand: false);
    expect(controller.primarySelection, sel(1, 4, 1, 1));
    controller.dispose();
  });

  test('an unrelated selection change clears smart-select history', () async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    await controller.smartSelect(expand: true);
    await controller.smartSelect(expand: true);
    expect(controller.primarySelection, sel(1, 1, 1, 8));

    controller.setSelections(<Selection>[caret(1, 5)]);
    await controller.smartSelect(expand: false);
    expect(controller.primarySelection, caret(1, 5));
    // The stack was rebuilt from the new caret: creating it prepends the
    // selection, and shrinking from index 0 is a no-op.
    await controller.smartSelect(expand: true);
    expect(controller.primarySelection, sel(1, 5, 1, 8));
    controller.dispose();
  });

  test('shrink without a built stack is a no-op', () async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    // Upstream builds the stack first and then moves backwards; index 0 cannot
    // move, so the selection stays untouched.
    await controller.smartSelect(expand: false);
    expect(controller.primarySelection, caret(1, 2));
    await controller.smartSelect(expand: false);
    expect(controller.primarySelection, caret(1, 2));
    await controller.smartSelect(expand: true);
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    controller.dispose();
  });

  test(
    'an edit alone keeps the stack (upstream only listens to cursor moves)',
    () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      controller.setSelections(<Selection>[caret(1, 2)]);
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 1, 1, 4));

      // The caret does not move, so upstream's `onDidChangeCursorPosition`
      // listener does not fire and the stack survives the edit.
      controller.value = 'foo bar baz';
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 1, 1, 8));
      controller.dispose();
    },
  );

  test(
    'a host-attached selection-range provider drives expand/shrink',
    () async {
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ChainProvider(<Range>[Range(1, 2, 1, 6)]),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        selectionRangeService: service,
      );
      controller.setSelections(<Selection>[caret(1, 2)]);

      // Provider chain merged with the always-added word provider; the
      // provider's (1,2 -> 1,6) is the innermost, the document range outermost.
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 2, 1, 6));
      await controller.smartSelect(expand: true);
      expect(controller.primarySelection, sel(1, 1, 1, 8));
      await controller.smartSelect(expand: false);
      expect(controller.primarySelection, sel(1, 2, 1, 6));
      await controller.smartSelect(expand: false);
      expect(controller.primarySelection, caret(1, 2));
      controller.dispose();
    },
  );

  test(
    'the smartSelect option selects the leading/trailing whitespace step',
    () async {
      final MonacoEditorController withTrivia = MonacoEditorController(
        text: 'foo bar\nbaz',
      );
      final MonacoEditorController noTrivia = MonacoEditorController(
        text: 'foo bar\nbaz',
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{
            'smartSelect': <String, Object?>{
              'selectLeadingAndTrailingWhitespace': false,
              'selectSubwords': true,
            },
          },
        ),
      );
      for (final MonacoEditorController controller in <MonacoEditorController>[
        withTrivia,
        noTrivia,
      ]) {
        controller.setSelections(<Selection>[caret(1, 2)]);
        await controller.smartSelect(expand: true);
        expect(controller.primarySelection, sel(1, 1, 1, 4));
      }
      // Default `selectLeadingAndTrailingWhitespace`: the line without trivia
      // comes before the line that includes the trailing spaces.
      await withTrivia.smartSelect(expand: true);
      expect(withTrivia.primarySelection, sel(1, 1, 1, 8));
      await withTrivia.smartSelect(expand: true);
      expect(withTrivia.primarySelection, sel(1, 1, 2, 4));
      // `selectLeadingAndTrailingWhitespace: false` skips that step.
      await noTrivia.smartSelect(expand: true);
      expect(noTrivia.primarySelection, sel(1, 1, 2, 4));
      withTrivia.dispose();
      noTrivia.dispose();
    },
  );

  test('read-only allows smart select', () async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    expect(
      controller.executeCommand('editor.action.smartSelect.expand'),
      isTrue,
    );
    await Future<void>.delayed(Duration.zero);
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    controller.dispose();
  });
}

/// A language provider that returns [ranges] for every requested position.
class _ChainProvider implements SelectionRangeProvider {
  _ChainProvider(this.ranges);

  final List<Range> ranges;

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async => <List<SelectionRange>>[
    for (final Position _ in positions)
      <SelectionRange>[
        for (final Range range in ranges) SelectionRange(range: range),
      ],
  ];
}
