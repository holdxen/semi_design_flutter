// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/comment/browser/lineCommentCommand.ts
// @bfbf12b (481 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - Erased `ITextModel` / `IEditOperationBuilder` / `ICursorStateComputerData`
//     / `ILanguageConfigurationService` are local structural contracts.
//   - Erased interfaces (`IInsertionPoint`, `ILinePreflightData`,
//     `IPreflightData*`, `ISimpleModel`) are local carriers.
//   - Cross-file private statics of BlockCommentCommand are reached through
//     documented public bridges in blockCommentCommand.dart.
// ---------------------------------------------------------------------------

import '../../../../base/common/char_code.dart' show CharCode;
import '../../../../base/common/strings.dart' as strings;
import '../../../../base/common/uint.dart' show Constants;
import '../../../common/core/edit_operation.dart'
    show EditOperation, ISingleEditOperation;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import './block_comment_command.dart' show BlockCommentCommand;

/// 1:1: `interface IInsertionPoint`
class IInsertionPoint {
  IInsertionPoint({required this.ignore, required this.commentStrOffset});

  bool ignore;
  int commentStrOffset;
}

/// 1:1: `interface ILinePreflightData`
class ILinePreflightData implements IInsertionPoint {
  ILinePreflightData({
    required this.ignore,
    required this.commentStr,
    required this.commentStrOffset,
    required this.commentStrLength,
  });

  bool ignore;
  String commentStr;
  int commentStrOffset;
  int commentStrLength;
}

/// 1:1: `interface IPreflightDataSupported`
class IPreflightDataSupported {
  IPreflightDataSupported({
    required this.shouldRemoveComments,
    required this.lines,
  }) : supported = true;

  final bool supported;
  final bool shouldRemoveComments;
  final List<ILinePreflightData> lines;
}

/// 1:1: `interface IPreflightDataUnsupported`
class IPreflightDataUnsupported {
  IPreflightDataUnsupported() : supported = false;

  final bool supported;
}

/// 1:1: `type IPreflightData = ...`
typedef IPreflightData = Object;

/// 1:1: `interface ISimpleModel`
abstract class ISimpleModel {
  String getLineContent(int lineNumber);
}

/// 1:1: `interface IEditOperationBuilder` surface used here.
abstract class IEditOperationBuilderForLineComment {
  void addEditOperation(IRange range, String? text);
  String trackSelection(Selection selection);
}

/// 1:1: `interface ICursorStateComputerData` surface used here.
abstract class ICursorStateComputerDataForLineComment {
  Selection getTrackedSelection(String id);
}

/// Minimal `ITextModel` surface used here (erased in model.dart).
abstract class ITextModelForLineComment implements ISimpleModel {
  int getLineCount();
  int getLineMaxColumn(int lineNumber);
  int getLineFirstNonWhitespaceColumn(int lineNumber);
  String getLanguageIdAtPosition(int lineNumber, int column);
  Object get tokenization;
}

/// 1:1: `const enum Type`
class Type {
  const Type._();

  static const int Toggle = 0;
  static const int ForceAdd = 1;
  static const int ForceRemove = 2;
}

/// 1:1: `export class LineCommentCommand`
class LineCommentCommand {
  LineCommentCommand(
    this.languageConfigurationService,
    this._selection,
    this._indentSize,
    this._type,
    this._insertSpace,
    this._ignoreEmptyLines, [
    bool? ignoreFirstLine,
  ])  : _selectionId = null,
        _deltaColumn = 0,
        _moveEndPositionDown = false,
        _ignoreFirstLine = ignoreFirstLine ?? false;

  final ILanguageConfigurationServiceForRegistry languageConfigurationService;
  final Selection _selection;
  final int _indentSize;
  final int _type;
  final bool _insertSpace;
  final bool _ignoreEmptyLines;

  String? _selectionId;
  int _deltaColumn;
  bool _moveEndPositionDown;
  final bool _ignoreFirstLine;

