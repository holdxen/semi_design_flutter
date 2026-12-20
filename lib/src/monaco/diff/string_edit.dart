// Port of vscode `src/vs/editor/common/core/edits/stringEdit.ts` (`StringEdit`,
// `StringReplacement`) and `src/vs/editor/common/core/edits/edit.ts`
// (`BaseEdit` / `BaseReplacement`, kept inline below) plus
// `src/vs/editor/common/core/edits/arrayEdit.ts` (`ArrayEdit`,
// `ArrayReplacement`).
//
// The three upstream files are one abstraction layer over "an ordered set of
// disjoint replacements applied at once"; `ArrayEdit` is `StringEdit` with
// items instead of characters, so they live in one Dart file here:
//  * [StringReplacement] / [StringEdit] — characters, with the
//    `compose`/`tryRebase`/`rebaseSkipConflicting` algebra;
//  * [ArrayReplacement] / [ArrayEdit] — arbitrary item lists, sharing the same
//    `compose` (`BaseEdit.compose`) with `apply`.
//
// Kept verbatim from upstream:
//  * `BaseEdit`'s constructor invariant (replacements sorted and disjoint;
//    violation is a bug, here an [ArgumentError]);
//  * `BaseEdit.compose` — the queue walk that copies the untouched parts of
//    `this` and slices the touching ones (`sliceRangeInReplacement`);
//  * `BaseStringEdit._tryRebase` — including `areConcurrentInserts` and
//    `isInsertStrictlyInsideRange` (two inserts at one offset always conflict);
//  * `BaseEdit.normalize` — adjacent replacements that may join (whether they
//    can depends on `removeSameTextPrefix`/`normalizeOnSource` upstream: they
//    cannot by default) are kept apart.
// Dropped (not needed by anything in this port, no test exercises them):
// `parse`/`toJson`, `trySwap`, `decomposeSplit`, EOL normalization, the
// `AnnotatedStringEdit` mapping and the freeze/debug helpers.
//
// Dart differences: `string | undefined` becomes `T?`; `slice` upstream
// carries an `OffsetRange` of the replacement text (used by `compose` to cut
// prefixes/suffixes) and is kept as [StringReplacement.slice].
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'abstract_text.dart';
import 'offset_range.dart' show OffsetRange;
import 'text_text_length.dart';

/// Upstream `BugIndicatingError` — an impossible state that means a bug in the
/// caller (it is a `throw`, not a recoverable failure, exactly like upstream).
Object _bug(String message) => ArgumentError(message);

/// 1:1: `BaseReplacement`.
abstract class _BaseReplacement {
  _BaseReplacement(this.replaceRange);

  final OffsetRange replaceRange;

  /// The length of the replacement value.
  int getNewLength();

  /// `getNewLength() - replaceRange.length`.
  int getLengthDelta() => getNewLength() - replaceRange.length;

  /// Whether this replacement is a no-op (empty range, empty value).
  bool get isEmpty => getNewLength() == 0 && replaceRange.length == 0;
}

/// 1:1: `BaseEdit`.
abstract class _BaseEdit<T extends _BaseReplacement, TEdit extends _BaseEdit<T, TEdit>> {
  /// Upstream asserts `replacements` are sorted and disjoint.
  _BaseEdit(this.replacements) {
    int lastEndEx = -1;
    for (final T replacement in replacements) {
      if (!(replacement.replaceRange.start >= lastEndEx)) {
        throw _bug('Edits must be disjoint and sorted. Found $replacement after $lastEndEx');
      }
      lastEndEx = replacement.replaceRange.endExclusive;
    }
  }

  final List<T> replacements;

  /// 1:1: `_createNew`.
  TEdit _createNew(List<T> replacements);

  /// 1:1: `equals` — structural equality, not equality of effect.
  bool equals(TEdit other) {
    if (replacements.length != other.replacements.length) {
      return false;
    }
    for (int i = 0; i < replacements.length; i++) {
      if (!_replacementEquals(replacements[i], other.replacements[i])) {
        return false;
      }
    }
    return true;
  }

  /// `T.equals(other)` (declared on each concrete replacement upstream).
  bool _replacementEquals(T a, T b);

  /// 1:1: `normalize` — drop no-op replacements and join touching ones when
  /// the replacement type allows joining.
  ///
  /// Upstream `tryJoinTouching` returns `undefined` for a plain
  /// `ArrayReplacement` slice (there is no way to concatenate arbitrary
  /// values without changing their identity), so nothing is joined here
  /// either: only no-op replacements are dropped.
  TEdit normalize() {
    final List<T> newReplacements = <T>[];
    for (final T r in replacements) {
      if (r.isEmpty) continue;
      newReplacements.add(r);
    }
    return _createNew(newReplacements);
  }

  /// 1:1: `compose` — `other.apply(this.apply(s0)) == this.compose(other).apply(s0)`.
  TEdit compose(TEdit other) {
    final TEdit edits1 = normalize();
    final TEdit edits2 = other.normalize();

    if (edits1.isEmpty) return edits2;
    if (edits2.isEmpty) return edits1;

    final List<T> edit1Queue = List<T>.of(edits1.replacements);
    final List<T> result = <T>[];

    int edit1ToEdit2 = 0;

    for (final T r2 in edits2.replacements) {
      // Copy over edit1 unmodified until it touches edit2.
      while (true) {
        final T? r1 = edit1Queue.isEmpty ? null : edit1Queue.first;
        if (r1 == null ||
            r1.replaceRange.start + edit1ToEdit2 + r1.getNewLength() >=
                r2.replaceRange.start) {
          break;
        }
        edit1Queue.removeAt(0);
        result.add(r1);
        edit1ToEdit2 += r1.getNewLength() - r1.replaceRange.length;
      }

      final int firstEdit1ToEdit2 = edit1ToEdit2;
      T? firstIntersecting;
      T? lastIntersecting;

      while (true) {
        final T? r1 = edit1Queue.isEmpty ? null : edit1Queue.first;
        if (r1 == null ||
            r1.replaceRange.start + edit1ToEdit2 > r2.replaceRange.endExclusive) {
          break;
        }
        firstIntersecting ??= r1;
        lastIntersecting = r1;
        edit1Queue.removeAt(0);
        edit1ToEdit2 += r1.getNewLength() - r1.replaceRange.length;
      }

      if (firstIntersecting == null) {
        result.add(_deltaReplacement(r2, -edit1ToEdit2));
      } else {
        final int newReplaceRangeStart = _min(
          firstIntersecting.replaceRange.start,
          r2.replaceRange.start - firstEdit1ToEdit2,
        );

        final int prefixLength =
            r2.replaceRange.start - (firstIntersecting.replaceRange.start + firstEdit1ToEdit2);
        if (prefixLength > 0) {
          result.add(
            _sliceReplacement(
              firstIntersecting,
              OffsetRange.emptyAt(newReplaceRangeStart),
              OffsetRange(0, prefixLength),
            ),
          );
        }
        if (lastIntersecting == null) {
          throw _bug('Invariant violation: lastIntersecting is undefined');
        }
        final int suffixLength = (lastIntersecting.replaceRange.endExclusive + edit1ToEdit2) -
            r2.replaceRange.endExclusive;
        if (suffixLength > 0) {
          final T e = _sliceReplacement(
            lastIntersecting,
            OffsetRange.ofStartAndLength(lastIntersecting.replaceRange.endExclusive, 0),
            OffsetRange(
              lastIntersecting.getNewLength() - suffixLength,
              lastIntersecting.getNewLength(),
            ),
          );
          edit1Queue.insert(0, e);
          edit1ToEdit2 -= e.getNewLength() - e.replaceRange.length;
        }

        final OffsetRange newReplaceRange = OffsetRange(
          newReplaceRangeStart,
          r2.replaceRange.endExclusive - edit1ToEdit2,
        );
        result.add(
          _sliceReplacement(r2, newReplaceRange, OffsetRange(0, r2.getNewLength())),
        );
      }
    }

    while (edit1Queue.isNotEmpty) {
      result.add(edit1Queue.removeAt(0));
    }

    return _createNew(result).normalize();
  }

