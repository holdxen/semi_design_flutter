// P5 acceptance — find runs on the engine model.
//
// With `EngineFeature.model` on, the search target is the ported `TextModel`
// itself, so line/offset conversion (including every EOL form) is the engine's.
// Compat keeps the controller adapter. Both must return identical matches.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

EngineAdoptionConfig engineModel() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{EngineFeature.model},
    );

String _fmt(List<SearchMatch> matches) => matches
    .map((SearchMatch m) => '${m.startOffset}-${m.endOffset}'
        '@${m.startLine}:${m.startColumn}')
    .join(' ');

void main() {
  group('P5 search — engine model parity', () {
    final List<({String name, String text, String query})> cases =
        <({String name, String text, String query})>[
      (name: 'single-line hit', text: 'foo bar foo', query: 'foo'),
      (name: 'multi-line hits', text: 'foo\nbar\nfoo', query: 'foo'),
      (name: 'case-insensitive', text: 'Foo foo FOO', query: 'foo'),
      (name: 'no hit', text: 'abc', query: 'xyz'),
      (name: 'empty line in between', text: 'a\n\nb', query: 'b'),
    ];

    for (final ({String name, String text, String query}) c in cases) {
      test(c.name, () {
        MonacoEditorController make(EngineAdoptionConfig adoption) =>
            MonacoEditorController(text: c.text, adoption: adoption);

        final MonacoEditorController compat =
            make(EngineAdoptionConfig.compat);
        final MonacoEditorController engine = make(engineModel());
        addTearDown(compat.dispose);
        addTearDown(engine.dispose);

        final List<SearchMatch> a =
            SearchModel.find(compat, query: c.query);
        final List<SearchMatch> b = SearchModel.find(engine, query: c.query);
        expect(_fmt(b), _fmt(a), reason: 'engine search must match compat');
      });
    }
  });

  group('P5 search — offsets and ranges', () {
    test('offsets line up with the document', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'abc\ndef',
        adoption: engineModel(),
      );
      addTearDown(c.dispose);

      final List<SearchMatch> matches = SearchModel.find(c, query: 'def');
      expect(matches, hasLength(1));
      final SearchMatch m = matches.single;
      expect(m.startOffset, 4, reason: 'after "abc\\n"');
      expect(m.endOffset, 7);
      expect(m.startLine, 2);
      expect(m.startColumn, 1);
      expect(m.endColumn, 4);
    });

    test('regex search finds groups', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'id1 id22 id333',
        adoption: engineModel(),
      );
      addTearDown(c.dispose);

      final List<SearchMatch> matches =
          SearchModel.find(c, query: r'id\d+', regex: true);
      expect(matches, hasLength(3));
      expect(matches.map((SearchMatch m) => m.endOffset - m.startOffset),
          <int>[3, 4, 5]);
    });

    test('whole-word search filters partial hits', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'cat category cat',
        adoption: engineModel(),
      );
      addTearDown(c.dispose);

      final List<SearchMatch> all = SearchModel.find(c, query: 'cat');
      final List<SearchMatch> word =
          SearchModel.find(c, query: 'cat', wholeWord: true);
      expect(all.length, greaterThan(word.length));
      expect(word, hasLength(2));
    });

    test('matchCase is honoured', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'Foo foo',
        adoption: engineModel(),
      );
      addTearDown(c.dispose);

      expect(SearchModel.find(c, query: 'foo', matchCase: true), hasLength(1));
      expect(SearchModel.find(c, query: 'foo', matchCase: false), hasLength(2));
    });
  });
}
