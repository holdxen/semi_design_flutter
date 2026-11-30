import 'dart:math' as math;

import 'package:flutter/services.dart'
    show TextEditingValue, TextRange, TextSelection;

/// A minimal single-range text replacement derived from an IME/platform
/// [TextEditingValue] update.
///
/// Platforms hand back the *entire* editing value (text + selection +
/// composing range) rather than an incremental edit. We reduce it to the
/// smallest changed span via a common-prefix/suffix diff so the controller can
/// apply it as one undoable edit.
class EditingValueDiff {
  const EditingValueDiff({
    required this.start,
    required this.end,
    required this.replacement,
    required this.selection,
    required this.composing,
  });

  /// Start offset (in the *current* text) of the replaced span.
  final int start;

  /// End offset (exclusive, in the *current* text) of the replaced span.
  final int end;

  /// Text that replaces `[start, end)`.
  final String replacement;

  /// Selection requested by the platform, in offsets of the *new* text.
  final TextSelection selection;

  /// Composing range requested by the platform, in offsets of the *new* text.
  final TextRange composing;

  bool get isEmpty => start == end && replacement.isEmpty;

  bool get isComposing => composing.isValid && !composing.isCollapsed;

  /// Applies this diff to [text], producing the new document text.
  String apply(String text) => text.replaceRange(start, end, replacement);

  @override
  String toString() => 'EditingValueDiff($start..$end -> "$replacement")';
}

/// Computes the minimal edit turning [currentText] into [next].text.
EditingValueDiff computeEditingValueDiff(
    String currentText, TextEditingValue next) {
  final String target = next.text;

  final int maxPrefix = math.min(currentText.length, target.length);
  int prefix = 0;
  while (prefix < maxPrefix &&
      currentText.codeUnitAt(prefix) == target.codeUnitAt(prefix)) {
    prefix++;
  }

  final int maxSuffix = math.min(
    currentText.length - prefix,
    target.length - prefix,
  );
  int suffix = 0;
  while (suffix < maxSuffix &&
      currentText.codeUnitAt(currentText.length - 1 - suffix) ==
          target.codeUnitAt(target.length - 1 - suffix)) {
    suffix++;
  }

  final int start = prefix;
  final int end = currentText.length - suffix;
  final String replacement = target.substring(prefix, target.length - suffix);

  return EditingValueDiff(
    start: start,
    end: end,
    replacement: replacement,
    selection: next.selection,
    composing: next.composing,
  );
}
