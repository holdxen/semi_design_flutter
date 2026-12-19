// Upstream-derived tests for find replace / replace-all / select-all-matches.
//
// Each case is a port of a test in
// `src/vs/editor/contrib/find/test/browser/findModel.test.ts` at upstream
// commit `bfbf12b35b9`, driving `FindModelBoundToEditorModel` (replace(),
// replaceAll(), selectAllMatches()) on a real editor. The fixture text and the
// expected line contents / cursor / match decorations are transcribed from the
// upstream assertions.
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

MonacoEditorController _editor() =>
    MonacoEditorController(text: _text, languageId: 'plaintext');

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
  group('replace()', () {
    test('"replace hello" replaces only a selected match and advances', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'hello',
          replaceString: 'hi',
          wholeWord: true,
        ),
      );
      const List<List<int>> decorations = <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[6, 27, 6, 32],
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
      ];
      expect(_ranges(find.matches), decorations);

      // Upstream `MoveTo({ position: new Position(6, 20) })`.
      editor.setSelections(<Selection>[Selection.collapsed(Position(6, 20))]);
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        6,
        20,
        6,
        20,
      ]);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hello world, Hello!" << endl;',
      );

      // The selection does not sit on a match yet: the next match is selected
      // and nothing is replaced.
      find.replace();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        6,
        27,
        6,
        32,
      ]);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hello world, Hello!" << endl;',
      );

      // The selection now sits on a match: it is replaced and the selection
      // advances to the following match.
      find.replace();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        7,
        14,
        7,
        19,
      ]);
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
      ]);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hello world, hi!" << endl;',
      );

      find.replace();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        8,
        14,
        8,
        19,
      ]);
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[8, 14, 8, 19],
      ]);
      expect(
        editor.model.getLineContent(7),
        '    cout << "hi world again" << endl;',
      );

      find.replace();
      // The last match wraps back to the first remaining one.
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        6,
        14,
        6,
        19,
      ]);
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
      ]);
      expect(
        editor.model.getLineContent(8),
        '    cout << "hi world again" << endl;',
      );

      find.replace();
      expect(_ranges(find.matches), const <List<int>>[]);
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        6,
        16,
        6,
        16,
      ]);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hi world, hi!" << endl;',
      );
    });

    test('"replace bla" walks adjacent matches on one line', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'bla', replaceString: 'ciao'),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[11, 4, 11, 7],
        <int>[11, 7, 11, 10],
        <int>[11, 10, 11, 13],
      ]);

      // Nothing is selected: select the first match.
      find.replace();
      expect(_ranges(find.matches), const <List<int>>[
        <int>[11, 4, 11, 7],
        <int>[11, 7, 11, 10],
        <int>[11, 10, 11, 13],
      ]);
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        11,
        4,
        11,
        7,
      ]);
      expect(editor.model.getLineContent(11), '// blablablaciao');

      find.replace();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        11,
        8,
        11,
        11,
      ]);
      expect(_ranges(find.matches), const <List<int>>[
        <int>[11, 8, 11, 11],
        <int>[11, 11, 11, 14],
      ]);
      expect(editor.model.getLineContent(11), '// ciaoblablaciao');

      find.replace();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        11,
        12,
        11,
        15,
      ]);
      expect(_ranges(find.matches), const <List<int>>[
        <int>[11, 12, 11, 15],
      ]);
      expect(editor.model.getLineContent(11), '// ciaociaoblaciao');

      find.replace();
      expect(_ranges(find.matches), const <List<int>>[]);
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        11,
        16,
        11,
        16,
      ]);
      expect(editor.model.getLineContent(11), '// ciaociaociaociao');
    });

    test('"replace when search string has look ahed regex"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: r'hello(?=\sworld)',
          replaceString: 'hi',
          regex: true,
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
      ]);

      find.replace();
      // Selects (and thereby highlights) the first match without replacing.
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        6,
        14,
        6,
        19,
      ]);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hello world, Hello!" << endl;',
      );

      find.replace();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        7,
        14,
        7,
        19,
      ]);
      expect(_ranges(find.matches), const <List<int>>[
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
      ]);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hi world, Hello!" << endl;',
      );
    });
  });

  group('replaceAll()', () {
    test('"replaceAll hello" replaces every match in one command', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'hello',
          replaceString: 'hi',
          wholeWord: true,
        ),
      );
      editor.setSelections(<Selection>[Selection.collapsed(Position(6, 20))]);
      expect(find.matchesCount, 4);

      expect(find.replaceAll(), 4);
      // The tracked selection moved left with the replacement before it.
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        6,
        17,
        6,
        17,
      ]);
      expect(_ranges(find.matches), const <List<int>>[]);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hi world, hi!" << endl;',
      );
      expect(
        editor.model.getLineContent(7),
        '    cout << "hi world again" << endl;',
      );
      expect(
        editor.model.getLineContent(8),
        '    cout << "hi world again" << endl;',
      );
    });

    test('"replaceAll two spaces with one space" merges touching edits', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: '  ', replaceString: ' '),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 1, 6, 3],
        <int>[6, 3, 6, 5],
        <int>[7, 1, 7, 3],
        <int>[7, 3, 7, 5],
        <int>[8, 1, 8, 3],
        <int>[8, 3, 8, 5],
        <int>[9, 1, 9, 3],
        <int>[9, 3, 9, 5],
      ]);

      expect(find.replaceAll(), 8);
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 1, 6, 3],
        <int>[7, 1, 7, 3],
        <int>[8, 1, 8, 3],
        <int>[9, 1, 9, 3],
      ]);
      expect(
        editor.model.getLineContent(6),
        '  cout << "hello world, Hello!" << endl;',
      );
      expect(
        editor.model.getLineContent(7),
        '  cout << "hello world again" << endl;',
      );
      expect(
        editor.model.getLineContent(8),
        '  cout << "Hello world again" << endl;',
      );
      expect(
        editor.model.getLineContent(9),
        '  cout << "helloworld again" << endl;',
      );
    });

    test('"replaceAll bla"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'bla', replaceString: 'ciao'),
      );
      expect(find.replaceAll(), 3);
      expect(_ranges(find.matches), const <List<int>>[]);
      expect(editor.model.getLineContent(11), '// ciaociaociaociao');
      expect(_fromRange(editor.primarySelection.getRange()), <int>[1, 1, 1, 1]);
    });

    test(r'"replaceAll bla with \t\n" expands into new lines', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'bla',
          replaceString: r'<\n\t>',
          regex: true,
        ),
      );
      expect(find.replaceAll(), 3);
      expect(_ranges(find.matches), const <List<int>>[]);
      expect(editor.model.getLineContent(11), '// <');
      expect(editor.model.getLineContent(12), '\t><');
      expect(editor.model.getLineContent(13), '\t><');
      expect(editor.model.getLineContent(14), '\t>ciao');
    });

    test('"issue #3516" keeps the cursor where the selection was', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'include',
          replaceString: 'bar',
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[2, 2, 2, 9],
        <int>[3, 2, 3, 9],
      ]);
      expect(find.replaceAll(), 2);
      expect(_fromRange(editor.primarySelection.getRange()), <int>[1, 1, 1, 1]);
      expect(editor.model.getLineContent(2), '#bar "cool.h"');
      expect(editor.model.getLineContent(3), '#bar <iostream>');
    });

    test('"replaceAll when search string has look ahed regex"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: r'hello(?=\sworld)',
          replaceString: 'hi',
          regex: true,
        ),
      );
      expect(find.replaceAll(), 3);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hi world, Hello!" << endl;',
      );
      expect(
        editor.model.getLineContent(7),
        '    cout << "hi world again" << endl;',
      );
      expect(
        editor.model.getLineContent(8),
        '    cout << "hi world again" << endl;',
      );
      expect(_ranges(find.matches), const <List<int>>[]);
    });

    test(
      '"replaceAll when search string has look ahed regex and replace string '
      'has capturing groups"',
      () {
        final MonacoEditorController editor = _editor();
        final FindController find = _find(
          editor,
          options: const FindOptions(
            searchString: r'wo(rl)d(?=.*;$)',
            replaceString: r'gi$1',
            regex: true,
          ),
        );
        // The look-ahead `(?=.*;$)` matches the text before the line-final
        // semicolon; the fixture lines 6..9 all end with `;`.
        expect(_ranges(find.matches), const <List<int>>[
          <int>[6, 20, 6, 25],
          <int>[7, 20, 7, 25],
          <int>[8, 20, 8, 25],
          <int>[9, 19, 9, 24],
        ]);
        expect(find.replaceAll(), 4);
        expect(
          editor.model.getLineContent(6),
          '    cout << "hello girl, Hello!" << endl;',
        );
        expect(
          editor.model.getLineContent(7),
          '    cout << "hello girl again" << endl;',
        );
        expect(
          editor.model.getLineContent(8),
          '    cout << "Hello girl again" << endl;',
        );
        expect(
          editor.model.getLineContent(9),
          '    cout << "hellogirl again" << endl;',
        );
        expect(_ranges(find.matches), const <List<int>>[]);
      },
    );

    test('"replaceAll preserving case" (preserveCase re-cases the static '
        'replacement)', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'hello',
          replaceString: 'goodbye',
          preserveCase: true,
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[6, 27, 6, 32],
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
        <int>[9, 14, 9, 19],
      ]);
      expect(find.replaceAll(), 5);
      expect(
        editor.model.getLineContent(6),
        '    cout << "goodbye world, Goodbye!" << endl;',
      );
      expect(
        editor.model.getLineContent(7),
        '    cout << "goodbye world again" << endl;',
      );
      expect(
        editor.model.getLineContent(8),
        '    cout << "Goodbye world again" << endl;',
      );
      expect(
        editor.model.getLineContent(9),
        '    cout << "goodbyeworld again" << endl;',
      );
      expect(_ranges(find.matches), const <List<int>>[]);
      expect(_fromRange(editor.primarySelection.getRange()), <int>[1, 1, 1, 1]);
    });

    test('"issue #18711 replaceAll with empty string"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'hello',
          replaceString: '',
          wholeWord: true,
        ),
      );
      expect(find.replaceAll(), 4);
      expect(_ranges(find.matches), const <List<int>>[]);
      expect(
        editor.model.getLineContent(6),
        '    cout << " world, !" << endl;',
      );
      expect(
        editor.model.getLineContent(7),
        '    cout << " world again" << endl;',
      );
      expect(
        editor.model.getLineContent(8),
        '    cout << " world again" << endl;',
      );
    });

    test('"issue #32522 replaceAll with ^ on more than 1000 matches"', () {
      // Upstream builds 1100 `line<n>\n` chunks; the model therefore has
      // 1101 lines and `^` matches at each of them.
      final StringBuffer initialText = StringBuffer();
      for (int i = 0; i < 1100; i++) {
        initialText.write('line$i\n');
      }
      final MonacoEditorController editor = MonacoEditorController(
        text: initialText.toString(),
        languageId: 'plaintext',
      );
      addTearDown(editor.dispose);
      final FindController find = FindController(
        editor,
        options: const FindOptions(
          searchString: '^',
          replaceString: 'a ',
          regex: true,
        ),
      );
      addTearDown(find.dispose);

      expect(find.replaceAll(), 1101);
      final StringBuffer expectedText = StringBuffer();
      for (int i = 0; i < 1100; i++) {
        expectedText.write('a line$i\n');
      }
      expectedText.write('a ');
      expect(editor.value, expectedText.toString());
    });

    test('"issue #19740 Find and replace capture group/backreference inserts '
        '`undefined` instead of empty string"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: r'hello(z)?',
          replaceString: r'hi$1',
          regex: true,
          matchCase: true,
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[7, 14, 7, 19],
        <int>[9, 14, 9, 19],
      ]);
      expect(find.replaceAll(), 3);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hi world, Hello!" << endl;',
      );
      expect(
        editor.model.getLineContent(7),
        '    cout << "hi world again" << endl;',
      );
      expect(
        editor.model.getLineContent(9),
        '    cout << "hiworld again" << endl;',
      );
      expect(_ranges(find.matches), const <List<int>>[]);
    });

    test('"replaceAll when search string is multiline and has look ahed regex '
        'and replace string has capturing groups"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: r'wo(rl)d(.*;\n)(?=.*hello)',
          replaceString: r'gi$1$2',
          regex: true,
          matchCase: true,
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 20, 7, 1],
        <int>[8, 20, 9, 1],
      ]);
      expect(find.replaceAll(), 2);
      expect(
        editor.model.getLineContent(6),
        '    cout << "hello girl, Hello!" << endl;',
      );
      expect(
        editor.model.getLineContent(8),
        '    cout << "Hello girl again" << endl;',
      );
      expect(_ranges(find.matches), const <List<int>>[]);
    });

    test('replaceAll is not limited by MATCHES_LIMIT', () {
      // `FindModelBoundToEditorModel.replaceAll()` re-runs `_findMatches` with
      // `MAX_SAFE_SMALL_INTEGER` (or the whole-document regex path), so every
      // occurrence is replaced even when the highlighted count is capped at
      // MATCHES_LIMIT = 19999.
      final String text = List<String>.filled(20001, 'a').join();
      final MonacoEditorController editor = MonacoEditorController(
        text: text,
        languageId: 'plaintext',
      );
      addTearDown(editor.dispose);
      final FindController find = FindController(
        editor,
        options: const FindOptions(searchString: 'a', replaceString: 'b'),
      );
      addTearDown(find.dispose);

      expect(find.matchesCount, 19999);
      expect(find.replaceAll(), 20001);
      expect(editor.value, List<String>.filled(20001, 'b').join());
      expect(_ranges(find.matches), const <List<int>>[]);
    });
  });

  group('selectAllMatches()', () {
    test('"selectAllMatches" selects every match in document order', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'hello',
          replaceString: 'hi',
          wholeWord: true,
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[6, 27, 6, 32],
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
      ]);

      find.selectAllMatches();
      expect(
        <List<int>>[
          for (final Selection selection in editor.selections)
            _fromRange(selection.getRange()),
        ],
        const <List<int>>[
          <int>[6, 14, 6, 19],
          <int>[6, 27, 6, 32],
          <int>[7, 14, 7, 19],
          <int>[8, 14, 8, 19],
        ],
      );
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        6,
        14,
        6,
        19,
      ]);
    });

    test('"issue #14143 selectAllMatches should maintain primary cursor if '
        'feasible"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'hello',
          replaceString: 'hi',
          wholeWord: true,
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[6, 27, 6, 32],
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
      ]);

      editor.setSelections(<Selection>[Selection(7, 14, 7, 19)]);
      find.selectAllMatches();

      // The editor selection that is one of the matches stays primary.
      expect(
        <List<int>>[
          for (final Selection selection in editor.selections)
            _fromRange(selection.getRange()),
        ],
        const <List<int>>[
          <int>[7, 14, 7, 19],
          <int>[6, 14, 6, 19],
          <int>[6, 27, 6, 32],
          <int>[8, 14, 8, 19],
        ],
      );
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        7,
        14,
        7,
        19,
      ]);
    });
  });

  group('content changes', () {
    test('"listens to model content changes" drops stale decorations', () async {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(
          searchString: 'hello',
          replaceString: 'hi',
          wholeWord: true,
        ),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[6, 14, 6, 19],
        <int>[6, 27, 6, 32],
        <int>[7, 14, 7, 19],
        <int>[8, 14, 8, 19],
      ]);

      // Upstream `model.setValue('hello\nhi')` flushes the model and
      // schedules `research` through the 100ms `_updateDecorationsScheduler`
      // (`findModel.ts:105-111,133`); the port matches that debounce. The
      // scheduled result: the new text keeps one whole-word match.
      editor.value = 'hello\nhi';
      // The debounce fires after 100ms.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(_ranges(find.matches), const <List<int>>[
        <int>[1, 1, 1, 6],
      ]);
      expect(_fromRange(editor.primarySelection.getRange()), <int>[1, 1, 1, 1]);
    });

    test('"issue #1914: NPE when there is only one find match"', () {
      final MonacoEditorController editor = _editor();
      final FindController find = _find(
        editor,
        options: const FindOptions(searchString: 'cool.h'),
      );
      expect(_ranges(find.matches), const <List<int>>[
        <int>[2, 11, 2, 17],
      ]);

      find.findNext();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        2,
        11,
        2,
        17,
      ]);
      find.findNext();
      expect(_fromRange(editor.primarySelection.getRange()), <int>[
        2,
        11,
        2,
        17,
      ]);
    });
  });
}
