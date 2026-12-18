// Port of VSCode
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/combineTextEditInfos.ts`
// (`combineTextEditInfos`).
//
// 1:1 with these Dart differences (documented):
//  * upstream mutates a `const result: TextEditInfo[]` whose last element is
//    replaced in `pushEdit`; here the same replace-last-entry step is done on a
//    `List<TextEditInfo>` (Dart has no structural-equality literal objects, so
//    the pushed plain object `{ startOffset, endOffset, newLength }` becomes a
//    [TextEditInfo]).
//  * upstream `ArrayQueue` (`@internal`) is not needed: the algorithm is
//    transcribed into an index walk ([_queueOffset] into the fixed mapping
//    list, [_curItem] = the upstream `curItem`) with the same dequeue/split
//    order, so the produced edits are identical. `takeWhile(v => true)` (drain
//    the rest) becomes a slice from the queue index.
//  * `Length | undefined` (upstream "infinity") becomes `Length?`.
import 'before_edit_position_mapper.dart';
import 'length.dart';

/// 1:1: `export function combineTextEditInfos(first, second)`.
List<TextEditInfo> combineTextEditInfos(
    List<TextEditInfo> textEditInfoFirst, List<TextEditInfo> textEditInfoSecond) {
  if (textEditInfoFirst.isEmpty) {
    return textEditInfoSecond;
  }
  if (textEditInfoSecond.isEmpty) {
    return textEditInfoFirst;
  }

  // s0: State before any edits
  final List<LengthMapping> s0ToS1Mapping = _toLengthMapping(textEditInfoFirst);
  // s1: State after first edit, but before second edit
  final List<LengthMapping?> s1ToS2Map = <LengthMapping?>[
    ..._toLengthMapping(textEditInfoSecond),
    null, // Copy everything from old to new
  ];
  // s2: State after both edits

  int queueIdx = 0;
  LengthMapping? curItem =
      s0ToS1Mapping.isEmpty ? null : s0ToS1Mapping[queueIdx++];

  LengthMapping? dequeue() {
    if (queueIdx >= s0ToS1Mapping.length) {
      return null;
    }
    return s0ToS1Mapping[queueIdx++];
  }

  /// [s1Length] null means length "infinity".
  List<LengthMapping> nextS0ToS1MapWithS1LengthOf(Length? s1Length) {
    if (s1Length == null) {
      final List<LengthMapping> arr = <LengthMapping>[
        ...s0ToS1Mapping.sublist(queueIdx),
      ];
      queueIdx = s0ToS1Mapping.length;
      if (curItem != null) {
        arr.insert(0, curItem!);
      }
      return arr;
    }

    final List<LengthMapping> result = <LengthMapping>[];
    while (curItem != null && !lengthIsZero(s1Length!)) {
      final (LengthMapping, LengthMapping?) split = curItem!.splitAt(s1Length);
      final LengthMapping item = split.$1;
      final LengthMapping? remainingItem = split.$2;
      result.add(item);
      s1Length = lengthDiffNonNegative(item.lengthAfter, s1Length);
      curItem = remainingItem ?? dequeue();
    }
    if (!lengthIsZero(s1Length!)) {
      result.add(LengthMapping(false, s1Length, s1Length));
    }
    return result;
  }

  final List<TextEditInfo> result = <TextEditInfo>[];

  void pushEdit(Length startOffset, Length endOffset, Length newLength) {
    if (result.isNotEmpty &&
        lengthEquals(result[result.length - 1].endOffset, startOffset)) {
      final TextEditInfo lastResult = result[result.length - 1];
      result[result.length - 1] = TextEditInfo(lastResult.startOffset,
          endOffset, lengthAdd(lastResult.newLength, newLength));
    } else {
      result.add(TextEditInfo(startOffset, endOffset, newLength));
    }
  }

  Length s0offset = lengthZero;
  for (final LengthMapping? s1ToS2 in s1ToS2Map) {
    final bool modified = s1ToS2?.modified ?? false;
    final List<LengthMapping> s0ToS1Map =
        nextS0ToS1MapWithS1LengthOf(s1ToS2?.lengthBefore);
    if (modified) {
      final Length s0Length =
          sumLengths(s0ToS1Map, (LengthMapping s) => s.lengthBefore);
      final Length s0EndOffset = lengthAdd(s0offset, s0Length);
      pushEdit(s0offset, s0EndOffset, s1ToS2!.lengthAfter);
      s0offset = s0EndOffset;
    } else {
      for (final LengthMapping s1 in s0ToS1Map) {
        final Length s0startOffset = s0offset;
        s0offset = lengthAdd(s0offset, s1.lengthBefore);
        if (s1.modified) {
          pushEdit(s0startOffset, s0offset, s1.lengthAfter);
        }
      }
    }
  }

  return result;
}

/// 1:1: `class LengthMapping`.
class LengthMapping {
  const LengthMapping(
    /// If false, length before and length after equal.
    this.modified,
    this.lengthBefore,
    this.lengthAfter,
  );

  final bool modified;
  final Length lengthBefore;
  final Length lengthAfter;

  /// 1:1: `splitAt(lengthAfter)`.
  (LengthMapping, LengthMapping?) splitAt(Length lengthAfter) {
    final Length remainingLengthAfter =
        lengthDiffNonNegative(lengthAfter, this.lengthAfter);
    if (lengthEquals(remainingLengthAfter, lengthZero)) {
      return (this, null);
    } else if (modified) {
      return (
        LengthMapping(modified, lengthBefore, lengthAfter),
        LengthMapping(modified, lengthZero, remainingLengthAfter),
      );
    } else {
      return (
        LengthMapping(modified, lengthAfter, lengthAfter),
        LengthMapping(modified, remainingLengthAfter, remainingLengthAfter),
      );
    }
  }

  @override
  String toString() =>
      '${modified ? 'M' : 'U'}:${lengthToObj(lengthBefore)} -> '
      '${lengthToObj(lengthAfter)}';
}

/// 1:1: `toLengthMapping(textEditInfos)`.
List<LengthMapping> _toLengthMapping(List<TextEditInfo> textEditInfos) {
  final List<LengthMapping> result = <LengthMapping>[];
  Length lastOffset = lengthZero;
  for (final TextEditInfo textEditInfo in textEditInfos) {
    final Length spaceLength =
        lengthDiffNonNegative(lastOffset, textEditInfo.startOffset);
    if (!lengthIsZero(spaceLength)) {
      result.add(LengthMapping(false, spaceLength, spaceLength));
    }

    final Length lengthBefore =
        lengthDiffNonNegative(textEditInfo.startOffset, textEditInfo.endOffset);
    result.add(LengthMapping(true, lengthBefore, textEditInfo.newLength));
    lastOffset = textEditInfo.endOffset;
  }
  return result;
}