  int _min(int a, int b) => a < b ? a : b;

  /// 1:1: `Replacement.slice(range, rangeInReplacement)`.
  T _sliceReplacement(T replacement, OffsetRange range, OffsetRange rangeInReplacement);

  /// 1:1: `Replacement.delta(offset)`.
  T _deltaReplacement(T replacement, int offset);

  /// 1:1: `isEmpty`.
  bool get isEmpty => replacements.isEmpty;

  @override
  String toString() =>
      '[${replacements.map((T e) => e.toString()).join(', ')}]';
}

/// 1:1: `BaseStringReplacement`.
abstract class _BaseStringReplacement extends _BaseReplacement {
  _BaseStringReplacement(super.replaceRange, this.newText);

  final String newText;

  @override
  int getNewLength() => newText.length;

  /// 1:1: `replace` — the same replacement applied to another string.
  String replaceWith(String str) =>
      '${str.substring(0, replaceRange.start)}$newText${str.substring(replaceRange.endExclusive)}';

  /// 1:1: `isNeutralOn`.
  bool isNeutralOn(String text) =>
      newText == text.substring(replaceRange.start, replaceRange.endExclusive);

  @override
  String toString() => '${replaceRange.toString()} -> ${_jsonQuote(newText)}';

  static String _jsonQuote(String s) =>
      '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', '\\n').replaceAll('\r', '\\r')}"';
}

/// 1:1: `BaseStringEdit`.
abstract class _BaseStringEdit<TEdit extends _BaseStringEdit<TEdit>>
    extends _BaseEdit<StringReplacement, TEdit> {
  _BaseStringEdit(super.replacements);

  /// 1:1: `apply`.
  String apply(String base) {
    final StringBuffer resultText = StringBuffer();
    int pos = 0;
    for (final StringReplacement edit in replacements) {
      resultText
        ..write(base.substring(pos, edit.replaceRange.start))
        ..write(edit.newText);
      pos = edit.replaceRange.endExclusive;
    }
    resultText.write(base.substring(pos));
    return resultText.toString();
  }

  /// 1:1: `inverseOnSlice`.
  StringEdit inverseOnSlice(String Function(int start, int endEx) getOriginalSlice) {
    final List<StringReplacement> edits = <StringReplacement>[];
    int offset = 0;
    for (final StringReplacement e in replacements) {
      edits.add(
        StringReplacement.replace(
          OffsetRange.ofStartAndLength(e.replaceRange.start + offset, e.newText.length),
          getOriginalSlice(e.replaceRange.start, e.replaceRange.endExclusive),
        ),
      );
      offset += e.newText.length - e.replaceRange.length;
    }
    return StringEdit(edits);
  }

  /// 1:1: `inverse`.
  StringEdit inverse(String original) =>
      inverseOnSlice((int start, int endEx) => original.substring(start, endEx));

  /// 1:1: `rebaseSkipConflicting`.
  StringEdit rebaseSkipConflicting(StringEdit base) => _tryRebase(base, false);

  /// 1:1: `tryRebase` — `null` where upstream returns `undefined`.
  StringEdit? tryRebase(StringEdit base) {
    try {
      return _tryRebase(base, true);
    } on _Conflict {
      return null;
    }
  }


  /// 1:1: `_tryRebase`.
  StringEdit _tryRebase(StringEdit base, bool noOverlap) {
    final List<StringReplacement> newEdits = <StringReplacement>[];

    int baseIdx = 0;
    int ourIdx = 0;
    int offset = 0;

    while (ourIdx < replacements.length || baseIdx < base.replacements.length) {
      // Take the edit that starts first.
      final StringReplacement? baseEdit =
          baseIdx < base.replacements.length ? base.replacements[baseIdx] : null;
      final StringReplacement? ourEdit =
          ourIdx < replacements.length ? replacements[ourIdx] : null;

      if (ourEdit == null) {
        // We processed all our edits.
        break;
      } else if (baseEdit == null) {
        // No more edits from base.
        final OffsetRange transformedRange = ourEdit.replaceRange.delta(offset);
        newEdits.add(StringReplacement(transformedRange, ourEdit.newText));
        ourIdx++;
      } else if (ourEdit.replaceRange.intersects(baseEdit.replaceRange) ||
          _areConcurrentInserts(ourEdit.replaceRange, baseEdit.replaceRange) ||
          _isInsertStrictlyInsideRange(ourEdit.replaceRange, baseEdit.replaceRange) ||
          _isInsertStrictlyInsideRange(baseEdit.replaceRange, ourEdit.replaceRange)) {
        ourIdx++; // Don't take our edit, as it is conflicting -> skip.
        // (Upstream `if (noOverlap) return undefined;` — noOverlap is always
        // true for `tryRebase`, so the conflicting case always bails out.)
        if (noOverlap) {
          throw const _Conflict();
        }
      } else if (ourEdit.replaceRange.start < baseEdit.replaceRange.start ||
          (ourEdit.replaceRange.isEmpty &&
              ourEdit.replaceRange.start == baseEdit.replaceRange.start)) {
        // Our edit starts first, or is an insert at the start of base's range.
        final OffsetRange transformedRange = ourEdit.replaceRange.delta(offset);
        newEdits.add(StringReplacement(transformedRange, ourEdit.newText));
        ourIdx++;
      } else {
        baseIdx++;
        offset += baseEdit.newText.length - baseEdit.replaceRange.length;
      }
    }

    return StringEdit(newEdits);
  }

  /// 1:1: `areConcurrentInserts` — two inserts at the same offset conflict.
  static bool _areConcurrentInserts(OffsetRange r1, OffsetRange r2) =>
      r1.isEmpty && r2.isEmpty && r1.start == r2.start;

  /// 1:1: `isInsertStrictlyInsideRange`.
  static bool _isInsertStrictlyInsideRange(OffsetRange insert, OffsetRange range) =>
      insert.isEmpty && range.start < insert.start && insert.start < range.endExclusive;

  /// 1:1: `getNewRanges`.
  List<OffsetRange> getNewRanges() {
    final List<OffsetRange> ranges = <OffsetRange>[];
    int offset = 0;
    for (final StringReplacement e in replacements) {
      ranges.add(
        OffsetRange.ofStartAndLength(e.replaceRange.start + offset, e.getNewLength()),
      );
      offset += e.getLengthDelta();
    }
    return ranges;
  }

  /// 1:1: `getJoinedReplaceRange` — `first.join(last)`.
  OffsetRange? getJoinedReplaceRange() {
    if (replacements.isEmpty) return null;
    return replacements.first.replaceRange.join(replacements.last.replaceRange);
  }

  /// 1:1: `getLengthDelta`.
  int getLengthDelta() =>
      replacements.fold<int>(0, (int sum, StringReplacement e) => sum + e.getLengthDelta());

  /// 1:1: `applyToOffset`.
  int applyToOffset(int originalOffset) {
    int accumulatedDelta = 0;
    for (final StringReplacement r in replacements) {
      if (r.replaceRange.start <= originalOffset) {
        if (originalOffset < r.replaceRange.endExclusive) {
          // The offset is in the replaced range.
          return r.replaceRange.start + accumulatedDelta;
        }
        accumulatedDelta += r.getNewLength() - r.replaceRange.length;
      } else {
        break;
      }
    }
    return originalOffset + accumulatedDelta;
  }

  /// 1:1: `applyToOffsetRange`.
  OffsetRange applyToOffsetRange(OffsetRange originalRange) => OffsetRange(
        applyToOffset(originalRange.start),
        applyToOffset(originalRange.endExclusive),
      );
}

