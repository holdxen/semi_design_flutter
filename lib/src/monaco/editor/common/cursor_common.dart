// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursorCommon.ts @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `IEditorConfiguration`/`ILanguageConfigurationService`/`ICommand` are
//     erased interfaces -> minimal local contracts / ported types.
//   - `CharacterMap`/`shouldAutoCloseBefore` object literals -> typed carriers.
//   - `SelectionStartKind`/`EditOperationType` const enums -> class + static const.
// ---------------------------------------------------------------------------

import './config/editor_configuration.dart' show IEditorConfiguration;
import './config/editor_options.dart'
    show
        ConfigurationChangedEvent,
        EditorAutoClosingEditStrategy,
        EditorAutoClosingStrategy,
        EditorAutoIndentStrategy,
        EditorAutoSurroundStrategy,
        EditorOption;
import './core/cursor_columns.dart' show CursorColumns;
import './core/misc/indentation.dart' show normalizeIndentation;
import './core/position.dart' show Position;
import './core/range.dart' show Range;
import './core/selection.dart' show ISelection, Selection;
import './input_mode.dart' show InputMode;
import './languages/auto_indent.dart' show CursorConfigurationForAutoIndent;
import './languages/language_configuration.dart'
    show AutoClosingPairs, CharacterPair, IAutoClosingPair;
import './languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import './languages/supports.dart' show createScopedLineTokens;
import './languages/supports/electric_character.dart' show IElectricAction;
import './model.dart' show TextModelResolvedOptions;
import './tokens/line_tokens.dart' show LineTokens;

/// 1:1: `interface IColumnSelectData`
class IColumnSelectData {
  IColumnSelectData(this.isReal, this.fromViewLineNumber,
      this.fromViewVisualColumn, this.toViewLineNumber, this.toViewVisualColumn);
  final bool isReal;
  final int fromViewLineNumber;
  final int fromViewVisualColumn;
  final int toViewLineNumber;
  final int toViewVisualColumn;
}

/// 1:1: `const enum EditOperationType`
class EditOperationType {
  static const int Other = 0;
  static const int DeletingLeft = 2;
  static const int DeletingRight = 3;
  static const int TypingOther = 4;
  static const int TypingFirstSpace = 5;
  static const int TypingConsecutiveSpace = 6;
}

/// 1:1: `interface CharacterMap` (`{ [char: string]: string }`)
typedef CharacterMap = Map<String, String>;

/// Auto-close predicate carrier.
class ShouldAutoCloseBefore {
  ShouldAutoCloseBefore(this.quote, this.comment, this.bracket);
  final bool Function(String ch) quote;
  final bool Function(String ch) comment;
  final bool Function(String ch) bracket;
}

bool _autoCloseAlways(String ch) => true;
bool _autoCloseNever(String ch) => false;
bool _autoCloseBeforeWhitespace(String ch) => ch == ' ' || ch == '\t';

