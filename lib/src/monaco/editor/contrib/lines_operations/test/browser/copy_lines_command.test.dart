// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/lines_operations/test/browser/
//   copyLinesCommand.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `testCommand` / `withTestCodeEditor` / `CopyLinesCommand` /
//     `DuplicateSelectionAction` are injected via
//     [CopyLinesCommandTestEnvironment] (headless; no DOM / editor).
//   - Verification target: the exact API-call fingerprint + official EXPECTED
//     (lines / selection after the command); actual results are not compared.
// ---------------------------------------------------------------------------

/// 1:1: `Selection` (selectionStartLineNumber / selectionStartColumn /
/// positionLineNumber / positionColumn).
class Selection {
  const Selection(this.selectionStartLineNumber, this.selectionStartColumn,
      this.positionLineNumber, this.positionColumn);

  final int selectionStartLineNumber;
  final int selectionStartColumn;
  final int positionLineNumber;
  final int positionColumn;

  List<int> toFingerprint() => <int>[
        selectionStartLineNumber,
        selectionStartColumn,
        positionLineNumber,
        positionColumn,
      ];

  @override
  String toString() =>
      '[$selectionStartLineNumber,$selectionStartColumn -> $positionLineNumber,$positionColumn]';
}

/// 1:1: injected environment (fake command factory / editor / asserts).
class CopyLinesCommandTestEnvironment {
  CopyLinesCommandTestEnvironment({
    required this.newCopyLinesCommand,
    required this.testCommand,
    required this.expectExpectedLines,
    required this.expectExpectedSelection,
    required this.withTestCodeEditor,
    required this.setSelections,
    required this.duplicateSelectionRun,
    required this.deepStrictEqual,
  });

  final void Function(Selection selection, bool copyDown) newCopyLinesCommand;
  final void Function(List<String> lines, Object? languageId, Selection selection)
      testCommand;
  final void Function(List<String> expectedLines) expectExpectedLines;
  final void Function(Selection expectedSelection) expectExpectedSelection;
  final void Function(String text, Map<String, Object?> opts, void Function() callback)
      withTestCodeEditor;
  final void Function(List<Selection> selections) setSelections;
  final void Function() duplicateSelectionRun;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
}

CopyLinesCommandTestEnvironment? _environment;
CopyLinesCommandTestEnvironment get _e => _environment!;

void configureCopyLinesCommandTestEnvironment(CopyLinesCommandTestEnvironment env) {
  _environment = env;
}

/// 1:1: `testCopyLinesDownCommand(lines, selection, expectedLines, expectedSelection)`.
void testCopyLinesDownCommand(List<String> lines, Selection selection,
    List<String> expectedLines, Selection expectedSelection) {
  _e.newCopyLinesCommand(selection, true);
  _e.testCommand(lines, null, selection);
  _e.expectExpectedLines(expectedLines);
  _e.expectExpectedSelection(expectedSelection);
}

/// 1:1: `testCopyLinesUpCommand(lines, selection, expectedLines, expectedSelection)`.
void testCopyLinesUpCommand(List<String> lines, Selection selection,
    List<String> expectedLines, Selection expectedSelection) {
  _e.newCopyLinesCommand(selection, false);
  _e.testCommand(lines, null, selection);
  _e.expectExpectedLines(expectedLines);
  _e.expectExpectedSelection(expectedSelection);
}

/// 1:1: `testDuplicateSelectionAction(lines, selections, expectedLines, expectedSelections)`.
void testDuplicateSelectionAction(List<String> lines, List<Selection> selections,
    List<String> expectedLines, List<Selection> expectedSelections) {
  _e.withTestCodeEditor(lines.join('\n'), <String, Object?>{}, () {
    _e.setSelections(selections);
    _e.duplicateSelectionRun();
    _e.deepStrictEqual('', expectedLines.join('\n'));
    _e.deepStrictEqual(
      selections.map((Selection s) => s.toString()).toList(),
      expectedSelections.map((Selection s) => s.toString()).toList(),
    );
  });
}

// Common line fixture used by every case.
List<String> get _lines => <String>[
      'first',
      'second line',
      'third line',
      'fourth line',
      'fifth',
    ];

// ---- suite: Editor Contrib - Copy Lines Command ----

void copyFirstLineDown() => testCopyLinesDownCommand(
      _lines,
      const Selection(1, 3, 1, 1),
      <String>['first', 'first', 'second line', 'third line', 'fourth line', 'fifth'],
      const Selection(2, 3, 2, 1),
    );

void copyFirstLineUp() => testCopyLinesUpCommand(
      _lines,
      const Selection(1, 3, 1, 1),
      <String>['first', 'first', 'second line', 'third line', 'fourth line', 'fifth'],
      const Selection(1, 3, 1, 1),
    );

void copyLastLineDown() => testCopyLinesDownCommand(
      _lines,
      const Selection(5, 3, 5, 1),
      <String>[
        'first', 'second line', 'third line', 'fourth line', 'fifth', 'fifth'
      ],
      const Selection(6, 3, 6, 1),
    );

void copyLastLineUp() => testCopyLinesUpCommand(
      _lines,
      const Selection(5, 3, 5, 1),
      <String>[
        'first', 'second line', 'third line', 'fourth line', 'fifth', 'fifth'
      ],
      const Selection(5, 3, 5, 1),
    );

void issue1322CopyLineUp() => testCopyLinesUpCommand(
      _lines,
      const Selection(3, 11, 3, 11),
      <String>[
        'first', 'second line', 'third line', 'third line', 'fourth line', 'fifth'
      ],
      const Selection(3, 11, 3, 11),
    );

void issue1322CopyLastLineUp() => testCopyLinesUpCommand(
      _lines,
      const Selection(5, 6, 5, 6),
      <String>[
        'first', 'second line', 'third line', 'fourth line', 'fifth', 'fifth'
      ],
      const Selection(5, 6, 5, 6),
    );

void copyManyLinesUp() => testCopyLinesUpCommand(
      _lines,
      const Selection(4, 3, 2, 1),
      <String>[
        'first', 'second line', 'third line', 'fourth line', 'second line',
        'third line', 'fourth line', 'fifth'
      ],
      const Selection(4, 3, 2, 1),
    );

void ignoreEmptySelection() => testCopyLinesUpCommand(
      _lines,
      const Selection(2, 1, 1, 1),
      <String>['first', 'first', 'second line', 'third line', 'fourth line', 'fifth'],
      const Selection(2, 1, 1, 1),
    );

// ---- suite: Editor Contrib - Duplicate Selection ----

void duplicateEmptySelection() => testDuplicateSelectionAction(
      _lines,
      <Selection>[const Selection(2, 2, 2, 2), const Selection(3, 2, 3, 2)],
      <String>[
        'first', 'second line', 'second line', 'third line', 'third line',
        'fourth line', 'fifth'
      ],
      <Selection>[const Selection(3, 2, 3, 2), const Selection(5, 2, 5, 2)],
    );

void duplicateWithSelection() => testDuplicateSelectionAction(
      _lines,
      <Selection>[const Selection(2, 1, 2, 4), const Selection(3, 1, 3, 4)],
      <String>[
        'first', 'secsecond line', 'thithird line', 'fourth line', 'fifth'
      ],
      <Selection>[const Selection(2, 4, 2, 7), const Selection(3, 4, 3, 7)],
    );