/// Thrown internally when `tryRebase` hits a conflicting edit; converted to
/// `null` at the public boundary (upstream returns `undefined` — a `throw` is
/// the only escape from the walk in Dart).
class _Conflict implements Exception {
  const _Conflict();
}

/// 1:1: `StringReplacement`.
class StringReplacement extends _BaseStringReplacement {
  /// 1:1: `new StringReplacement(range, text)`.
  StringReplacement(super.replaceRange, super.newText);

  /// 1:1: `StringReplacement.insert`.
  static StringReplacement insert(int offset, String text) =>
      StringReplacement(OffsetRange.emptyAt(offset), text);

  /// 1:1: `StringReplacement.replace`.
  static StringReplacement replace(OffsetRange range, String text) =>
      StringReplacement(range, text);

  /// 1:1: `StringReplacement.delete`.
  static StringReplacement delete(OffsetRange range) =>
      StringReplacement(range, '');

  /// 1:1: `equals`.
  bool equals(StringReplacement other) =>
      replaceRange.equals(other.replaceRange) && newText == other.newText;

  /// 1:1: `tryJoinTouching`.
  StringReplacement? tryJoinTouching(StringReplacement other) => StringReplacement(
        replaceRange.joinRightTouching(other.replaceRange),
        newText + other.newText,
      );

  /// 1:1: `slice(range, rangeInReplacement?)`.
  ///
  /// [rangeInReplacement] selects the part of [newText] to keep; when omitted
  /// the whole text is kept (upstream `slice` without the second argument).
  StringReplacement slice(OffsetRange range, [OffsetRange? rangeInReplacement]) =>
      StringReplacement(
        range,
        rangeInReplacement == null ? newText : rangeInReplacement.substring(newText),
      );

  /// 1:1: `inverse` — notes: upstream exposes it via `toEdit().inverse`.
  StringReplacement inverse(String base) => StringReplacement(
        OffsetRange.ofStartAndLength(replaceRange.start, newText.length),
        base.substring(replaceRange.start, replaceRange.endExclusive),
      );

  /// 1:1: `removeCommonSuffixPrefix(originalText)`
  /// (`edits/stringEdit.ts:222-239`): the minimal replacement that turns
  /// `originalText` into the same result as this edit.
  StringReplacement removeCommonSuffixPrefix(String originalText) {
    final String oldText =
        originalText.substring(replaceRange.start, replaceRange.endExclusive);
    final int prefixLen = commonPrefixLength(oldText, newText);
    int suffixLen = commonSuffixLength(oldText, newText);
    if (suffixLen > oldText.length - prefixLen) {
      suffixLen = oldText.length - prefixLen;
    }
    if (suffixLen > newText.length - prefixLen) {
      suffixLen = newText.length - prefixLen;
    }
    final OffsetRange range = OffsetRange(
      replaceRange.start + prefixLen,
      replaceRange.endExclusive - suffixLen,
    );
    final String text =
        newText.substring(prefixLen, newText.length - suffixLen);
    return StringReplacement(range, text);
  }

  StringReplacement delta(int offset) =>
      StringReplacement(replaceRange.delta(offset), newText);
}

/// 1:1: `StringEdit`.
class StringEdit extends _BaseStringEdit<StringEdit> {
  /// 1:1: `new StringEdit(replacements)` — the sorted/disjoint check is in the
  /// `BaseEdit` constructor.
  StringEdit(super.replacements);

  /// 1:1: `StringEdit.empty`.
  static final StringEdit empty = StringEdit(<StringReplacement>[]);

  /// 1:1: `StringEdit.create`.
  static StringEdit create(List<StringReplacement> replacements) =>
      StringEdit(replacements);

  /// 1:1: `StringEdit.single`.
  static StringEdit single(StringReplacement replacement) =>
      StringEdit(<StringReplacement>[replacement]);

  /// 1:1: `StringEdit.replace`.
  static StringEdit replace(OffsetRange range, String replacement) =>
      StringEdit(<StringReplacement>[StringReplacement(range, replacement)]);

  /// 1:1: `StringEdit.insert`.
  static StringEdit insert(int offset, String replacement) =>
      StringEdit(<StringReplacement>[
        StringReplacement(OffsetRange.emptyAt(offset), replacement),
      ]);

  /// 1:1: `StringEdit.delete`.
  static StringEdit delete(OffsetRange range) =>
      StringEdit(<StringReplacement>[StringReplacement(range, '')]);

  /// 1:1: `StringEdit.compose(edits)`.
  static StringEdit composeAll(List<StringEdit> edits) {
    if (edits.isEmpty) return StringEdit.empty;
    StringEdit result = edits[0];
    for (int i = 1; i < edits.length; i++) {
      result = result.compose(edits[i]);
    }
    return result;
  }

  @override
  StringEdit _createNew(List<StringReplacement> replacements) =>
      StringEdit(replacements);

  @override
  bool _replacementEquals(StringReplacement a, StringReplacement b) => a.equals(b);

  @override
  StringReplacement _sliceReplacement(
    StringReplacement replacement,
    OffsetRange range,
    OffsetRange rangeInReplacement,
  ) =>
      replacement.slice(range, rangeInReplacement);

  @override
  StringReplacement _deltaReplacement(StringReplacement replacement, int offset) =>
      replacement.delta(offset);
}

/// 1:1: `ArrayReplacement`.
class ArrayReplacement<T> extends _BaseReplacement {
  ArrayReplacement(super.replaceRange, this.newValue);

  /// Upstream names this `newValue`.
  final List<T> newValue;

  @override
  int getNewLength() => newValue.length;

  /// 1:1: `equals`.
  bool equals(ArrayReplacement<T> other) {
    if (!replaceRange.equals(other.replaceRange)) return false;
    if (newValue.length != other.newValue.length) return false;
    for (int i = 0; i < newValue.length; i++) {
      if (newValue[i] != other.newValue[i]) return false;
    }
    return true;
  }