/// 1:1: `class CursorConfiguration`
class CursorConfiguration implements CursorConfigurationForAutoIndent {
  CursorConfiguration(
    String languageId,
    TextModelResolvedOptions modelOptions,
    IEditorConfiguration configuration,
    this.languageConfigurationService,
  )   : _languageId = languageId,
        _electricChars = null {
    final Object options = configuration.options;
    final Object layoutInfo = _get(options, EditorOption.layoutInfo)!;
    final Object fontInfo = _get(options, EditorOption.fontInfo)!;

    readOnly = _get(options, EditorOption.readOnly) as bool;
    tabSize = modelOptions.tabSize;
    indentSize = modelOptions.indentSize;
    insertSpaces = modelOptions.insertSpaces;
    stickyTabStops = _get(options, EditorOption.stickyTabStops) as bool;
    lineHeight = ((fontInfo as dynamic).lineHeight as num).toInt();
    typicalHalfwidthCharacterWidth =
        (fontInfo as dynamic).typicalHalfwidthCharacterWidth as num;
    pageSize = _maxI(
        1,
        _floorI((layoutInfo as dynamic).height / lineHeight) - 2);
    useTabStops = _get(options, EditorOption.useTabStops) as bool;
    trimWhitespaceOnDelete =
        _get(options, EditorOption.trimWhitespaceOnDelete) as bool;
    wordSeparators = _get(options, EditorOption.wordSeparators) as String;
    emptySelectionClipboard =
        _get(options, EditorOption.emptySelectionClipboard) as bool;
    copyWithSyntaxHighlighting =
        _get(options, EditorOption.copyWithSyntaxHighlighting) as bool;
    multiCursorMergeOverlapping =
        _get(options, EditorOption.multiCursorMergeOverlapping) as bool;
    multiCursorPaste = (_get(options, EditorOption.multiCursorPaste) as String?) ?? 'spread';
    multiCursorLimit = (_get(options, EditorOption.multiCursorLimit) as num?)?.toInt() ?? 1000;
    autoClosingBrackets = (_get(options, EditorOption.autoClosingBrackets) as String?) ?? 'languageDefined';
    autoClosingComments = (_get(options, EditorOption.autoClosingComments) as String?) ?? 'languageDefined';
    autoClosingQuotes = (_get(options, EditorOption.autoClosingQuotes) as String?) ?? 'languageDefined';
    autoClosingDelete = (_get(options, EditorOption.autoClosingDelete) as String?) ?? 'always';
    autoClosingOvertype = (_get(options, EditorOption.autoClosingOvertype) as String?) ?? 'auto';
    autoSurround = (_get(options, EditorOption.autoSurround) as String?) ?? 'languageDefined';
    autoIndent = (_get(options, EditorOption.autoIndent) as int?) ?? EditorAutoIndentStrategy.none;
    wordSegmenterLocales =
        (_get(options, EditorOption.wordSegmenterLocales) as List?)?.cast<String>() ?? <String>[];
    overtypeOnPaste = (_get(options, EditorOption.overtypeOnPaste) as bool?) ?? false;

    surroundingPairs = <String, String>{};
    shouldAutoCloseBefore = ShouldAutoCloseBefore(
      _getShouldAutoClose(languageId, autoClosingQuotes, true),
      _getShouldAutoClose(languageId, autoClosingComments, false),
      _getShouldAutoClose(languageId, autoClosingBrackets, false),
    );
    autoClosingPairs = languageConfigurationService
        .getLanguageConfiguration(languageId)
        .getAutoClosingPairs();
    final List<IAutoClosingPair>? pairs = languageConfigurationService
        .getLanguageConfiguration(languageId)
        .getSurroundingPairs();
    if (pairs != null) {
      for (final IAutoClosingPair pair in pairs) {
        surroundingPairs[pair.open] = pair.close;
      }
    }
    blockCommentStartToken = languageConfigurationService
        .getLanguageConfiguration(languageId)
        .comments
        ?.blockCommentStartToken;
  }

  static Object? _get(Object options, Object key) =>
      (options as dynamic).get(key) as Object?;
  static int _maxI(int a, int b) => a > b ? a : b;
  static int _floorI(num v) => v.floor();

  late final bool readOnly;
  late final num tabSize;
  late final num indentSize;
  late final bool insertSpaces;
  late final bool stickyTabStops;
  late final int pageSize;
  late final int lineHeight;
  late final num typicalHalfwidthCharacterWidth;
  late final bool useTabStops;
  late final bool trimWhitespaceOnDelete;
  late final String wordSeparators;
  late final bool emptySelectionClipboard;
  late final bool copyWithSyntaxHighlighting;
  late final bool multiCursorMergeOverlapping;
  late final String multiCursorPaste;
  late final int multiCursorLimit;
  late final String autoClosingBrackets;
  late final String autoClosingComments;
  late final String autoClosingQuotes;
  late final String autoClosingDelete;
  late final String autoClosingOvertype;
  late final String autoSurround;
  late final int autoIndent;
  late final AutoClosingPairs autoClosingPairs;
  late final CharacterMap surroundingPairs;
  late final String? blockCommentStartToken;
  late final ShouldAutoCloseBefore shouldAutoCloseBefore;
  late final List<String> wordSegmenterLocales;
  late final bool overtypeOnPaste;

  final String _languageId;
  Map<String, bool>? _electricChars;
  final ILanguageConfigurationServiceForRegistry languageConfigurationService;

