// Upstream-derived tests for find-start seeding and the
// `editor.find.seedSearchStringFromSelection` option semantics.
//
// Ports of `src/vs/editor/contrib/find/test/browser/findController.test.ts`
// (upstream commit `bfbf12b35b9`) plus the source behaviour of
// `getSelectionSearchString` / `CommonFindController._start` /
// `CommonFindController.setSearchString` in `findController.ts`.
//
// The upstream tests assert editor-observable results (the find state's
// searchString / searchScope, and the selection after `moveToNextMatch`), which
// map onto `FindController.options.searchString`, `searchScopes` and
// `primarySelection` here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_start.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

List<int> _fromRange(Range range) => <int>[
  range.startLineNumber,
  range.startColumn,
  range.endLineNumber,
  range.endColumn,
];

MonacoEditorController _editor(
  List<String> lines, {
  MonacoEditorOptions? options,
}) {
  final MonacoEditorController editor = MonacoEditorController(
    text: lines.join('\n'),
    languageId: 'plaintext',
    options: options,
  );
  addTearDown(editor.dispose);
  return editor;
}

FindController _find(
  MonacoEditorController editor, {
  FindOptions options = const FindOptions(),
}) {
  final FindController find = FindController(editor, options: options);
  addTearDown(find.dispose);
  return find;
}

