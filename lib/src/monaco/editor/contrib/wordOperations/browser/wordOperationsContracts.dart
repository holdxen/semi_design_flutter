// ---------------------------------------------------------------------------
// Platform adaptation carrier for `contrib/wordOperations/browser/
// wordOperations.ts` (still pending as a full 1:1 port). Provides the erased
// `DeleteWordCommand` / `MoveWordCommand` base shapes so wordPartOperations
// can be ported 1:1 without importing an untranslated module.
// ---------------------------------------------------------------------------

import '../../../../editor/common/cursor/cursorWordOperations.dart'
    show DeleteWordContext, WordNavigationType;
import '../../../../editor/common/core/position.dart' show Position;
import '../../../../editor/common/core/range.dart' show Range;

/// 1:1: options shape of `DeleteWordCommand`.
class DeleteWordCommandOptions {
  DeleteWordCommandOptions({
    required this.whitespaceHeuristics,
    required this.wordNavigationType,
    required this.id,
    this.precondition,
    this.kbOpts,
  });

  final bool whitespaceHeuristics;
  final int wordNavigationType;
  final String id;
  final Object? precondition;
  final Map<String, Object?>? kbOpts;
}

/// 1:1: `class DeleteWordCommand` (minimal erased carrier).
abstract class DeleteWordCommand {
  DeleteWordCommand(this.options);

  final DeleteWordCommandOptions options;

  /// 1:1: hook implemented by subclasses.
  Range delete(DeleteWordContext ctx, int wordNavigationType);
}

/// 1:1: options shape of `MoveWordCommand`.
class MoveWordCommandOptions {
  MoveWordCommandOptions({
    required this.inSelectionMode,
    required this.wordNavigationType,
    required this.id,
    this.precondition,
    this.kbOpts,
  });

  final bool inSelectionMode;
  final int wordNavigationType;
  final String id;
  final Object? precondition;
  final Map<String, Object?>? kbOpts;
}

/// 1:1: `class MoveWordCommand` (minimal erased carrier).
abstract class MoveWordCommand {
  MoveWordCommand(this.options);

  final MoveWordCommandOptions options;

  /// 1:1: hook implemented by subclasses.
  Position move(Object wordSeparators, Object model, Position position,
      int wordNavigationType, bool hasMulticursor);
}
