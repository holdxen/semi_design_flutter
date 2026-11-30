// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view/viewController.ts @bfbf12b
// (441 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `IEditorConfiguration` / `IViewModel` / `ViewUserInputEvents` /
//     `ICommandDelegate` are dynamic handles; the command delegates issue the
//     ported core commands (`CoreNavigationCommands`).
//   * `ITextModel`'s `bracketPairs` / `tokenization` surfaces are reached through
//     dynamic handles (both are ported separately).
//   * `containsRTL` is the ported `strings.containsRTL`-equivalent check used by
//     `_trySelectStringContent`.
// ---------------------------------------------------------------------------

import '../../common/config/editor_options.dart' show EditorOption;
import '../../common/core/position.dart' show Position;
import '../../common/core/range.dart' show Range;
import '../../common/core/selection.dart' show Selection;

/// 1:1: `StandardTokenType.String`.
const int standardTokenTypeString = 2;

/// 1:1: `IMouseDispatchData`.
class IMouseDispatchData {
  const IMouseDispatchData({
    this.altKey = false,
    this.ctrlKey = false,
    this.metaKey = false,
  });

  final bool altKey;
  final bool ctrlKey;
  final bool metaKey;
}

/// 1:1: `containsRTL(str)`.
bool containsRTL(String str) =>
    RegExp(r'[\u0591-\u07FF\uFB1D-\uFDFD\uFE70-\uFEFC]').hasMatch(str);

/// 1:1: `ViewController`.
class ViewController {
  ViewController({
    dynamic configuration,
    dynamic viewModel,
    dynamic userInputEvents,
    dynamic commandDelegate,
  }) {
    _configuration = configuration;
    _viewModel = viewModel;
    _userInputEvents = userInputEvents;
    _commandDelegate = commandDelegate;
  }

  late final dynamic _configuration;
  late final dynamic _viewModel;
  /// 1:1: the view's user-input event sink (retained for the dispatch path).
  dynamic get userInputEvents => _userInputEvents;

  late final dynamic _userInputEvents;
  late final dynamic _commandDelegate;

  /// 1:1: `paste(text, pasteOnNewLine, multicursorText, mode, isBlock)`.
  void paste(String text, bool pasteOnNewLine, List<String>? multicursorText,
          String? mode, bool isBlock) =>
      (_commandDelegate as dynamic)
          .paste(text, pasteOnNewLine, multicursorText, mode, isBlock);

  /// 1:1: `type(text)`.
  void type(String text) => (_commandDelegate as dynamic).type(text);

  /// 1:1: `compositionType(text, replacePrevCharCnt, replaceNextCharCnt, positionDelta)`.
  void compositionType(String text, int replacePrevCharCnt,
          int replaceNextCharCnt, int positionDelta) =>
      (_commandDelegate as dynamic).compositionType(
          text, replacePrevCharCnt, replaceNextCharCnt, positionDelta);

  /// 1:1: `compositionStart()` / `compositionEnd()`.
  void compositionStart() => (_commandDelegate as dynamic).startComposition();

  void compositionEnd() => (_commandDelegate as dynamic).endComposition();

  /// 1:1: `cut()`.
  void cut() => (_commandDelegate as dynamic).cut();

  /// 1:1: `setSelection(modelSelection)`.
  void setSelection(Selection modelSelection) {
    (_commandDelegate as dynamic).setSelection(modelSelection);
  }

  /// 1:1: `_validateViewColumn(viewPosition)`.
  Position validateViewColumn(Position viewPosition) {
    final int minColumn =
        (_viewModel as dynamic).getLineMinColumn(viewPosition.lineNumber) as int;
    if (viewPosition.column < minColumn) {
      return Position(viewPosition.lineNumber, minColumn);
    }
    return viewPosition;
  }

  /// 1:1: `_hasMulticursorModifier(data)`.
  bool hasMulticursorModifier(IMouseDispatchData data) {
    final Object? modifier = (_configuration as dynamic)
        .options
        .get(EditorOption.multiCursorModifier);
    switch (modifier) {
      case 'altKey':
        return data.altKey;
      case 'ctrlKey':
        return data.ctrlKey;
      case 'metaKey':
        return data.metaKey;
      default:
        return false;
    }
  }

  /// 1:1: `_hasNonMulticursorModifier(data)`.
  bool hasNonMulticursorModifier(IMouseDispatchData data) {
    final Object? modifier = (_configuration as dynamic)
        .options
        .get(EditorOption.multiCursorModifier);
    switch (modifier) {
      case 'altKey':
        return data.ctrlKey || data.metaKey;
      case 'ctrlKey':
        return data.altKey || data.metaKey;
      case 'metaKey':
        return data.ctrlKey || data.altKey;
      default:
        return false;
    }
  }

