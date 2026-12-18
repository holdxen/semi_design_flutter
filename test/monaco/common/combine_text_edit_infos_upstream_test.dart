// Upstream: `src/vs/editor/test/common/model/bracketPairColorizer/combineTextEditInfos.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart targets (all new for this file):
//  * `lib/src/monaco/textbuffer/combine_text_edit_infos.dart` — `combineTextEditInfos.ts`;
//  * `lib/src/monaco/textbuffer/before_edit_position_mapper.dart` — `TextEditInfo`;
//  * `lib/src/monaco/textbuffer/length.dart` — `length.ts`.
//
// Every expectation is the upstream assertion
//   `assert.deepStrictEqual(textModelS2.getValue(), textModelS0.getValue())`
// (`runTest`'s final check, plus its `throw new Error('Invalid edit: ' + value)`
// guard for edits whose replaced text is not `L|C|\n`); nothing is derived from
// the Dart implementation. `runTest`, `getRandomEditInfos`, `getRandomEdit` and
// `toEdit` are transcribed 1:1 from the upstream source.
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * upstream `createTextModel(str)` builds a `TextModel`; here the same
//    piece-tree buffer is created with `Document.create(str)`, and the three
//    `TextModel` calls the upstream body makes are mapped to `Document`:
//    `getValue()` -> `Document.getValue`, `getValueInRange(range)` ->
//    `Document.getValueInRange`, `getOffsetAt(pos)` -> `Document.getOffsetAt`,
//    `getPositionAt(offset)` -> `Document.getPositionAt`,
//    `getValueLength()` -> `Document.getLength`, and
//    `applyEdits([{ range, text }])` -> `Document.applyEdits` with one
//    `ValidAnnotatedEditOperation(range, text)` (the single-edit shape the
//    upstream literal has).
//  * upstream `Random` (`src/vs/editor/test/common/core/random.ts`) is a
//    MersenneTwister; the port below is the same 624-entry generator with the
//    same `nextIntRange`, so seed `i` draws exactly the upstream draws.
//  * `Range.fromPositions`, `lengthToPosition`, `lengthAdd`, `positionToLength`,
//    `toLength` and `lengthToObj` are the lib functions of the same names; the
//    `TextEditInfo` swap `applyEdits` verifies is the upstream
//    `textModelS2.applyEdits([{ range, text: textModelS0.getValueInRange(...) }])`
//    statement.
//
// The two `RegExp` / `expect` calls are the upstream
// `value.match(/^(L|C|\n)*$/)` guard and the final
// `assert.deepStrictEqual(textModelS2.getValue(), textModelS0.getValue())`.
//
// The whole file is ported: 1 upstream `suite` (`combineTextEditInfos`) with
// 50 `test(...)` cases (`for (let seed = 0; seed < 50; seed++) test('test' + seed)`),
// 0 skips. Upstream generates them with a loop; they are declared literally so
// the drift guard can count them, with identical seeds.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/text_text_length.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/before_edit_position_mapper.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/combine_text_edit_infos.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/length.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 1:1 with the upstream test helper's `Random` surface: the only members
/// `combineTextEditInfos.test.ts` uses are `Random.create(seed)` and
/// `nextIntRange(start, endExclusive)`.
abstract class _Random {
  static _Random create(int seed) => _MersenneTwister(seed);

  int nextIntRange(int start, int endExclusive);
}

/// 1:1: `class MersenneTwister extends Random` (`random.ts`).
class _MersenneTwister extends _Random {
  _MersenneTwister(int seed) : _mt = List<int>.filled(624, 0) {
    _mt[0] = seed; // upstream `seed >>> 0` (all seeds here are small).
    for (int i = 1; i < 624; i++) {
      final int s = _mt[i - 1] ^ (_mt[i - 1] >> 30);
      final int high = ((s & 0xffff0000) >> 16) * 0x6c078965;
      final int low = (s & 0x0000ffff) * 0x6c078965;
      _mt[i] = ((high << 16) + low + i) & 0xffffffff;
    }
  }

