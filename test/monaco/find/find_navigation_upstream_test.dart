// Upstream-derived tests for the find navigation state machine.
//
// Every case is a port of a test in
// `src/vs/editor/contrib/find/test/browser/findModel.test.ts` at upstream
// commit `bfbf12b35b9` (the `findTest(...)` suite, which drives
// `FindModelBoundToEditorModel` on a real editor). The expectations below are
// transcribed from the upstream `assertFindState(editor, cursor, highlighted,
// findDecorations)` calls: `cursor` is the editor selection, `findDecorations`
// is the full ordered match list; the Dart `FindController` exposes both
// directly (`primarySelection` / `matches`).
//
// The shared fixture text is the upstream suite's `textArr`:
//
//   1  // my cool header
//   2  #include "cool.h"
//   3  #include <iostream>
//   4  (empty)
//   5  int main() {
//   6      cout << "hello world, Hello!" << endl;
//   7      cout << "hello world again" << endl;
//   8      cout << "Hello world again" << endl;
//   9      cout << "helloworld again" << endl;
//   10 }
//   11 // blablablaciao
//   12 (empty)
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart'
    show FindMatch;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const List<String> _textArr = <String>[
  '// my cool header',
  '#include "cool.h"',
  '#include <iostream>',
  '',
  'int main() {',
  '    cout << "hello world, Hello!" << endl;',
  '    cout << "hello world again" << endl;',
  '    cout << "Hello world again" << endl;',
  '    cout << "helloworld again" << endl;',
  '}',
  '// blablablaciao',
  '',
];

String get _text => _textArr.join('\n');

List<int> _fromRange(Range range) => <int>[
  range.startLineNumber,
  range.startColumn,
  range.endLineNumber,
  range.endColumn,
];

List<List<int>> _ranges(List<FindMatch> matches) => <List<int>>[
  for (final FindMatch match in matches) _fromRange(match.range),
];

/// Asserts the upstream `assertFindState` triple: cursor, highlighted current
/// match (only when upstream expects one) and the full find decoration list.
void _assertFindState(
  MonacoEditorController editor,
  FindController find, {
  required List<int> cursor,
  List<int>? highlighted,
  required List<List<int>> findDecorations,
}) {
  expect(
    _fromRange(editor.primarySelection.getRange()),
    cursor,
    reason: 'cursor',
  );
  expect(_ranges(find.matches), findDecorations, reason: 'findDecorations');
  if (highlighted != null) {
    final FindMatch? current = find.currentMatch;
    expect(current, isNotNull, reason: 'highlighted');
    expect(_fromRange(current!.range), highlighted, reason: 'highlighted');
  }
}

MonacoEditorController _editor() =>
    MonacoEditorController(text: _text, languageId: 'plaintext');

/// Upstream `findTest` cleanup: dispose the find model and the state, then the
/// editor.
FindController _find(
  MonacoEditorController editor, {
  FindOptions options = const FindOptions(),
  bool? loop,
}) {
  final FindController find = FindController(
    editor,
    options: options,
    loop: loop,
  );
  addTearDown(find.dispose);
  addTearDown(editor.dispose);
  return find;
}

