// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/commands/sideEditing.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `withTestCodeEditor` / model / viewModel / EditOperation / assert are
//     injected via [SideEditingEnvironment] (headless; no DOM / TextModel).
//   - Verification target: the exact API-call fingerprint + official EXPECTED;
//     actual results are not compared (test-vector mode).
// ---------------------------------------------------------------------------

/// 1:1: `Range` (1-based line/column, start/end).
class Range {
  const Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  List<int> toFingerprint() => <int>[
        startLineNumber,
        startColumn,
        endLineNumber,
        endColumn,
      ];
}

/// 1:1: `Selection` (extends Range with direction via start/position).
class Selection extends Range {
  const Selection(super.sl, super.sc, super.el, super.ec);

  @override
  String toString() =>
      '[$startLineNumber,$startColumn -> $endLineNumber,$endColumn]';
}

/// 1:1: a single edit operation `{ range, text, forceMoveMarkers, kind }`.
class EditOp {
  const EditOp(this.range, this.text, this.forceMoveMarkers, this.kind);

  final Object range; // Range fingerprint (List<int>) or Position-based
  final String? text;
  final bool forceMoveMarkers;
  final String? kind;

  Map<String, Object?> toFingerprint() {
    final Map<String, Object?> out = <String, Object?>{
      'forceMoveMarkers': forceMoveMarkers,
      'range': range,
      'text': text,
    };
    if (kind != null) out['kind'] = kind;
    return out;
  }
}

/// 1:1: one `registerTests` case `[name, selection, editRange, editText, expected]`.
class SideEditingCase {
  const SideEditingCase(this.name, this.selection, this.editRange, this.editText,
      this.expected);

  final String name;
  final Range selection;
  final Range editRange;
  final String editText;
  final List<Selection> expected; // 4 selections (2 forceMoveMarkers x 2 directions) (2 forceMoveMarkers × 2 directions)
}

/// 1:1: injected environment (fake editor / model / viewModel / asserts).
class SideEditingEnvironment {
  SideEditingEnvironment({
    required this.withTestCodeEditor,
    required this.setSelections,
    required this.applyEdits,
    required this.deepStrictEqual,
  });

  final void Function(Object text, Map<String, Object?> opts, void Function() callback)
      withTestCodeEditor;
  final void Function(String source, List<Selection> selections) setSelections;
  final void Function(List<EditOp> edits) applyEdits;
  final void Function(Object? expected, String? msg) deepStrictEqual;
}

SideEditingEnvironment? _environment;
SideEditingEnvironment get _e => _environment!;

void configureSideEditingEnvironment(SideEditingEnvironment env) {
  _environment = env;
}

/// 1:1: `EditOperation.replace(range, text, forceMoveMarkers?)`.
EditOp editReplace(Range range, String? text, [bool forceMoveMarkers = false]) =>
    EditOp(range.toFingerprint(), text, forceMoveMarkers, 'replace');

/// 1:1: `EditOperation.insert(position, text)` (position is a Range at collapsed point).
EditOp editInsert(Range position, String text) =>
    EditOp(position.toFingerprint(), text, true, 'insert');

/// 1:1: `EditOperation.replaceMove(range, text)`.
EditOp editReplaceMove(Range range, String? text) =>
    EditOp(range.toFingerprint(), text, true, 'replaceMove');

/// 1:1: first suite's `testCommand(lines, selections, edits, expectedLines, expectedSelections)`.
void testCommand(List<String> lines, List<Selection> selections, List<EditOp> edits,
    List<String> expectedLines, List<Selection> expectedSelections) {
  _e.withTestCodeEditor(lines, <String, Object?>{}, () {
    _e.setSelections('tests', selections);
    _e.applyEdits(edits);
    _e.deepStrictEqual(expectedLines, null);
    _e.deepStrictEqual(
      expectedSelections.map((Selection s) => s.toString()).toList(),
      null,
    );
  });
}