  /// 1:1: `slice(range, rangeInReplacement)`.
  ArrayReplacement<T> slice(OffsetRange range, OffsetRange rangeInReplacement) =>
      ArrayReplacement<T>(range, rangeInReplacement.slice(newValue));

  ArrayReplacement<T> delta(int offset) =>
      ArrayReplacement<T>(replaceRange.delta(offset), newValue);

  @override
  String toString() => '{ ${replaceRange.toString()} -> ${newValue.length} }';
}

/// 1:1: `ArrayEdit`.
class ArrayEdit<T> extends _BaseEdit<ArrayReplacement<T>, ArrayEdit<T>> {
  ArrayEdit(super.replacements);

  /// 1:1: `ArrayEdit.empty`.
  static final ArrayEdit<Never> empty = ArrayEdit<Never>(<ArrayReplacement<Never>>[]);

  /// 1:1: `ArrayEdit.create`.
  static ArrayEdit<T> create<T>(List<ArrayReplacement<T>> replacements) =>
      ArrayEdit<T>(replacements);

  /// 1:1: `ArrayEdit.single`.
  static ArrayEdit<T> single<T>(ArrayReplacement<T> replacement) =>
      ArrayEdit<T>(<ArrayReplacement<T>>[replacement]);

  /// 1:1: `ArrayEdit.replace`.
  static ArrayEdit<T> replace<T>(OffsetRange range, List<T> replacement) =>
      ArrayEdit<T>(<ArrayReplacement<T>>[ArrayReplacement<T>(range, replacement)]);

  /// 1:1: `ArrayEdit.insert`.
  static ArrayEdit<T> insert<T>(int offset, List<T> replacement) =>
      ArrayEdit<T>(<ArrayReplacement<T>>[
        ArrayReplacement<T>(OffsetRange.emptyAt(offset), replacement),
      ]);

  /// 1:1: `ArrayEdit.delete`.
  static ArrayEdit<T> delete<T>(OffsetRange range) =>
      ArrayEdit<T>(<ArrayReplacement<T>>[ArrayReplacement<T>(range, <T>[])]);

  /// 1:1: `apply`.
  List<T> apply(List<T> data) {
    final List<T> resultData = <T>[];
    int pos = 0;
    for (final ArrayReplacement<T> edit in replacements) {
      resultData.addAll(data.sublist(pos, edit.replaceRange.start));
      resultData.addAll(edit.newValue);
      pos = edit.replaceRange.endExclusive;
    }
    resultData.addAll(data.sublist(pos));
    return resultData;
  }

  /// 1:1: `inverse`.
  ArrayEdit<T> inverse(List<T> baseVal) {
    final List<ArrayReplacement<T>> edits = <ArrayReplacement<T>>[];
    int offset = 0;
    for (final ArrayReplacement<T> e in replacements) {
      edits.add(
        ArrayReplacement<T>(
          OffsetRange.ofStartAndLength(e.replaceRange.start + offset, e.newValue.length),
          baseVal.sublist(e.replaceRange.start, e.replaceRange.endExclusive),
        ),
      );
      offset += e.newValue.length - e.replaceRange.length;
    }
    return ArrayEdit<T>(edits);
  }

  @override
  ArrayEdit<T> _createNew(List<ArrayReplacement<T>> replacements) =>
      ArrayEdit<T>(replacements);

  @override
  bool _replacementEquals(ArrayReplacement<T> a, ArrayReplacement<T> b) => a.equals(b);

  @override
  ArrayReplacement<T> _sliceReplacement(
    ArrayReplacement<T> replacement,
    OffsetRange range,
    OffsetRange rangeInReplacement,
  ) =>
      replacement.slice(range, rangeInReplacement);

  @override
  ArrayReplacement<T> _deltaReplacement(ArrayReplacement<T> replacement, int offset) =>
      replacement.delta(offset);
}

// ---------------------------------------------------------------------------
// Port of vscode `src/vs/editor/common/core/edits/textEdit.ts` (`TextEdit`,
// `TextReplacement`) plus the two `src/vs/base/common/strings.ts` helpers it
// uses (`commonPrefixLength`, `commonSuffixLength`).
//
// Kept verbatim from upstream:
//  * `TextEdit`'s constructor invariant (`checkAdjacentItems`: each
//    replacement starts at or after the previous one's end, here an
//    [ArgumentError] on violation);
//  * `normalize` (joins touching edits, drops empty ones);
//  * `apply` / `applyToString` / `inverse` / `getNewRanges` / `toReplacement`
//    / `mapPosition` / `mapRange` / `inverseMapPosition` / `inverseMapRange`;
//  * `TextReplacement.removeCommonPrefixAndSuffix` (and the prefix/suffix
//    halves) and `isEffectiveDeletion`, including the `\r\n` -> `\n`
//    normalization and the surrogate-pair-safe `TextLength.addToPosition`;
//  * `removeCommonPrefixAndSuffix` is the one `textEdit.test.ts` case that
//    observes normalization.
//
// Dropped (not exercised by anything in this port, like the dropped members
// of `StringEdit` above): `toString(text)`, `equals`, `toSingleEditOperation`,
// `extendToCoverRange` / `extendToFullLine`, `joinReplacements` /
// `fromStringReplacement` / `fromStringEdit`, `fromParallelReplacementsUnsorted`
// and `compose` (the AI-written upstream merge walk). `TextEdit.compose` is
// therefore absent; `stringEdit.test.ts` covers the same algebra through
// [StringEdit.compose].
//
// Dart differences (documented):
//  * `rangeFromPositions(start, end)` throws when `start` is after `end`
//    (upstream `BugIndicatingError`), except for the
//    `Number.MAX_SAFE_INTEGER` column special case, kept as [maxSafeInteger];
//  * `Position | Range` return types become [PositionOrRange], a small
//    sealed-ish carrier with [PositionOrRange.startPosition]/
//    [PositionOrRange.endPosition] so callers can pick a corner exactly like
//    upstream `getStart`/`getEnd`;
//  * `removeAll('\r\n', '\n')` -> Dart `String.replaceAll`.

/// 1:1: the upstream `rangeFromPositions` helper used by `textEdit.ts`.
Range _rangeFromPositions(Position start, Position end) {
  if (start.lineNumber == end.lineNumber && start.column == maxSafeInteger) {
    return Range.fromPositions(end, end);
  } else if (!Position.isBeforeOrEqual(start, end)) {
    throw _bug('start must be before end');
  }
  return Range(start.lineNumber, start.column, end.lineNumber, end.column);
}

/// Upstream `Position | Range` (the return type of `mapPosition`).
///
/// `isPosition` selects which of the two upstream shapes an instance carries;
/// [startPosition]/[endPosition] are the upstream `getStart`/`getEnd` helpers
/// from `mapRange` (a `Position` is its own start and end).
class PositionOrRange {
  const PositionOrRange.position(this.position)
      : range = null;
  const PositionOrRange.range(this.range) : position = null;

  final Position? position;
  final Range? range;

  bool get isPosition => position != null;

  /// Upstream `getStart(p)`.
  Position get startPosition => position ?? range!.getStartPosition();

