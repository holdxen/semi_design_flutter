// Upstream-derived acceptance tests for the piece-tree buffer.
//
// Every expected value in this file comes from a frozen capture of the real
// Upstream runtime (VS Code HEAD `src/vs/editor/common/model/pieceTreeTextBuffer/*.ts`),
// replayed from the scenarios in
// `src/vs/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts`.
// The capture is produced by `reference/capture_upstream_textbuffer.mts`; see
// `reference/upstream_piece_tree_reference.json` for commit/hash provenance.
//
// The randomized tests mirror the Upstream "random is unsupervised" suite and
// use the Upstream test's own oracle (a plain string + line splitter) rather
// than any Dart output.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_base.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer_builder.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/rb_tree_base.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_model_search.dart';

const String _referencePath =
    'test/monaco/textbuffer/reference/upstream_piece_tree_reference.json';

Map<String, dynamic> _loadReference() =>
    jsonDecode(File(_referencePath).readAsStringSync()) as Map<String, dynamic>;

PieceTreeTextBuffer createTextBuffer(List<String> chunks,
    {bool normalize = true}) {
  final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder();
  for (final String chunk in chunks) {
    builder.acceptChunk(chunk);
  }
  return builder.finish(normalize).create(DefaultEndOfLine.lf).textBuffer;
}

List<String> _strings(dynamic value) =>
    (value as List<dynamic>).map((dynamic e) => e as String).toList();

Range _rangeFrom(List<dynamic> r) => Range(
    r[0] as int, r[1] as int, r[2] as int, r[3] as int);

List<int> _pos(dynamic position) =>
    (position as List<dynamic>).map((dynamic e) => e as int).toList();

String trimLineFeed(String text) {
  if (text.isEmpty) return text;
  if (text.length == 1) {
    final int c = text.codeUnitAt(0);
    return (c == 10 || c == 13) ? '' : text;
  }
  final int last = text.codeUnitAt(text.length - 1);
  if (last == 10) {
    return text.codeUnitAt(text.length - 2) == 13
        ? text.substring(0, text.length - 2)
        : text.substring(0, text.length - 1);
  }
  if (last == 13) return text.substring(0, text.length - 1);
  return text;
}

/// 1:1 port of the Upstream `assertTreeInvariants` helper.
int _depth(TreeNode n) {
  if (identical(n, sentinel)) return 1;
  expect(_depth(n.left), _depth(n.right), reason: 'red-black depth');
  return (n.color == NodeColor.black ? 1 : 0) + _depth(n.left);
}

({int size, int lf}) _assertValidNode(TreeNode n) {
  if (identical(n, sentinel)) return (size: 0, lf: 0);
  if (n.color == NodeColor.red) {
    expect(n.left.color, NodeColor.black, reason: 'red node has black left');
    expect(n.right.color, NodeColor.black, reason: 'red node has black right');
  }
  final ({int size, int lf}) actualLeft = _assertValidNode(n.left);
  expect(actualLeft.lf, n.lf_left, reason: 'lf_left matches left subtree');
  expect(actualLeft.size, n.size_left, reason: 'size_left matches left subtree');
  final ({int size, int lf}) actualRight = _assertValidNode(n.right);
  return (
    size: n.size_left + n.piece.length + actualRight.size,
    lf: n.lf_left + n.piece.lineFeedCnt + actualRight.lf,
  );
}

void expectTreeInvariants(PieceTreeBase tree) {
  expect(sentinel.color, NodeColor.black);
  expect(identical(sentinel.parent, sentinel), isTrue);
  expect(identical(sentinel.left, sentinel), isTrue);
  expect(identical(sentinel.right, sentinel), isTrue);
  expect(sentinel.size_left, 0);
  expect(sentinel.lf_left, 0);
  if (identical(tree.root, sentinel)) return;
  expect(tree.root.color, NodeColor.black);
  expect(_depth(tree.root.left), _depth(tree.root.right));
  _assertValidNode(tree.root);
}