void main() {
  group('find model next (findModel.test.ts "find model next")', () {
    // Upstream `findState.change({ searchString: 'hello', wholeWord: true }, false)`.
    const List<List<int>> decorations = <List<int>>[
      <int>[6, 14, 6, 19],
      <int>[6, 27, 6, 32],
      <int>[7, 14, 7, 19],
      <int>[8, 14, 8, 19],
    ];

    test('findNext walks the matches and wraps around', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[6, 14, 6, 19],
        highlighted: <int>[6, 14, 6, 19],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[6, 27, 6, 32],
        highlighted: <int>[6, 27, 6, 32],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[8, 14, 8, 19],
        highlighted: <int>[8, 14, 8, 19],
        findDecorations: decorations,
      );

      // The fifth step wraps back to the first match.
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[6, 14, 6, 19],
        highlighted: <int>[6, 14, 6, 19],
        findDecorations: decorations,
      );
    });
  });

  group('find model prev (findModel.test.ts "find model prev")', () {
    const List<List<int>> decorations = <List<int>>[
      <int>[6, 14, 6, 19],
      <int>[6, 27, 6, 32],
      <int>[7, 14, 7, 19],
      <int>[8, 14, 8, 19],
    ];

    test('findPrevious wraps back through the matches', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      // Nothing before 1:1 => the wrap-around fallback picks the last match.
      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[8, 14, 8, 19],
        highlighted: <int>[8, 14, 8, 19],
        findDecorations: decorations,
      );

      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );

      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[6, 27, 6, 32],
        highlighted: <int>[6, 27, 6, 32],
        findDecorations: decorations,
      );

      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[6, 14, 6, 19],
        highlighted: <int>[6, 14, 6, 19],
        findDecorations: decorations,
      );

      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[8, 14, 8, 19],
        highlighted: <int>[8, 14, 8, 19],
        findDecorations: decorations,
      );
    });
  });

  group('find model navigation stays in scope', () {
    const List<List<int>> decorations = <List<int>>[
      <int>[7, 14, 7, 19],
      <int>[8, 14, 8, 19],
    ];

    test('"find model next stays in scope" wraps inside the scope only', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      find.setSearchScope(Range(7, 1, 9, 1));
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[8, 14, 8, 19],
        highlighted: <int>[8, 14, 8, 19],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );
    });

    test('"find model prev stays in scope" wraps inside the scope only', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      find.setSearchScope(Range(7, 1, 9, 1));
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[8, 14, 8, 19],
        highlighted: <int>[8, 14, 8, 19],
        findDecorations: decorations,
      );
      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );
      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[8, 14, 8, 19],
        highlighted: <int>[8, 14, 8, 19],
        findDecorations: decorations,
      );
    });

    test('"multi-selection find model next stays in scope (overlap)" merges '
        'intersecting scopes', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      // Upstream `searchScope: [new Range(7, 1, 8, 2), new Range(8, 1, 9, 1)]`.
      find.setSearchScopes(<Range>[Range(7, 1, 8, 2), Range(8, 1, 9, 1)]);
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[8, 14, 8, 19],
        highlighted: <int>[8, 14, 8, 19],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );
    });

    test(
      '"multi-selection find model next stays in scope" searches each scope',
      () {
        final MonacoEditorController editor = _editor();
        final FindController find = _find(
          editor,
          options: const FindOptions(
            searchString: 'hello',
            matchCase: true,
            wholeWord: false,
          ),
        );
        // Upstream `searchScope: [new Range(6, 1, 7, 38), new Range(9, 3, 9, 38)]`.
        find.setSearchScopes(<Range>[Range(6, 1, 7, 38), Range(9, 3, 9, 38)]);
        const List<List<int>> multiScopeDecorations = <List<int>>[
          <int>[6, 14, 6, 19],
          // `matchCase: false` would find this match as well:
          // [6, 27, 6, 32],
          <int>[7, 14, 7, 19],
          // `wholeWord: true` would exclude this match:
          <int>[9, 14, 9, 19],
        ];
        _assertFindState(
          editor,
          find,
          cursor: <int>[1, 1, 1, 1],
          findDecorations: multiScopeDecorations,
        );

        find.findNext();
        _assertFindState(
          editor,
          find,
          cursor: <int>[6, 14, 6, 19],
          highlighted: <int>[6, 14, 6, 19],
          findDecorations: multiScopeDecorations,
        );
        find.findNext();
        _assertFindState(
          editor,
          find,
          cursor: <int>[7, 14, 7, 19],
          highlighted: <int>[7, 14, 7, 19],
          findDecorations: multiScopeDecorations,
        );
        find.findNext();
        _assertFindState(
          editor,
          find,
          cursor: <int>[9, 14, 9, 19],
          highlighted: <int>[9, 14, 9, 19],
          findDecorations: multiScopeDecorations,
        );
        find.findNext();
        _assertFindState(
          editor,
          find,
          cursor: <int>[6, 14, 6, 19],
          highlighted: <int>[6, 14, 6, 19],
          findDecorations: multiScopeDecorations,
        );
      },
    );

    test('a scope change with moveCursor research selects the next match', () {
      // The find widget toggles "find in selection" with
      // `state.change({ searchScope }, true)`; upstream `research(true)` then
      // calls `_moveToNextMatch(decorations.startPosition)`.
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      find.setSearchScopes(<Range>[Range(7, 1, 9, 1)], moveCursor: true);
      _assertFindState(
        editor,
        find,
        cursor: <int>[7, 14, 7, 19],
        highlighted: <int>[7, 14, 7, 19],
        findDecorations: decorations,
      );
    });

    test('"issue #27083. search scope works even if it is a single line"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      // Upstream `searchScope: [new Range(7, 1, 8, 1)]` — a single line scope.
      find.setSearchScope(Range(7, 1, 8, 1));
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: const <List<int>>[
          <int>[7, 14, 7, 19],
        ],
      );
    });
  });

  group('find model with no matches', () {
    test(
      '"find model next/prev with no matches" leaves the selection alone',
      () {
        final MonacoEditorController editor = _editor();
        final FindController find = _find(
          editor,
          options: const FindOptions(searchString: 'helloo', wholeWord: true),
        );
        _assertFindState(
          editor,
          find,
          cursor: <int>[1, 1, 1, 1],
          findDecorations: const <List<int>>[],
        );
        expect(find.findNext(), isFalse);
        _assertFindState(
          editor,
          find,
          cursor: <int>[1, 1, 1, 1],
          findDecorations: const <List<int>>[],
        );
        expect(find.findPrevious(), isFalse);
        _assertFindState(
          editor,
          find,
          cursor: <int>[1, 1, 1, 1],
          findDecorations: const <List<int>>[],
        );
      },
    );
  });

  group('find model respects the cursor position', () {
    test('"find model next/prev respects cursor position"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello', wholeWord: true),
      );
      // Upstream `MoveTo({ position: new Position(6, 20) })`.
      editor.setSelections(<Selection>[Selection.collapsed(Position(6, 20))]);
      _assertFindState(
        editor,
        find,
        cursor: <int>[6, 20, 6, 20],
        findDecorations: const <List<int>>[
          <int>[6, 14, 6, 19],
          <int>[6, 27, 6, 32],
          <int>[7, 14, 7, 19],
          <int>[8, 14, 8, 19],
        ],
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[6, 27, 6, 32],
        highlighted: <int>[6, 27, 6, 32],
        findDecorations: const <List<int>>[
          <int>[6, 14, 6, 19],
          <int>[6, 27, 6, 32],
          <int>[7, 14, 7, 19],
          <int>[8, 14, 8, 19],
        ],
      );
    });

    test(
      '"find model reacts to position change" (research moves the cursor)',
      () {
        final MonacoEditorController editor = _editor();
        final FindController find = _find(
          editor,
          options: const FindOptions(searchString: 'hello'),
        );
        const List<List<int>> decorations = <List<int>>[
          <int>[6, 14, 6, 19],
          <int>[6, 27, 6, 32],
          <int>[7, 14, 7, 19],
          <int>[8, 14, 8, 19],
          <int>[9, 14, 9, 19],
        ];
        _assertFindState(
          editor,
          find,
          cursor: <int>[1, 1, 1, 1],
          findDecorations: decorations,
        );

        // Upstream `MoveTo({ position: new Position(6, 20) })` keeps the match
        // list unchanged (the selection is not on a match).
        editor.setSelections(<Selection>[Selection.collapsed(Position(6, 20))]);
        _assertFindState(
          editor,
          find,
          cursor: <int>[6, 20, 6, 20],
          findDecorations: decorations,
        );

        // Upstream `findState.change({ searchString: 'Hello' }, true)`: the
        // `moveCursor` research moves to the next match after 6:20 (6:27), and
        // matching stays case-insensitive (`matchCase` defaults to false).
        find.updateOptions(
          const FindOptions(searchString: 'Hello'),
          moveCursor: true,
        );
        _assertFindState(
          editor,
          find,
          cursor: <int>[6, 27, 6, 32],
          highlighted: <int>[6, 27, 6, 32],
          findDecorations: decorations,
        );
      },
    );
  });

  group('empty matches advance one line for ^ / \$', () {
    test('"find ^"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: '^', regex: true),
      );
      const List<List<int>> decorations = <List<int>>[
        <int>[1, 1, 1, 1],
        <int>[2, 1, 2, 1],
        <int>[3, 1, 3, 1],
        <int>[4, 1, 4, 1],
        <int>[5, 1, 5, 1],
        <int>[6, 1, 6, 1],
        <int>[7, 1, 7, 1],
        <int>[8, 1, 8, 1],
        <int>[9, 1, 9, 1],
        <int>[10, 1, 10, 1],
        <int>[11, 1, 11, 1],
        <int>[12, 1, 12, 1],
      ];
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      // The match at the cursor is skipped by the "stuck at this position"
      // rule (`_nextSearchPosition` moves a whole line for `^` / `$`).
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[2, 1, 2, 1],
        highlighted: <int>[2, 1, 2, 1],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[3, 1, 3, 1],
        highlighted: <int>[3, 1, 3, 1],
        findDecorations: decorations,
      );
    });

    test('"find \$"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: r'$', regex: true),
      );
      const List<List<int>> decorations = <List<int>>[
        <int>[1, 18, 1, 18],
        <int>[2, 18, 2, 18],
        <int>[3, 20, 3, 20],
        <int>[4, 1, 4, 1],
        <int>[5, 13, 5, 13],
        <int>[6, 43, 6, 43],
        <int>[7, 41, 7, 41],
        <int>[8, 41, 8, 41],
        <int>[9, 40, 9, 40],
        <int>[10, 2, 10, 2],
        <int>[11, 17, 11, 17],
        <int>[12, 1, 12, 1],
      ];
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 18, 1, 18],
        highlighted: <int>[1, 18, 1, 18],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[2, 18, 2, 18],
        highlighted: <int>[2, 18, 2, 18],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[3, 20, 3, 20],
        highlighted: <int>[3, 20, 3, 20],
        findDecorations: decorations,
      );
    });

    test('"find next ^\$" wraps between the two empty lines', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: r'^$', regex: true),
      );
      const List<List<int>> decorations = <List<int>>[
        <int>[4, 1, 4, 1],
        <int>[12, 1, 12, 1],
      ];
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[4, 1, 4, 1],
        highlighted: <int>[4, 1, 4, 1],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[12, 1, 12, 1],
        highlighted: <int>[12, 1, 12, 1],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[4, 1, 4, 1],
        highlighted: <int>[4, 1, 4, 1],
        findDecorations: decorations,
      );
    });

    test('"find .*" matches every line', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: '.*', regex: true),
      );
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: const <List<int>>[
          <int>[1, 1, 1, 18],
          <int>[2, 1, 2, 18],
          <int>[3, 1, 3, 20],
          <int>[4, 1, 4, 1],
          <int>[5, 1, 5, 13],
          <int>[6, 1, 6, 43],
          <int>[7, 1, 7, 41],
          <int>[8, 1, 8, 41],
          <int>[9, 1, 9, 40],
          <int>[10, 1, 10, 2],
          <int>[11, 1, 11, 17],
          <int>[12, 1, 12, 1],
        ],
      );
    });

    test('"find next ^.*\$"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: r'^.*$', regex: true),
      );
      const List<List<int>> decorations = <List<int>>[
        <int>[1, 1, 1, 18],
        <int>[2, 1, 2, 18],
        <int>[3, 1, 3, 20],
        <int>[4, 1, 4, 1],
        <int>[5, 1, 5, 13],
        <int>[6, 1, 6, 43],
        <int>[7, 1, 7, 41],
        <int>[8, 1, 8, 41],
        <int>[9, 1, 9, 40],
        <int>[10, 1, 10, 2],
        <int>[11, 1, 11, 17],
        <int>[12, 1, 12, 1],
      ];
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 18],
        highlighted: <int>[1, 1, 1, 18],
        findDecorations: decorations,
      );
      find.findNext();
      _assertFindState(
        editor,
        find,
        cursor: <int>[2, 1, 2, 18],
        highlighted: <int>[2, 1, 2, 18],
        findDecorations: decorations,
      );
    });

    test('"find prev ^.*\$"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: r'^.*$', regex: true),
      );
      const List<List<int>> decorations = <List<int>>[
        <int>[1, 1, 1, 18],
        <int>[2, 1, 2, 18],
        <int>[3, 1, 3, 20],
        <int>[4, 1, 4, 1],
        <int>[5, 1, 5, 13],
        <int>[6, 1, 6, 43],
        <int>[7, 1, 7, 41],
        <int>[8, 1, 8, 41],
        <int>[9, 1, 9, 40],
        <int>[10, 1, 10, 2],
        <int>[11, 1, 11, 17],
        <int>[12, 1, 12, 1],
      ];
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[12, 1, 12, 1],
        highlighted: <int>[12, 1, 12, 1],
        findDecorations: decorations,
      );
      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[11, 1, 11, 17],
        highlighted: <int>[11, 1, 11, 17],
        findDecorations: decorations,
      );
    });

    test('"find prev ^\$"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: r'^$', regex: true),
      );
      const List<List<int>> decorations = <List<int>>[
        <int>[4, 1, 4, 1],
        <int>[12, 1, 12, 1],
      ];
      _assertFindState(
        editor,
        find,
        cursor: <int>[1, 1, 1, 1],
        findDecorations: decorations,
      );

      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[12, 1, 12, 1],
        highlighted: <int>[12, 1, 12, 1],
        findDecorations: decorations,
      );
      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[4, 1, 4, 1],
        highlighted: <int>[4, 1, 4, 1],
        findDecorations: decorations,
      );
      find.findPrevious();
      _assertFindState(
        editor,
        find,
        cursor: <int>[12, 1, 12, 1],
        highlighted: <int>[12, 1, 12, 1],
        findDecorations: decorations,
      );
    });
  });

  group('loop control (findModel.test.ts "issue #3516: Control behavior of '
      'Next operations")', () {
    test('not looping back to beginning', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello'),
        loop: false,
      );
      expect(find.matchesCount, 5);

      // Test next operations
      expect(find.matchesPosition, 0);
      expect(find.canNavigateForward, isTrue);
      expect(find.canNavigateBack, isTrue);

      find.findNext();
      expect(find.matchesPosition, 1);
      expect(find.canNavigateForward, isTrue);
      expect(find.canNavigateBack, isFalse);

      find.findNext();
      expect(find.matchesPosition, 2);
      expect(find.canNavigateForward, isTrue);
      expect(find.canNavigateBack, isTrue);

      find.findNext();
      expect(find.matchesPosition, 3);
      find.findNext();
      expect(find.matchesPosition, 4);
      find.findNext();
      expect(find.matchesPosition, 5);
      expect(find.canNavigateForward, isFalse);
      expect(find.canNavigateBack, isTrue);

      // Further "next" calls re-focus the last item instead of wrapping.
      expect(find.findNext(), isFalse);
      expect(find.matchesPosition, 5);
      expect(find.findNext(), isFalse);
      expect(find.matchesPosition, 5);

      // Test previous operations
      find.findPrevious();
      expect(find.matchesPosition, 4);
      expect(find.canNavigateForward, isTrue);
      expect(find.canNavigateBack, isTrue);

      find.findPrevious();
      expect(find.matchesPosition, 3);
      find.findPrevious();
      expect(find.matchesPosition, 2);
      find.findPrevious();
      expect(find.matchesPosition, 1);
      expect(find.canNavigateBack, isFalse);

      // Further "previous" calls re-focus the first item.
      expect(find.findPrevious(), isFalse);
      expect(find.matchesPosition, 1);
      expect(find.findPrevious(), isFalse);
      expect(find.matchesPosition, 1);
    });

    test('looping back to beginning', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'hello'),
      );
      expect(find.matchesCount, 5);

      expect(find.matchesPosition, 0);
      expect(find.canNavigateForward, isTrue);
      expect(find.canNavigateBack, isTrue);

      find.findNext();
      expect(find.matchesPosition, 1);
      expect(find.canNavigateForward, isTrue);
      expect(find.canNavigateBack, isTrue);
      find.findNext();
      expect(find.matchesPosition, 2);
      find.findNext();
      expect(find.matchesPosition, 3);
      find.findNext();
      expect(find.matchesPosition, 4);
      find.findNext();
      expect(find.matchesPosition, 5);

      // Wraps back to the first match.
      expect(find.findNext(), isTrue);
      expect(find.matchesPosition, 1);
      find.findNext();
      expect(find.matchesPosition, 2);

      // Test previous operations
      find.findPrevious();
      expect(find.matchesPosition, 1);
      // Wraps back to the last match.
      find.findPrevious();
      expect(find.matchesPosition, 5);
      find.findPrevious();
      expect(find.matchesPosition, 4);
      find.findPrevious();
      expect(find.matchesPosition, 3);
      find.findPrevious();
      expect(find.matchesPosition, 2);
      find.findPrevious();
      expect(find.matchesPosition, 1);
    });
  });

  test(
    '"issue #288515: Wrong current index in find widget if matches > 1000"',
    () {
      // Upstream: 1001 lines of 'hello', cursor selecting 'hello' at line 900.
      final List<String> lines = <String>[
        for (int i = 0; i < 1001; i++) 'hello',
      ];
      final MonacoEditorController editor = MonacoEditorController(
        text: lines.join('\n'),
        languageId: 'plaintext',
      );
      addTearDown(editor.dispose);
      editor.setSelections(<Selection>[Selection(900, 1, 900, 6)]);
      final FindController find = FindController(
        editor,
        options: const FindOptions(searchString: 'hello'),
      );
      addTearDown(find.dispose);

      expect(find.matchesCount, 1001);
      // With the cursor selecting 'hello' at line 900, matchesPosition is 900.
      expect(find.matchesPosition, 900);
    },
  );
}
