// Model-level option carriers for `TextModel`.
//
// 1:1 reference: `src/vs/editor/common/model.ts`
// (`TextModelResolvedOptions`, `ITextModelUpdateOptions`,
// `IModelOptionsChangedEvent`) and `FormattingOptions` from
// `src/vs/editor/common/languages.ts`.
//
// Upstream stores these on the model and exposes them through
// `getOptions()` / `updateOptions()` / `getFormattingOptions()` /
// `detectIndentation()`. In this port the storage lives in the `TextModel`
// wrapper (`editor_view/text_model.dart`); the pure value objects live here so
// the textbuffer layer and the wrapper can share them without importing the
// editor-view layer.
//
// Dart differences:
//  * Upstream's `indentSize: number | 'tabSize'` is represented as `Object`
//    accepting either an `int` or the literal `'tabSize'`. `originalIndentSize`
//    keeps the same `int | 'tabSize'` shape.
//  * `bracketPairColorizationOptions` is not part of this port's model options
//    yet (the bracket-pair colorizer is not wired to the model; see
//    `interval_tree.dart`'s option carrier for what decorations read).

import 'piece_tree_types.dart' show DefaultEndOfLine;

/// 1:1: `export class TextModelResolvedOptions`.
class TextModelResolvedOptions {
  TextModelResolvedOptions._(
    this.tabSize,
    this.indentSize,
    this._indentSizeIsTabSize,
    this.insertSpaces,
    this.defaultEOL,
    this.trimAutoWhitespace,
  );

  /// Builds resolved options from the creation/update shape.
  ///
  /// Normalisation matches Upstream: `tabSize` and `indentSize` are clamped to
  /// at least 1, and `indentSize: 'tabSize'` resolves to `tabSize` while
  /// remembering that it tracks it (so a later `tabSize` update also moves
  /// `indentSize`).
  factory TextModelResolvedOptions({
    required int tabSize,
    required Object indentSize,
    required bool insertSpaces,
    int defaultEOL = DefaultEndOfLine.lf,
    required bool trimAutoWhitespace,
  }) {
    final int normalizedTabSize = tabSize < 1 ? 1 : tabSize;
    final bool indentSizeIsTabSize = indentSize == 'tabSize';
    final int normalizedIndentSize;
    if (indentSizeIsTabSize) {
      normalizedIndentSize = normalizedTabSize;
    } else {
      final int requested = indentSize as int;
      normalizedIndentSize = requested < 1 ? 1 : requested;
    }
    return TextModelResolvedOptions._(
      normalizedTabSize,
      normalizedIndentSize,
      indentSizeIsTabSize,
      insertSpaces,
      defaultEOL,
      trimAutoWhitespace,
    );
  }

  /// The effective tab size.
  final int tabSize;

  /// The effective indent size; equals [tabSize] when `indentSize: 'tabSize'`.
  final int indentSize;

  /// Whether `indentSize` was specified as `'tabSize'`.
  final bool _indentSizeIsTabSize;

  /// Whether tabs are rendered/inserted as spaces.
  final bool insertSpaces;

  /// The `DefaultEndOfLine` used when replacing the buffer (`TextModel.setValue`).
  final int defaultEOL;

  /// Whether auto whitespace trimming is on. Stored for option round-tripping;
  /// no trim pass is currently implemented on the buffer.
  final bool trimAutoWhitespace;

  /// 1:1: `originalIndentSize` — either the indent size or `'tabSize'`.
  Object get originalIndentSize => _indentSizeIsTabSize ? 'tabSize' : indentSize;

  /// Dart-friendly spelling of the `_indentSizeIsTabSize` flag.
  bool get indentSizeIsTabSize => _indentSizeIsTabSize;

  /// 1:1: `equals(other)`.
  bool equals(TextModelResolvedOptions other) =>
      tabSize == other.tabSize &&
      _indentSizeIsTabSize == other._indentSizeIsTabSize &&
      indentSize == other.indentSize &&
      insertSpaces == other.insertSpaces &&
      defaultEOL == other.defaultEOL &&
      trimAutoWhitespace == other.trimAutoWhitespace;

  /// 1:1: `createChangeEvent(newOpts)` — which of the four exposed options
  /// actually changed.
  ModelOptionsChangedEvent createChangeEvent(TextModelResolvedOptions newOpts) =>
      ModelOptionsChangedEvent(
        tabSize: tabSize != newOpts.tabSize,
        indentSize: indentSize != newOpts.indentSize,
        insertSpaces: insertSpaces != newOpts.insertSpaces,
        trimAutoWhitespace: trimAutoWhitespace != newOpts.trimAutoWhitespace,
      );

  @override
  String toString() => 'TextModelResolvedOptions(tabSize: $tabSize, '
      'indentSize: ${originalIndentSize == 'tabSize' ? 'tabSize' : indentSize}, '
      'insertSpaces: $insertSpaces, defaultEOL: $defaultEOL, '
      'trimAutoWhitespace: $trimAutoWhitespace)';
}

/// 1:1: `export interface ITextModelUpdateOptions`.
///
/// A `null` field means "not mentioned" and keeps the current value. A
/// `null`-valued copy of an existing option cannot be expressed, which matches
/// Upstream's `typeof x !== 'undefined'` checks.
class TextModelUpdateOptions {
  const TextModelUpdateOptions({
    this.tabSize,
    this.indentSize,
    this.insertSpaces,
    this.trimAutoWhitespace,
  });

  final int? tabSize;

  /// Either an `int` or `'tabSize'`.
  final Object? indentSize;

  final bool? insertSpaces;
  final bool? trimAutoWhitespace;
}

/// 1:1: `export interface IModelOptionsChangedEvent`.
class ModelOptionsChangedEvent {
  const ModelOptionsChangedEvent({
    required this.tabSize,
    required this.indentSize,
    required this.insertSpaces,
    required this.trimAutoWhitespace,
  });

  final bool tabSize;
  final bool indentSize;
  final bool insertSpaces;
  final bool trimAutoWhitespace;

  @override
  String toString() => 'ModelOptionsChangedEvent(tabSize: $tabSize, '
      'indentSize: $indentSize, insertSpaces: $insertSpaces, '
      'trimAutoWhitespace: $trimAutoWhitespace)';
}

/// 1:1: `export interface FormattingOptions` (`common/languages.ts`).
///
/// `TextModel.getFormattingOptions()` reports `indentSize` as `tabSize`
/// (Upstream: `tabSize: this._options.indentSize`), so formatting providers see
/// the effective indent unit rather than the editor's visual tab width.
class FormattingOptions {
  const FormattingOptions({
    required this.tabSize,
    required this.insertSpaces,
  });

  final int tabSize;
  final bool insertSpaces;

  @override
  bool operator ==(Object other) =>
      other is FormattingOptions &&
      other.tabSize == tabSize &&
      other.insertSpaces == insertSpaces;

  @override
  int get hashCode => Object.hash(tabSize, insertSpaces);

  @override
  String toString() =>
      'FormattingOptions(tabSize: $tabSize, insertSpaces: $insertSpaces)';
}
