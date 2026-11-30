import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void _expectConsistent(DiffModel m, String original, String modified) {
  expect(m.originalLines.where((DiffLine l) => l.type != DiffLineType.insert).length,
      original.split('\n').length);
  expect(m.modifiedLines.where((DiffLine l) => l.type != DiffLineType.delete).length,
      modified.split('\n').length);
  expect(m.added,
      m.modifiedLines.where((DiffLine l) => l.type == DiffLineType.insert).length);
  expect(m.removed,
      m.originalLines.where((DiffLine l) => l.type == DiffLineType.delete).length);
  final List<String> orig = m.originalLines
      .where((DiffLine l) => l.type != DiffLineType.insert)
      .map((DiffLine l) => l.text)
      .toList();
  final List<String> mod = m.modifiedLines
      .where((DiffLine l) => l.type != DiffLineType.delete)
      .map((DiffLine l) => l.text)
      .toList();
  expect(orig, original.split('\n'));
  expect(mod, modified.split('\n'));
}

List<SearchMatch> _search(String text,
        {required String query,
        bool matchCase = false,
        bool wholeWord = false,
        bool regex = false}) =>
    SearchModel.find(
      MonacoEditorController(text: text),
      query: query,
      matchCase: matchCase,
      wholeWord: wholeWord,
      regex: regex,
    );

void main() {
  group('diff uses the ported line diff computer', () {
    test('insert / delete / replace produce consistent line models', () {
      final List<(String, String)> cases = <(String, String)>[
        ('a\nb\nc', 'a\nx\nc'),
        ('a\nb\nc\n', 'a\nc\n'),
        ('a\nb', 'a\nb\nc'),
        ('', 'x'),
        ('x', ''),
        ('a\nb\nc\nd', 'd\nc\nb\na'),
        ('one\ntwo\nthree\nfour', 'one\n2\n3\nfour'),
      ];
      for (final (String a, String b) in cases) {
        final DiffModel m = DiffModel.compute(a, b);
        _expectConsistent(m, a, b);
      }
    });

    test('single-line change keeps all other lines equal', () {
      final List<String> lines =
          List<String>.generate(200, (int i) => 'line $i').toList();
      final String a = lines.join('\n');
      lines[100] = 'changed';
      final String b = lines.join('\n');
      final DiffModel m = DiffModel.compute(a, b);
      expect(m.added, 1);
      expect(m.removed, 1);
      expect(m.originalLines.where((DiffLine l) => l.type == DiffLineType.equal).length,
          199);
      _expectConsistent(m, a, b);
    });

    test('identical documents report no changes', () {
      final DiffModel m = DiffModel.compute('a\nb\nc', 'a\nb\nc');
      expect(m.isIdentical, isTrue);
      expect(m.added, 0);
      expect(m.removed, 0);
      _expectConsistent(m, 'a\nb\nc', 'a\nb\nc');
    });
  });

  group('search uses the ported TextModelSearch', () {
    test('case sensitivity', () {
      expect(_search('foo Foo FOO', query: 'foo').length, 3);
      expect(_search('foo Foo FOO', query: 'foo', matchCase: true).length, 1);
    });

    test('whole word uses Monaco word separators', () {
      final List<SearchMatch> m =
          _search('foo foobar bar_foo', query: 'foo', wholeWord: true);
      expect(m.length, 1);
      expect(m.single.startColumn, 1);
    });

    test('regex and multiline regex', () {
      expect(_search('a1 b2 c3', query: r'\b[a-z]\d\b', regex: true).length, 3);
      final List<SearchMatch> multi =
          _search('one\ntwo\nthree', query: r'one\ntwo', regex: true);
      expect(multi, hasLength(1));
      expect(multi.single.startLine, 1);
      expect(multi.single.endLine, 2);
      expect(multi.single.endColumn, 4);
    });

    test('offsets and positions agree, including surrogate pairs', () {
      const String text = '😀 foo\nbar foo';
      final List<SearchMatch> m = _search(text, query: 'foo');
      expect(m, hasLength(2));
      expect(m[0].startOffset, 3);
      expect(m[0].startColumn, 4);
      expect(m[0].startLine, 1);
      expect(m[1].startLine, 2);
      expect(text.substring(m[0].startOffset, m[0].endOffset), 'foo');
      expect(m[1].startOffset, 11);
    });

    test('invalid regex yields no matches instead of throwing', () {
      expect(_search('abc', query: '(', regex: true), isEmpty);
    });
  });
}