/// 1:1: second suite's `_runTest` (one of 4 sub-runs in `runTest`).
void _runTest(Range selection, bool inverse, Range editRange, String editText,
    bool forceMoveMarkers, String expectedSelection, String msg) {
  const List<String> lines = <String>[
    'My First Line',
    'My Second Line',
    'Third Line',
  ];
  _e.withTestCodeEditor(lines.join('\n'), <String, Object?>{}, () {
    final Selection sel = inverse
        ? Selection(selection.endLineNumber, selection.endColumn,
            selection.startLineNumber, selection.startColumn)
        : Selection(selection.startLineNumber, selection.startColumn,
            selection.endLineNumber, selection.endColumn);
    _e.setSelections('tests', <Selection>[sel]);
    _e.applyEdits(<EditOp>[
      EditOp(editRange.toFingerprint(), editText, forceMoveMarkers, null)
    ]);
    _e.deepStrictEqual(expectedSelection, msg);
  });
}

/// 1:1: second suite's `runTest(selection, editRange, editText, expected)`.
void runParameterizedCase(SideEditingCase c) {
  // expected[0][0], expected[1][0] -> regular selection, no-force / force
  _runTest(c.selection, false, c.editRange, c.editText, false,
      c.expected[0].toString(), '0-0-regular-no-force');
  _runTest(c.selection, false, c.editRange, c.editText, true,
      c.expected[1].toString(), '1-0-regular-force');
  // RTL selection: expected[0][1] / expected[1][1]
  _runTest(c.selection, true, c.editRange, c.editText, false,
      c.expected[2].toString(), '0-1-inverse-no-force');
  _runTest(c.selection, true, c.editRange, c.editText, true,
      c.expected[3].toString(), '1-1-inverse-force');
}

// ---- suite: Editor Side Editing - collapsed selection (7 cases) ----

void replaceAtSelection() => testCommand(
      <String>['first', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(1, 1, 1, 1)],
      <EditOp>[editReplace(const Range(1, 1, 1, 1), 'something ')],
      <String>['something first', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(1, 11, 1, 11)],
    );

void replaceAtSelection2() => testCommand(
      <String>['first', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(1, 1, 1, 6)],
      <EditOp>[editReplace(const Range(1, 1, 1, 6), 'something')],
      <String>['something', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(1, 1, 1, 10)],
    );

void insertAtSelection() => testCommand(
      <String>['first', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(1, 1, 1, 1)],
      <EditOp>[editInsert(const Range(1, 1, 1, 1), 'something ')],
      <String>['something first', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(1, 11, 1, 11)],
    );

void insertAtSelectionMaxColumn() => testCommand(
      <String>['first', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(1, 6, 1, 6)],
      <EditOp>[editInsert(const Range(1, 6, 1, 6), ' something\nnew ')],
      <String>['first something', 'new ', 'second line', 'third line', 'fourth'],
      <Selection>[const Selection(2, 5, 2, 5)],
    );

void issue3994ReplaceOnTop() => testCommand(
      <String>['\$obj = New-Object "system.col"'],
      <Selection>[const Selection(1, 30, 1, 30)],
      <EditOp>[editReplaceMove(const Range(1, 19, 1, 31), '"System.Collections"')],
      <String>['\$obj = New-Object "System.Collections"'],
      <Selection>[const Selection(1, 39, 1, 39)],
    );

void issue15267SuggestionAddsLine() => testCommand(
      <String>[
        'package main', '', 'import (', '\t"fmt"', ')', '',
        'func main(', '\tfmt.Println(strings.Con)', '}'
      ],
      <Selection>[const Selection(8, 25, 8, 25)],
      <EditOp>[editReplaceMove(const Range(5, 1, 5, 1), '\t"strings"\n')],
      <String>[
        'package main', '', 'import (', '\t"fmt"', '\t"strings"', ')', '',
        'func main(', '\tfmt.Println(strings.Con)', '}'
      ],
      <Selection>[const Selection(9, 25, 9, 25)],
    );

void issue15236SelectionsBroke() => testCommand(
      <String>['foofoofoo, foofoofoo, bar'],
      <Selection>[
        const Selection(1, 1, 1, 10),
        const Selection(1, 12, 1, 21)
      ],
      <EditOp>[
        editReplace(const Range(1, 1, 1, 10), ''),
        editReplace(const Range(1, 12, 1, 21), ''),
      ],
      <String>[', , bar'],
      <Selection>[
        const Selection(1, 1, 1, 1),
        const Selection(1, 3, 1, 3)
      ],
    );

