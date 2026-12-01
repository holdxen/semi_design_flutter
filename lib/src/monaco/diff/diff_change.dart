// Port of VSCode `src/vs/base/common/diff/diffChange.ts`.
//
// 1:1 移植：`IDiffChange` 是接口，`DiffChange` 是可变的实现（`PrettifyChanges` 会原地
// 调整 start/length，因此字段必须可写）。
//
// 偏移都是「元素索引」，对字符串而言是 code unit 下标（除非调用方用码点序列），
// 对行级 diff 而言是行号下标（0 基）。

/// 一处差异：原文/修改序列中受影响的区间。
abstract interface class IDiffChange {
  /// 原文序列中受影响的起始元素下标。
  int get originalStart;

  /// 原文序列中受影响的元素个数。
  int get originalLength;

  /// 修改序列中受影响的起始元素下标。
  int get modifiedStart;

  /// 修改序列中受影响的（新增）元素个数。
  int get modifiedLength;
}

/// [IDiffChange] 的默认实现，字段可变以支持 diff 的「美化」阶段原地调整。
class DiffChange implements IDiffChange {
  DiffChange(
    this.originalStart,
    this.originalLength,
    this.modifiedStart,
    this.modifiedLength,
  );

  @override
  int originalStart;

  @override
  int originalLength;

  @override
  int modifiedStart;

  @override
  int modifiedLength;

  /// 原文区间结束（不含）。
  int getOriginalEnd() => originalStart + originalLength;

  /// 修改区间结束（不含）。
  int getModifiedEnd() => modifiedStart + modifiedLength;

  @override
  bool operator ==(Object other) =>
      other is DiffChange &&
      other.originalStart == originalStart &&
      other.originalLength == originalLength &&
      other.modifiedStart == modifiedStart &&
      other.modifiedLength == modifiedLength;

  @override
  int get hashCode =>
      Object.hash(originalStart, originalLength, modifiedStart, modifiedLength);

  @override
  String toString() =>
      'DiffChange(original: $originalStart+$originalLength, '
      'modified: $modifiedStart+$modifiedLength)';
}