  /// Do an initial pass over the lines and gather info about the line comment
  /// string. Returns null if any of the lines doesn't support a line comment.
  static List<ILinePreflightData>? _gatherPreflightCommentStrings(
    ITextModelForLineComment model,
    int startLineNumber,
    int endLineNumber,
    ILanguageConfigurationServiceForRegistry languageConfigurationService,
  ) {
    (model.tokenization as dynamic).tokenizeIfCheap(startLineNumber);
    final String languageId =
        model.getLanguageIdAtPosition(startLineNumber, 1);

    final Object? config = (languageConfigurationService
        .getLanguageConfiguration(languageId) as dynamic).comments as Object?;
    final Object? commentStr = config == null
        ? null
        : (config as dynamic).lineCommentToken as Object?;
    if (commentStr == null ||
        (commentStr as String).isEmpty) {
      // Mode does not support line comments
      return null;
    }

    final List<ILinePreflightData> lines = <ILinePreflightData>[];
    for (int i = 0, lineCount = endLineNumber - startLineNumber + 1;
        i < lineCount;
        i++) {
      lines.add(ILinePreflightData(
        ignore: false,
        commentStr: commentStr as String,
        commentStrOffset: 0,
        commentStrLength: (commentStr as String).length,
      ));
    }

    return lines;
  }

  /// Analyze lines and decide which lines are relevant and what the toggle
  /// should do.
  static IPreflightData _analyzeLines(
    int type,
    bool insertSpace,
    ISimpleModel model,
    List<ILinePreflightData> lines,
    int startLineNumber,
    bool ignoreEmptyLines,
    bool ignoreFirstLine,
    ILanguageConfigurationServiceForRegistry languageConfigurationService,
    String languageId,
  ) {
    bool onlyWhitespaceLines = true;

    final Object? config = (languageConfigurationService
        .getLanguageConfiguration(languageId) as dynamic).comments as Object?;
    final bool lineCommentNoIndent = config == null
        ? false
        : ((config as dynamic).lineCommentNoIndent as bool?) ?? false;

    late final bool shouldRemoveComments;
    if (type == Type.Toggle) {
      shouldRemoveComments = true;
    } else if (type == Type.ForceAdd) {
      shouldRemoveComments = false;
    } else {
      shouldRemoveComments = true;
    }
    bool removeComments = shouldRemoveComments;

    for (int i = 0, lineCount = lines.length; i < lineCount; i++) {
      final ILinePreflightData lineData = lines[i];
      final int lineNumber = startLineNumber + i;

      if (lineNumber == startLineNumber && ignoreFirstLine) {
        // first line ignored
        lineData.ignore = true;
        continue;
      }

      final String lineContent = model.getLineContent(lineNumber);
      final int lineContentStartOffset =
          strings.firstNonWhitespaceIndex(lineContent);

      if (lineContentStartOffset == -1) {
        // Empty or whitespace only line
        lineData.ignore = ignoreEmptyLines;
        lineData.commentStrOffset =
            lineCommentNoIndent ? 0 : lineContent.length;
        continue;
      }

      onlyWhitespaceLines = false;
      final int offset = lineCommentNoIndent ? 0 : lineContentStartOffset;
      lineData.ignore = false;
      lineData.commentStrOffset = offset;

      if (removeComments &&
          !BlockCommentCommand.haystackHasNeedleAtOffset(
              lineContent, lineData.commentStr, offset)) {
        if (type == Type.Toggle) {
          // Every line so far has been a line comment, but this one is not
          removeComments = false;
        } else if (type == Type.ForceAdd) {
          // Will not happen
        } else {
          lineData.ignore = true;
        }
      }

      if (removeComments && insertSpace) {
        // Remove a following space if present
        final int commentStrEndOffset =
            lineContentStartOffset + lineData.commentStrLength;
        if (commentStrEndOffset < lineContent.length &&
            lineContent.codeUnitAt(commentStrEndOffset) == CharCode.Space) {
          lineData.commentStrLength += 1;
        }
      }
    }

    if (type == Type.Toggle && onlyWhitespaceLines) {
      // For only whitespace lines, we insert comments
      removeComments = false;

      // Also, no longer ignore them
      for (int i = 0, lineCount = lines.length; i < lineCount; i++) {
        lines[i].ignore = false;
      }
    }

    return IPreflightDataSupported(
      shouldRemoveComments: removeComments,
      lines: lines,
    );
  }