  /// 1:1: `static shouldRecreate(e)`
  static bool shouldRecreate(ConfigurationChangedEvent e) {
    return _changed(e, EditorOption.layoutInfo) ||
        _changed(e, EditorOption.wordSeparators) ||
        _changed(e, EditorOption.emptySelectionClipboard) ||
        _changed(e, EditorOption.multiCursorMergeOverlapping) ||
        _changed(e, EditorOption.multiCursorPaste) ||
        _changed(e, EditorOption.multiCursorLimit) ||
        _changed(e, EditorOption.autoClosingBrackets) ||
        _changed(e, EditorOption.autoClosingComments) ||
        _changed(e, EditorOption.autoClosingQuotes) ||
        _changed(e, EditorOption.autoClosingDelete) ||
        _changed(e, EditorOption.autoClosingOvertype) ||
        _changed(e, EditorOption.autoSurround) ||
        _changed(e, EditorOption.useTabStops) ||
        _changed(e, EditorOption.trimWhitespaceOnDelete) ||
        _changed(e, EditorOption.fontInfo) ||
        _changed(e, EditorOption.readOnly) ||
        _changed(e, EditorOption.wordSegmenterLocales) ||
        _changed(e, EditorOption.overtypeOnPaste);
  }

  static bool _changed(ConfigurationChangedEvent e, int option) =>
      (e as dynamic).hasChanged(option) as bool;

  Map<String, bool> get electricChars {
    final Map<String, bool>? existing = _electricChars;
    if (existing != null) return existing;
    final Map<String, bool> chars = <String, bool>{};
    final List<String>? electric = languageConfigurationService
        .getLanguageConfiguration(_languageId)
        .electricCharacter
        ?.getElectricCharacters();
    if (electric != null) {
      for (final String c in electric) {
        chars[c] = true;
      }
    }
    _electricChars = chars;
    return chars;
  }

  /// 1:1: `get inputMode()`
  String get inputMode => InputMode.getInputMode().name;

  /// 1:1: `onElectricCharacter(character, context, column)`
  IElectricAction? onElectricCharacter(
      String character, LineTokens context, int column) {
    final Object scoped = createScopedLineTokens(context, column - 1);
    final String languageId = (scoped as dynamic).languageId as String;
    final Object? support = languageConfigurationService
        .getLanguageConfiguration(languageId)
        .electricCharacter;
    if (support == null) return null;
    return (support as dynamic).onElectricCharacter(
        character, scoped, column - (scoped as dynamic).firstCharOffset) as IElectricAction?;
  }

  String normalizeIndentationStr(String str) =>
      normalizeIndentation(str, indentSize.toInt(), insertSpaces);

  bool Function(String ch) _getShouldAutoClose(
      String languageId, Object autoCloseConfig, bool forQuotes) {
    switch (autoCloseConfig) {
      case 'beforeWhitespace':
        return _autoCloseBeforeWhitespace;
      case 'languageDefined':
        return _getLanguageDefinedShouldAutoClose(languageId, forQuotes);
      case 'always':
        return _autoCloseAlways;
      case 'never':
        return _autoCloseNever;
      default:
        return _autoCloseNever;
    }
  }

  bool Function(String ch) _getLanguageDefinedShouldAutoClose(
      String languageId, bool forQuotes) {
    final String set = languageConfigurationService
        .getLanguageConfiguration(languageId)
        .getAutoCloseBeforeSet(forQuotes);
    return (String c) => set.indexOf(c) != -1;
  }

  /// 1:1: `visibleColumnFromColumn(model, position)`
  int visibleColumnFromColumn(ICursorSimpleModel model, Position position) =>
      CursorColumns.visibleColumnFromColumn(
          model.getLineContent(position.lineNumber), position.column, tabSize.toInt());

  /// 1:1: `columnFromVisibleColumn(model, lineNumber, visibleColumn)`
  int columnFromVisibleColumn(
      ICursorSimpleModel model, int lineNumber, num visibleColumn) {
    int result = CursorColumns.columnFromVisibleColumn(
        model.getLineContent(lineNumber), visibleColumn.toInt(), tabSize.toInt());
    final int minColumn = model.getLineMinColumn(lineNumber);
    if (result < minColumn) return minColumn;
    final int maxColumn = model.getLineMaxColumn(lineNumber);
    if (result > maxColumn) return maxColumn;
    return result;
  }
}

/// 1:1: `interface ICursorSimpleModel`
abstract class ICursorSimpleModel {
  int getLineCount();
  String getLineContent(int lineNumber);
  int getLineMinColumn(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  int getLineFirstNonWhitespaceColumn(int lineNumber);
  int getLineLastNonWhitespaceColumn(int lineNumber);
  Position normalizePosition(Position position, int affinity);

  /// Gets the column at which indentation stops at a given line.
  int getLineIndentColumn(int lineNumber);
}

/// 1:1: `type PartialCursorState`
abstract class PartialCursorState {}

/// 1:1: `class CursorState`
class CursorState implements PartialCursorState {
  CursorState(this.modelState, this.viewState);

