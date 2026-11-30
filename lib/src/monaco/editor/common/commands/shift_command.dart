// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/commands/shiftCommand.ts @bfbf12b
// Translated 1:1. Do not refactor.
// ITextModel/IEditOperationBuilder/ICursorStateComputerData are erased
// interfaces carried by commandInterfaces.dart; tokenization calls are dynamic.
// ---------------------------------------------------------------------------

import '../../../base/common/char_code.dart' show CharCode;
import '../../../base/common/strings.dart' as strings;
import '../config/editor_options.dart' show EditorAutoIndentStrategy;
import '../core/cursor_columns.dart' show CursorColumns;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection, SelectionDirection;
import '../languages/enter_action.dart' show getEnterAction;
import '../languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import './command_interfaces.dart'
    show
        ICommand,
        ICursorStateComputerData,
        IEditOperationBuilder,
        ITextModelForCommand;

/// 1:1: `interface IShiftCommandOpts`
class IShiftCommandOpts {
  IShiftCommandOpts({
    required this.isUnshift,
    required this.tabSize,
    required this.indentSize,
    required this.insertSpaces,
    required this.useTabStops,
    required this.autoIndent,
  });

  final bool isUnshift;
  final int tabSize;
  final int indentSize;
  final bool insertSpaces;
  final bool useTabStops;
  final int autoIndent;
}

/// 1:1: `cachedStringRepeat` with repeatCache
final Map<String, List<String>> _repeatCache = <String, List<String>>{};
String _cachedStringRepeat(String str, int count) {
  if (count <= 0) return '';
  final List<String>? existing = _repeatCache[str];
  if (existing == null) {
    _repeatCache[str] = <String>['', str];
  }
  final List<String> cache = _repeatCache[str]!;
  for (int i = cache.length; i <= count; i++) {
    cache.add(cache[i - 1] + str);
  }
  return cache[count];
}

/// 1:1: `export class ShiftCommand implements ICommand`
class ShiftCommand implements ICommand {
  ShiftCommand(
    Selection range,
    this._opts,
    this._languageConfigurationService,
  )   : _selection = range,
        _selectionId = null,
        _useLastEditRangeForCursorEndPosition = false,
        _selectionStartColumnStaysPut = false;

  final IShiftCommandOpts _opts;
  final Selection _selection;
  final ILanguageConfigurationServiceForRegistry _languageConfigurationService;
  String? _selectionId;
  bool _useLastEditRangeForCursorEndPosition;
  bool _selectionStartColumnStaysPut;

  /// 1:1: `unshiftIndent`
  static String unshiftIndent(String line, int column, int tabSize,
          int indentSize, bool insertSpaces) =>
      _indentAtStop(line, column, tabSize, indentSize, insertSpaces, false);

  /// 1:1: `shiftIndent`
  static String shiftIndent(String line, int column, int tabSize,
          int indentSize, bool insertSpaces) =>
      _indentAtStop(line, column, tabSize, indentSize, insertSpaces, true);

  static String _indentAtStop(String line, int column, int tabSize,
      int indentSize, bool insertSpaces, bool forward) {
    final int contentStartVisibleColumn =
        CursorColumns.visibleColumnFromColumn(line, column, tabSize);
    if (insertSpaces) {
      final String indent = _cachedStringRepeat(' ', indentSize);
      final int desiredTabStop = forward
          ? CursorColumns.nextIndentTabStop(contentStartVisibleColumn, indentSize)
          : CursorColumns.prevIndentTabStop(contentStartVisibleColumn, indentSize);
      return _cachedStringRepeat(indent, desiredTabStop ~/ indentSize);
    }
    final String indent = '\t';
    final int desiredTabStop = forward
        ? CursorColumns.nextRenderTabStop(contentStartVisibleColumn, tabSize)
        : CursorColumns.prevRenderTabStop(contentStartVisibleColumn, tabSize);
    return _cachedStringRepeat(indent, desiredTabStop ~/ tabSize);
  }

  void _addEditOperation(
      IEditOperationBuilder builder, Range range, String text) {
    if (_useLastEditRangeForCursorEndPosition) {
      builder.addTrackedEditOperation(range, text);
    } else {
      builder.addEditOperation(range, text);
    }
  }

