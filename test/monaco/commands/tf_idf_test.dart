// TF-IDF ranking used for quick command "similar commands", MON-F-45.
//
// Derived from upstream `src/vs/base/test/common/tfIdf.test.ts`: the calculator,
// term splitting and normalization must rank documents the same way so the
// palette's `> 0.5` / at-most-5 tiers behave like
// `AbstractCommandsQuickAccessProvider`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/tf_idf.dart';

TfIdfDocument _doc(String key, Object content) => TfIdfDocument(
  key: key,
  textChunks: content is List<String> ? content : <String>[content as String],
);

List<String> _scoreKeys(List<TfIdfScore> scores) {
  final List<TfIdfScore> sorted = <TfIdfScore>[...scores]
    ..sort((TfIdfScore a, TfIdfScore b) {
      final int byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.key.compareTo(b.key);
    });
  return <String>[for (final TfIdfScore score in sorted) score.key];
}

void main() {
  group('TfIdfCalculator', () {
    test('returns no scores without documents', () {
      expect(TfIdfCalculator().calculateScores('something'), isEmpty);
    });

    test('returns no scores for a term that is not in a document', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[_doc('A', 'cat dog fish')]);
      expect(tfidf.calculateScores('elepant'), isEmpty);
    });

    test('scores the document with an exact match', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          _doc('A', 'cat dog cat'),
          _doc('B', 'cat fish'),
        ]);
      expect(_scoreKeys(tfidf.calculateScores('dog')), <String>['A']);
    });

    test('ranks more matches first', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          _doc('/A', 'cat dog cat'),
          _doc('/B', 'cat fish'),
          _doc('/C', 'frog'),
        ]);
      expect(_scoreKeys(tfidf.calculateScores('cat')), <String>['/A', '/B']);
      final TfIdfCalculator all = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          _doc('/A', 'cat dog cat cat'),
          _doc('/B', 'cat fish'),
          _doc('/C', 'frog cat cat'),
        ]);
      expect(_scoreKeys(all.calculateScores('cat')), <String>['/A', '/C', '/B']);
    });

    test('weighs less common terms higher', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          _doc('/A', 'cat dog cat'),
          _doc('/B', 'fish'),
          _doc('/C', 'cat cat cat cat'),
          _doc('/D', 'cat fish'),
        ]);
      expect(
        _scoreKeys(tfidf.calculateScores('cat the dog')),
        <String>['/A', '/C', '/D'],
      );
    });

    test('weighs chunks with less common terms higher', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          _doc('/A', <String>['cat dog cat', 'fish']),
          _doc('/B', <String>['cat cat cat cat dog', 'dog']),
        ]);
      expect(_scoreKeys(tfidf.calculateScores('cat')), <String>['/B', '/A']);
      expect(_scoreKeys(tfidf.calculateScores('dog')), <String>['/A', '/B', '/B']);
      expect(
        _scoreKeys(tfidf.calculateScores('cat the dog')),
        <String>['/B', '/A', '/B'],
      );
      expect(_scoreKeys(tfidf.calculateScores('lake fish')), <String>['/A']);
    });

    test('ignores case and punctuation', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          _doc('/A', 'Cat doG.cat'),
          _doc('/B', 'cAt fiSH'),
          _doc('/C', 'frOg'),
        ]);
      expect(
        _scoreKeys(tfidf.calculateScores('. ,CaT!  ')),
        <String>['/A', '/B'],
      );
    });

    test('matches camelCase words', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[
          _doc('/A', 'catDog cat'),
          _doc('/B', 'fishCatFish'),
          _doc('/C', 'frogcat'),
        ]);
      expect(_scoreKeys(tfidf.calculateScores('catDOG')), <String>['/A', '/B']);
    });

    test('does not match a deleted document', () {
      final TfIdfDocument docA = _doc('/A', 'cat dog cat');
      final TfIdfDocument docB = _doc('/B', 'cat fish');
      final TfIdfDocument docC = _doc('/C', 'frog');
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[docA, docB, docC]);
      expect(_scoreKeys(tfidf.calculateScores('cat')), <String>['/A', '/B']);
      tfidf.deleteDocument(docA.key);
      expect(_scoreKeys(tfidf.calculateScores('cat')), <String>['/B']);
      tfidf.deleteDocument(docC.key);
      expect(_scoreKeys(tfidf.calculateScores('cat')), <String>['/B']);
      tfidf.deleteDocument(docB.key);
      expect(tfidf.calculateScores('cat'), isEmpty);
    });

    test('updateDocuments replaces an existing document', () {
      final TfIdfCalculator tfidf = TfIdfCalculator()
        ..updateDocuments(<TfIdfDocument>[_doc('/A', 'cat dog')]);
      expect(tfidf.calculateScores('cat'), isNotEmpty);
      tfidf.updateDocuments(<TfIdfDocument>[_doc('/A', 'fish')]);
      expect(tfidf.calculateScores('cat'), isEmpty);
      expect(tfidf.calculateScores('fish'), isNotEmpty);
    });
  });

  group('term splitting', () {
    test('requires at least three letters starting with a letter', () {
      expect(TfIdfCalculator.splitTerms('a ab abc abcd'), <String>['abc', 'abcd']);
      expect(TfIdfCalculator.splitTerms('1abc abc1'), <String>['abc1']);
      expect(TfIdfCalculator.splitTerms('AB CDEF'), <String>['cdef']);
    });

    test('splits camel case parts of at least three letters', () {
      expect(
        TfIdfCalculator.splitTerms('fooBarBaz'),
        <String>['foobarbaz', 'foo', 'bar', 'baz'],
      );
      expect(TfIdfCalculator.splitTerms('aBc'), <String>['abc']);
    });

    test('keeps CJK and accented runs as terms', () {
      expect(TfIdfCalculator.splitTerms('撤销命令'), <String>['撤销命令']);
      expect(TfIdfCalculator.splitTerms('résumé'), <String>['résumé']);
    });
  });

  group('normalizeTfIdfScores', () {
    test('sorts descending and normalizes into [0, 1]', () {
      final List<NormalizedTfIdfScore> normalized = normalizeTfIdfScores(<TfIdfScore>[
        const TfIdfScore('low', 1),
        const TfIdfScore('high', 4),
        const TfIdfScore('mid', 2),
      ]);
      expect(normalized.map((NormalizedTfIdfScore s) => s.key), <String>[
        'high',
        'mid',
        'low',
      ]);
      expect(normalized.first.score, 1);
      expect(normalized[1].score, 0.5);
      expect(normalized.last.score, 0.25);
    });

    test('empty input stays empty', () {
      expect(normalizeTfIdfScores(const <TfIdfScore>[]), isEmpty);
    });
  });
}