  final SingleCursorState modelState;
  final SingleCursorState viewState;

  static PartialModelCursorState fromModelState(SingleCursorState modelState) =>
      PartialModelCursorState(modelState);
  static PartialViewCursorState fromViewState(SingleCursorState viewState) =>
      PartialViewCursorState(viewState);

  static PartialModelCursorState fromModelSelection(ISelection modelSelection) {
    final Selection selection = Selection.liftSelection(modelSelection);
    final SingleCursorState modelState = SingleCursorState(
      Range.fromPositions(selection.getSelectionStart()),
      SelectionStartKind.Simple,
      0,
      selection.getPosition(),
      0,
    );
    return CursorState.fromModelState(modelState);
  }

  static List<PartialModelCursorState> fromModelSelections(
          List<ISelection> modelSelections) =>
      modelSelections
          .map((ISelection s) => fromModelSelection(s))
          .toList();

  bool equals(CursorState other) =>
      viewState.equals(other.viewState) && modelState.equals(other.modelState);
}

/// 1:1: `class PartialModelCursorState`
class PartialModelCursorState implements PartialCursorState {
  PartialModelCursorState(this.modelState);
  final SingleCursorState modelState;
  final SingleCursorState? viewState = null;
}

/// 1:1: `class PartialViewCursorState`
class PartialViewCursorState implements PartialCursorState {
  PartialViewCursorState(this.viewState);
  final SingleCursorState? modelState = null;
  final SingleCursorState viewState;
}

/// 1:1: `const enum SelectionStartKind`
class SelectionStartKind {
  static const int Simple = 0;
  static const int Word = 1;
  static const int Line = 2;
}

/// 1:1: `class SingleCursorState`
class SingleCursorState {
  SingleCursorState(this.selectionStart, this.selectionStartKind,
      this.selectionStartLeftoverVisibleColumns, this.position,
      this.leftoverVisibleColumns)
      : selection = _computeSelection(selectionStart, position);

  final Range selectionStart;
  final int selectionStartKind;
  final num selectionStartLeftoverVisibleColumns;
  final Position position;
  final num leftoverVisibleColumns;
  final Selection selection;

  bool equals(SingleCursorState other) =>
      selectionStartLeftoverVisibleColumns ==
          other.selectionStartLeftoverVisibleColumns &&
      leftoverVisibleColumns == other.leftoverVisibleColumns &&
      selectionStartKind == other.selectionStartKind &&
      position.equals(other.position) &&
      selectionStart.equalsRange(other.selectionStart);

  bool hasSelection() =>
      !selection.isEmpty() || !selectionStart.isEmpty();

  SingleCursorState move(bool inSelectionMode, int lineNumber, int column,
          num leftoverVisibleColumns) =>
      inSelectionMode
          ? SingleCursorState(
              selectionStart,
              selectionStartKind,
              selectionStartLeftoverVisibleColumns,
              Position(lineNumber, column),
              leftoverVisibleColumns,
            )
          : SingleCursorState(
              Range(lineNumber, column, lineNumber, column),
              SelectionStartKind.Simple,
              leftoverVisibleColumns,
              Position(lineNumber, column),
              leftoverVisibleColumns,
            );

  static Selection _computeSelection(
      Range selectionStart, Position position) {
    if (selectionStart.isEmpty() ||
        !position.isBeforeOrEqual(selectionStart.getStartPosition())) {
      return Selection.fromPositions(
          selectionStart.getStartPosition(), end: position);
    }
    return Selection.fromPositions(
        selectionStart.getEndPosition(), end: position);
  }
}

/// 1:1: `class EditOperationResult`
class EditOperationResult {
  EditOperationResult(
    this.type,
    this.commands, {
    required this.shouldPushStackElementBefore,
    required this.shouldPushStackElementAfter,
    this.followUp,
  });

  final int type;
  final List<Object?> commands;
  final bool shouldPushStackElementBefore;
  final bool shouldPushStackElementAfter;
  final EditOperationResult? Function(List<Selection> selections)? followUp;
}

/// 1:1: `isQuote(ch)`
bool isQuote(String ch) => ch == "'" || ch == '"' || ch == '`';
