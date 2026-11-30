import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('SearchModel', () {
    final MonacoEditorController c = MonacoEditorController(
      text: 'foo bar foo\nFOO baz',
    );
    tearDownAll(c.dispose);

    test('plain, case-sensitive', () {
      final List<SearchMatch> m =
          SearchModel.find(c, query: 'foo', matchCase: true);
      expect(m.length, 2);
      expect(m[0].startLine, 1);
      expect(m[0].startColumn, 1);
      expect(m[1].startColumn, 9);
    });

    test('plain, case-insensitive', () {
      final List<SearchMatch> m = SearchModel.find(c, query: 'foo');
      expect(m.length, 3);
      expect(m[2].startLine, 2);
    });

    test('whole word', () {
      final MonacoEditorController t =
          MonacoEditorController(text: 'foobar foo');
      final List<SearchMatch> m =
          SearchModel.find(t, query: 'foo', wholeWord: true);
      expect(m.length, 1);
      expect(m.single.startColumn, 8);
      t.dispose();
    });

    test('regex', () {
      final List<SearchMatch> m =
          SearchModel.find(c, query: r'f.o', regex: true);
      expect(m.length, 3);
    });

    test('empty query → no matches', () {
      expect(SearchModel.find(c, query: ''), isEmpty);
    });
  });

  group('FindController', () {
    test('query → matches + highlights; next/previous cycle', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'foo foo foo');
      final FindController f = FindController(controller: c);

      f.setQuery('foo');
      expect(f.matchCount, 3);
      expect(f.currentIndex, 0);
      expect(c.searchMatches.length, 3);
      expect(c.currentSearchMatch, 0);
      expect(c.selectionOffsets.start, 0);

      f.next();
      expect(f.currentIndex, 1);
      expect(c.selectionOffsets.start, 4);

      f.next();
      f.next(); // wrap to 0
      expect(f.currentIndex, 0);

      f.previous(); // wrap to 2
      expect(f.currentIndex, 2);

      expect(f.statusLabel, '3/3');
      f.dispose();
      expect(c.searchMatches, isEmpty);
      c.dispose();
    });

    test('options change recomputes', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'Foo foo');
      final FindController f = FindController(controller: c);
      f.setQuery('foo');
      expect(f.matchCount, 2);
      f.setMatchCase(true);
      expect(f.matchCount, 1);
      f.dispose();
      c.dispose();
    });
  });

  group('Find UI', () {
    testWidgets('toggle find shows FindBar and searches', (WidgetTester tester) async {
      final MonacoEditorController c =
          MonacoEditorController(text: 'foo bar\nfoo baz');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 300,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      c.setFindVisible(true);
      await tester.pump();
      expect(find.byType(FindBar), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'foo');
      await tester.pump();
      expect(c.searchMatches.length, 2);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });
}