  /// Upstream `getEnd(p)`.
  Position get endPosition => position ?? range!.getEndPosition();

  @override
  String toString() => position?.toString() ?? range.toString();
}

/// 1:1: `export class TextEdit`.
class TextEdit {
  /// 1:1: `new TextEdit(replacements)` — upstream `assertFn(() =>
  /// checkAdjacentItems(...))`.
  TextEdit(this.replacements) {
    Position? previousEnd;
    for (final TextReplacement replacement in replacements) {
      final Position start = replacement.range.getStartPosition();
      final Position end = replacement.range.getEndPosition();
      if (previousEnd != null && !Position.isBeforeOrEqual(previousEnd, start)) {
        throw _bug('Edits must be ordered and non-overlapping');
      }
      if (!Position.isBeforeOrEqual(start, end)) {
        throw _bug('start must be before end');
      }
      previousEnd = end;
    }
  }

  /// 1:1: `TextEdit.replace(originalRange, newText)`.
  static TextEdit replace(Range originalRange, String newText) =>
      TextEdit(<TextReplacement>[TextReplacement(originalRange, newText)]);

  /// 1:1: `TextEdit.delete(range)`.
  static TextEdit delete(Range range) =>
      TextEdit(<TextReplacement>[TextReplacement(range, '')]);

  /// 1:1: `TextEdit.insert(position, newText)`.
  static TextEdit insert(Position position, String newText) => TextEdit(
      <TextReplacement>[
        TextReplacement(Range.fromPositions(position, position), newText)
      ]);

  /// 1:1: `TextEdit.fromParallelReplacementsUnsorted(replacements)`: sorts by
  /// range start (`Range.compareRangesUsingStarts`).
  static TextEdit fromParallelReplacementsUnsorted(
    List<TextReplacement> replacements,
  ) {
    final List<TextReplacement> sorted = List<TextReplacement>.of(replacements)
      ..sort(
        (TextReplacement a, TextReplacement b) =>
            Range.compareRangesUsingStarts(a.range, b.range),
      );
    return TextEdit(sorted);
  }

  final List<TextReplacement> replacements;

  /// 1:1: `normalize()` — joins touching edits and removes empty edits.
  TextEdit normalize() {
    final List<TextReplacement> result = <TextReplacement>[];
    for (final TextReplacement r in replacements) {
      if (result.isNotEmpty &&
          Position.equals(
              result[result.length - 1].range.getEndPosition(),
              r.range.getStartPosition())) {
        final TextReplacement last = result[result.length - 1];
        result[result.length - 1] =
            TextReplacement(last.range.plus(r.range), last.text + r.text);
      } else if (!r.isEmpty) {
        result.add(r);
      }
    }
    return TextEdit(result);
  }

  /// 1:1: `mapPosition(position)`.
  PositionOrRange mapPosition(Position position) {
    int lineDelta = 0;
    int curLine = 0;
    int columnDeltaInCurLine = 0;

    for (final TextReplacement replacement in replacements) {
      final Position start = replacement.range.getStartPosition();

      if (Position.isBeforeOrEqual(position, start)) {
        break;
      }

      final Position end = replacement.range.getEndPosition();
      final TextLength len = TextLength.ofText(replacement.text);
      if (Position.isBefore(position, end)) {
        final Position startPos = Position(
          start.lineNumber + lineDelta,
          start.column +
              (start.lineNumber + lineDelta == curLine
                  ? columnDeltaInCurLine
                  : 0),
        );
        final Position endPos = len.addToPosition(startPos);
        return PositionOrRange.range(_rangeFromPositions(startPos, endPos));
      }

      if (start.lineNumber + lineDelta != curLine) {
        columnDeltaInCurLine = 0;
      }

      lineDelta +=
          len.lineCount - (replacement.range.endLineNumber - replacement.range.startLineNumber);

      if (len.lineCount == 0) {
        if (end.lineNumber != start.lineNumber) {
          columnDeltaInCurLine += len.columnCount - (end.column - 1);
        } else {
          columnDeltaInCurLine += len.columnCount - (end.column - start.column);
        }
      } else {
        columnDeltaInCurLine = len.columnCount;
      }
      curLine = end.lineNumber + lineDelta;
    }

    return PositionOrRange.position(Position(
      position.lineNumber + lineDelta,
      position.column +
          (position.lineNumber + lineDelta == curLine
              ? columnDeltaInCurLine
              : 0),
    ));
  }

  /// 1:1: `mapRange(range)`.
  Range mapRange(Range range) {
    final Position start = mapPosition(range.getStartPosition()).startPosition;
    final Position end = mapPosition(range.getEndPosition()).endPosition;
    return _rangeFromPositions(start, end);
  }

  /// 1:1: `inverseMapPosition(positionAfterEdit, doc)`.
  PositionOrRange inverseMapPosition(Position positionAfterEdit, AbstractText doc) {
    final TextEdit reversed = inverse(doc);
    return reversed.mapPosition(positionAfterEdit);
  }

  /// 1:1: `inverseMapRange(range, doc)`.
  Range inverseMapRange(Range range, AbstractText doc) {
    final TextEdit reversed = inverse(doc);
    return reversed.mapRange(range);
  }

  /// 1:1: `compose(other)` — invariant
  /// `other.applyToString(this.applyToString(s0)) ==
  /// this.compose(other).applyToString(s0)`.
  ///
  /// This is the upstream `TextEdit.compose` walk kept verbatim (upstream
  /// warns it is "written by AI, but well tested"; it is *not* the same
  /// algorithm as [StringEdit.compose] — it walks the `s0` positions of both
  /// edits, which is why `e2`'s ranges are positions in `s1`). Every branch,
  /// local-name and order of operations is copied 1:1; the only Dart
  /// differences are the two closures (`ensureHead`/`splitText`) becoming
  /// private methods over [_TextEditComposeState], and `string | null`
  /// becoming `String?`.
  TextEdit compose(TextEdit other) {
    final _TextEditComposeState state = _TextEditComposeState(this, other);
    return state.run();
  }

  /// 1:1: `apply(text)`.
  String apply(AbstractText text) {
    final StringBuffer result = StringBuffer();
    Position lastEditEnd = const Position(1, 1);
    for (final TextReplacement replacement in replacements) {
      final Range editRange = replacement.range;
      final Position editStart = editRange.getStartPosition();
      final Position editEnd = editRange.getEndPosition();

      final Range r = _rangeFromPositions(lastEditEnd, editStart);
      if (!r.isEmptyRange()) {
        result.write(text.getValueOfRange(r));
      }
      result.write(replacement.text);
      lastEditEnd = editEnd;
    }
    final Range r = _rangeFromPositions(lastEditEnd, text.endPositionExclusive);
    if (!r.isEmptyRange()) {
      result.write(text.getValueOfRange(r));
    }
    return result.toString();
  }

  /// 1:1: `applyToString(str)`.
  String applyToString(String str) => apply(StringText(str));

  /// 1:1: `inverse(doc)`.
  TextEdit inverse(AbstractText doc) {
    final List<Range> ranges = getNewRanges();
    return TextEdit(<TextReplacement>[
      for (int idx = 0; idx < replacements.length; idx++)
        TextReplacement(ranges[idx], doc.getValueOfRange(replacements[idx].range)),
    ]);
  }