  final List<int> _mt;
  int _index = 0;

  int _nextInt() {
    if (_index == 0) {
      _generateNumbers();
    }

    int y = _mt[_index];
    y = y ^ (y >> 11);
    y = y ^ ((y << 7) & 0x9d2c5680);
    y = y ^ ((y << 15) & 0xefc60000);
    y = y ^ (y >> 18);

    _index = (_index + 1) % 624;

    return y & 0xffffffff;
  }

  @override
  int nextIntRange(int start, int endExclusive) {
    final int range = endExclusive - start;
    return (_nextInt() / (0x100000000 / range)).floor() + start;
  }

  void _generateNumbers() {
    for (int i = 0; i < 624; i++) {
      final int y =
          (_mt[i] & 0x80000000) + (_mt[(i + 1) % 624] & 0x7fffffff);
      _mt[i] = _mt[(i + 397) % 624] ^ (y >> 1);
      if (y % 2 != 0) {
        _mt[i] = _mt[i] ^ 0x9908b0df;
      }
    }
  }
}

/// 1:1: upstream `function runTest(seed)`.
void _runTest(int seed) {
  final _Random rng = _Random.create(seed);

  const String str = 'abcde\nfghij\nklmno\npqrst\n';
  final Document textModelS0 = Document.create(str);

  final List<TextEditInfo> edits1 =
      _getRandomEditInfos(textModelS0, rng.nextIntRange(1, 4), rng);
  final Document textModelS1 = Document.create(textModelS0.getValue());
  textModelS1.applyEdits(<ValidAnnotatedEditOperation>[
    for (final TextEditInfo e in edits1) _toEdit(e),
  ]);

  final List<TextEditInfo> edits2 =
      _getRandomEditInfos(textModelS1, rng.nextIntRange(1, 4), rng);
  final Document textModelS2 = Document.create(textModelS1.getValue());
  textModelS2.applyEdits(<ValidAnnotatedEditOperation>[
    for (final TextEditInfo e in edits2) _toEdit(e),
  ]);

  final List<TextEditInfo> combinedEdits =
      combineTextEditInfos(edits1, edits2);
  for (final TextEditInfo edit in combinedEdits) {
    final Range range = Range.fromPositions(
        lengthToPosition(edit.startOffset),
        lengthToPosition(lengthAdd(edit.startOffset, edit.newLength)));
    final String value = textModelS2.getValueInRange(range);
    if (!RegExp(r'^(L|C|\n)*$').hasMatch(value)) {
      throw StateError('Invalid edit: $value');
    }
    textModelS2.applyEdits(<ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
        null,
        range,
        textModelS0.getValueInRange(Range.fromPositions(
            lengthToPosition(edit.startOffset),
            lengthToPosition(edit.endOffset))),
        false,
        false,
        false,
      ),
    ]);
  }

  expect(textModelS2.getValue(), textModelS0.getValue());
}

/// 1:1: `export function getRandomEditInfos(textModel, count, rng, disjoint = false)`.
List<TextEditInfo> _getRandomEditInfos(
    Document textModel, int count, _Random rng,
    {bool disjoint = false}) {
  final List<TextEditInfo> edits = <TextEditInfo>[];
  int i = 0;
  for (int j = 0; j < count; j++) {
    edits.add(_getRandomEdit(textModel, i, rng));
    final Position endPosition = lengthToPosition(edits[j].endOffset);
    i = textModel.getOffsetAt(endPosition.lineNumber, endPosition.column) +
        (disjoint ? 1 : 0);
  }
  return edits;
}

