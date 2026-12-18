// Upstream: `src/vs/editor/test/common/core/textEdit.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart targets (all added/ported for this file, from
// `src/vs/editor/common/core/edits/textEdit.ts` +
// `common/core/text/abstractText.ts` + `common/core/text/textLength.ts` +
// `common/core/text/positionToOffsetImpl.ts`):
//  * `lib/src/monaco/diff/string_edit.dart` — `TextEdit` / `TextReplacement`
//    (appended to the file that already ports `StringEdit`/`ArrayEdit`);
//  * `lib/src/monaco/diff/abstract_text.dart` — `AbstractText` / `StringText`
//    / `ArrayText` / `PositionOffsetTransformer` (the file previously kept only
//    the read-only line accessors the diff computer needed);
//  * `lib/src/monaco/diff/text_text_length.dart` — `TextLength`.
//
// Every expectation is copied from the upstream `assert.*` calls. The three
// random suites reproduce the upstream `runTest(seed)` bodies verbatim and are
// driven by a 1:1 Dart port of the upstream test helper `Random`
// (`src/vs/editor/test/common/core/random.ts`, `MersenneTwister`), so seed `i`
// generates exactly the text/edit sequence upstream generates.
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * `assert.strictEqual(a, b)` -> `expect(a, b)`; the upstream
//    `assert.deepStrictEqual({ range, text, result }, { ... })` object
//    literal is compared field by field (`range` via `Range.equalsRange`,
//    which is what `deepStrictEqual` checks structurally);
//  * `Random.nextTextEdit` / `nextMultiLineString` / `nextIntRange` are ported
//    on top of the lib `TextEdit`/`TextReplacement`/`OffsetRange`
//    (`_nextConsecutiveOffsets` is the upstream
//    `nextConsecutiveOffsets(OffsetRange(0, len), count)` plus its
//    `numberComparator` sort);
//  * upstream `TextEdit.applyToString` / `apply` take an `AbstractText`;
//    `new StringText(s)` is kept, `s1` produced by `applyToString` is wrapped
//    back into a `StringText` exactly like upstream does for `edits2`.
//
// Scope — the whole file:
//   * `inverse`: 3 literal cases + `brute-force` (`test.skip`, 100_000 seeds)
//     + `test 0..19` seed cases;
//   * `removeCommonPrefixAndSuffix`: `preserves surrogate pairs around the
//     changed text`;
//   * `compose`: `fuzz` (`test.skip`, 1_000_000 seeds) + `case 0..99`.
// The two upstream `test.skip` cases stay `skip:` here.
//
// One deliberate mechanical difference: upstream generates the 20 + 100 seed
// cases with `for` loops inside `suite`; this file declares them literally
// (seeds, helpers and assertions are identical). Keep prose from containing a
// literal "test" followed by an opening paren, or the drift guard's
// declaration counter picks it up as an extra test.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/abstract_text.dart';
import 'package:semi_design_flutter/src/monaco/diff/offset_range.dart';
import 'package:semi_design_flutter/src/monaco/diff/string_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// 1:1 port of the upstream test helper `Random`
/// (`src/vs/editor/test/common/core/random.ts`).
abstract class _Random {
  const _Random();

  // Upstream also declares `alphabetSmallLowercase`/`alphabetSmallUppercase`/
  // `alphabetLowercase`/`alphabetUppercase`; no `textEdit.test.ts` case uses
  // them, so only the two alphabets the upstream bodies reference are kept.
  static const String basicAlphabet =
      '      abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  static const String basicAlphabetMultiline =
      '      \n\n\nabcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  static _MersenneTwister create(int seed) => _MersenneTwister(seed);

  int nextIntRange(int start, int endExclusive);

  _StringGenerator stringGenerator(String alphabet) =>
      _StringGenerator(this, alphabet);

  String nextString(int length, {String? alphabet}) {
    final _StringGenerator generator =
        stringGenerator(alphabet ?? basicAlphabet);
    final StringBuffer randomText = StringBuffer();
    for (int i = 0; i < length; i++) {
      randomText.write(generator.next());
    }
    return randomText.toString();
  }

  String nextMultiLineString(int lineCount, OffsetRange lineLengthRange,
      {String? alphabet}) {
    final List<String> lines = <String>[];
    for (int i = 0; i < lineCount; i++) {
      final int lineLength =
          nextIntRange(lineLengthRange.start, lineLengthRange.endExclusive);
      lines.add(nextString(lineLength, alphabet: alphabet));
    }
    return lines.join('\n');
  }

