// 1:1 replay of pieceTreeTextBuffer/pieceTreeBase.ts end-to-end behavior:
// creation, insert/delete, offset<->position, line APIs, ranges, search,
// snapshots, EOL normalization, equality, large-text splitting.
// Truth: tool/ts2dart/_batch657_truth.cjs -> batch657_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/word_character_classifier.dart'
    show getMapForWordSeparators, WordCharacterClassifier;
import 'package:semi_design_flutter/src/monaco/editor/common/model.dart'
    show SearchData;
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_base.dart'
    show
        createLineStarts,
        createLineStartsFast,
        PieceTreeBase,
        StringBuffer;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch657_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

List<StringBuffer> _mkChunks(List<String> texts) => texts
    .map((String t) => StringBuffer(t, createLineStartsFast(t)))
    .toList();

const String _wordSeparators =
    '`~!@#\$%^&*()-=+[{]}|;:\'\",.<>/?';

SearchData _mkSearchData(
    String searchString, bool isRegex, bool matchCase, String? wordSeparators) {
  final RegExp regex =
      RegExp(searchString, caseSensitive: matchCase);
  final String? simpleSearch = (!isRegex && matchCase) ? searchString : null;
  final WordCharacterClassifier? classifier = wordSeparators != null
      ? getMapForWordSeparators(wordSeparators, <String>[])
      : null;
  return SearchData(regex, classifier, simpleSearch);
}