// ---- suite: SideEditing (62 parameterized cases) ----
/// 62 parameterized cases from the 'SideEditing' suite (1:1 from TS).
/// Each: name, selection(range), editRange, editText, expected[4] selections.
/// expected order: [e00, e10, e01, e11] = runTest's expected[0][0], [1][0], [0][1], [1][1].
final List<SideEditingCase> sideEditingCases = <SideEditingCase>[
  SideEditingCase('before', Range(1, 4, 1, 4), Range(1, 3, 1, 3), 'xx', <Selection>[Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6)]),
  SideEditingCase('equal', Range(1, 4, 1, 4), Range(1, 4, 1, 4), 'xx', <Selection>[Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6)]),
  SideEditingCase('after', Range(1, 4, 1, 4), Range(1, 5, 1, 5), 'xx', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('before', Range(1, 4, 1, 9), Range(1, 3, 1, 3), 'xx', <Selection>[Selection(1, 6, 1, 11), Selection(1, 6, 1, 11), Selection(1, 11, 1, 6), Selection(1, 11, 1, 6)]),
  SideEditingCase('start', Range(1, 4, 1, 9), Range(1, 4, 1, 4), 'xx', <Selection>[Selection(1, 4, 1, 11), Selection(1, 6, 1, 11), Selection(1, 11, 1, 4), Selection(1, 11, 1, 6)]),
  SideEditingCase('inside', Range(1, 4, 1, 9), Range(1, 5, 1, 5), 'xx', <Selection>[Selection(1, 4, 1, 11), Selection(1, 4, 1, 11), Selection(1, 11, 1, 4), Selection(1, 11, 1, 4)]),
  SideEditingCase('end', Range(1, 4, 1, 9), Range(1, 9, 1, 9), 'xx', <Selection>[Selection(1, 4, 1, 11), Selection(1, 4, 1, 11), Selection(1, 11, 1, 4), Selection(1, 11, 1, 4)]),
  SideEditingCase('after', Range(1, 4, 1, 9), Range(1, 10, 1, 10), 'xx', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 9), Selection(1, 9, 1, 4), Selection(1, 9, 1, 4)]),
  SideEditingCase('edit.end < range.start', Range(1, 4, 1, 4), Range(1, 1, 1, 3), '', <Selection>[Selection(1, 2, 1, 2), Selection(1, 2, 1, 2), Selection(1, 2, 1, 2), Selection(1, 2, 1, 2)]),
  SideEditingCase('edit.end <= range.start', Range(1, 4, 1, 4), Range(1, 2, 1, 4), '', <Selection>[Selection(1, 2, 1, 2), Selection(1, 2, 1, 2), Selection(1, 2, 1, 2), Selection(1, 2, 1, 2)]),
  SideEditingCase('edit.start < range.start && edit.end > range.end', Range(1, 4, 1, 4), Range(1, 3, 1, 5), '', <Selection>[Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3)]),
  SideEditingCase('edit.start >= range.end', Range(1, 4, 1, 4), Range(1, 4, 1, 6), '', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.start > range.end', Range(1, 4, 1, 4), Range(1, 5, 1, 7), '', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.end < range.start', Range(1, 4, 1, 9), Range(1, 1, 1, 3), '', <Selection>[Selection(1, 2, 1, 7), Selection(1, 2, 1, 7), Selection(1, 7, 1, 2), Selection(1, 7, 1, 2)]),
  SideEditingCase('edit.end <= range.start', Range(1, 4, 1, 9), Range(1, 2, 1, 4), '', <Selection>[Selection(1, 2, 1, 7), Selection(1, 2, 1, 7), Selection(1, 7, 1, 2), Selection(1, 7, 1, 2)]),
  SideEditingCase('edit.start < range.start && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 5), '', <Selection>[Selection(1, 3, 1, 7), Selection(1, 3, 1, 7), Selection(1, 7, 1, 3), Selection(1, 7, 1, 3)]),
  SideEditingCase('edit.start < range.start && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 9), '', <Selection>[Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3)]),
  SideEditingCase('edit.start < range.start && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 10), '', <Selection>[Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3)]),
  SideEditingCase('edit.start == range.start && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 6), '', <Selection>[Selection(1, 4, 1, 7), Selection(1, 4, 1, 7), Selection(1, 7, 1, 4), Selection(1, 7, 1, 4)]),
  SideEditingCase('edit.start == range.start && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 9), '', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.start == range.start && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 10), '', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 7), '', <Selection>[Selection(1, 4, 1, 7), Selection(1, 4, 1, 7), Selection(1, 7, 1, 4), Selection(1, 7, 1, 4)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 9), '', <Selection>[Selection(1, 4, 1, 5), Selection(1, 4, 1, 5), Selection(1, 5, 1, 4), Selection(1, 5, 1, 4)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 10), '', <Selection>[Selection(1, 4, 1, 5), Selection(1, 4, 1, 5), Selection(1, 5, 1, 4), Selection(1, 5, 1, 4)]),
  SideEditingCase('edit.start == range.end', Range(1, 4, 1, 9), Range(1, 9, 1, 11), '', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 9), Selection(1, 9, 1, 4), Selection(1, 9, 1, 4)]),
  SideEditingCase('edit.start > range.end', Range(1, 4, 1, 9), Range(1, 10, 1, 11), '', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 9), Selection(1, 9, 1, 4), Selection(1, 9, 1, 4)]),
  SideEditingCase('edit.end < range.start', Range(1, 4, 1, 4), Range(1, 1, 1, 3), 'c', <Selection>[Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3)]),
  SideEditingCase('edit.end <= range.start', Range(1, 4, 1, 4), Range(1, 2, 1, 4), 'c', <Selection>[Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3), Selection(1, 3, 1, 3)]),
  SideEditingCase('edit.start < range.start && edit.end > range.end', Range(1, 4, 1, 4), Range(1, 3, 1, 5), 'c', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.start >= range.end', Range(1, 4, 1, 4), Range(1, 4, 1, 6), 'c', <Selection>[Selection(1, 4, 1, 4), Selection(1, 5, 1, 5), Selection(1, 4, 1, 4), Selection(1, 5, 1, 5)]),
  SideEditingCase('edit.start > range.end', Range(1, 4, 1, 4), Range(1, 5, 1, 7), 'c', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.end < range.start', Range(1, 4, 1, 9), Range(1, 1, 1, 3), 'c', <Selection>[Selection(1, 3, 1, 8), Selection(1, 3, 1, 8), Selection(1, 8, 1, 3), Selection(1, 8, 1, 3)]),
  SideEditingCase('edit.end <= range.start', Range(1, 4, 1, 9), Range(1, 2, 1, 4), 'c', <Selection>[Selection(1, 3, 1, 8), Selection(1, 3, 1, 8), Selection(1, 8, 1, 3), Selection(1, 8, 1, 3)]),
  SideEditingCase('edit.start < range.start && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 5), 'c', <Selection>[Selection(1, 4, 1, 8), Selection(1, 4, 1, 8), Selection(1, 8, 1, 4), Selection(1, 8, 1, 4)]),
  SideEditingCase('edit.start < range.start && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 9), 'c', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.start < range.start && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 10), 'c', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.start == range.start && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 6), 'c', <Selection>[Selection(1, 4, 1, 8), Selection(1, 5, 1, 8), Selection(1, 8, 1, 4), Selection(1, 8, 1, 5)]),
  SideEditingCase('edit.start == range.start && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 9), 'c', <Selection>[Selection(1, 4, 1, 5), Selection(1, 5, 1, 5), Selection(1, 5, 1, 4), Selection(1, 5, 1, 5)]),
  SideEditingCase('edit.start == range.start && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 10), 'c', <Selection>[Selection(1, 4, 1, 5), Selection(1, 5, 1, 5), Selection(1, 5, 1, 4), Selection(1, 5, 1, 5)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 7), 'c', <Selection>[Selection(1, 4, 1, 8), Selection(1, 4, 1, 8), Selection(1, 8, 1, 4), Selection(1, 8, 1, 4)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 9), 'c', <Selection>[Selection(1, 4, 1, 6), Selection(1, 4, 1, 6), Selection(1, 6, 1, 4), Selection(1, 6, 1, 4)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 10), 'c', <Selection>[Selection(1, 4, 1, 6), Selection(1, 4, 1, 6), Selection(1, 6, 1, 4), Selection(1, 6, 1, 4)]),
  SideEditingCase('edit.start == range.end', Range(1, 4, 1, 9), Range(1, 9, 1, 11), 'c', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 10), Selection(1, 9, 1, 4), Selection(1, 10, 1, 4)]),
  SideEditingCase('edit.start > range.end', Range(1, 4, 1, 9), Range(1, 10, 1, 11), 'c', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 9), Selection(1, 9, 1, 4), Selection(1, 9, 1, 4)]),
  SideEditingCase('edit.end < range.start', Range(1, 4, 1, 4), Range(1, 1, 1, 3), 'cccc', <Selection>[Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6)]),
  SideEditingCase('edit.end <= range.start', Range(1, 4, 1, 4), Range(1, 2, 1, 4), 'cccc', <Selection>[Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6), Selection(1, 6, 1, 6)]),
  SideEditingCase('edit.start < range.start && edit.end > range.end', Range(1, 4, 1, 4), Range(1, 3, 1, 5), 'cccc', <Selection>[Selection(1, 4, 1, 4), Selection(1, 7, 1, 7), Selection(1, 4, 1, 4), Selection(1, 7, 1, 7)]),
  SideEditingCase('edit.start >= range.end', Range(1, 4, 1, 4), Range(1, 4, 1, 6), 'cccc', <Selection>[Selection(1, 4, 1, 4), Selection(1, 8, 1, 8), Selection(1, 4, 1, 4), Selection(1, 8, 1, 8)]),
  SideEditingCase('edit.start > range.end', Range(1, 4, 1, 4), Range(1, 5, 1, 7), 'cccc', <Selection>[Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4), Selection(1, 4, 1, 4)]),
  SideEditingCase('edit.end < range.start', Range(1, 4, 1, 9), Range(1, 1, 1, 3), 'cccc', <Selection>[Selection(1, 6, 1, 11), Selection(1, 6, 1, 11), Selection(1, 11, 1, 6), Selection(1, 11, 1, 6)]),
  SideEditingCase('edit.end <= range.start', Range(1, 4, 1, 9), Range(1, 2, 1, 4), 'cccc', <Selection>[Selection(1, 4, 1, 11), Selection(1, 6, 1, 11), Selection(1, 11, 1, 4), Selection(1, 11, 1, 6)]),
  SideEditingCase('edit.start < range.start && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 5), 'cccc', <Selection>[Selection(1, 4, 1, 11), Selection(1, 7, 1, 11), Selection(1, 11, 1, 4), Selection(1, 11, 1, 7)]),
  SideEditingCase('edit.start < range.start && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 9), 'cccc', <Selection>[Selection(1, 4, 1, 7), Selection(1, 7, 1, 7), Selection(1, 7, 1, 4), Selection(1, 7, 1, 7)]),
  SideEditingCase('edit.start < range.start && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 3, 1, 10), 'cccc', <Selection>[Selection(1, 4, 1, 7), Selection(1, 7, 1, 7), Selection(1, 7, 1, 4), Selection(1, 7, 1, 7)]),
  SideEditingCase('edit.start == range.start && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 6), 'cccc', <Selection>[Selection(1, 4, 1, 11), Selection(1, 8, 1, 11), Selection(1, 11, 1, 4), Selection(1, 11, 1, 8)]),
  SideEditingCase('edit.start == range.start && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 9), 'cccc', <Selection>[Selection(1, 4, 1, 8), Selection(1, 8, 1, 8), Selection(1, 8, 1, 4), Selection(1, 8, 1, 8)]),
  SideEditingCase('edit.start == range.start && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 4, 1, 10), 'cccc', <Selection>[Selection(1, 4, 1, 8), Selection(1, 8, 1, 8), Selection(1, 8, 1, 4), Selection(1, 8, 1, 8)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end < range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 7), 'cccc', <Selection>[Selection(1, 4, 1, 11), Selection(1, 4, 1, 11), Selection(1, 11, 1, 4), Selection(1, 11, 1, 4)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end == range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 9), 'cccc', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 9), Selection(1, 9, 1, 4), Selection(1, 9, 1, 4)]),
  SideEditingCase('edit.start > range.start && edit.start < range.end && edit.end > range.end', Range(1, 4, 1, 9), Range(1, 5, 1, 10), 'cccc', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 9), Selection(1, 9, 1, 4), Selection(1, 9, 1, 4)]),
  SideEditingCase('edit.start == range.end', Range(1, 4, 1, 9), Range(1, 9, 1, 11), 'cccc', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 13), Selection(1, 9, 1, 4), Selection(1, 13, 1, 4)]),
  SideEditingCase('edit.start > range.end', Range(1, 4, 1, 9), Range(1, 10, 1, 11), 'cccc', <Selection>[Selection(1, 4, 1, 9), Selection(1, 4, 1, 9), Selection(1, 9, 1, 4), Selection(1, 9, 1, 4)]),
];