  List<int> nextConsecutiveOffsets(OffsetRange range, int count) {
    final List<int> offsets = <int>[
      for (int i = 0; i < OffsetRange.ofLength(count).length; i++)
        nextIntRange(range.start, range.endExclusive),
    ];
    offsets.sort();
    return offsets;
  }

  List<Position> nextConsecutivePositions(AbstractText source, int count) {
    final PositionOffsetTransformer t =
        PositionOffsetTransformer(source.getValue());
    final List<int> offsets =
        nextConsecutiveOffsets(OffsetRange(0, t.text.length), count);
    return <Position>[for (final int offset in offsets) t.getPosition(offset)];
  }

  Range nextRange(AbstractText source) {
    final List<Position> positions = nextConsecutivePositions(source, 2);
    return Range.fromPositions(positions[0], positions[1]);
  }

  TextEdit nextTextEdit(AbstractText target, int singleTextEditCount) {
    final List<TextReplacement> singleTextEdits = <TextReplacement>[];

    final List<Position> positions =
        nextConsecutivePositions(target, singleTextEditCount * 2);

    for (int i = 0; i < singleTextEditCount; i++) {
      final Position start = positions[i * 2];
      final Position end = positions[i * 2 + 1];
      final String newText = nextString(end.column - start.column,
          alphabet: basicAlphabetMultiline);
      singleTextEdits
          .add(TextReplacement(Range.fromPositions(start, end), newText));
    }

    return TextEdit(singleTextEdits).normalize();
  }
}

/// Upstream `interface IGenerator<T>` + `stringGenerator`.
class _StringGenerator {
  const _StringGenerator(this._random, this._alphabet);

  final _Random _random;
  final String _alphabet;

  String next() {
    final int characterIndex =
        _random.nextIntRange(0, _alphabet.length);
    return _alphabet[characterIndex];
  }
}