/// Compares one captured state (from the Upstream runtime) against the Dart port.
void expectState(PieceTreeTextBuffer buffer, Map<String, dynamic> exp,
    String where) {
  final PieceTreeBase tree = buffer.getPieceTree();

  expect(tree.getLinesRawContent(), exp['raw'], reason: '$where: raw content');
  expect(tree.getLineCount(), exp['lineCount'], reason: '$where: line count');
  expect(buffer.getLineCount(), exp['lineCount'], reason: '$where: buffer line count');
  expect(buffer.getLength(), exp['length'], reason: '$where: length');
  expect(buffer.getEOL(), exp['eol'], reason: '$where: EOL');
  expect(tree.getLinesContent(), _strings(exp['lines']), reason: '$where: lines');
  expect(buffer.getLinesContent(), _strings(exp['lines']),
      reason: '$where: buffer lines');
  expect(buffer.mightContainRTL(), exp['mightContainRTL'],
      reason: '$where: mightContainRTL');
  expect(buffer.mightContainNonBasicASCII(), exp['mightContainNonBasicASCII'],
      reason: '$where: mightContainNonBasicASCII');
  expect(buffer.mightContainUnusualLineTerminators(),
      exp['mightContainUnusualLineTerminators'],
      reason: '$where: mightContainUnusualLineTerminators');

  final List<String> rawLines = _strings(exp['rawLines']);
  for (int i = 0; i < rawLines.length; i++) {
    expect(tree.getLineRawContent(i + 1), rawLines[i],
        reason: '$where: getLineRawContent(${i + 1})');
  }

  final List<dynamic> lineRanges = exp['lineRanges'] as List<dynamic>;
  for (int i = 0; i < lineRanges.length; i++) {
    final Map<String, dynamic> row = lineRanges[i] as Map<String, dynamic>;
    final Range range = _rangeFrom(row['range'] as List<dynamic>);
    // Upstream `testLinesContent` calls `PieceTreeBase.getValueInRange(range)`
    // (raw line ending, no EOL normalization), so compare against the tree.
    expect(trimLineFeed(tree.getValueInRange(range)), row['expectedLine'],
        reason: '$where: testLinesContent line ${i + 1}');
    expect(tree.getValueInRange(range), row['value'],
        reason: '$where: getValueInRange(${row['range']})');
    expect(buffer.getValueLengthInRange(range), row['length'],
        reason: '$where: getValueLengthInRange(${row['range']})');
    expect(buffer.getCharacterCountInRange(range), row['characterCount'],
        reason: '$where: getCharacterCountInRange(${row['range']})');
  }

  for (final dynamic entry in exp['lineStarts'] as List<dynamic>) {
    final Map<String, dynamic> row = entry as Map<String, dynamic>;
    final int offset = row['offset'] as int;
    final List<int> position = _pos(row['position']);
    expect(position, [offset == 0 ? 1 : position[0], position[1]],
        reason: '$where: captured position sanity');
    final pos = tree.getPositionAt(offset);
    expect([pos.lineNumber, pos.column], position,
        reason: '$where: getPositionAt($offset)');
    expect(tree.getOffsetAt(pos.lineNumber, pos.column), offset,
        reason: '$where: offset round-trip at $offset');
    final int line = (row['position'] as List<dynamic>)[0] as int;
    expect(tree.getOffsetAt(line, 1), row['offsetAt'],
        reason: '$where: getOffsetAt($line, 1)');
  }

  for (final dynamic entry in exp['preStarts'] as List<dynamic>) {
    final Map<String, dynamic> row = entry as Map<String, dynamic>;
    final int offset = row['offset'] as int;
    final pos = tree.getPositionAt(offset);
    expect([pos.lineNumber, pos.column], _pos(row['position']),
        reason: '$where: getPositionAt($offset) before line start');
    expect(tree.getOffsetAt(pos.lineNumber, pos.column), row['offsetBack'],
        reason: '$where: offset round-trip at $offset');
  }

  final dynamic allOffsets = exp['allOffsets'];
  if (allOffsets != null) {
    for (final dynamic entry in allOffsets as List<dynamic>) {
      final Map<String, dynamic> row = entry as Map<String, dynamic>;
      final int offset = row['offset'] as int;
      final pos = tree.getPositionAt(offset);
      expect([pos.lineNumber, pos.column], _pos(row['position']),
          reason: '$where: getPositionAt($offset)');
      expect(tree.getOffsetAt(pos.lineNumber, pos.column), row['offsetBack'],
          reason: '$where: round-trip at $offset');
      expect(tree.getOffsetAt(pos.lineNumber, pos.column), offset,
          reason: '$where: round-trip equals offset $offset');
    }
  }
}

