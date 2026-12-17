// Upstream-derived tests for the find option combinations (matchCase /
// wholeWord / regex / multiline) at the service layer.
//
// Ports of `src/vs/editor/contrib/find/test/browser/findController.test.ts`
// (`matchCase`, `wholeWord`) and of the option interactions asserted by
// `findModel.test.ts` at upstream commit `bfbf12b35b9`. The upstream tests read
// the selection the find model moved to after the search string changed with
// `moveCursor: true`; here that is
// `updateOptions(..., moveCursor: true)` plus `primarySelection`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

List<int> _fromRange(Range range) => <int>[
  range.startLineNumber,
  range.startColumn,
  range.endLineNumber,
  range.endColumn,
];

MonacoEditorController _editor(List<String> lines) {
  final MonacoEditorController editor = MonacoEditorController(
    text: lines.join('\n'),
    languageId: 'plaintext',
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
  test('"matchCase" — only the case-exact match is highlighted', () {
    final MonacoEditorController editor = _editor(<String>[
      'abc',
      'ABC',
      'XYZ',
      'ABC',
    ]);
    final FindController find = _find(editor);
    // Upstream: a pending `editor.matchCase` preference is applied when the
    // widget opens; typing 'ABC' then highlights the second line.
    find.updateOptions(
      const FindOptions(searchString: 'ABC', matchCase: true),
      moveCursor: true,
    );
    expect(find.matchesCount, 2);
    expect(_fromRange(editor.primarySelection.getRange()), <int>[2, 1, 2, 4]);
  });

  test('"wholeWord" — only the whole-word match is highlighted', () {
    final MonacoEditorController editor = _editor(<String>[
      'ABC',
      'AB',
      'XYZ',
      'ABC',
    ]);
    final FindController find = _find(editor);
    find.updateOptions(
      const FindOptions(searchString: 'AB', wholeWord: true),
      moveCursor: true,
    );
    expect(find.matchesCount, 1);
    expect(_fromRange(editor.primarySelection.getRange()), <int>[2, 1, 2, 3]);
  });

  test('matchCase and wholeWord combine', () {
    // Upstream `findModel.test.ts` "find model next": 'hello' with wholeWord
    // excludes 'helloworld'; matchCase excludes 'Hello'.
    final MonacoEditorController editor = _editor(<String>[
      'hello world, Hello!',
      'hello world again',
      'Hello world again',
      'helloworld again',
    ]);
    final FindController find = _find(
      editor,
      options: const FindOptions(searchString: 'hello', wholeWord: true),
    );
    expect(find.matchesCount, 4);
    find.updateOptions(
      const FindOptions(
        searchString: 'hello',
        wholeWord: true,
        matchCase: true,
      ),
    );
    expect(find.matchesCount, 2);
    find.updateOptions(
      const FindOptions(searchString: 'hello', matchCase: true),
    );
    expect(find.matchesCount, 3);
  });

  test('a plain query containing a newline becomes a multiline search', () {
    // `SearchParams.parseSearchRequest`: a non-regex search string with a
    // newline is searched across lines (`isMultiline`).
    final MonacoEditorController editor = _editor(<String>[
      'foo',
      'bar',
      'foo',
      'bar',
    ]);
    final FindController find = _find(
      editor,
      options: const FindOptions(searchString: 'foo\nbar'),
    );
    expect(find.matchesCount, 2);
    expect(_fromRange(find.matches.first.range), <int>[1, 1, 2, 4]);
  });

  test('the regex flag changes whole-word escaping', () {
    // `SearchParams` turns on `wholeWord` through the regex text itself; a
    // plain 'AB' with wholeWord must not match 'ABC' even in regex mode.
    final MonacoEditorController editor = _editor(<String>['ABC', 'AB']);
    final FindController find = _find(
      editor,
      options: const FindOptions(searchString: r'\bAB\b', regex: true),
    );
    expect(find.matchesCount, 1);
    expect(_fromRange(find.matches.first.range), <int>[2, 1, 2, 3]);
  });
}