void main() {
  group('pieceTreeBase.ts (1:1 truth replay)', () {
    test('createLineStartsFast / createLineStarts', () {
      expect(jsonEncode(createLineStartsFast('a\nb\nc')), _t['ls:lf']);
      expect(jsonEncode(createLineStartsFast('a\r\nb\r\nc')), _t['ls:crlf']);
      expect(jsonEncode(createLineStartsFast('a\rb\rc')), _t['ls:cr']);
      expect(jsonEncode(createLineStartsFast('a\nb\r\nc\rd')), _t['ls:mixed']);
      final List<int> r = <int>[];
      final ls = createLineStarts(r, 'a\r\nb\tcé\nd');
      expect(jsonEncode(<Object?>[
        ls.lineStarts, ls.cr, ls.lf, ls.crlf, ls.isBasicASCII,
      ]), _t['ls:create']);
    });

    test('creation + raw/lines content + metadata', () {
      final PieceTreeBase tree =
          PieceTreeBase(_mkChunks(<String>['first line\nsecond line\nthird line']), '\n', true);
      expect(tree.getLinesRawContent(), _t['create:raw']);
      expect(jsonEncode(tree.getLinesContent()), _t['create:lines']);
      expect(tree.getLength(), _t['create:len']);
      expect(tree.getLineCount(), _t['create:lineCnt']);
      expect(tree.getEOL(), _t['create:eol']);
    });

    test('insert at middle/start/end + append fast path', () {
      final PieceTreeBase tree =
          PieceTreeBase(_mkChunks(<String>['first line\nsecond line\nthird line']), '\n', true);
      tree.insert(6, 'INSERTED ');
      expect(tree.getLinesRawContent(), _t['insert:middle']);
      tree.insert(0, 'START\n');
      expect(tree.getLinesRawContent(), _t['insert:start']);
      tree.insert(tree.getLength(), '\nEND');
      expect(tree.getLinesRawContent(), _t['insert:end']);
      tree.insert(tree.getLength(), ' tail');
      expect(tree.getLinesRawContent(), _t['insert:append']);
      expect(tree.getLineCount(), _t['insert:lineCnt']);
      expect(tree.getLength(), _t['insert:len']);
    });

    test('delete head/tail/middle/across nodes', () {
      final PieceTreeBase tree =
          PieceTreeBase(_mkChunks(<String>['first line\nsecond line\nthird line']), '\n', true);
      tree.insert(6, 'INSERTED ');
      tree.insert(0, 'START\n');
      tree.insert(tree.getLength(), '\nEND');
      tree.insert(tree.getLength(), ' tail');
      tree.delete(0, 6); // remove 'START\n'
      expect(tree.getLinesRawContent(), _t['delete:head']);
      tree.delete(tree.getLength() - 5, 5); // remove ' tail'
      expect(tree.getLinesRawContent(), _t['delete:tail']);
      tree.delete(6, 9); // remove 'INSERTED '
      expect(tree.getLinesRawContent(), _t['delete:middle']);
      tree.insert(0, 'abcdef ghij klmnop\nqrst uvwxyz\n');
      expect(tree.getLinesRawContent(), _t['delete:prep']);
      tree.delete(7, 5);
      expect(tree.getLinesRawContent(), _t['delete:across']);
    });

    test('offset <-> position mapping + char codes', () {
      final PieceTreeBase t5 =
          PieceTreeBase(_mkChunks(<String>['alpha\nbeta\ngamma\ndelta']), '\n', true);
      expect(jsonEncode(<int>[0, 6, 7, 11, 12, 17, 18, 23].map((int o) {
        final p = t5.getPositionAt(o);
        return <int>[p.lineNumber, p.column];
      }).toList()), _t['pos:offsets']);
      expect('${t5.getOffsetAt(1, 1)}|${t5.getOffsetAt(2, 3)}|${t5.getOffsetAt(4, 5)}',
          _t['pos:offAt']);
      expect(jsonEncode(<int>[1, 2, 3, 4].map((int l) {
        final int lineLen = t5.getLineLength(l);
        final int off = t5.getOffsetAt(l, 1);
        final p = t5.getPositionAt(off);
        return <int>[l, lineLen, p.lineNumber, p.column];
      }).toList()), _t['pos:roundtrip']);
      expect(jsonEncode(<int>[
        t5.getCharCode(0), t5.getCharCode(5), t5.getCharCode(6),
      ]), _t['pos:charCode']);
    });

    test('line content APIs', () {
      final PieceTreeBase t5 =
          PieceTreeBase(_mkChunks(<String>['alpha\nbeta\ngamma\ndelta']), '\n', true);
      expect(jsonEncode(<int>[1, 2, 3, 4].map((int l) => t5.getLineContent(l)).toList()),
          _t['line:content']);
      expect(jsonEncode(<int>[1, 2, 3, 4].map((int l) => t5.getLineRawContent(l)).toList()),
          _t['line:raw']);
      expect(jsonEncode(<int>[1, 2, 3, 4].map((int l) => t5.getLineLength(l)).toList()),
          _t['line:length']);
    });

    test('getValueInRange with EOL rewrite', () {
      final PieceTreeBase t5 =
          PieceTreeBase(_mkChunks(<String>['alpha\nbeta\ngamma\ndelta']), '\n', true);
      final Range range = Range(1, 3, 3, 3);
      expect(t5.getValueInRange(range), _t['range:value']);
      expect(t5.getValueInRange(range, '\r\n'), _t['range:valueEol']);
    });

    test('findMatchesLineByLine: simple / wordSeparators / regex capture',
        () {
      final PieceTreeBase t8 = PieceTreeBase(
          _mkChunks(<String>['foo bar foo\nbaz foo\nqux foo bar']), '\n', true);
      final SearchData sd1 = _mkSearchData('foo', false, true, null);
      final matches1 =
          t8.findMatchesLineByLine(Range(1, 1, 3, 12), sd1, false, 100);
      expect(jsonEncode(matches1.map((m) => <int>[
            m.range.startLineNumber, m.range.startColumn,
          ]).toList()), _t['search:simple']);

      final SearchData sd2 = _mkSearchData('foo', false, true, _wordSeparators);
      final matches2 =
          t8.findMatchesLineByLine(Range(1, 1, 3, 12), sd2, false, 100);
      expect(jsonEncode(matches2.map((m) => <int>[
            m.range.startLineNumber, m.range.startColumn,
          ]).toList()), _t['search:wordSep']);

      final SearchData sd3 = _mkSearchData('f(o+)', true, true, null);
      final matches3 =
          t8.findMatchesLineByLine(Range(1, 1, 3, 12), sd3, true, 100);
      expect(jsonEncode(matches3.map((m) => <Object?>[
            m.range.startColumn,
            m.matches == null ? null : m.matches![1],
          ]).toList()), _t['search:regexCapture']);
    });

    test('createSnapshot read sequence', () {
      final PieceTreeBase t9 = PieceTreeBase(
          _mkChunks(<String>['snapshot text\nline two']), '\n', true);
      final snap = t9.createSnapshot('BOM|');
      final List<String> parts = <String>[];
      while (true) {
        final String? part = snap.read();
        if (part == null) {
          break;
        }
        parts.add(part);
      }
      expect(jsonEncode(parts), _t['snapshot:parts']);
    });

    test('setEOL normalizes content', () {
      final PieceTreeBase t10 =
          PieceTreeBase(_mkChunks(<String>['a\r\nb\rc\nd']), '\n', false);
      t10.setEOL('\n');
      expect(jsonEncode(<Object?>[
        t10.getLinesRawContent(), t10.getEOL(), t10.getLineCount(),
      ]), _t['eol:normalized']);
      final PieceTreeBase t10b =
          PieceTreeBase(_mkChunks(<String>['x\ny']), '\n', true);
      t10b.setEOL('\r\n');
      expect(jsonEncode(<Object?>[
        t10b.getLinesRawContent(), t10b.getEOL(),
      ]), _t['eol:crlf']);
    });

    test('equal compares content regardless of chunking', () {
      final PieceTreeBase t11a =
          PieceTreeBase(_mkChunks(<String>['same content\nsecond']), '\n', true);
      final PieceTreeBase t11b = PieceTreeBase(
          _mkChunks(<String>['same ', 'content', '\nsecond']), '\n', true);
      final PieceTreeBase t11c =
          PieceTreeBase(_mkChunks(<String>['different content']), '\n', true);
      expect(t11a.equal(t11b), _t['equal:same']);
      expect(t11a.equal(t11c), _t['equal:diff']);
    });

    test('large insert splits into AverageBufferSize chunks', () {
      final PieceTreeBase t12 =
          PieceTreeBase(_mkChunks(<String>['base']), '\n', true);
      t12.insert(4, 'x' * 70000 + '\n' + 'y' * 100);
      expect(t12.getLength(), _t['large:len']);
      expect(t12.getLineContent(1).substring(0, 20), _t['large:head']);
      expect(t12.getLinesRawContent().substring(t12.getLength() - 10),
          _t['large:tail']);
    });
  });
}
