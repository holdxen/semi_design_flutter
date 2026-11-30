import 'package:flutter/services.dart' show TextEditingValue, TextRange;

/// Tracks the platform IME composition (预编辑) range while typing.
///
/// The bridge feeds each platform [TextEditingValue] here. While a composition
/// is active we ask the controller to *coalesce* edits so the whole preedit
/// sequence collapses into a single undo step.
class ImeCompositionState {
  TextRange _range = TextRange.empty;

  /// Current composing range (offsets in the platform text). Empty when idle.
  TextRange get composingRange => _range;

  /// Whether the platform is currently composing (preedit) text.
  bool get isComposing => _range.isValid && !_range.isCollapsed;

  /// Updates from a platform editing value; returns true if composition is now
  /// active.
  bool updateFrom(TextEditingValue value) {
    _range = value.composing;
    return isComposing;
  }

  /// Clears the composition state (e.g. on blur or commit).
  void reset() {
    _range = TextRange.empty;
  }

  @override
  String toString() => 'ImeCompositionState($_range, active=$isComposing)';
}