  /// 1:1: `getNewRanges()`.
  List<Range> getNewRanges() {
    final List<Range> newRanges = <Range>[];
    int previousEditEndLineNumber = 0;
    int lineOffset = 0;
    int columnOffset = 0;
    for (final TextReplacement replacement in replacements) {
      final TextLength textLength = TextLength.ofText(replacement.text);
      final Position newRangeStart = Position.lift(Position(
        replacement.range.startLineNumber + lineOffset,
        replacement.range.startColumn +
            (replacement.range.startLineNumber == previousEditEndLineNumber
                ? columnOffset
                : 0),
      ));
      final Range newRange = textLength.createRange(newRangeStart);
      newRanges.add(newRange);
      lineOffset = newRange.endLineNumber - replacement.range.endLineNumber;
      columnOffset = newRange.endColumn - replacement.range.endColumn;
      previousEditEndLineNumber = replacement.range.endLineNumber;
    }
    return newRanges;
  }

  /// 1:1: `toReplacement(text)`.
  TextReplacement toReplacement(AbstractText text) {
    if (replacements.isEmpty) {
      throw _bug('No replacements');
    }
    if (replacements.length == 1) {
      return replacements[0];
    }

    final Position startPos = replacements[0].range.getStartPosition();
    final Position endPos = replacements[replacements.length - 1].range.getEndPosition();

    final StringBuffer newText = StringBuffer();

    for (int i = 0; i < replacements.length; i++) {
      final TextReplacement curEdit = replacements[i];
      newText.write(curEdit.text);
      if (i < replacements.length - 1) {
        final TextReplacement nextEdit = replacements[i + 1];
        final Range gapRange = Range.fromPositions(
            curEdit.range.getEndPosition(), nextEdit.range.getStartPosition());
        final String gapText = text.getValueOfRange(gapRange);
        newText.write(gapText);
      }
    }
    return TextReplacement(Range.fromPositions(startPos, endPos), newText.toString());
  }
}

/// 1:1: `export class TextReplacement`.
class TextReplacement {
  const TextReplacement(this.range, this.text);

  final Range range;
  final String text;

  /// 1:1: `isEmpty`.
  bool get isEmpty => range.isEmptyRange() && text.isEmpty;

  /// 1:1: `TextReplacement.equals(first, second)`.
  static bool equalsReplacement(TextReplacement first, TextReplacement second) =>
      Range.equalsRange(first.range, second.range) && first.text == second.text;

  /// 1:1: `TextReplacement.fromStringReplacement(replacement,
  /// initialState)`.
  static TextReplacement fromStringReplacement(
    StringReplacement replacement,
    AbstractText initialState,
  ) => TextReplacement(
    initialState.getTransformer().getRange(replacement.replaceRange),
    replacement.newText,
  );

  /// 1:1: `equals(other)`.
  bool equals(TextReplacement other) => equalsReplacement(this, other);

  /// 1:1: `toEdit()`.
  TextEdit toEdit() => TextEdit(<TextReplacement>[this]);

  /// 1:1: `extendToCoverRange(range, initialValue)`.
  TextReplacement extendToCoverRange(Range range, AbstractText initialValue) {
    if (Range.containsRange(this.range, range)) {
      return this;
    }

    final Range newRange = this.range.plus(range);
    final String textBefore = initialValue.getValueOfRange(
        Range.fromPositions(newRange.getStartPosition(), this.range.getStartPosition()));
    final String textAfter = initialValue.getValueOfRange(
        Range.fromPositions(this.range.getEndPosition(), newRange.getEndPosition()));
    final String newText = textBefore + text + textAfter;
    return TextReplacement(newRange, newText);
  }

  /// 1:1: `extendToFullLine(initialValue)`.
  TextReplacement extendToFullLine(AbstractText initialValue) {
    final Range newRange = Range(
      range.startLineNumber,
      1,
      range.endLineNumber,
      initialValue.getTransformer().getLineLength(range.endLineNumber) + 1,
    );
    return extendToCoverRange(newRange, initialValue);
  }

  /// 1:1: `removeCommonPrefixAndSuffix(text)`.
  TextReplacement removeCommonPrefixAndSuffix(AbstractText text) {
    final TextReplacement prefix = removeCommonPrefix(text);
    final TextReplacement suffix = prefix.removeCommonSuffix(text);
    return suffix;
  }

  /// 1:1: `removeCommonPrefix(text)`.
  TextReplacement removeCommonPrefix(AbstractText text) {
    final String normalizedOriginalText =
        text.getValueOfRange(range).replaceAll('\r\n', '\n');
    final String normalizedModifiedText = this.text.replaceAll('\r\n', '\n');

    final int commonPrefixLen =
        commonPrefixLength(normalizedOriginalText, normalizedModifiedText);
    final Position start = TextLength.ofText(
            normalizedOriginalText.substring(0, commonPrefixLen))
        .addToPosition(range.getStartPosition());

    final String newText = normalizedModifiedText.substring(commonPrefixLen);
    final Range newRange = Range.fromPositions(start, range.getEndPosition());
    return TextReplacement(newRange, newText);
  }

  /// 1:1: `removeCommonSuffix(text)`.
  TextReplacement removeCommonSuffix(AbstractText text) {
    final String normalizedOriginalText =
        text.getValueOfRange(range).replaceAll('\r\n', '\n');
    final String normalizedModifiedText = this.text.replaceAll('\r\n', '\n');

    final int commonSuffixLen =
        commonSuffixLength(normalizedOriginalText, normalizedModifiedText);
    final Position end = TextLength.ofText(normalizedOriginalText.substring(
            0, normalizedOriginalText.length - commonSuffixLen))
        .addToPosition(range.getStartPosition());

    final String newText = normalizedModifiedText.substring(
        0, normalizedModifiedText.length - commonSuffixLen);
    final Range newRange = Range.fromPositions(range.getStartPosition(), end);
    return TextReplacement(newRange, newText);
  }

  /// 1:1: `isEffectiveDeletion(text)`.
  bool isEffectiveDeletion(AbstractText text) {
    String newText = this.text.replaceAll('\r\n', '\n');
    String existingText = text.getValueOfRange(range).replaceAll('\r\n', '\n');
    final int l = commonPrefixLength(newText, existingText);
    newText = newText.substring(l);
    existingText = existingText.substring(l);
    final int r = commonSuffixLength(newText, existingText);
    newText = newText.substring(0, newText.length - r);
    existingText = existingText.substring(0, existingText.length - r);

    return newText == '';
  }
}

/// Upstream `src/vs/base/common/strings.ts#commonPrefixLength`.
int commonPrefixLength(String a, String b) {
  final int len = a.length < b.length ? a.length : b.length;
  for (int i = 0; i < len; i++) {
    if (a.codeUnitAt(i) != b.codeUnitAt(i)) {
      return i;
    }
  }
  return len;
}

/// Upstream `src/vs/base/common/strings.ts#commonSuffixLength`.
int commonSuffixLength(String a, String b) {
  final int len = a.length < b.length ? a.length : b.length;
  for (int i = 1; i <= len; i++) {
    if (a.codeUnitAt(a.length - i) != b.codeUnitAt(b.length - i)) {
      return i - 1;
    }
  }
  return len;
}