void _applyStep(PieceTreeBase tree, Map<String, dynamic> op) {
  if (op['kind'] == 'insert') {
    tree.insert(op['offset'] as int, op['text'] as String);
  } else {
    tree.delete(op['offset'] as int, op['length'] as int);
  }
}

void _runScenario(Map<String, dynamic> scenario) {
  final String label = '${scenario['suite']} / ${scenario['name']}';
  final PieceTreeTextBuffer buffer = createTextBuffer(
      _strings(scenario['chunks']),
      normalize: scenario['normalize'] as bool);
  final PieceTreeBase tree = buffer.getPieceTree();

  expectState(buffer, scenario['initial'] as Map<String, dynamic>,
      '$label [initial]');
  expectTreeInvariants(tree);

  final List<dynamic> ops = scenario['ops'] as List<dynamic>;
  final List<dynamic> steps = scenario['steps'] as List<dynamic>;
  expect(steps.length, ops.length, reason: '$label: one captured state per op');
  for (int i = 0; i < ops.length; i++) {
    _applyStep(tree, ops[i] as Map<String, dynamic>);
    final Map<String, dynamic> step = steps[i] as Map<String, dynamic>;
    expect(tree.getLinesRawContent(), step['raw'],
        reason: '$label: raw after op $i (${step['op']})');
    expect(tree.getLineCount(), step['lineCount'],
        reason: '$label: lineCount after op $i');
    final List<String> stepRawLines = _strings(step['rawLines']);
    for (int l = 0; l < stepRawLines.length; l++) {
      expect(tree.getLineRawContent(l + 1), stepRawLines[l],
          reason: '$label: rawLine ${l + 1} after op $i');
    }
    expectTreeInvariants(tree);
  }

  expectState(
      buffer, scenario['final'] as Map<String, dynamic>, '$label [final]');
  expectTreeInvariants(tree);

  if (scenario['rangeValues'] != null) {
    for (final dynamic entry in scenario['rangeValues'] as List<dynamic>) {
      final Map<String, dynamic> row = entry as Map<String, dynamic>;
      final Range range = _rangeFrom(row['range'] as List<dynamic>);
      expect(buffer.getPieceTree().getValueInRange(range), row['value'],
          reason: '$label: extra range $range value');
      expect(buffer.getValueLengthInRange(range), row['length'],
          reason: '$label: extra range $range length');
      expect(buffer.getCharacterCountInRange(range), row['characterCount'],
          reason: '$label: extra range $range characterCount');
    }
  }
}

// ---------------------------------------------------------------------------
// Upstream random tests: content oracle is a plain Dart string (the same
// oracle the Upstream test maintains with `str = str.substring(...)`).
// ---------------------------------------------------------------------------

const String _alphabet =
    'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\r\n';

String _randomStr(Random random, int length) => List<String>.generate(length,
    (_) => _alphabet[random.nextInt(_alphabet.length)]).join();

List<int> _lineStartsOf(String str) {
  final List<int> lineStarts = <int>[0];
  final RegExp re = RegExp(r'\r\n|\r|\n');
  for (final RegExpMatch m in re.allMatches(str)) {
    final int start = m.start + m[0]!.length;
    lineStarts.add(start);
    if (start == str.length) break;
  }
  return lineStarts;
}