  /// Analyze all lines and decide exactly what to do.
  static IPreflightData _gatherPreflightData(
    int type,
    bool insertSpace,
    ITextModelForLineComment model,
    int startLineNumber,
    int endLineNumber,
    bool ignoreEmptyLines,
    bool ignoreFirstLine,
    ILanguageConfigurationServiceForRegistry languageConfigurationService,
  ) {
    final List<ILinePreflightData>? lines = _gatherPreflightCommentStrings(
        model, startLineNumber, endLineNumber, languageConfigurationService);
    final String languageId =
        model.getLanguageIdAtPosition(startLineNumber, 1);
    if (lines == null) {
      return IPreflightDataUnsupported();
    }

    return _analyzeLines(
        type,
        insertSpace,
        model,
        lines,
        startLineNumber,
        ignoreEmptyLines,
        ignoreFirstLine,
        languageConfigurationService,
        languageId);
  }

  /// Given a successful analysis, execute either insert or remove comments.
  void _executeLineComments(
    ISimpleModel model,
    IEditOperationBuilderForLineComment builder,
    IPreflightDataSupported data,
    Selection s,
  ) {
    late final List<ISingleEditOperation> ops;

    if (data.shouldRemoveComments) {
      ops = _createRemoveLineCommentsOperations(data.lines, s.startLineNumber);
    } else {
      _normalizeInsertionPoint(
          model, data.lines, s.startLineNumber, _indentSize);
      ops = _createAddLineCommentsOperations(data.lines, s.startLineNumber);
    }

    final Position cursorPosition = Position(s.positionLineNumber, s.positionColumn);

    for (final ISingleEditOperation op in ops) {
      builder.addEditOperation(op.range, op.text);
      if (Range.isEmptyStatic(op.range) &&
          Range.getStartPositionStatic(op.range).equals(cursorPosition)) {
        final String lineContent = model.getLineContent(cursorPosition.lineNumber);
        if (lineContent.length + 1 == cursorPosition.column) {
          _deltaColumn = (op.text ?? '').length;
        }
      }
    }

    _selectionId = builder.trackSelection(s);
  }

  List<ISingleEditOperation>? _attemptRemoveBlockComment(
    ITextModelForLineComment model,
    Selection s,
    String startToken,
    String endToken,
  ) {
    int startLineNumber = s.startLineNumber;
    int endLineNumber = s.endLineNumber;

    final int startTokenAllowedBeforeColumn = endToken.length +
        _maxI(
          model.getLineFirstNonWhitespaceColumn(s.startLineNumber),
          s.startColumn,
        );

    int startTokenIndex = _jsLastIndexOf(
        model.getLineContent(startLineNumber),
        startToken,
        startTokenAllowedBeforeColumn - 1);
    int endTokenIndex = _jsIndexOf(
        model.getLineContent(endLineNumber),
        endToken,
        s.endColumn - 1 - startToken.length);

    if (startTokenIndex != -1 && endTokenIndex == -1) {
      endTokenIndex = _jsIndexOf(model.getLineContent(startLineNumber),
          endToken, startTokenIndex + startToken.length);
      endLineNumber = startLineNumber;
    }

    if (startTokenIndex == -1 && endTokenIndex != -1) {
      startTokenIndex = _jsLastIndexOf(model.getLineContent(endLineNumber),
          startToken, endTokenIndex);
      startLineNumber = endLineNumber;
    }

    if (s.isEmpty() && (startTokenIndex == -1 || endTokenIndex == -1)) {
      startTokenIndex = model.getLineContent(startLineNumber).indexOf(startToken);
      if (startTokenIndex != -1) {
        endTokenIndex = _jsIndexOf(model.getLineContent(startLineNumber),
            endToken, startTokenIndex + startToken.length);
      }
    }

    // We have to adjust to possible inner white space.
    if (startTokenIndex != -1 &&
        _jsCharCodeAt(model.getLineContent(startLineNumber),
                startTokenIndex + startToken.length) ==
            CharCode.Space) {
      startToken += ' ';
    }

    if (endTokenIndex != -1 &&
        _jsCharCodeAt(model.getLineContent(endLineNumber), endTokenIndex - 1) ==
            CharCode.Space) {
      endToken = ' ' + endToken;
      endTokenIndex -= 1;
    }

    if (startTokenIndex != -1 && endTokenIndex != -1) {
      return BlockCommentCommand.createRemoveBlockCommentOperations(
        Range(
            startLineNumber,
            startTokenIndex + startToken.length + 1,
            endLineNumber,
            endTokenIndex + 1),
        startToken,
        endToken,
      );
    }

    return null;
  }