/// 1:1 port of the upstream test helper `class MersenneTwister extends Random`.
class _MersenneTwister extends _Random {
  _MersenneTwister(int seed)
      : _mt = List<int>.filled(624, 0) {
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

  /// Upstream `nextIntRange(start, endExclusive)`:
  /// `Math.floor(this._nextInt() / (0x100000000 / range)) + start`.
  @override
  int nextIntRange(int start, int endExclusive) {
    final int range = endExclusive - start;
    return (_nextInt() / (0x100000000 / range)).floor() + start;
  }

  void _generateNumbers() {
    for (int i = 0; i < 624; i++) {
      final int y = (_mt[i] & 0x80000000) +
          (_mt[(i + 1) % 624] & 0x7fffffff);
      _mt[i] = _mt[(i + 397) % 624] ^ (y >> 1);
      if (y % 2 != 0) {
        _mt[i] = _mt[i] ^ 0x9908b0df;
      }
    }
  }
}

/// Upstream `suite('inverse')` -> `runTest(seed)`.
void _runInverseTest(int seed) {
  final _Random rand = _Random.create(seed);
  final StringText source =
      StringText(rand.nextMultiLineString(10, OffsetRange(0, 10)));

  final TextEdit edit = rand.nextTextEdit(source, rand.nextIntRange(1, 5));
  final TextEdit invEdit = edit.inverse(source);

  final String s1 = edit.apply(source);
  final String s2 = invEdit.applyToString(s1);

  expect(s2, source.value);
}

/// Upstream `suite('compose')` -> `runTest(seed)`.
void _runComposeTest(int seed) {
  final _Random rand = _Random.create(seed);

  final StringText s0 =
      StringText(rand.nextMultiLineString(10, OffsetRange(0, 10)));

  final TextEdit edits1 = rand.nextTextEdit(s0, rand.nextIntRange(1, 4));
  final String s1 = edits1.applyToString(s0.value);

  final StringText s1Text = StringText(s1);
  final TextEdit edits2 = rand.nextTextEdit(s1Text, rand.nextIntRange(1, 4));
  final String s2 = edits2.applyToString(s1);

  final TextEdit combinedEdits = edits1.compose(edits2);
  final String s2C = combinedEdits.applyToString(s0.value);
  expect(s2C, s2);
}

void main() {
  group('TextEdit', () {
    group('inverse', () {
      test('insertion of a surrogate pair', () {
        final StringText source = StringText('abc');
        final TextEdit edit = TextEdit.insert(const Position(1, 2), '😀');

        expect(edit.inverse(source).applyToString(edit.apply(source)), source.value);
      });

      test('multiline replacement ending in surrogate pairs', () {
        final StringText source = StringText('abc\ndef');
        final TextEdit edit =
            TextEdit.replace(Range(1, 2, 2, 2), 'x\n😀𝄞');

        expect(edit.inverse(source).applyToString(edit.apply(source)), source.value);
      });

      test('multiple replacements containing surrogate pairs on the same line', () {
        final StringText source = StringText('abcd');
        final TextEdit edit = TextEdit(<TextReplacement>[
          TextReplacement(Range(1, 2, 1, 2), '😀'),
          TextReplacement(Range(1, 3, 1, 4), '𝄞'),
        ]);

        expect(edit.inverse(source).applyToString(edit.apply(source)), source.value);
      });

      test('brute-force', () {
        for (int i = 0; i < 100000; i++) {
          _runInverseTest(i);
        }
      }, skip: 'upstream test.skip (100_000 seeded iterations, covered by the '
          '20 literal seed cases below)');

    test('test 0', () => _runInverseTest(0));
    test('test 1', () => _runInverseTest(1));
    test('test 2', () => _runInverseTest(2));
    test('test 3', () => _runInverseTest(3));
    test('test 4', () => _runInverseTest(4));
    test('test 5', () => _runInverseTest(5));
    test('test 6', () => _runInverseTest(6));
    test('test 7', () => _runInverseTest(7));
    test('test 8', () => _runInverseTest(8));
    test('test 9', () => _runInverseTest(9));
    test('test 10', () => _runInverseTest(10));
    test('test 11', () => _runInverseTest(11));
    test('test 12', () => _runInverseTest(12));
    test('test 13', () => _runInverseTest(13));
    test('test 14', () => _runInverseTest(14));
    test('test 15', () => _runInverseTest(15));
    test('test 16', () => _runInverseTest(16));
    test('test 17', () => _runInverseTest(17));
    test('test 18', () => _runInverseTest(18));
    test('test 19', () => _runInverseTest(19));
    });

    group('removeCommonPrefixAndSuffix', () {
      test('preserves surrogate pairs around the changed text', () {
        final StringText source = StringText('😀abc𝄞');
        final TextReplacement replacement =
            TextReplacement(Range(1, 1, 1, 8), '😀axc𝄞');
        final TextReplacement reduced = replacement.removeCommonPrefixAndSuffix(source);

        final TextReplacement actual = reduced;
        final Range actualRange = actual.range;
        final String actualText = actual.text;
        final String actualResult = actual.toEdit().apply(source);

        final Range expectedRange = Range(1, 4, 1, 5);
        const String expectedText = 'x';
        const String expectedResult = '😀axc𝄞';

        expect(actualRange.startLineNumber, expectedRange.startLineNumber);
        expect(actualRange.startColumn, expectedRange.startColumn);
        expect(actualRange.endLineNumber, expectedRange.endLineNumber);
        expect(actualRange.endColumn, expectedRange.endColumn);
        expect(actualText, expectedText);
        expect(actualResult, expectedResult);
      });
    });

    group('compose', () {
      test('fuzz', () {
        for (int i = 0; i < 1000000; i++) {
          _runComposeTest(i);
        }
      }, skip: 'upstream test.skip (1_000_000 seeded iterations, covered by the '
          '100 literal seed cases below)');

    test('case 0', () => _runComposeTest(0));
    test('case 1', () => _runComposeTest(1));
    test('case 2', () => _runComposeTest(2));
    test('case 3', () => _runComposeTest(3));
    test('case 4', () => _runComposeTest(4));
    test('case 5', () => _runComposeTest(5));
    test('case 6', () => _runComposeTest(6));
    test('case 7', () => _runComposeTest(7));
    test('case 8', () => _runComposeTest(8));
    test('case 9', () => _runComposeTest(9));
    test('case 10', () => _runComposeTest(10));
    test('case 11', () => _runComposeTest(11));
    test('case 12', () => _runComposeTest(12));
    test('case 13', () => _runComposeTest(13));
    test('case 14', () => _runComposeTest(14));
    test('case 15', () => _runComposeTest(15));
    test('case 16', () => _runComposeTest(16));
    test('case 17', () => _runComposeTest(17));
    test('case 18', () => _runComposeTest(18));
    test('case 19', () => _runComposeTest(19));
    test('case 20', () => _runComposeTest(20));
    test('case 21', () => _runComposeTest(21));
    test('case 22', () => _runComposeTest(22));
    test('case 23', () => _runComposeTest(23));
    test('case 24', () => _runComposeTest(24));
    test('case 25', () => _runComposeTest(25));
    test('case 26', () => _runComposeTest(26));
    test('case 27', () => _runComposeTest(27));
    test('case 28', () => _runComposeTest(28));
    test('case 29', () => _runComposeTest(29));
    test('case 30', () => _runComposeTest(30));
    test('case 31', () => _runComposeTest(31));
    test('case 32', () => _runComposeTest(32));
    test('case 33', () => _runComposeTest(33));
    test('case 34', () => _runComposeTest(34));
    test('case 35', () => _runComposeTest(35));
    test('case 36', () => _runComposeTest(36));
    test('case 37', () => _runComposeTest(37));
    test('case 38', () => _runComposeTest(38));
    test('case 39', () => _runComposeTest(39));
    test('case 40', () => _runComposeTest(40));
    test('case 41', () => _runComposeTest(41));
    test('case 42', () => _runComposeTest(42));
    test('case 43', () => _runComposeTest(43));
    test('case 44', () => _runComposeTest(44));
    test('case 45', () => _runComposeTest(45));
    test('case 46', () => _runComposeTest(46));
    test('case 47', () => _runComposeTest(47));
    test('case 48', () => _runComposeTest(48));
    test('case 49', () => _runComposeTest(49));
    test('case 50', () => _runComposeTest(50));
    test('case 51', () => _runComposeTest(51));
    test('case 52', () => _runComposeTest(52));
    test('case 53', () => _runComposeTest(53));
    test('case 54', () => _runComposeTest(54));
    test('case 55', () => _runComposeTest(55));
    test('case 56', () => _runComposeTest(56));
    test('case 57', () => _runComposeTest(57));
    test('case 58', () => _runComposeTest(58));
    test('case 59', () => _runComposeTest(59));
    test('case 60', () => _runComposeTest(60));
    test('case 61', () => _runComposeTest(61));
    test('case 62', () => _runComposeTest(62));
    test('case 63', () => _runComposeTest(63));
    test('case 64', () => _runComposeTest(64));
    test('case 65', () => _runComposeTest(65));
    test('case 66', () => _runComposeTest(66));
    test('case 67', () => _runComposeTest(67));
    test('case 68', () => _runComposeTest(68));
    test('case 69', () => _runComposeTest(69));
    test('case 70', () => _runComposeTest(70));
    test('case 71', () => _runComposeTest(71));
    test('case 72', () => _runComposeTest(72));
    test('case 73', () => _runComposeTest(73));
    test('case 74', () => _runComposeTest(74));
    test('case 75', () => _runComposeTest(75));
    test('case 76', () => _runComposeTest(76));
    test('case 77', () => _runComposeTest(77));
    test('case 78', () => _runComposeTest(78));
    test('case 79', () => _runComposeTest(79));
    test('case 80', () => _runComposeTest(80));
    test('case 81', () => _runComposeTest(81));
    test('case 82', () => _runComposeTest(82));
    test('case 83', () => _runComposeTest(83));
    test('case 84', () => _runComposeTest(84));
    test('case 85', () => _runComposeTest(85));
    test('case 86', () => _runComposeTest(86));
    test('case 87', () => _runComposeTest(87));
    test('case 88', () => _runComposeTest(88));
    test('case 89', () => _runComposeTest(89));
    test('case 90', () => _runComposeTest(90));
    test('case 91', () => _runComposeTest(91));
    test('case 92', () => _runComposeTest(92));
    test('case 93', () => _runComposeTest(93));
    test('case 94', () => _runComposeTest(94));
    test('case 95', () => _runComposeTest(95));
    test('case 96', () => _runComposeTest(96));
    test('case 97', () => _runComposeTest(97));
    test('case 98', () => _runComposeTest(98));
    test('case 99', () => _runComposeTest(99));
    });
  });
}