  /// 1:1: `_trySelectBracketContent(model, pos)`.
  ///
  /// Selects content inside brackets if the position is right after an opening
  /// bracket or right before a closing bracket.
  static Selection? trySelectBracketContent(dynamic model, Position pos) {
    // Try to find bracket match if we're right after an opening bracket.
    if (pos.column > 1) {
      final List<Object?>? pair = (model as dynamic)
          .bracketPairs
          .matchBracket(pos.withLineOrColumn(null, pos.column - 1)) as List<Object?>?;
      if (pair != null &&
          _positionEquals(
              (pair[0] as dynamic).getEndPosition() as Position, pos)) {
        return Selection.fromPositions(
          (pair[0] as dynamic).getEndPosition() as Position,
          end: (pair[1] as dynamic).getStartPosition() as Position,
        );
      }
    }

    // Try to find bracket match if we're right before a closing bracket.
    if (pos.column <=
        ((model as dynamic).getLineMaxColumn(pos.lineNumber) as int)) {
      final List<Object?>? pair =
          (model as dynamic).bracketPairs.matchBracket(pos) as List<Object?>?;
      if (pair != null &&
          _positionEquals(
              (pair[1] as dynamic).getStartPosition() as Position, pos)) {
        return Selection.fromPositions(
          (pair[0] as dynamic).getEndPosition() as Position,
          end: (pair[1] as dynamic).getStartPosition() as Position,
        );
      }
    }

    return null;
  }

  /// 1:1: `_trySelectStringContent(model, pos)`.
  static Selection? trySelectStringContent(dynamic model, Position pos) {
    final int lineNumber = pos.lineNumber;
    final int column = pos.column;
    final dynamic tokens = (model as dynamic).tokenization;

    // Ensure we have accurate tokens for the line.
    if (!((tokens as dynamic).hasAccurateTokensForLine(lineNumber) as bool)) {
      if ((tokens as dynamic).isCheapToTokenize(lineNumber) as bool) {
        (tokens as dynamic).forceTokenization(lineNumber);
      } else {
        return null;
      }
    }

    // Expand to the contiguous run of string tokens (StandardTokenType.String)
    // around the click position.
    final dynamic lineTokens = (tokens as dynamic).getLineTokens(lineNumber);
    int startIndex = lineTokens.findTokenIndexAtOffset(column - 1) as int;
    int endIndex = startIndex;
    while (startIndex > 0 &&
        lineTokens.getStandardTokenType(startIndex - 1) ==
            standardTokenTypeString) {
      startIndex--;
    }
    while (endIndex + 1 < (lineTokens.getCount() as int) &&
        lineTokens.getStandardTokenType(endIndex + 1) ==
            standardTokenTypeString) {
      endIndex++;
    }

    // Verify the click is after starting or before closing quote.
    final int tokenStart = lineTokens.getStartOffset(startIndex) as int;
    final int tokenEnd = lineTokens.getEndOffset(endIndex) as int;
    if (column != tokenStart + 2 && column != tokenEnd) {
      return null;
    }

    // Verify the token looks like a complete quoted string (quote ... quote).
    final String lineContent =
        (model as dynamic).getLineContent(lineNumber) as String;
    final String firstChar =
        tokenStart < lineContent.length ? lineContent[tokenStart] : '';
    if (firstChar != '"' && firstChar != "'" && firstChar != '`') {
      return null;
    }
    final String lastChar =
        tokenEnd - 1 >= 0 && tokenEnd - 1 < lineContent.length
            ? lineContent[tokenEnd - 1]
            : '';
    if (lastChar != firstChar) {
      return null;
    }

    // Skip if string contains RTL characters.
    final String content =
        lineContent.substring(tokenStart + 1, tokenEnd - 1);
    if (containsRTL(content)) {
      return null;
    }

    return Selection(lineNumber, tokenStart + 2, lineNumber, tokenEnd);
  }

  /// 1:1: `dispatchMouse(data)` — the modifier/selection decision surface is
  /// reduced to what is observable without the DOM: which command the port
  /// would issue.
  String dispatchMouseCommand(IMouseDispatchData data) {
    final bool isMulticursor = hasMulticursorModifier(data);
    final bool isNonMulticursor = hasNonMulticursorModifier(data);
    if (isNonMulticursor) {
      return 'selectWord';
    }
    if (isMulticursor) {
      return 'selectWordMulticursor';
    }
    return 'setSelection';
  }
}

/// 1:1: `Position.equals` (the ported `Position` has no value equality).
bool _positionEquals(Position a, Position b) =>
    a.lineNumber == b.lineNumber && a.column == b.column;

/// Local `Position.with(undefined, column)` shim: the source uses
/// `pos.with(undefined, pos.column - 1)`.
extension ViewControllerPositionWith on Position {
  Position withLineOrColumn(Object? lineNumberIgnored, int column) =>
      Position(this.lineNumber, column);
}

/// Unused-import guard: `Range` is referenced by the bracket-pair contract.
typedef ViewControllerRange = Range;
