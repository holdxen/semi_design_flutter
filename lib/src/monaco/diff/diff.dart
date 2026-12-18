// VSCode / Monaco 的 diff 算法移植（不含 Diff 编辑器 UI）。
//
// 分层：
//   * 基础：Myers LCS（`diff.ts`）+ legacy 行/字符 `DiffComputer`
//   * 现代：`DefaultLinesDiffComputer`（词级细化、启发式优化、move 检测）
//   * 数据模型：`Range`/`LineRange`/`RangeMapping`/`DetailedLineRangeMapping`/`LinesDiff`
export 'diff_change.dart';
export 'diff_computer.dart';
export 'lcs_diff.dart';

// 现代 diff 子系统
export 'diff_support.dart';
export 'offset_range.dart';
export 'line_range.dart';
export 'abstract_text.dart';
export 'diff_algorithm.dart';
export 'myers_diff_algorithm.dart';
export 'dynamic_programming_diffing.dart';
export 'line_sequence.dart';
export 'lines_slice_char_sequence.dart';
export 'heuristic_sequence_optimizations.dart';
export 'diff_utils.dart';
export 'compute_moved_lines.dart';
export 'range_mapping.dart';
export 'lines_diff_computer.dart';
export 'default_lines_diff_computer.dart';
export 'legacy_lines_diff_computer.dart';
export 'lines_diff_computers.dart';

// 文档级 diff provider（`common/diff/documentDiffProvider.ts`）与校验/回退
// （`verifyLinesDiff.ts` / `linesDiffWithFallback.ts`）。
export 'document_diff_provider.dart';
export 'document_diff_provider_impl.dart';
export 'lines_diff_with_fallback.dart';
export 'verify_lines_diff.dart';