/// Mutable locals of upstream `TextEdit.compose` (its two inner closures
/// `ensureHead` / `splitText` capture them). 1:1: field names follow the
/// upstream variable names.
class _TextEditComposeState {
  _TextEditComposeState(TextEdit self, TextEdit other) {
    edits1 = self.normalize();
    edits2 = other.normalize();
  }

  late final TextEdit edits1;
  late final TextEdit edits2;

  int edit1Idx = 0;
  int lastEdit1EndS0Line = 1;
  int lastEdit1EndS0Col = 1;

  int headSrcRangeStartLine = 0;
  int headSrcRangeStartCol = 0;
  int headSrcRangeEndLine = 0;
  int headSrcRangeEndCol = 0;
  String? headText;
  int headLengthLine = 0;
  int headLengthCol = 0;

  bool headHasValue = false;
  bool headIsInfinite = false;

  int currentPosInS1Line = 1;
  int currentPosInS1Col = 1;

  final List<TextReplacement> resultReplacements = <TextReplacement>[];

  /// Upstream `ensureHead()`.
  void ensureHead() {
    if (headHasValue) {
      return;
    }

    if (edit1Idx < edits1.replacements.length) {
      final TextReplacement nextEdit = edits1.replacements[edit1Idx];
      final Position nextEditStart = nextEdit.range.getStartPosition();

      final bool gapIsEmpty = (lastEdit1EndS0Line == nextEditStart.lineNumber) &&
          (lastEdit1EndS0Col == nextEditStart.column);

      if (!gapIsEmpty) {
        headSrcRangeStartLine = lastEdit1EndS0Line;
        headSrcRangeStartCol = lastEdit1EndS0Col;
        headSrcRangeEndLine = nextEditStart.lineNumber;
        headSrcRangeEndCol = nextEditStart.column;

        headText = null;

        if (lastEdit1EndS0Line == nextEditStart.lineNumber) {
          headLengthLine = 0;
          headLengthCol = nextEditStart.column - lastEdit1EndS0Col;
        } else {
          headLengthLine = nextEditStart.lineNumber - lastEdit1EndS0Line;
          headLengthCol = nextEditStart.column - 1;
        }

        headHasValue = true;
        lastEdit1EndS0Line = nextEditStart.lineNumber;
        lastEdit1EndS0Col = nextEditStart.column;
      } else {
        final Position nextEditEnd = nextEdit.range.getEndPosition();
        headSrcRangeStartLine = nextEditStart.lineNumber;
        headSrcRangeStartCol = nextEditStart.column;
        headSrcRangeEndLine = nextEditEnd.lineNumber;
        headSrcRangeEndCol = nextEditEnd.column;

        headText = nextEdit.text;

        int line = 0;
        int column = 0;
        final String text = nextEdit.text;
        for (int i = 0; i < text.length; i++) {
          if (text.codeUnitAt(i) == 10) {
            line++;
            column = 0;
          } else {
            column++;
          }
        }
        headLengthLine = line;
        headLengthCol = column;

        headHasValue = true;
        lastEdit1EndS0Line = nextEditEnd.lineNumber;
        lastEdit1EndS0Col = nextEditEnd.column;
        edit1Idx++;
      }
    } else {
      headIsInfinite = true;
      headSrcRangeStartLine = lastEdit1EndS0Line;
      headSrcRangeStartCol = lastEdit1EndS0Col;
      headHasValue = true;
    }
  }

  /// Upstream `splitText(text, lenLine, lenCol)`.
  List<String> splitText(String text, int lenLine, int lenCol) {
    if (lenLine == 0 && lenCol == 0) {
      return <String>['', text];
    }
    int line = 0;
    int offset = 0;
    while (line < lenLine) {
      final int idx = text.indexOf('\n', offset);
      if (idx == -1) {
        throw _bug('Text length mismatch');
      }
      offset = idx + 1;
      line++;
    }
    offset += lenCol;
    return <String>[text.substring(0, offset), text.substring(offset)];
  }