void main() {
  group('getSelectionSearchString (findController.ts)', () {
    test('single mode needs a single-line selection', () {
      final MonacoEditorController editor = _editor(<String>['ABC', 'ABC']);
      // A multi-line selection is not seeded in `single` mode.
      editor.setSelections(<Selection>[Selection(1, 2, 2, 2)]);
      expect(getSelectionSearchString(editor), isNull);
      // `multiple` mode seeds it.
      expect(
        getSelectionSearchString(
          editor,
          seedSearchStringFromSelection: FindSeedSearchString.multiple,
        ),
        'BC\nA',
      );
    });

    test('a non-empty selection seeds its text', () {
      final MonacoEditorController editor = _editor(<String>[
        'var x = (3 * 5)',
      ]);
      editor.setSelections(<Selection>[Selection(1, 9, 1, 13)]);
      expect(getSelectionSearchString(editor), '(3 *');
    });

    test('a collapsed caret seeds the word at the position', () {
      final MonacoEditorController editor = _editor(<String>[
        'import nls = require(\'vs/nls\');',
      ]);
      editor.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 9)),
      ]);
      expect(getSelectionSearchString(editor), 'nls');
    });

    test(
      'seedSearchStringFromNonEmptySelection disables the word fallback',
      () {
        final MonacoEditorController editor = _editor(<String>['ABC']);
        editor.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        // `editor.find.seedSearchStringFromSelection: 'selection'` only seeds from
        // a non-empty selection.
        expect(
          getSelectionSearchString(
            editor,
            seedSearchStringFromNonEmptySelection: true,
          ),
          isNull,
        );
        // A non-empty selection still seeds.
        editor.setSelections(<Selection>[Selection(1, 1, 1, 3)]);
        expect(
          getSelectionSearchString(
            editor,
            seedSearchStringFromNonEmptySelection: true,
          ),
          'AB',
        );
      },
    );

    test('the option-to-seed mapping', () {
      // `StartFindAction`: never => 'none'; otherwise 'single' with
      // `seedSearchStringFromNonEmptySelection: option === 'selection'`.
      expect(
        FindStartSeedOptions.forOption(
          MonacoSeedSearchStringFromSelection.never,
        ),
        isNull,
      );
      expect(
        FindStartSeedOptions.forOption(
          MonacoSeedSearchStringFromSelection.always,
        ),
        const FindStartSeedOptions(),
      );
      expect(
        FindStartSeedOptions.forOption(
          MonacoSeedSearchStringFromSelection.singleSelection,
        ),
        const FindStartSeedOptions(seedSearchStringFromNonEmptySelection: true),
      );
      // `MatchFindAction`/`StartFindReplaceAction` pass 'none' while the find
      // widget already has a search string.
      expect(
        matchFindSeedOptions(
          MonacoSeedSearchStringFromSelection.always,
          searchStringIsEmpty: false,
        ),
        isNull,
      );
      expect(
        matchFindSeedOptions(
          MonacoSeedSearchStringFromSelection.always,
          searchStringIsEmpty: true,
        ),
        const FindStartSeedOptions(),
      );
    });
  });

  group('find start seeding (CommonFindController._start)', () {
    test('"issue #6149: Auto-escape highlighted text for search and replace '
        'regex mode"', () {
      final MonacoEditorController editor = _editor(<String>[
        'var x = (3 * 5)',
        'var y = (3 * 5)',
        'var z = (3  * 5)',
      ]);
      // Upstream: toggleRegex() then StartFindAction with the selection set.
      final FindController find = _find(
        editor,
        options: const FindOptions(regex: true),
      );
      editor.setSelections(<Selection>[Selection(1, 9, 1, 13)]);
      // `_start` escapes the seeded text when the state is a regex.
      expect(
        seedSearchStringForFindStart(
          editor,
          const FindStartSeedOptions(),
          isRegex: true,
        ),
        r'\(3 \*',
      );
      find.startFind(const FindStartOptions(seed: FindStartSeedOptions()));
      expect(find.options.searchString, r'\(3 \*');
      // The escaped literal matches lines 1 and 2 only (line 3 has two spaces).
      expect(find.matchesCount, 2);

      find.findNext();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        2,
        9,
        2,
        13,
      ]);
      find.findNext();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        1,
        9,
        1,
        13,
      ]);
    });

    test('"issue #3090: F3 does not loop with two matches on a single line" '
        '(F3 acts like Find Under Cursor)', () {
      final MonacoEditorController editor = _editor(<String>[
        'import nls = require(\'vs/nls\');',
      ]);
      editor.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 9)),
      ]);
      final FindController find = _find(editor);
      // `MatchFindAction` on an empty search string seeds the word at the
      // cursor when `seedSearchStringFromSelection` is not 'never'.
      final FindStartSeedOptions? seed = matchFindSeedOptions(
        MonacoSeedSearchStringFromSelection.always,
        searchStringIsEmpty: find.options.searchString.isEmpty,
      );
      find.startFind(FindStartOptions(seed: seed));
      expect(find.options.searchString, 'nls');
      expect(find.matchesCount, 2);

      find.findNext();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        1,
        26,
        1,
        29,
      ]);
      find.findNext();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        1,
        8,
        1,
        11,
      ]);
    });

    test(
      '"issue #1857: F3, Find Next, acts like Find Under Cursor" — an existing '
      'search string is not re-seeded',
      () {
        final MonacoEditorController editor = _editor(<String>[
          'XYZ',
          'ABC',
          'XYZ',
          'ABC',
        ]);
        editor.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 4)),
        ]);
        final FindController find = _find(
          editor,
          options: const FindOptions(searchString: 'ABC'),
        );
        // The widget still holds 'ABC'; a match action passes `'none'`.
        expect(
          matchFindSeedOptions(
            MonacoSeedSearchStringFromSelection.always,
            searchStringIsEmpty: false,
          ),
          isNull,
        );
        find.startFind(const FindStartOptions());
        expect(find.options.searchString, 'ABC');

        // F3 continues with the existing search string.
        find.findNext();
        expect(_fromRange(editor.primarySelection.getRange()), <int>[
          2,
          1,
          2,
          4,
        ]);
      },
    );

    test('"issue #47400, CMD+E supports feeding multiple line of text into the '
        'find widget"', () {
      final MonacoEditorController editor = _editor(<String>[
        'ABC',
        'ABC',
        'XYZ',
        'ABC',
        'ABC',
      ]);
      final FindController find = _find(editor);
      // `StartFindWithSelectionAction` uses the 'multiple' seed mode.
      editor.setSelections(<Selection>[Selection(1, 1, 2, 4)]);
      find.startFind(
        const FindStartOptions(seed: FindStartSeedOptions.withSelection),
      );
      expect(find.options.searchString.split('\n'), <String>['ABC', 'ABC']);
      // The multi-line search string matches both adjacent ABC/ABC blocks.
      expect(find.matchesCount, 2);
    });

    test('"issue #109756, CMD+E with empty cursor should always work"', () {
      final MonacoEditorController editor = _editor(<String>['ABC', 'ABC']);
      final FindController find = _find(editor);
      editor.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      find.startFind(
        const FindStartOptions(seed: FindStartSeedOptions.withSelection),
      );
      // `multiple` mode falls back to the word at the collapsed caret.
      expect(find.options.searchString, 'ABC');
    });

    test('"issue #38232: Find Next Selection, regex enabled"', () {
      final MonacoEditorController editor = _editor(<String>[
        '([funny]',
        '',
        '([funny]',
      ]);
      final FindController find = _find(
        editor,
        options: const FindOptions(regex: true),
      );
      editor.setSelections(<Selection>[Selection(1, 1, 1, 9)]);
      // `SelectionMatchFindAction` seeds through `getSelectionSearchString`
      // and `setSearchString`, which auto-escapes in regex mode.
      final String? seed = getSelectionSearchString(editor);
      expect(seed, '([funny]');
      find.setSearchString(seed!);
      expect(find.options.searchString, r'\(\[funny\]');
      expect(find.matchesCount, 2);

      find.findNext();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[3, 1, 3, 9]);
    });
  });

  group('updateSearchScope (IFindStartOptions.updateSearchScope)', () {
    List<String> lines = <String>[
      'var x = (3 * 5)',
      'var y = (3 * 5)',
      'var z = (3 * 5)',
    ];

    test(
      '"issue #27083: Update search scope once find widget becomes visible"',
      () {
        final MonacoEditorController editor = _editor(lines);
        final FindController find = _find(editor);
        editor.setSelections(<Selection>[Selection(1, 1, 2, 1)]);
        find.startFind(const FindStartOptions(updateSearchScope: true));
        expect(
          <List<int>>[
            for (final Range scope in find.searchScopes!) _fromRange(scope),
          ],
          <List<int>>[
            <int>[1, 1, 2, 1],
          ],
        );

        editor.setSelections(<Selection>[
          Selection(1, 1, 2, 1),
          Selection(2, 1, 2, 5),
        ]);
        find.startFind(const FindStartOptions(updateSearchScope: true));
        expect(
          <List<int>>[
            for (final Range scope in find.searchScopes!) _fromRange(scope),
          ],
          <List<int>>[
            <int>[1, 1, 2, 1],
            <int>[2, 1, 2, 5],
          ],
        );
      },
    );

    test('"issue #58604: Do not update searchScope if it is empty"', () {
      final MonacoEditorController editor = _editor(lines);
      final FindController find = _find(editor);
      editor.setSelections(<Selection>[Selection(1, 2, 1, 2)]);
      find.startFind(const FindStartOptions(updateSearchScope: true));
      expect(find.searchScopes, isNull);
    });

    test('"issue #58604: Update searchScope if it is not empty"', () {
      final MonacoEditorController editor = _editor(lines);
      final FindController find = _find(editor);
      editor.setSelections(<Selection>[Selection(1, 2, 1, 3)]);
      find.startFind(const FindStartOptions(updateSearchScope: true));
      expect(
        <List<int>>[
          for (final Range scope in find.searchScopes!) _fromRange(scope),
        ],
        <List<int>>[
          <int>[1, 2, 1, 3],
        ],
      );
    });

    test(
      '"issue #27083: Find in selection when multiple lines are selected"',
      () {
        final MonacoEditorController editor = _editor(lines);
        final FindController find = _find(editor);
        editor.setSelections(<Selection>[Selection(1, 6, 2, 1)]);
        find.startFind(const FindStartOptions(updateSearchScope: true));
        expect(
          <List<int>>[
            for (final Range scope in find.searchScopes!) _fromRange(scope),
          ],
          <List<int>>[
            <int>[1, 6, 2, 1],
          ],
        );
      },
    );

    test('the loop option flows from the start arguments', () {
      final MonacoEditorController editor = _editor(<String>['foo foo']);
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'foo'),
      );
      find.startFind(const FindStartOptions(loop: false));
      expect(find.loop, isFalse);
      expect(find.matchesCount, 2);
    });

    test('a missing loop option keeps editor.find.loop', () {
      final MonacoEditorController editor = _editor(
        <String>['foo foo'],
        options: MonacoEditorOptions(
          find: const MonacoFindOptions(loop: false),
        ),
      );
      final FindController find = _find(editor);
      expect(find.loop, isFalse);
    });
  });

  group('empty / invalid queries', () {
    test('an empty query has no matches and no navigation', () {
      final MonacoEditorController editor = _editor(<String>['foo']);
      final FindController find = _find(editor);
      expect(find.matchesCount, 0);
      expect(find.matchesPosition, 0);
      expect(find.findNext(), isFalse);
      expect(find.findPrevious(), isFalse);
      expect(find.replace(), isFalse);
      expect(find.replaceAll(), 0);
      find.selectAllMatches();
      expect(editor.primarySelection.getRange(), Range(1, 1, 1, 1));
    });

    test('an invalid regex query reports no matches instead of throwing', () {
      final MonacoEditorController editor = _editor(<String>['foo']);
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: '(', regex: true),
      );
      expect(find.matchesCount, 0);
      expect(find.findNext(), isFalse);
    });
  });

  group('autoFindInSelection (FindController._start)', () {
    // `FindController._start` switches on `editor.find.autoFindInSelection`:
    //   * 'always'  -> updateSearchScope = true
    //   * 'never'   -> updateSearchScope = false
    //   * 'multiline' -> updateSearchScope =
    //       selection.startLineNumber !== selection.endLineNumber
    test("'never' leaves Find in Selection off", () {
      expect(
        autoFindInSelectionUpdatesScope(
          MonacoAutoFindInSelection.never,
          Selection(1, 2, 1, 6),
        ),
        isFalse,
      );
      expect(
        autoFindInSelectionUpdatesScope(
          MonacoAutoFindInSelection.never,
          Selection(1, 2, 3, 6),
        ),
        isFalse,
      );
    });

    test("'always' turns Find in Selection on for any selection", () {
      // A non-empty single-line selection.
      expect(
        autoFindInSelectionUpdatesScope(
          MonacoAutoFindInSelection.always,
          Selection(1, 2, 1, 6),
        ),
        isTrue,
      );
      // A multi-line selection.
      expect(
        autoFindInSelectionUpdatesScope(
          MonacoAutoFindInSelection.always,
          Selection(1, 2, 3, 6),
        ),
        isTrue,
      );
      // An empty selection: the scope itself is only updated when some
      // selection is non-empty (`CommonFindController._start`), but the option
      // still asks for a scope update.
      expect(
        autoFindInSelectionUpdatesScope(
          MonacoAutoFindInSelection.always,
          Selection.collapsed(const Position(1, 2)),
        ),
        isTrue,
      );
    });

    test("'multiline' requires the selection to span more than one line", () {
      expect(
        autoFindInSelectionUpdatesScope(
          MonacoAutoFindInSelection.multiline,
          Selection(1, 2, 1, 6),
        ),
        isFalse,
      );
      expect(
        autoFindInSelectionUpdatesScope(
          MonacoAutoFindInSelection.multiline,
          Selection(1, 2, 2, 6),
        ),
        isTrue,
      );
    });
  });
}