/// 1:1 port of Upstream `testLineStarts`.
void expectLineStarts(String str, PieceTreeBase tree) {
  final List<int> lineStarts = _lineStartsOf(str);
  for (int i = 0; i < lineStarts.length; i++) {
    final pos = tree.getPositionAt(lineStarts[i]);
    expect([pos.lineNumber, pos.column], [i + 1, 1],
        reason: 'position at line start ${i + 1}');
    expect(tree.getOffsetAt(i + 1, 1), lineStarts[i],
        reason: 'offset at line ${i + 1}');
  }
  for (int i = 1; i < lineStarts.length; i++) {
    final pos = tree.getPositionAt(lineStarts[i] - 1);
    expect(tree.getOffsetAt(pos.lineNumber, pos.column), lineStarts[i] - 1,
        reason: 'round trip before line start $i');
  }
}

/// 1:1 port of Upstream `testLinesContent`.
void expectLinesContent(String str, PieceTreeBase tree) {
  final List<String> lines = str.split(RegExp(r'\r\n|\r|\n'));
  expect(tree.getLineCount(), lines.length, reason: 'line count');
  expect(tree.getLinesRawContent(), str, reason: 'raw content');
  for (int i = 0; i < lines.length; i++) {
    expect(tree.getLineContent(i + 1), lines[i], reason: 'line ${i + 1}');
    final int endColumn = lines[i].length + (i == lines.length - 1 ? 1 : 2);
    expect(
        trimLineFeed(tree.getValueInRange(Range(i + 1, 1, i + 1, endColumn))),
        lines[i],
        reason: 'value in range for line ${i + 1}');
  }
}