  /// Upstream body of `compose(other)`, after the `normalize()`/empty checks.
  TextEdit run() {
    if (edits1.replacements.isEmpty) {
      return edits2;
    }
    if (edits2.replacements.isEmpty) {
      return edits1;
    }

    for (final TextReplacement r2 in edits2.replacements) {
      final Position r2Start = r2.range.getStartPosition();
      final Position r2End = r2.range.getEndPosition();

      while (true) {
        if (currentPosInS1Line == r2Start.lineNumber &&
            currentPosInS1Col == r2Start.column) {
          break;
        }
        ensureHead();

        if (headIsInfinite) {
          final int distLine;
          final int distCol;
          if (currentPosInS1Line == r2Start.lineNumber) {
            distLine = 0;
            distCol = r2Start.column - currentPosInS1Col;
          } else {
            distLine = r2Start.lineNumber - currentPosInS1Line;
            distCol = r2Start.column - 1;
          }

          currentPosInS1Line = r2Start.lineNumber;
          currentPosInS1Col = r2Start.column;

          if (distLine == 0) {
            headSrcRangeStartCol += distCol;
          } else {
            headSrcRangeStartLine += distLine;
            headSrcRangeStartCol = distCol + 1;
          }
          break;
        }

        final int headEndInS1Line;
        final int headEndInS1Col;
        if (headLengthLine == 0) {
          headEndInS1Line = currentPosInS1Line;
          headEndInS1Col = currentPosInS1Col + headLengthCol;
        } else {
          headEndInS1Line = currentPosInS1Line + headLengthLine;
          headEndInS1Col = headLengthCol + 1;
        }

        bool r2StartIsBeforeHeadEnd = false;
        if (r2Start.lineNumber < headEndInS1Line) {
          r2StartIsBeforeHeadEnd = true;
        } else if (r2Start.lineNumber == headEndInS1Line) {
          r2StartIsBeforeHeadEnd = r2Start.column < headEndInS1Col;
        }

        if (r2StartIsBeforeHeadEnd) {
          final int splitLenLine;
          final int splitLenCol;
          if (currentPosInS1Line == r2Start.lineNumber) {
            splitLenLine = 0;
            splitLenCol = r2Start.column - currentPosInS1Col;
          } else {
            splitLenLine = r2Start.lineNumber - currentPosInS1Line;
            splitLenCol = r2Start.column - 1;
          }

          final int remainingLenLine;
          final int remainingLenCol;
          if (splitLenLine == headLengthLine) {
            remainingLenLine = 0;
            remainingLenCol = headLengthCol - splitLenCol;
          } else {
            remainingLenLine = headLengthLine - splitLenLine;
            remainingLenCol = headLengthCol;
          }

          if (headText != null) {
            final List<String> parts = splitText(headText!, splitLenLine, splitLenCol);
            resultReplacements.add(TextReplacement(
              Range(headSrcRangeStartLine, headSrcRangeStartCol,
                  headSrcRangeEndLine, headSrcRangeEndCol),
              parts[0],
            ));

            headText = parts[1];
            headLengthLine = remainingLenLine;
            headLengthCol = remainingLenCol;

            headSrcRangeStartLine = headSrcRangeEndLine;
            headSrcRangeStartCol = headSrcRangeEndCol;
          } else {
            final int splitPosLine;
            final int splitPosCol;
            if (splitLenLine == 0) {
              splitPosLine = headSrcRangeStartLine;
              splitPosCol = headSrcRangeStartCol + splitLenCol;
            } else {
              splitPosLine = headSrcRangeStartLine + splitLenLine;
              splitPosCol = splitLenCol + 1;
            }

            headSrcRangeStartLine = splitPosLine;
            headSrcRangeStartCol = splitPosCol;

            headLengthLine = remainingLenLine;
            headLengthCol = remainingLenCol;
          }
          currentPosInS1Line = r2Start.lineNumber;
          currentPosInS1Col = r2Start.column;
          break;
        }

        if (headText != null) {
          resultReplacements.add(TextReplacement(
            Range(headSrcRangeStartLine, headSrcRangeStartCol,
                headSrcRangeEndLine, headSrcRangeEndCol),
            headText!,
          ));
        }

        currentPosInS1Line = headEndInS1Line;
        currentPosInS1Col = headEndInS1Col;
        headHasValue = false;
      }

      int? consumedStartS0Line;
      int? consumedStartS0Col;
      int? consumedEndS0Line;
      int? consumedEndS0Col;

      while (true) {
        if (currentPosInS1Line == r2End.lineNumber &&
            currentPosInS1Col == r2End.column) {
          break;
        }
        ensureHead();

        if (headIsInfinite) {
          final int distLine;
          final int distCol;
          if (currentPosInS1Line == r2End.lineNumber) {
            distLine = 0;
            distCol = r2End.column - currentPosInS1Col;
          } else {
            distLine = r2End.lineNumber - currentPosInS1Line;
            distCol = r2End.column - 1;
          }

          final int rangeInS0EndLine;
          final int rangeInS0EndCol;
          if (distLine == 0) {
            rangeInS0EndLine = headSrcRangeStartLine;
            rangeInS0EndCol = headSrcRangeStartCol + distCol;
          } else {
            rangeInS0EndLine = headSrcRangeStartLine + distLine;
            rangeInS0EndCol = distCol + 1;
          }

          if (consumedStartS0Line == null) {
            consumedStartS0Line = headSrcRangeStartLine;
            consumedStartS0Col = headSrcRangeStartCol;
          }
          consumedEndS0Line = rangeInS0EndLine;
          consumedEndS0Col = rangeInS0EndCol;

          currentPosInS1Line = r2End.lineNumber;
          currentPosInS1Col = r2End.column;

          headSrcRangeStartLine = rangeInS0EndLine;
          headSrcRangeStartCol = rangeInS0EndCol;
          break;
        }

        final int headEndInS1Line;
        final int headEndInS1Col;
        if (headLengthLine == 0) {
          headEndInS1Line = currentPosInS1Line;
          headEndInS1Col = currentPosInS1Col + headLengthCol;
        } else {
          headEndInS1Line = currentPosInS1Line + headLengthLine;
          headEndInS1Col = headLengthCol + 1;
        }

        bool r2EndIsBeforeHeadEnd = false;
        if (r2End.lineNumber < headEndInS1Line) {
          r2EndIsBeforeHeadEnd = true;
        } else if (r2End.lineNumber == headEndInS1Line) {
          r2EndIsBeforeHeadEnd = r2End.column < headEndInS1Col;
        }

        if (r2EndIsBeforeHeadEnd) {
          final int splitLenLine;
          final int splitLenCol;
          if (currentPosInS1Line == r2End.lineNumber) {
            splitLenLine = 0;
            splitLenCol = r2End.column - currentPosInS1Col;
          } else {
            splitLenLine = r2End.lineNumber - currentPosInS1Line;
            splitLenCol = r2End.column - 1;
          }

          final int remainingLenLine;
          final int remainingLenCol;
          if (splitLenLine == headLengthLine) {
            remainingLenLine = 0;
            remainingLenCol = headLengthCol - splitLenCol;
          } else {
            remainingLenLine = headLengthLine - splitLenLine;
            remainingLenCol = headLengthCol;
          }

          if (headText != null) {
            if (consumedStartS0Line == null) {
              consumedStartS0Line = headSrcRangeStartLine;
              consumedStartS0Col = headSrcRangeStartCol;
            }
            consumedEndS0Line = headSrcRangeEndLine;
            consumedEndS0Col = headSrcRangeEndCol;

            final List<String> parts = splitText(headText!, splitLenLine, splitLenCol);
            headText = parts[1];
            headLengthLine = remainingLenLine;
            headLengthCol = remainingLenCol;

            headSrcRangeStartLine = headSrcRangeEndLine;
            headSrcRangeStartCol = headSrcRangeEndCol;
          } else {
            final int splitPosLine;
            final int splitPosCol;
            if (splitLenLine == 0) {
              splitPosLine = headSrcRangeStartLine;
              splitPosCol = headSrcRangeStartCol + splitLenCol;
            } else {
              splitPosLine = headSrcRangeStartLine + splitLenLine;
              splitPosCol = splitLenCol + 1;
            }

            if (consumedStartS0Line == null) {
              consumedStartS0Line = headSrcRangeStartLine;
              consumedStartS0Col = headSrcRangeStartCol;
            }
            consumedEndS0Line = splitPosLine;
            consumedEndS0Col = splitPosCol;

            headSrcRangeStartLine = splitPosLine;
            headSrcRangeStartCol = splitPosCol;

            headLengthLine = remainingLenLine;
            headLengthCol = remainingLenCol;
          }
          currentPosInS1Line = r2End.lineNumber;
          currentPosInS1Col = r2End.column;
          break;
        }

        if (consumedStartS0Line == null) {
          consumedStartS0Line = headSrcRangeStartLine;
          consumedStartS0Col = headSrcRangeStartCol;
        }
        consumedEndS0Line = headSrcRangeEndLine;
        consumedEndS0Col = headSrcRangeEndCol;

        currentPosInS1Line = headEndInS1Line;
        currentPosInS1Col = headEndInS1Col;
        headHasValue = false;
      }

      if (consumedStartS0Line != null) {
        resultReplacements.add(TextReplacement(
          Range(consumedStartS0Line, consumedStartS0Col!,
              consumedEndS0Line!, consumedEndS0Col!),
          r2.text,
        ));
      } else {
        ensureHead();
        final int insertPosS0Line = headSrcRangeStartLine;
        final int insertPosS0Col = headSrcRangeStartCol;
        resultReplacements.add(TextReplacement(
          Range(insertPosS0Line, insertPosS0Col, insertPosS0Line, insertPosS0Col),
          r2.text,
        ));
      }
    }

    while (true) {
      ensureHead();
      if (headIsInfinite) {
        break;
      }
      if (headText != null) {
        resultReplacements.add(TextReplacement(
          Range(headSrcRangeStartLine, headSrcRangeStartCol,
              headSrcRangeEndLine, headSrcRangeEndCol),
          headText!,
        ));
      }
      headHasValue = false;
    }

    return TextEdit(resultReplacements).normalize();
  }
}