  @override
  void getEditOperations(ITextModelForCommand model,
      IEditOperationBuilder builder) {
    final int startLine = _selection.startLineNumber;
    int endLine = _selection.endLineNumber;
    if (_selection.endColumn == 1 && startLine != endLine) {
      endLine = endLine - 1;
    }

    final int tabSize = _opts.tabSize;
    final int indentSize = _opts.indentSize;
    final bool insertSpaces = _opts.insertSpaces;
    final bool shouldIndentEmptyLines = startLine == endLine;

    if (_opts.useTabStops) {
      if (_selection.isEmpty() &&
          RegExp(r'^\s*$').hasMatch(model.getLineContent(startLine))) {
        _useLastEditRangeForCursorEndPosition = true;
      }

      int previousLineExtraSpaces = 0;
      int extraSpaces = 0;
      for (int lineNumber = startLine;
          lineNumber <= endLine;
          lineNumber++, previousLineExtraSpaces = extraSpaces) {
        extraSpaces = 0;
        final String lineText = model.getLineContent(lineNumber);
        int indentationEndIndex = strings.firstNonWhitespaceIndex(lineText);

        if (_opts.isUnshift &&
            (lineText.isEmpty || indentationEndIndex == 0)) {
          continue;
        }
        if (!shouldIndentEmptyLines &&
            !_opts.isUnshift &&
            lineText.isEmpty) {
          continue;
        }
        if (indentationEndIndex == -1) {
          indentationEndIndex = lineText.length;
        }

        if (lineNumber > 1) {
          final int contentStartVisibleColumn = CursorColumns
              .visibleColumnFromColumn(
                  lineText, indentationEndIndex + 1, tabSize);
          if (contentStartVisibleColumn % indentSize != 0) {
            if ((model.tokenization as dynamic)
                .isCheapToTokenize(lineNumber - 1) as bool) {
              final Object? enterAction = getEnterAction(
                _opts.autoIndent,
                model as dynamic,
                Range(
                    lineNumber - 1,
                    (model as dynamic).getLineMaxColumn(lineNumber - 1) as int,
                    lineNumber - 1,
                    (model as dynamic).getLineMaxColumn(lineNumber - 1) as int),
                _languageConfigurationService,
              );
              if (enterAction != null) {
                extraSpaces = previousLineExtraSpaces;
                final String append =
                    (enterAction as dynamic).appendText as String? ?? '';
                for (int j = 0; j < append.length && extraSpaces < indentSize; j++) {
                  if (append.codeUnitAt(j) == CharCode.Space) {
                    extraSpaces++;
                  } else {
                    break;
                  }
                }
                final int remove =
                    (enterAction as dynamic).removeText as int? ?? 0;
                extraSpaces = extraSpaces - remove > 0 ? extraSpaces - remove : 0;
                for (int j = 0; j < extraSpaces; j++) {
                  if (indentationEndIndex == 0 ||
                      lineText.codeUnitAt(indentationEndIndex - 1) !=
                          CharCode.Space) {
                    break;
                  }
                  indentationEndIndex--;
                }
              }
            }
          }
        }

        if (_opts.isUnshift && indentationEndIndex == 0) continue;

        final String desiredIndent = _opts.isUnshift
            ? unshiftIndent(lineText, indentationEndIndex + 1, tabSize,
                indentSize, insertSpaces)
            : shiftIndent(lineText, indentationEndIndex + 1, tabSize,
                indentSize, insertSpaces);
        _addEditOperation(
            builder, Range(lineNumber, 1, lineNumber, indentationEndIndex + 1),
            desiredIndent);
        if (lineNumber == startLine && !_selection.isEmpty()) {
          _selectionStartColumnStaysPut =
              _selection.startColumn <= indentationEndIndex + 1;
        }
      }
    } else {
      if (!_opts.isUnshift &&
          _selection.isEmpty() &&
          (model as dynamic).getLineLength(startLine) == 0) {
        _useLastEditRangeForCursorEndPosition = true;
      }
      final String oneIndent = insertSpaces
          ? _cachedStringRepeat(' ', indentSize)
          : '\t';

      for (int lineNumber = startLine; lineNumber <= endLine; lineNumber++) {
        final String lineText = model.getLineContent(lineNumber);
        int indentationEndIndex = strings.firstNonWhitespaceIndex(lineText);

        if (_opts.isUnshift &&
            (lineText.isEmpty || indentationEndIndex == 0)) {
          continue;
        }
        if (!shouldIndentEmptyLines &&
            !_opts.isUnshift &&
            lineText.isEmpty) {
          continue;
        }
        if (indentationEndIndex == -1) {
          indentationEndIndex = lineText.length;
        }
        if (_opts.isUnshift && indentationEndIndex == 0) continue;

        if (_opts.isUnshift) {
          indentationEndIndex =
              indentationEndIndex < indentSize ? indentationEndIndex : indentSize;
          for (int i = 0; i < indentationEndIndex; i++) {
            if (lineText.codeUnitAt(i) == CharCode.Tab) {
              indentationEndIndex = i + 1;
              break;
            }
          }
          _addEditOperation(
              builder,
              Range(lineNumber, 1, lineNumber, indentationEndIndex + 1),
              '');
        } else {
          _addEditOperation(builder, Range(lineNumber, 1, lineNumber, 1),
              oneIndent);
          if (lineNumber == startLine && !_selection.isEmpty()) {
            _selectionStartColumnStaysPut = _selection.startColumn == 1;
          }
        }
      }
    }
    _selectionId = builder.trackSelection(_selection);
  }

  @override
  Selection computeCursorState(
      ITextModelForCommand model, ICursorStateComputerData helper) {
    if (_useLastEditRangeForCursorEndPosition) {
      final Object lastOp = helper.getInverseEditOperations()[0] as Object;
      final Range r = (lastOp as dynamic).range as Range;
      return Selection(r.endLineNumber, r.endColumn, r.endLineNumber, r.endColumn);
    }
    final Selection result = helper.getTrackedSelection(_selectionId!);
    if (_selectionStartColumnStaysPut) {
      final int initialStartColumn = _selection.startColumn;
      final int resultStartColumn = result.startColumn;
      if (resultStartColumn <= initialStartColumn) return result;
      if (result.getDirection() == SelectionDirection.LTR) {
        return Selection(result.startLineNumber, initialStartColumn,
            result.endLineNumber, result.endColumn);
      }
      return Selection(result.endLineNumber, result.endColumn,
          result.startLineNumber, initialStartColumn);
    }
    return result;
  }
}