  /// Given an unsuccessful analysis, delegate to the block comment command.
  void _executeBlockComment(
    ITextModelForLineComment model,
    IEditOperationBuilderForLineComment builder,
    Selection s,
  ) {
    (model.tokenization as dynamic).tokenizeIfCheap(s.startLineNumber);
    final String languageId = model.getLanguageIdAtPosition(s.startLineNumber, 1);
    final Object? config = (languageConfigurationService
        .getLanguageConfiguration(languageId) as dynamic).comments as Object?;
    if (config == null ||
        (config as dynamic).blockCommentStartToken == null ||
        (config as dynamic).blockCommentEndToken == null) {
      // Mode does not support block comments
      return;
    }

    final String startToken =
        (config as dynamic).blockCommentStartToken as String;
    final String endToken = (config as dynamic).blockCommentEndToken as String;

    List<ISingleEditOperation>? ops =
        _attemptRemoveBlockComment(model, s, startToken, endToken);
    if (ops == null) {
      if (s.isEmpty()) {
        final String lineContent = model.getLineContent(s.startLineNumber);
        int firstNonWhitespaceIndex =
            strings.firstNonWhitespaceIndex(lineContent);
        if (firstNonWhitespaceIndex == -1) {
          // Line is empty or contains only whitespace
          firstNonWhitespaceIndex = lineContent.length;
        }
        ops = BlockCommentCommand.createAddBlockCommentOperations(
          Range(
            s.startLineNumber,
            firstNonWhitespaceIndex + 1,
            s.startLineNumber,
            lineContent.length + 1,
          ),
          startToken,
          endToken,
          _insertSpace,
        );
      } else {
        ops = BlockCommentCommand.createAddBlockCommentOperations(
          Range(
            s.startLineNumber,
            model.getLineFirstNonWhitespaceColumn(s.startLineNumber),
            s.endLineNumber,
            model.getLineMaxColumn(s.endLineNumber),
          ),
          startToken,
          endToken,
          _insertSpace,
        );
      }

      if (ops.length == 1) {
        // Leave cursor after token and Space
        _deltaColumn = startToken.length + 1;
      }
    }
    _selectionId = builder.trackSelection(s);
    for (final ISingleEditOperation op in ops) {
      builder.addEditOperation(op.range, op.text);
    }
  }

  void getEditOperations(Object model, Object builder) {
    final ITextModelForLineComment m = model as ITextModelForLineComment;
    final IEditOperationBuilderForLineComment b =
        builder as IEditOperationBuilderForLineComment;

    Selection s = _selection;
    _moveEndPositionDown = false;

    if (s.startLineNumber == s.endLineNumber && _ignoreFirstLine) {
      b.addEditOperation(
          Range(s.startLineNumber, m.getLineMaxColumn(s.startLineNumber),
              s.startLineNumber + 1, 1),
          s.startLineNumber == m.getLineCount() ? '' : '\n');
      _selectionId = b.trackSelection(s);
      return;
    }

    if (s.startLineNumber < s.endLineNumber && s.endColumn == 1) {
      _moveEndPositionDown = true;
      s = s.setEndPosition(
          s.endLineNumber - 1, m.getLineMaxColumn(s.endLineNumber - 1));
    }

    final IPreflightData data = _gatherPreflightData(
      _type,
      _insertSpace,
      m,
      s.startLineNumber,
      s.endLineNumber,
      _ignoreEmptyLines,
      _ignoreFirstLine,
      languageConfigurationService,
    );

    if (data is IPreflightDataSupported) {
      _executeLineComments(m, b, data, s);
      return;
    }

    _executeBlockComment(m, b, s);
  }

  Selection computeCursorState(Object model, Object helper) {
    Selection result = (helper as ICursorStateComputerDataForLineComment)
        .getTrackedSelection(_selectionId!);

    if (_moveEndPositionDown) {
      result = result.setEndPosition(result.endLineNumber + 1, 1);
    }

    return Selection(
      result.selectionStartLineNumber,
      result.selectionStartColumn + _deltaColumn,
      result.positionLineNumber,
      result.positionColumn + _deltaColumn,
    );
  }