/// 1:1: `function getRandomEdit(textModel, rangeOffsetStart, rng)`.
TextEditInfo _getRandomEdit(
    Document textModel, int rangeOffsetStart, _Random rng) {
  final int textModelLength = textModel.getLength();
  final int offsetStart = rng.nextIntRange(rangeOffsetStart, textModelLength);
  final int offsetEnd = rng.nextIntRange(offsetStart, textModelLength);

  final int lineCount = rng.nextIntRange(0, 3);
  final int columnCount = rng.nextIntRange(0, 5);

  return TextEditInfo(
    positionToLength(textModel.getPositionAt(offsetStart)),
    positionToLength(textModel.getPositionAt(offsetEnd)),
    toLength(lineCount, columnCount),
  );
}

/// 1:1: `function toEdit(editInfo)`.
ValidAnnotatedEditOperation _toEdit(TextEditInfo editInfo) {
  final TextLength l = lengthToObj(editInfo.newLength);
  String text = '';

  for (int i = 0; i < l.lineCount; i++) {
    text += 'LLL\n';
  }
  for (int i = 0; i < l.columnCount; i++) {
    text += 'C';
  }

  return ValidAnnotatedEditOperation(
    null,
    Range.fromPositions(lengthToPosition(editInfo.startOffset),
        lengthToPosition(editInfo.endOffset)),
    text,
    false,
    false,
    false,
  );
}

void main() {
  group('combineTextEditInfos', () {
    test('test0', () {
      _runTest(0);
    });

    test('test1', () {
      _runTest(1);
    });

    test('test2', () {
      _runTest(2);
    });

    test('test3', () {
      _runTest(3);
    });

    test('test4', () {
      _runTest(4);
    });

    test('test5', () {
      _runTest(5);
    });

    test('test6', () {
      _runTest(6);
    });

    test('test7', () {
      _runTest(7);
    });

    test('test8', () {
      _runTest(8);
    });

    test('test9', () {
      _runTest(9);
    });

    test('test10', () {
      _runTest(10);
    });

    test('test11', () {
      _runTest(11);
    });

    test('test12', () {
      _runTest(12);
    });

    test('test13', () {
      _runTest(13);
    });

    test('test14', () {
      _runTest(14);
    });

    test('test15', () {
      _runTest(15);
    });

    test('test16', () {
      _runTest(16);
    });

    test('test17', () {
      _runTest(17);
    });

    test('test18', () {
      _runTest(18);
    });

    test('test19', () {
      _runTest(19);
    });

    test('test20', () {
      _runTest(20);
    });

    test('test21', () {
      _runTest(21);
    });

    test('test22', () {
      _runTest(22);
    });

    test('test23', () {
      _runTest(23);
    });

    test('test24', () {
      _runTest(24);
    });

    test('test25', () {
      _runTest(25);
    });

    test('test26', () {
      _runTest(26);
    });

    test('test27', () {
      _runTest(27);
    });

    test('test28', () {
      _runTest(28);
    });

    test('test29', () {
      _runTest(29);
    });

    test('test30', () {
      _runTest(30);
    });

    test('test31', () {
      _runTest(31);
    });

    test('test32', () {
      _runTest(32);
    });

    test('test33', () {
      _runTest(33);
    });

    test('test34', () {
      _runTest(34);
    });

    test('test35', () {
      _runTest(35);
    });

    test('test36', () {
      _runTest(36);
    });

    test('test37', () {
      _runTest(37);
    });

    test('test38', () {
      _runTest(38);
    });

    test('test39', () {
      _runTest(39);
    });

    test('test40', () {
      _runTest(40);
    });

    test('test41', () {
      _runTest(41);
    });

    test('test42', () {
      _runTest(42);
    });

    test('test43', () {
      _runTest(43);
    });

    test('test44', () {
      _runTest(44);
    });

    test('test45', () {
      _runTest(45);
    });

    test('test46', () {
      _runTest(46);
    });

    test('test47', () {
      _runTest(47);
    });

    test('test48', () {
      _runTest(48);
    });

    test('test49', () {
      _runTest(49);
    });
  });
}