void main() {
  final Map<String, dynamic> reference = _loadReference();

  group('reference provenance', () {
    test('capture metadata identifies the Upstream checkout and test file',
        () {
      final Map<String, dynamic> meta =
          reference['meta'] as Map<String, dynamic>;
      expect(meta['upstreamRepo'], 'microsoft/vscode');
      expect(meta['upstreamCommit'], matches(RegExp(r'^[0-9a-f]{40}$')));
      expect(
          meta['upstreamTestFile'],
          'src/vs/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts');
      expect(meta['upstreamTestFileGitHash'],
          matches(RegExp(r'^[0-9a-f]{40}$')));
      expect((reference['scenarios'] as List<dynamic>).length, greaterThan(70));
    });
  });

  group('port of pieceTreeTextBuffer.test.ts (captured Upstream runtime)', () {
    final List<dynamic> scenarios = reference['scenarios'] as List<dynamic>;
    final Map<String, List<Map<String, dynamic>>> bySuite =
        <String, List<Map<String, dynamic>>>{};
    for (final dynamic entry in scenarios) {
      final Map<String, dynamic> s = entry as Map<String, dynamic>;
      bySuite.putIfAbsent(s['suite'] as String, () => <Map<String, dynamic>>[])
          .add(s);
    }
    for (final MapEntry<String, List<Map<String, dynamic>>> suite
        in bySuite.entries) {
      group(suite.key, () {
        for (final Map<String, dynamic> scenario in suite.value) {
          test(scenario['name'] as String, () => _runScenario(scenario));
        }
      });
    }
  });

  group('random is unsupervised (Upstream oracle, fixed seed)', () {
    test('random insert delete: 1000 edits match the string oracle', () {
      final Random random = Random(0x5EED1);
      final PieceTreeTextBuffer buffer =
          createTextBuffer(<String>[''], normalize: false);
      final PieceTreeBase tree = buffer.getPieceTree();
      String str = '';
      for (int i = 0; i < 1000; i++) {
        if (random.nextDouble() < 0.6) {
          final String text = _randomStr(random, 100);
          final int pos = random.nextInt(str.length + 1);
          tree.insert(pos, text);
          str = str.substring(0, pos) + text + str.substring(pos);
        } else {
          // Upstream `randomInt(str.length)` yields 0 when the document is
          // empty (Math.floor(Math.random() * 0)); Dart nextInt(0) throws.
          final int pos = str.isEmpty ? 0 : random.nextInt(str.length);
          final int length = min(str.length - pos, random.nextInt(10));
          tree.delete(pos, length);
          str = str.substring(0, pos) + str.substring(pos + length);
        }
      }
      expect(tree.getLinesRawContent(), str);
      expectLineStarts(str, tree);
      expectLinesContent(str, tree);
      expectTreeInvariants(tree);
    });

    test('random chunks: 5x1000-char chunks + 1000 edits match the oracle', () {
      final Random random = Random(0x5EED2);
      final List<String> chunks = List<String>.generate(
          5, (_) => _randomStr(random, 1000));
      final PieceTreeTextBuffer buffer =
          createTextBuffer(chunks, normalize: false);
      final PieceTreeBase tree = buffer.getPieceTree();
      String str = chunks.join();
      for (int i = 0; i < 1000; i++) {
        if (random.nextDouble() < 0.6) {
          final String text = _randomStr(random, 100);
          final int pos = random.nextInt(str.length + 1);
          tree.insert(pos, text);
          str = str.substring(0, pos) + text + str.substring(pos);
        } else {
          final int pos = str.isEmpty ? 0 : random.nextInt(str.length);
          final int length = min(str.length - pos, random.nextInt(10));
          tree.delete(pos, length);
          str = str.substring(0, pos) + str.substring(pos + length);
        }
      }
      expect(tree.getLinesRawContent(), str);
      expectLineStarts(str, tree);
      expectLinesContent(str, tree);
      expectTreeInvariants(tree);
    });

    test('random chunks 2: content is re-validated after every edit', () {
      final Random random = Random(0x5EED3);
      final List<String> chunks = <String>[_randomStr(random, 1000)];
      final PieceTreeTextBuffer buffer =
          createTextBuffer(chunks, normalize: false);
      final PieceTreeBase tree = buffer.getPieceTree();
      String str = chunks.join();
      for (int i = 0; i < 50; i++) {
        if (random.nextDouble() < 0.6) {
          final String text = _randomStr(random, 30);
          final int pos = random.nextInt(str.length + 1);
          tree.insert(pos, text);
          str = str.substring(0, pos) + text + str.substring(pos);
        } else {
          final int pos = str.isEmpty ? 0 : random.nextInt(str.length);
          final int length = min(str.length - pos, random.nextInt(10));
          tree.delete(pos, length);
          str = str.substring(0, pos) + str.substring(pos + length);
        }
        expectLinesContent(str, tree);
        expectTreeInvariants(tree);
      }
      expect(tree.getLinesRawContent(), str);
      expectLineStarts(str, tree);
      expectLinesContent(str, tree);
      expectTreeInvariants(tree);
    });
  });

  group('buffer api (captured Upstream runtime)', () {
    test('equal', () {
      for (final dynamic entry in reference['equalCases'] as List<dynamic>) {
        final Map<String, dynamic> group = entry as Map<String, dynamic>;
        for (final dynamic pairEntry in group['pairs'] as List<dynamic>) {
          final Map<String, dynamic> pair = pairEntry as Map<String, dynamic>;
          final PieceTreeTextBuffer a =
              createTextBuffer(_strings(pair['left']));
          final PieceTreeTextBuffer b =
              createTextBuffer(_strings(pair['right']));
          expect(a.getPieceTree().equal(b.getPieceTree()), pair['expected'],
              reason: '${pair['left']} vs ${pair['right']}');
          expect(a.equals(b), pair['expected'],
              reason: 'buffer equals ${pair['left']} vs ${pair['right']}');
          expect(b.equals(a), pair['expected'],
              reason: 'buffer equals (reversed) ${pair['left']} vs ${pair['right']}');
        }
      }
    });

    test('getLineCharCode (Upstream issue #45735 / #47733)', () {
      for (final dynamic entry in reference['charCodeCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final PieceTreeTextBuffer buffer =
            createTextBuffer(_strings(c['chunks']));
        final PieceTreeBase tree = buffer.getPieceTree();
        final List<dynamic> queries = c['queries'] as List<dynamic>;
        final List<dynamic> expected = c['expected'] as List<dynamic>;
        expect(expected.length, queries.length);
        for (int i = 0; i < queries.length; i++) {
          final int line = (queries[i] as List<dynamic>)[0] as int;
          final int index = (queries[i] as List<dynamic>)[1] as int;
          expect(tree.getLineCharCode(line, index), expected[i],
              reason: '${c['name']}: getLineCharCode($line, $index)');
          expect(buffer.getLineCharCode(line, index), expected[i]);
        }
      }
    });

    test('getNearestChunk', () {
      for (final dynamic entry
          in reference['nearestChunkCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final PieceTreeTextBuffer buffer =
            createTextBuffer(_strings(c['chunks']));
        final PieceTreeBase tree = buffer.getPieceTree();
        tree.insert(3, 'ABC');
        expect(tree.getLineContent(1),
            (c['first'] as Map<String, dynamic>)['lineContent']);
        for (final dynamic p
            in (c['first'] as Map<String, dynamic>)['probes'] as List<dynamic>) {
          final Map<String, dynamic> probe = p as Map<String, dynamic>;
          expect(tree.getNearestChunk(probe['offset'] as int), probe['chunk'],
              reason: 'first getNearestChunk(${probe['offset']})');
        }
        tree.delete(9, 1);
        expect(tree.getLineContent(1),
            (c['second'] as Map<String, dynamic>)['lineContent']);
        for (final dynamic p
            in (c['second'] as Map<String, dynamic>)['probes']
                as List<dynamic>) {
          final Map<String, dynamic> probe = p as Map<String, dynamic>;
          expect(tree.getNearestChunk(probe['offset'] as int), probe['chunk'],
              reason: 'second getNearestChunk(${probe['offset']})');
        }
      }
    });

    test('getFirstLineText', () {
      for (final dynamic entry
          in reference['firstLineCases'] as List<dynamic>) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder();
        for (final String chunk in _strings(c['chunks'])) {
          builder.acceptChunk(chunk);
        }
        expect(builder.finish(true).getFirstLineText(c['limit'] as int),
            c['expected'],
            reason: 'getFirstLineText(${c['limit']}) for ${c['chunks']}');
      }
    });
  });

  group('snapshot (Upstream createSnapshot scenarios, buffer level)', () {
    for (final dynamic entry in reference['snapshotCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      final String name = c['name'] as String;
      test(name, () {
        final List<String> initialChunks = c['chunks'] != null
            ? _strings(c['chunks'])
            : <String>[c['initial'] as String];
        final PieceTreeTextBuffer buffer = createTextBuffer(initialChunks);

        void applyEdits(List<dynamic> edits) {
          // Upstream snapshot tests apply one edit per `model.applyEdits` call.
          for (final dynamic e in edits) {
            final Map<String, dynamic> edit = e as Map<String, dynamic>;
            buffer.applyEdits(<ValidAnnotatedEditOperation>[
              ValidAnnotatedEditOperation(
                null,
                _rangeFrom(edit['range'] as List<dynamic>),
                edit['text'] as String,
                false,
                false,
                false,
              ),
            ], false, false);
          }
        }

        if (c['snapshotReads'] != null) {
          // Port of the Upstream `TextModel.createSnapshot` suite. Note: this
          // exercises the raw `PieceTreeBuffer.createSnapshot`; TextModelSnapshot
          // in Upstream coalesces chunks and suppresses the empty first chunk,
          // which the Dart `TextModel.createSnapshot` now mirrors and
          // `upstream_text_model_test.dart` asserts against a real-TextModel
          // capture (`upstream_text_model_reference.json`).
          final bool preserveBOM = name.contains('BOM');
          final ITextSnapshot snapshot = buffer.createSnapshot(preserveBOM);
          final List<String?> reads = <String?>[];
          String? chunk = snapshot.read();
          while (chunk != null) {
            reads.add(chunk);
            chunk = snapshot.read();
          }
          reads.add(null);
          final List<dynamic> expected = c['snapshotReads'] as List<dynamic>;
          expect(reads.length, expected.length,
              reason: '$name: snapshot read count');
          for (int i = 0; i < expected.length; i++) {
            expect(reads[i], expected[i], reason: '$name: snapshot read $i');
          }
          if (c['lineContent'] != null) {
            expect(buffer.getLineContent(1), c['lineContent']);
          }
          return;
        }

        applyEdits(c['editsBeforeSnapshot'] as List<dynamic>);
        // Snapshots are snapshots-of-the-tree, not re-readable streams: Upstream
        // reads each snapshot exactly once, and only *after* the later edits.
        final ITextSnapshot snapshot = buffer.createSnapshot(false);

        applyEdits(c['editsAfterSnapshot'] as List<dynamic>);
        expect(_readSnapshot(snapshot), c['snapshotBeforeEdits'],
            reason: '$name: original snapshot is immutable');
        expect(_readSnapshot(buffer.createSnapshot(false)),
            c['snapshotAfterEdits'],
            reason: '$name: fresh snapshot after edits');
        expect(_currentContent(buffer), c['contentAfter'],
            reason: '$name: buffer content after edits');
        if (c['upstreamExpected'] != null) {
          final Map<String, dynamic> up =
              c['upstreamExpected'] as Map<String, dynamic>;
          expect(c['snapshotAfterEdits'], up['snapshot1After'],
              reason: '$name: Upstream expected snapshot1 content');
          expect(c['contentAfter'], up['afterEdits'],
              reason: '$name: Upstream expected content after edits');
        }
      });
    }
  });

  group('chunk based search (Upstream PieceTreeBase.findMatchesLineByLine)', () {
    for (final dynamic entry in reference['searchCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test(c['name'] as String, () {
        final PieceTreeTextBuffer buffer =
            createTextBuffer(_strings(c['chunks']));
        final PieceTreeBase tree = buffer.getPieceTree();
        final List<dynamic> ops = c['ops'] as List<dynamic>;
        final Map<String, dynamic> query = c['query'] as Map<String, dynamic>;
        final SearchParams params = SearchParams(
          query['pattern'] as String,
          query['isRegex'] as bool,
          false,
          query['wordSeparators'] as String?,
        );
        final bool capture = query['capture'] as bool;

        List<List<int>> search(List<int> r) => TextModelSearch.findMatches(
              buffer,
              params,
              _rangeFrom(r),
              capture,
              1000,
            )
                .map((FindMatch m) => <int>[
                      m.range.startLineNumber,
                      m.range.startColumn,
                      m.range.endLineNumber,
                      m.range.endColumn,
                    ])
                .toList();

        if (c['steps'] != null) {
          final List<dynamic> steps = c['steps'] as List<dynamic>;
          for (int i = 0; i < ops.length; i++) {
            _applyStep(tree, ops[i] as Map<String, dynamic>);
            final Map<String, dynamic> step = steps[i] as Map<String, dynamic>;
            expect(search((step['range'] as List<dynamic>).cast<int>()),
                (step['expectedRanges'] as List<dynamic>)
                    .map((dynamic e) => (e as List<dynamic>).cast<int>())
                    .toList(),
                reason: 'search after step $i');
          }
        } else {
          for (final dynamic op in ops) {
            _applyStep(tree, op as Map<String, dynamic>);
          }
          expect(
              search((c['range'] as List<dynamic>).cast<int>()),
              (c['expectedRanges'] as List<dynamic>)
                  .map((dynamic e) => (e as List<dynamic>).cast<int>())
                  .toList());
        }
      });
    }
  });

  group('text model buffer reads (Upstream textModel.test.ts scenarios)',
      () {
    test('getValueLengthInRange / getValueInRange across EOL preferences', () {
      final List<dynamic> cases =
          (reference['valueLengthCases'] as List<dynamic>)
              .where((dynamic e) =>
                  (e as Map<String, dynamic>)['results'] != null)
              .toList();
      expect(cases, hasLength(2));
      for (final dynamic entry in cases) {
        final Map<String, dynamic> c = entry as Map<String, dynamic>;
        final PieceTreeTextBuffer buffer =
            createTextBuffer(<String>[c['text'] as String]);
        for (final dynamic rowEntry in c['results'] as List<dynamic>) {
          final Map<String, dynamic> row = rowEntry as Map<String, dynamic>;
          final Range range = _rangeFrom(row['range'] as List<dynamic>);
          final int eol = switch (row['eol'] as String) {
            'lf' => EndOfLinePreference.lf,
            'crlf' => EndOfLinePreference.crlf,
            _ => EndOfLinePreference.textDefined,
          };
          expect(buffer.getValueLengthInRange(range, eol), row['length'],
              reason: 'length ${row['range']} eol=${row['eol']}');
          if (row['value'] != null) {
            expect(buffer.getValueInRange(range, eol), row['value'],
                reason: 'value ${row['range']} eol=${row['eol']}');
          }
          if (row['characterCount'] != null) {
            expect(buffer.getCharacterCountInRange(range, eol),
                row['characterCount'],
                reason: 'characterCount ${row['range']} eol=${row['eol']}');
          }
        }
      }
    });

    test('getLineFirst/LastNonWhitespaceColumn', () {
      final Map<String, dynamic> c =
          (reference['valueLengthCases'] as List<dynamic>)[2]
              as Map<String, dynamic>;
      final PieceTreeTextBuffer firstBuffer =
          createTextBuffer(<String>[c['firstText'] as String]);
      final PieceTreeTextBuffer lastBuffer =
          createTextBuffer(<String>[c['lastText'] as String]);
      final List<int> expectedFirst =
          (c['firstNonWhitespace'] as List<dynamic>).cast<int>();
      final List<int> expectedLast =
          (c['lastNonWhitespace'] as List<dynamic>).cast<int>();
      expect(expectedFirst.length, firstBuffer.getLineCount());
      expect(expectedLast.length, lastBuffer.getLineCount());
      for (int i = 0; i < expectedFirst.length; i++) {
        expect(firstBuffer.getLineFirstNonWhitespaceColumn(i + 1),
            expectedFirst[i],
            reason: 'getLineFirstNonWhitespaceColumn(${i + 1})');
      }
      for (int i = 0; i < expectedLast.length; i++) {
        expect(lastBuffer.getLineLastNonWhitespaceColumn(i + 1),
            expectedLast[i],
            reason: 'getLineLastNonWhitespaceColumn(${i + 1})');
      }
    });

    test('TextModelData.fromString: EOL, lines, RTL and basic-ASCII flags', () {
      final Map<String, dynamic> c =
          (reference['valueLengthCases'] as List<dynamic>)[3]
              as Map<String, dynamic>;
      for (final dynamic entry in c['dataCases'] as List<dynamic>) {
        final Map<String, dynamic> row = entry as Map<String, dynamic>;
        final PieceTreeTextBuffer buffer =
            createTextBuffer(<String>[row['text'] as String]);
        expect(buffer.getEOL(), row['eol'], reason: 'EOL for ${row['text']}');
        expect(buffer.getLinesContent(), _strings(row['lines']),
            reason: 'lines for ${row['text']}');
        expect(buffer.mightContainRTL(), row['containsRTL'],
            reason: 'RTL for ${row['text']}');
        expect(buffer.mightContainNonBasicASCII(), !(row['isBasicASCII'] as bool),
            reason: 'basic ASCII for ${row['text']}');
      }
    });
  });
}

String _readSnapshot(ITextSnapshot snapshot) {
  final StringBuffer sb = StringBuffer();
  String? chunk = snapshot.read();
  while (chunk != null) {
    sb.write(chunk);
    chunk = snapshot.read();
  }
  return sb.toString();
}

String _currentContent(PieceTreeTextBuffer buffer) => buffer.getValueInRange(
    Range(1, 1, buffer.getLineCount(), buffer.getLineMaxColumn(buffer.getLineCount())));