  /// Generate edit operations in the remove line comment case.
  static List<ISingleEditOperation> _createRemoveLineCommentsOperations(
      List<ILinePreflightData> lines, int startLineNumber) {
    final List<ISingleEditOperation> res = <ISingleEditOperation>[];

    for (int i = 0; i < lines.length; i++) {
      final ILinePreflightData lineData = lines[i];

      if (lineData.ignore) {
        continue;
      }

      res.add(EditOperation.delete(Range(
        startLineNumber + i,
        lineData.commentStrOffset + 1,
        startLineNumber + i,
        lineData.commentStrOffset + lineData.commentStrLength + 1,
      )));
    }

    return res;
  }

  /// Generate edit operations in the add line comment case.
  List<ISingleEditOperation> _createAddLineCommentsOperations(
      List<ILinePreflightData> lines, int startLineNumber) {
    final List<ISingleEditOperation> res = <ISingleEditOperation>[];
    final String afterCommentStr = _insertSpace ? ' ' : '';

    for (int i = 0; i < lines.length; i++) {
      final ILinePreflightData lineData = lines[i];

      if (lineData.ignore) {
        continue;
      }

      res.add(EditOperation.insert(
          Position(startLineNumber + i, lineData.commentStrOffset + 1),
          lineData.commentStr + afterCommentStr));
    }

    return res;
  }

  static int nextVisibleColumn(int currentVisibleColumn, int indentSize,
          bool isTab, int columnSize) =>
      isTab
          ? currentVisibleColumn + (indentSize - (currentVisibleColumn % indentSize))
          : currentVisibleColumn + columnSize;

  /// Adjust insertion points to have them vertically aligned in the add line
  /// comment case.
  static void _normalizeInsertionPoint(ISimpleModel model,
      List<IInsertionPoint> lines, int startLineNumber, int indentSize) {
    int minVisibleColumn = Constants.MAX_SAFE_SMALL_INTEGER;
    late int j;
    late int lenJ;

    for (int i = 0; i < lines.length; i++) {
      if (lines[i].ignore) {
        continue;
      }

      final String lineContent = model.getLineContent(startLineNumber + i);

      int currentVisibleColumn = 0;
      j = 0;
      lenJ = lines[i].commentStrOffset;
      for (; currentVisibleColumn < minVisibleColumn && j < lenJ; j++) {
        currentVisibleColumn = nextVisibleColumn(
            currentVisibleColumn,
            indentSize,
            lineContent.codeUnitAt(j) == CharCode.Tab,
            1);
      }

      if (currentVisibleColumn < minVisibleColumn) {
        minVisibleColumn = currentVisibleColumn;
      }
    }

    minVisibleColumn = (minVisibleColumn / indentSize).floor() * indentSize;

    for (int i = 0; i < lines.length; i++) {
      if (lines[i].ignore) {
        continue;
      }

      final String lineContent = model.getLineContent(startLineNumber + i);

      int currentVisibleColumn = 0;
      j = 0;
      lenJ = lines[i].commentStrOffset;
      for (; currentVisibleColumn < minVisibleColumn && j < lenJ; j++) {
        currentVisibleColumn = nextVisibleColumn(
            currentVisibleColumn,
            indentSize,
            lineContent.codeUnitAt(j) == CharCode.Tab,
            1);
      }

      if (currentVisibleColumn > minVisibleColumn) {
        lines[i].commentStrOffset = j - 1;
      } else {
        lines[i].commentStrOffset = j;
      }
    }
  }

  static int _maxI(int a, int b) => a > b ? a : b;
}

/// JS `String.indexOf` clamps a negative start to 0; Dart throws.
int _jsIndexOf(String source, String pattern, int start) {
  if (start < 0) start = 0;
  if (start > source.length) start = source.length;
  return source.indexOf(pattern, start);
}

/// JS `String.lastIndexOf` clamps `position` to `[0, length]` and returns -1
/// for a negative position; Dart throws for out-of-range start.
int _jsLastIndexOf(String source, String pattern, int from) {
  if (from < 0) return -1;
  if (from > source.length) from = source.length;
  return source.lastIndexOf(pattern, from);
}

/// JS `String.charCodeAt` returns NaN for out-of-range indices; Dart throws.
/// Return a value that is never `CharCode.Space` for out-of-range indices.
int _jsCharCodeAt(String source, int index) {
  if (index < 0 || index >= source.length) return -1;
  return source.codeUnitAt(index);
}
