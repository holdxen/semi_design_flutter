// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorMoveCommands.ts @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations (documented inline):
//   - Erased interfaces `IViewModel` / `ITextModel` are carried as local
//     structural contracts (`IViewModelForCursorMoveCommands`,
//     `ITextModelForCursorMoveCommands`).
//   - `namespace CursorMove` -> class with static members; `const enum`
//     Direction/Unit -> static const int; `SimpleMoveDirection` /
//     `ViewportDirection` type aliases -> int.
//   - `Partial<RawArguments>` -> RawArguments with nullable fields.
//   - cursors[i] = ... on a preallocated array -> `add` in the same order.
// ---------------------------------------------------------------------------

import '../../../base/common/json_schema.dart' show IJSONSchema;
import '../../../base/common/types.dart' as types;
import '../../../platform/commands/common/commands.dart'
    show ICommandMetadata, ICommandMetadataArg;
import '../core/position.dart' show IPosition, Position;
import '../core/range.dart' show Range;
import '../cursor_common.dart'
    show
        CursorConfiguration,
        CursorState,
        ICursorSimpleModel,
        PartialCursorState,
        SelectionStartKind,
        SingleCursorState;
import '../model.dart' show TextDirection;
import '../view_model.dart';
import '../coordinates_converter.dart' show ICoordinatesConverter;
import './cursor_move_operations.dart' show CursorPosition, MoveOperations;
import './cursor_word_operations.dart' show WordOperations;

/// Minimal `ITextModel` surface used here (erased in model.dart).
abstract class ITextModelForCursorMoveCommands extends ICursorSimpleModel {
  Position validatePosition(Position pos);
}

/// Minimal `IViewModel` surface used here (erased in viewModel.dart).
abstract class IViewModelForCursorMoveCommands extends ICursorSimpleModel {
  CursorConfiguration get cursorConfig;
  ITextModelForCursorMoveCommands get model;
  ICoordinatesConverter get coordinatesConverter;
  int getLineLength(int lineNumber);
  int getTextDirection(int lineNumber);
  List<Range> getHiddenAreas();
  Range getCompletelyVisibleViewRange();

  // ICursorSimpleModel members (IViewModel extends ICursorSimpleModel in TS).
  @override
  int getLineCount();
  @override
  String getLineContent(int lineNumber);
  @override
  int getLineMinColumn(int lineNumber);
  @override
  int getLineMaxColumn(int lineNumber);
  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber);
  @override
  int getLineLastNonWhitespaceColumn(int lineNumber);
  @override
  Position normalizePosition(Position position, int affinity);
  @override
  int getLineIndentColumn(int lineNumber);
}

/// 1:1: `export class CursorMoveCommands`
class CursorMoveCommands {
  static List<PartialCursorState> addCursorDown(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool useLogicalLine) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState(cursor.modelState, cursor.viewState));
      if (useLogicalLine) {
        result.add(CursorState.fromModelState(MoveOperations.translateDown(
            viewModel.cursorConfig, viewModel.model, cursor.modelState)));
      } else {
        result.add(CursorState.fromViewState(MoveOperations.translateDown(
            viewModel.cursorConfig, viewModel, cursor.viewState)));
      }
    }
    return result;
  }

  static List<PartialCursorState> addCursorUp(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool useLogicalLine) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState(cursor.modelState, cursor.viewState));
      if (useLogicalLine) {
        result.add(CursorState.fromModelState(MoveOperations.translateUp(
            viewModel.cursorConfig, viewModel.model, cursor.modelState)));
      } else {
        result.add(CursorState.fromViewState(MoveOperations.translateUp(
            viewModel.cursorConfig, viewModel, cursor.viewState)));
      }
    }
    return result;
  }

  static List<PartialCursorState> moveToBeginningOfLine(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(_moveToLineStart(viewModel, cursor, inSelectionMode));
    }
    return result;
  }

  static PartialCursorState _moveToLineStart(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode) {
    final int currentViewStateColumn = cursor.viewState.position.column;
    final int currentModelStateColumn = cursor.modelState.position.column;
    final bool isFirstLineOfWrappedLine =
        currentViewStateColumn == currentModelStateColumn;

    final int currentViewStatelineNumber = cursor.viewState.position.lineNumber;
    final int firstNonBlankColumn = viewModel.getLineFirstNonWhitespaceColumn(
        currentViewStatelineNumber);
    final bool isBeginningOfViewLine =
        currentViewStateColumn == firstNonBlankColumn;

    if (!isFirstLineOfWrappedLine && !isBeginningOfViewLine) {
      return _moveToLineStartByView(viewModel, cursor, inSelectionMode);
    } else {
      return _moveToLineStartByModel(viewModel, cursor, inSelectionMode);
    }
  }

  static PartialCursorState _moveToLineStartByView(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode) {
    return CursorState.fromViewState(MoveOperations.moveToBeginningOfLine(
        viewModel.cursorConfig, viewModel, cursor.viewState, inSelectionMode));
  }

  static PartialCursorState _moveToLineStartByModel(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode) {
    return CursorState.fromModelState(MoveOperations.moveToBeginningOfLine(
        viewModel.cursorConfig,
        viewModel.model,
        cursor.modelState,
        inSelectionMode));
  }

  static List<PartialCursorState> moveToEndOfLine(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      bool sticky) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(_moveToLineEnd(viewModel, cursor, inSelectionMode, sticky));
    }
    return result;
  }

  static PartialCursorState _moveToLineEnd(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      bool sticky) {
    final Position viewStatePosition = cursor.viewState.position;
    final int viewModelMaxColumn =
        viewModel.getLineMaxColumn(viewStatePosition.lineNumber);
    final bool isEndOfViewLine = viewStatePosition.column == viewModelMaxColumn;

    final Position modelStatePosition = cursor.modelState.position;
    final int modelMaxColumn =
        viewModel.model.getLineMaxColumn(modelStatePosition.lineNumber);
    final bool isEndLineOfWrappedLine = viewModelMaxColumn -
            viewStatePosition.column ==
        modelMaxColumn - modelStatePosition.column;

    if (isEndOfViewLine || isEndLineOfWrappedLine) {
      return _moveToLineEndByModel(viewModel, cursor, inSelectionMode, sticky);
    } else {
      return _moveToLineEndByView(viewModel, cursor, inSelectionMode, sticky);
    }
  }

  static PartialCursorState _moveToLineEndByView(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      bool sticky) {
    return CursorState.fromViewState(MoveOperations.moveToEndOfLine(
        viewModel.cursorConfig,
        viewModel,
        cursor.viewState,
        inSelectionMode,
        sticky));
  }

  static PartialCursorState _moveToLineEndByModel(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      bool sticky) {
    return CursorState.fromModelState(MoveOperations.moveToEndOfLine(
        viewModel.cursorConfig,
        viewModel.model,
        cursor.modelState,
        inSelectionMode,
        sticky));
  }

  /// Accepts `Object` so contrib actions can pass their opaque view model
  /// carrier (TS has no nominal type check here).
  static List<PartialCursorState> expandLineSelection(
      Object viewModel, List<CursorState> cursors) {
    final dynamic vm = viewModel;
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int startLineNumber = cursor.modelState.selection.startLineNumber;
      final int lineCount = (vm.model as dynamic).getLineCount() as int;

      int endLineNumber = cursor.modelState.selection.endLineNumber;
      late final int endColumn;
      if (endLineNumber == lineCount) {
        endColumn = (vm.model as dynamic).getLineMaxColumn(lineCount) as int;
      } else {
        endLineNumber++;
        endColumn = 1;
      }

      result.add(CursorState.fromModelState(SingleCursorState(
        Range(startLineNumber, 1, startLineNumber, 1),
        SelectionStartKind.Simple,
        0,
        Position(endLineNumber, endColumn),
        0,
      )));
    }
    return result;
  }

  static List<PartialCursorState> moveToBeginningOfBuffer(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState.fromModelState(
          MoveOperations.moveToBeginningOfBuffer(viewModel.cursorConfig,
              viewModel.model, cursor.modelState, inSelectionMode)));
    }
    return result;
  }

  static List<PartialCursorState> moveToEndOfBuffer(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState.fromModelState(MoveOperations.moveToEndOfBuffer(
          viewModel.cursorConfig,
          viewModel.model,
          cursor.modelState,
          inSelectionMode)));
    }
    return result;
  }

  static PartialCursorState selectAll(
      IViewModelForCursorMoveCommands viewModel, CursorState cursor) {
    final int lineCount = viewModel.model.getLineCount();
    final int maxColumn = viewModel.model.getLineMaxColumn(lineCount);

    return CursorState.fromModelState(SingleCursorState(
      Range(1, 1, 1, 1),
      SelectionStartKind.Simple,
      0,
      Position(lineCount, maxColumn),
      0,
    ));
  }

  static PartialCursorState line(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      IPosition _position,
      IPosition? _viewPosition) {
    final Position position = viewModel.model.validatePosition(
        Position(_position.lineNumber, _position.column));
    final Position viewPosition = (_viewPosition != null
        ? viewModel.coordinatesConverter.validateViewPosition(
            Position(_viewPosition.lineNumber, _viewPosition.column), position)
        : viewModel.coordinatesConverter
            .convertModelPositionToViewPosition(position));

    if (!inSelectionMode) {
      // Entering line selection for the first time
      final int lineCount = viewModel.model.getLineCount();

      int selectToLineNumber = position.lineNumber + 1;
      int selectToColumn = 1;
      if (selectToLineNumber > lineCount) {
        selectToLineNumber = lineCount;
        selectToColumn = viewModel.model.getLineMaxColumn(selectToLineNumber);
      }

      return CursorState.fromModelState(SingleCursorState(
        Range(position.lineNumber, 1, selectToLineNumber, selectToColumn),
        SelectionStartKind.Line,
        0,
        Position(selectToLineNumber, selectToColumn),
        0,
      ));
    }

    // Continuing line selection
    final int enteringLineNumber =
        cursor.modelState.selectionStart.getStartPosition().lineNumber;

    if (position.lineNumber < enteringLineNumber) {
      return CursorState.fromViewState(cursor.viewState.move(
          true, viewPosition.lineNumber, 1, 0));
    } else if (position.lineNumber > enteringLineNumber) {
      final int lineCount = viewModel.getLineCount();

      int selectToViewLineNumber = viewPosition.lineNumber + 1;
      int selectToViewColumn = 1;
      if (selectToViewLineNumber > lineCount) {
        selectToViewLineNumber = lineCount;
        selectToViewColumn = viewModel.getLineMaxColumn(selectToViewLineNumber);
      }

      return CursorState.fromViewState(cursor.viewState.move(
          true, selectToViewLineNumber, selectToViewColumn, 0));
    } else {
      final Position endPositionOfSelectionStart =
          cursor.modelState.selectionStart.getEndPosition();
      return CursorState.fromModelState(cursor.modelState.move(
          true,
          endPositionOfSelectionStart.lineNumber,
          endPositionOfSelectionStart.column,
          0));
    }
  }

  static PartialCursorState word(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      IPosition _position) {
    final Position position = viewModel.model.validatePosition(
        Position(_position.lineNumber, _position.column));
    return CursorState.fromModelState(WordOperations.word(
        viewModel.cursorConfig,
        viewModel.model,
        cursor.modelState,
        inSelectionMode,
        position));
  }

  static PartialCursorState cancelSelection(
      IViewModelForCursorMoveCommands viewModel, CursorState cursor) {
    if (!cursor.modelState.hasSelection()) {
      return CursorState(cursor.modelState, cursor.viewState);
    }

    final int lineNumber = cursor.viewState.position.lineNumber;
    final int column = cursor.viewState.position.column;

    return CursorState.fromViewState(SingleCursorState(
      Range(lineNumber, column, lineNumber, column),
      SelectionStartKind.Simple,
      0,
      Position(lineNumber, column),
      0,
    ));
  }

  static PartialCursorState moveTo(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      IPosition _position,
      IPosition? _viewPosition) {
    if (inSelectionMode) {
      if (cursor.modelState.selectionStartKind == SelectionStartKind.Word) {
        return word(viewModel, cursor, inSelectionMode, _position);
      }
      if (cursor.modelState.selectionStartKind == SelectionStartKind.Line) {
        return line(viewModel, cursor, inSelectionMode, _position, _viewPosition);
      }
    }
    final Position position = viewModel.model.validatePosition(
        Position(_position.lineNumber, _position.column));
    final Position viewPosition = (_viewPosition != null
        ? viewModel.coordinatesConverter.validateViewPosition(
            Position(_viewPosition.lineNumber, _viewPosition.column), position)
        : viewModel.coordinatesConverter
            .convertModelPositionToViewPosition(position));
    return CursorState.fromViewState(cursor.viewState.move(
        inSelectionMode, viewPosition.lineNumber, viewPosition.column, 0));
  }

  /// Returns `null` for an unknown direction, mirroring the source.
  static List<PartialCursorState>? simpleMove(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      int direction,
      bool inSelectionMode,
      num value,
      int unit) {
    switch (direction) {
      case CursorMove.Left:
        if (unit == CursorMove.HalfLine) {
          return _moveHalfLineLeft(viewModel, cursors, inSelectionMode);
        } else {
          return _moveLeft(viewModel, cursors, inSelectionMode, value.toInt());
        }
      case CursorMove.Right:
        if (unit == CursorMove.HalfLine) {
          return _moveHalfLineRight(viewModel, cursors, inSelectionMode);
        } else {
          return _moveRight(viewModel, cursors, inSelectionMode, value.toInt());
        }
      case CursorMove.Up:
        if (unit == CursorMove.WrappedLine) {
          return _moveUpByViewLines(
              viewModel, cursors, inSelectionMode, value.toInt());
        } else if (unit == CursorMove.FoldedLine) {
          return _moveUpByFoldedLines(
              viewModel, cursors, inSelectionMode, value.toInt());
        } else {
          return _moveUpByModelLines(
              viewModel, cursors, inSelectionMode, value.toInt());
        }
      case CursorMove.Down:
        if (unit == CursorMove.WrappedLine) {
          return _moveDownByViewLines(
              viewModel, cursors, inSelectionMode, value.toInt());
        } else if (unit == CursorMove.FoldedLine) {
          return _moveDownByFoldedLines(
              viewModel, cursors, inSelectionMode, value.toInt());
        } else {
          return _moveDownByModelLines(
              viewModel, cursors, inSelectionMode, value.toInt());
        }
      case CursorMove.PrevBlankLine:
        if (unit == CursorMove.WrappedLine) {
          return cursors
              .map((CursorState cursor) => CursorState.fromViewState(
                  MoveOperations.moveToPrevBlankLine(viewModel.cursorConfig,
                      viewModel, cursor.viewState, inSelectionMode)))
              .toList();
        } else {
          return cursors
              .map((CursorState cursor) => CursorState.fromModelState(
                  MoveOperations.moveToPrevBlankLine(viewModel.cursorConfig,
                      viewModel.model, cursor.modelState, inSelectionMode)))
              .toList();
        }
      case CursorMove.NextBlankLine:
        if (unit == CursorMove.WrappedLine) {
          return cursors
              .map((CursorState cursor) => CursorState.fromViewState(
                  MoveOperations.moveToNextBlankLine(viewModel.cursorConfig,
                      viewModel, cursor.viewState, inSelectionMode)))
              .toList();
        } else {
          return cursors
              .map((CursorState cursor) => CursorState.fromModelState(
                  MoveOperations.moveToNextBlankLine(viewModel.cursorConfig,
                      viewModel.model, cursor.modelState, inSelectionMode)))
              .toList();
        }
      case CursorMove.WrappedLineStart:
        return _moveToViewMinColumn(viewModel, cursors, inSelectionMode);
      case CursorMove.WrappedLineFirstNonWhitespaceCharacter:
        return _moveToViewFirstNonWhitespaceColumn(
            viewModel, cursors, inSelectionMode);
      case CursorMove.WrappedLineColumnCenter:
        return _moveToViewCenterColumn(viewModel, cursors, inSelectionMode);
      case CursorMove.WrappedLineEnd:
        return _moveToViewMaxColumn(viewModel, cursors, inSelectionMode);
      case CursorMove.WrappedLineLastNonWhitespaceCharacter:
        return _moveToViewLastNonWhitespaceColumn(
            viewModel, cursors, inSelectionMode);
      default:
        return null;
    }
  }

  static List<PartialCursorState>? viewportMove(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      int direction,
      bool inSelectionMode,
      num value) {
    final Range visibleViewRange = viewModel.getCompletelyVisibleViewRange();
    final Range visibleModelRange = viewModel.coordinatesConverter
        .convertViewRangeToModelRange(visibleViewRange);
    switch (direction) {
      case CursorMove.ViewPortTop:
        final int modelLineNumber = _firstLineNumberInRange(
            viewModel.model, visibleModelRange, value.toInt());
        final int modelColumn = viewModel.model
            .getLineFirstNonWhitespaceColumn(modelLineNumber);
        return <PartialCursorState>[
          _moveToModelPosition(viewModel, cursors[0], inSelectionMode,
              modelLineNumber, modelColumn)
        ];
      case CursorMove.ViewPortBottom:
        final int modelLineNumber = _lastLineNumberInRange(
            viewModel.model, visibleModelRange, value.toInt());
        final int modelColumn = viewModel.model
            .getLineFirstNonWhitespaceColumn(modelLineNumber);
        return <PartialCursorState>[
          _moveToModelPosition(viewModel, cursors[0], inSelectionMode,
              modelLineNumber, modelColumn)
        ];
      case CursorMove.ViewPortCenter:
        final int modelLineNumber = ((visibleModelRange.startLineNumber +
                visibleModelRange.endLineNumber) /
            2).round();
        final int modelColumn = viewModel.model
            .getLineFirstNonWhitespaceColumn(modelLineNumber);
        return <PartialCursorState>[
          _moveToModelPosition(viewModel, cursors[0], inSelectionMode,
              modelLineNumber, modelColumn)
        ];
      case CursorMove.ViewPortIfOutside:
        final List<PartialCursorState> result = <PartialCursorState>[];
        for (final CursorState cursor in cursors) {
          result.add(findPositionInViewportIfOutside(
              viewModel, cursor, visibleViewRange, inSelectionMode));
        }
        return result;
      default:
        return null;
    }
  }

  static PartialCursorState findPositionInViewportIfOutside(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      Range visibleViewRange,
      bool inSelectionMode) {
    final int viewLineNumber = cursor.viewState.position.lineNumber;

    if (visibleViewRange.startLineNumber <= viewLineNumber &&
        viewLineNumber <= visibleViewRange.endLineNumber - 1) {
      return CursorState(cursor.modelState, cursor.viewState);
    } else {
      late final int newViewLineNumber;
      if (viewLineNumber > visibleViewRange.endLineNumber - 1) {
        newViewLineNumber = visibleViewRange.endLineNumber - 1;
      } else if (viewLineNumber < visibleViewRange.startLineNumber) {
        newViewLineNumber = visibleViewRange.startLineNumber;
      } else {
        newViewLineNumber = viewLineNumber;
      }
      final CursorPosition position = MoveOperations.vertical(
          viewModel.cursorConfig,
          viewModel,
          viewLineNumber,
          cursor.viewState.position.column,
          cursor.viewState.leftoverVisibleColumns,
          newViewLineNumber,
          false);
      return CursorState.fromViewState(cursor.viewState.move(
          inSelectionMode,
          position.lineNumber,
          position.column,
          position.leftoverVisibleColumns));
    }
  }

  /// Find the nth line start included in the range (from the start).
  static int _firstLineNumberInRange(
      ICursorSimpleModel model, Range range, int count) {
    int startLineNumber = range.startLineNumber;
    if (range.startColumn != model.getLineMinColumn(startLineNumber)) {
      startLineNumber++;
    }
    return _minI(range.endLineNumber, startLineNumber + count - 1);
  }

  /// Find the nth line start included in the range (from the end).
  static int _lastLineNumberInRange(
      ICursorSimpleModel model, Range range, int count) {
    int startLineNumber = range.startLineNumber;
    if (range.startColumn != model.getLineMinColumn(startLineNumber)) {
      startLineNumber++;
    }
    return _maxI(startLineNumber, range.endLineNumber - count + 1);
  }

  static List<PartialCursorState> _moveLeft(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int noOfColumns) {
    return cursors.map((CursorState cursor) {
      final int direction =
          viewModel.getTextDirection(cursor.viewState.position.lineNumber);
      final bool isRtl = direction == TextDirection.RTL;

      return CursorState.fromViewState(isRtl
          ? MoveOperations.moveRight(viewModel.cursorConfig, viewModel,
              cursor.viewState, inSelectionMode, noOfColumns)
          : MoveOperations.moveLeft(viewModel.cursorConfig, viewModel,
              cursor.viewState, inSelectionMode, noOfColumns));
    }).toList();
  }

  static List<PartialCursorState> _moveHalfLineLeft(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int viewLineNumber = cursor.viewState.position.lineNumber;
      final int halfLine =
          (viewModel.getLineLength(viewLineNumber) / 2).round();
      result.add(CursorState.fromViewState(MoveOperations.moveLeft(
          viewModel.cursorConfig,
          viewModel,
          cursor.viewState,
          inSelectionMode,
          halfLine)));
    }
    return result;
  }

  static List<PartialCursorState> _moveRight(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int noOfColumns) {
    return cursors.map((CursorState cursor) {
      final int direction =
          viewModel.getTextDirection(cursor.viewState.position.lineNumber);
      final bool isRtl = direction == TextDirection.RTL;

      return CursorState.fromViewState(isRtl
          ? MoveOperations.moveLeft(viewModel.cursorConfig, viewModel,
              cursor.viewState, inSelectionMode, noOfColumns)
          : MoveOperations.moveRight(viewModel.cursorConfig, viewModel,
              cursor.viewState, inSelectionMode, noOfColumns));
    }).toList();
  }

  static List<PartialCursorState> _moveHalfLineRight(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int viewLineNumber = cursor.viewState.position.lineNumber;
      final int halfLine =
          (viewModel.getLineLength(viewLineNumber) / 2).round();
      result.add(CursorState.fromViewState(MoveOperations.moveRight(
          viewModel.cursorConfig,
          viewModel,
          cursor.viewState,
          inSelectionMode,
          halfLine)));
    }
    return result;
  }

  static List<PartialCursorState> _moveDownByViewLines(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int linesCount) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState.fromViewState(MoveOperations.moveDown(
          viewModel.cursorConfig,
          viewModel,
          cursor.viewState,
          inSelectionMode,
          linesCount)));
    }
    return result;
  }

  static List<PartialCursorState> _moveDownByModelLines(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int linesCount) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState.fromModelState(MoveOperations.moveDown(
          viewModel.cursorConfig,
          viewModel.model,
          cursor.modelState,
          inSelectionMode,
          linesCount)));
    }
    return result;
  }

  static List<PartialCursorState> _moveUpByViewLines(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int linesCount) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState.fromViewState(MoveOperations.moveUp(
          viewModel.cursorConfig,
          viewModel,
          cursor.viewState,
          inSelectionMode,
          linesCount)));
    }
    return result;
  }

  static List<PartialCursorState> _moveUpByModelLines(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int linesCount) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      result.add(CursorState.fromModelState(MoveOperations.moveUp(
          viewModel.cursorConfig,
          viewModel.model,
          cursor.modelState,
          inSelectionMode,
          linesCount)));
    }
    return result;
  }

  static List<PartialCursorState> _moveDownByFoldedLines(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int count) {
    final ITextModelForCursorMoveCommands model = viewModel.model;
    final int lineCount = model.getLineCount();
    final List<Range> hiddenAreas = viewModel.getHiddenAreas();

    return cursors.map((CursorState cursor) {
      final int startLine = cursor.modelState.hasSelection() && !inSelectionMode
          ? cursor.modelState.selection.endLineNumber
          : cursor.modelState.position.lineNumber;

      final int targetLine =
          _targetFoldedDown(startLine, count, hiddenAreas, lineCount);
      final int delta = targetLine - startLine;
      if (delta == 0) {
        return CursorState.fromModelState(cursor.modelState);
      }
      return CursorState.fromModelState(MoveOperations.moveDown(
          viewModel.cursorConfig, model, cursor.modelState, inSelectionMode, delta));
    }).toList();
  }

  static List<PartialCursorState> _moveUpByFoldedLines(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode,
      int count) {
    final ITextModelForCursorMoveCommands model = viewModel.model;
    final List<Range> hiddenAreas = viewModel.getHiddenAreas();

    return cursors.map((CursorState cursor) {
      final int startLine = cursor.modelState.hasSelection() && !inSelectionMode
          ? cursor.modelState.selection.startLineNumber
          : cursor.modelState.position.lineNumber;

      final int targetLine = _targetFoldedUp(startLine, count, hiddenAreas);
      final int delta = startLine - targetLine;
      if (delta == 0) {
        return CursorState.fromModelState(cursor.modelState);
      }
      return CursorState.fromModelState(MoveOperations.moveUp(
          viewModel.cursorConfig, model, cursor.modelState, inSelectionMode, delta));
    }).toList();
  }

  /// Compute the target line after moving `count` steps downward from
  /// `startLine`, treating each folded region as a single step.
  static int _targetFoldedDown(
      int startLine, int count, List<Range> hiddenAreas, int lineCount) {
    int line = startLine;
    int i = 0;

    while (i < hiddenAreas.length && hiddenAreas[i].endLineNumber < line + 1) {
      i++;
    }

    for (int step = 0; step < count; step++) {
      if (line >= lineCount) {
        return lineCount;
      }

      int candidate = line + 1;
      while (i < hiddenAreas.length && hiddenAreas[i].endLineNumber < candidate) {
        i++;
      }

      if (i < hiddenAreas.length && hiddenAreas[i].startLineNumber <= candidate) {
        candidate = hiddenAreas[i].endLineNumber + 1;
      }

      if (candidate > lineCount) {
        return line;
      }

      line = candidate;
    }

    return line;
  }

  /// Compute the target line after moving `count` steps upward from
  /// `startLine`, treating each folded region as a single step.
  static int _targetFoldedUp(
      int startLine, int count, List<Range> hiddenAreas) {
    int line = startLine;
    int i = hiddenAreas.length - 1;

    while (i >= 0 && hiddenAreas[i].startLineNumber > line - 1) {
      i--;
    }

    for (int step = 0; step < count; step++) {
      if (line <= 1) {
        return 1;
      }

      int candidate = line - 1;
      while (i >= 0 && hiddenAreas[i].startLineNumber > candidate) {
        i--;
      }

      if (i >= 0 && hiddenAreas[i].endLineNumber >= candidate) {
        candidate = hiddenAreas[i].startLineNumber - 1;
      }

      if (candidate < 1) {
        return line;
      }

      line = candidate;
    }

    return line;
  }

  static PartialCursorState _moveToViewPosition(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      int toViewLineNumber,
      int toViewColumn) {
    return CursorState.fromViewState(cursor.viewState
        .move(inSelectionMode, toViewLineNumber, toViewColumn, 0));
  }

  static PartialCursorState _moveToModelPosition(
      IViewModelForCursorMoveCommands viewModel,
      CursorState cursor,
      bool inSelectionMode,
      int toModelLineNumber,
      int toModelColumn) {
    return CursorState.fromModelState(cursor.modelState
        .move(inSelectionMode, toModelLineNumber, toModelColumn, 0));
  }

  static List<PartialCursorState> _moveToViewMinColumn(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int viewLineNumber = cursor.viewState.position.lineNumber;
      final int viewColumn = viewModel.getLineMinColumn(viewLineNumber);
      result.add(_moveToViewPosition(
          viewModel, cursor, inSelectionMode, viewLineNumber, viewColumn));
    }
    return result;
  }

  static List<PartialCursorState> _moveToViewFirstNonWhitespaceColumn(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int viewLineNumber = cursor.viewState.position.lineNumber;
      final int viewColumn =
          viewModel.getLineFirstNonWhitespaceColumn(viewLineNumber);
      result.add(_moveToViewPosition(
          viewModel, cursor, inSelectionMode, viewLineNumber, viewColumn));
    }
    return result;
  }

  static List<PartialCursorState> _moveToViewCenterColumn(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int viewLineNumber = cursor.viewState.position.lineNumber;
      final int viewColumn = ((viewModel.getLineMaxColumn(viewLineNumber) +
              viewModel.getLineMinColumn(viewLineNumber)) /
          2).round();
      result.add(_moveToViewPosition(
          viewModel, cursor, inSelectionMode, viewLineNumber, viewColumn));
    }
    return result;
  }

  static List<PartialCursorState> _moveToViewMaxColumn(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int viewLineNumber = cursor.viewState.position.lineNumber;
      final int viewColumn = viewModel.getLineMaxColumn(viewLineNumber);
      result.add(_moveToViewPosition(
          viewModel, cursor, inSelectionMode, viewLineNumber, viewColumn));
    }
    return result;
  }

  static List<PartialCursorState> _moveToViewLastNonWhitespaceColumn(
      IViewModelForCursorMoveCommands viewModel,
      List<CursorState> cursors,
      bool inSelectionMode) {
    final List<PartialCursorState> result = <PartialCursorState>[];
    for (final CursorState cursor in cursors) {
      final int viewLineNumber = cursor.viewState.position.lineNumber;
      final int viewColumn =
          viewModel.getLineLastNonWhitespaceColumn(viewLineNumber);
      result.add(_moveToViewPosition(
          viewModel, cursor, inSelectionMode, viewLineNumber, viewColumn));
    }
    return result;
  }

  static int _minI(int a, int b) => a < b ? a : b;
  static int _maxI(int a, int b) => a > b ? a : b;
}

/// 1:1: `export namespace CursorMove`
class CursorMove {
  static bool isCursorMoveArgs(Object? arg) {
    if (!types.isObject(arg)) {
      return false;
    }

    final Map<dynamic, dynamic> cursorMoveArg = arg as Map<dynamic, dynamic>;

    if (!types.isString(cursorMoveArg['to'])) {
      return false;
    }

    if (!types.isUndefined(cursorMoveArg['select']) &&
        !types.isBoolean(cursorMoveArg['select'])) {
      return false;
    }

    if (!types.isUndefined(cursorMoveArg['by']) &&
        !types.isString(cursorMoveArg['by'])) {
      return false;
    }

    if (!types.isUndefined(cursorMoveArg['value']) &&
        !types.isNumber(cursorMoveArg['value'])) {
      return false;
    }

    if (!types.isUndefined(cursorMoveArg['noHistory']) &&
        !types.isBoolean(cursorMoveArg['noHistory'])) {
      return false;
    }

    return true;
  }

  static final ICommandMetadata metadata = ICommandMetadata(
    description: 'Move cursor to a logical position in the view',
    args: <ICommandMetadataArg>[
      ICommandMetadataArg(
        name: 'Cursor move argument object',
        description: r'''Property-value pairs that can be passed through this argument:
					* 'to': A mandatory logical position value providing where to move the cursor.
						```
						'left', 'right', 'up', 'down', 'prevBlankLine', 'nextBlankLine',
						'wrappedLineStart', 'wrappedLineEnd', 'wrappedLineColumnCenter'
						'wrappedLineFirstNonWhitespaceCharacter', 'wrappedLineLastNonWhitespaceCharacter'
						'viewPortTop', 'viewPortCenter', 'viewPortBottom', 'viewPortIfOutside'
						```
					* 'by': Unit to move. Default is computed based on 'to' value.
						```
						'line', 'wrappedLine', 'character', 'halfLine', 'foldedLine'
						```
					Use 'foldedLine' with 'up'/'down' to move by logical lines while treating each
					folded region as a single step.
					* 'value': Number of units to move. Default is '1'.
					* 'select': If 'true' makes the selection. Default is 'false'.
					* 'noHistory': If 'true' does not add the movement to navigation history. Default is 'false'.
				''',
        constraint: isCursorMoveArgs,
        schema: <String, Object?>{
          'type': 'object',
          'required': <String>['to'],
          'properties': <String, Object?>{
            'to': <String, Object?>{
              'type': 'string',
              'enum': <String>[
                'left',
                'right',
                'up',
                'down',
                'prevBlankLine',
                'nextBlankLine',
                'wrappedLineStart',
                'wrappedLineEnd',
                'wrappedLineColumnCenter',
                'wrappedLineFirstNonWhitespaceCharacter',
                'wrappedLineLastNonWhitespaceCharacter',
                'viewPortTop',
                'viewPortCenter',
                'viewPortBottom',
                'viewPortIfOutside',
              ],
            },
            'by': <String, Object?>{
              'type': 'string',
              'enum': <String>[
                'line',
                'wrappedLine',
                'character',
                'halfLine',
                'foldedLine',
              ],
            },
            'value': <String, Object?>{'type': 'number', 'default': 1},
            'select': <String, Object?>{'type': 'boolean', 'default': false},
            'noHistory': <String, Object?>{'type': 'boolean', 'default': false},
          },
        } as IJSONSchema,
      ),
    ],
  );

  /// Positions in the view for cursor move command.
  static const Map<String, String> RawDirection = <String, String>{
    'Left': 'left',
    'Right': 'right',
    'Up': 'up',
    'Down': 'down',
    'PrevBlankLine': 'prevBlankLine',
    'NextBlankLine': 'nextBlankLine',
    'WrappedLineStart': 'wrappedLineStart',
    'WrappedLineFirstNonWhitespaceCharacter':
        'wrappedLineFirstNonWhitespaceCharacter',
    'WrappedLineColumnCenter': 'wrappedLineColumnCenter',
    'WrappedLineEnd': 'wrappedLineEnd',
    'WrappedLineLastNonWhitespaceCharacter':
        'wrappedLineLastNonWhitespaceCharacter',
    'ViewPortTop': 'viewPortTop',
    'ViewPortCenter': 'viewPortCenter',
    'ViewPortBottom': 'viewPortBottom',
    'ViewPortIfOutside': 'viewPortIfOutside',
  };

  /// Units for Cursor move 'by' argument.
  static const Map<String, String> RawUnit = <String, String>{
    'Line': 'line',
    'WrappedLine': 'wrappedLine',
    'Character': 'character',
    'HalfLine': 'halfLine',
    'FoldedLine': 'foldedLine',
  };

  /// 1:1: `interface RawArguments` (source: `parse(args: Partial<RawArguments>)`).
  static ParsedArguments? parse(RawArguments args) {
    if (args.to == null || args.to!.isEmpty) {
      // illegal arguments
      return null;
    }

    late final int direction;
    switch (args.to) {
      case 'left':
        direction = CursorMove.Left;
        break;
      case 'right':
        direction = CursorMove.Right;
        break;
      case 'up':
        direction = CursorMove.Up;
        break;
      case 'down':
        direction = CursorMove.Down;
        break;
      case 'prevBlankLine':
        direction = CursorMove.PrevBlankLine;
        break;
      case 'nextBlankLine':
        direction = CursorMove.NextBlankLine;
        break;
      case 'wrappedLineStart':
        direction = CursorMove.WrappedLineStart;
        break;
      case 'wrappedLineFirstNonWhitespaceCharacter':
        direction = CursorMove.WrappedLineFirstNonWhitespaceCharacter;
        break;
      case 'wrappedLineColumnCenter':
        direction = CursorMove.WrappedLineColumnCenter;
        break;
      case 'wrappedLineEnd':
        direction = CursorMove.WrappedLineEnd;
        break;
      case 'wrappedLineLastNonWhitespaceCharacter':
        direction = CursorMove.WrappedLineLastNonWhitespaceCharacter;
        break;
      case 'viewPortTop':
        direction = CursorMove.ViewPortTop;
        break;
      case 'viewPortBottom':
        direction = CursorMove.ViewPortBottom;
        break;
      case 'viewPortCenter':
        direction = CursorMove.ViewPortCenter;
        break;
      case 'viewPortIfOutside':
        direction = CursorMove.ViewPortIfOutside;
        break;
      default:
        return null;
    }

    int unit = CursorMove.None;
    switch (args.by) {
      case 'line':
        unit = CursorMove.Line;
        break;
      case 'wrappedLine':
        unit = CursorMove.WrappedLine;
        break;
      case 'character':
        unit = CursorMove.Character;
        break;
      case 'halfLine':
        unit = CursorMove.HalfLine;
        break;
      case 'foldedLine':
        unit = CursorMove.FoldedLine;
        break;
    }

    return ParsedArguments(
      direction: direction,
      unit: unit,
      select: args.select == true,
      value: (args.value != null && args.value != 0) ? args.value! : 1,
      noHistory: args.noHistory == true,
    );
  }

  /// 1:1: `export const enum Direction`.
  static const int Left = 0;
  static const int Right = 1;
  static const int Up = 2;
  static const int Down = 3;
  static const int PrevBlankLine = 4;
  static const int NextBlankLine = 5;
  static const int WrappedLineStart = 6;
  static const int WrappedLineFirstNonWhitespaceCharacter = 7;
  static const int WrappedLineColumnCenter = 8;
  static const int WrappedLineEnd = 9;
  static const int WrappedLineLastNonWhitespaceCharacter = 10;
  static const int ViewPortTop = 11;
  static const int ViewPortCenter = 12;
  static const int ViewPortBottom = 13;
  static const int ViewPortIfOutside = 14;

  /// 1:1: `export const enum Unit`.
  static const int None = 0;
  static const int Line = 1;
  static const int WrappedLine = 2;
  static const int Character = 3;
  static const int HalfLine = 4;
  static const int FoldedLine = 5;
}

/// 1:1: `interface RawArguments` (source: `Partial<RawArguments>` in `parse`).
class RawArguments {
  RawArguments({this.to, this.select, this.by, this.value, this.noHistory});

  final String? to;
  final bool? select;
  final String? by;
  final num? value;
  final bool? noHistory;
}

/// 1:1: `interface ParsedArguments`
class ParsedArguments {
  ParsedArguments({
    required this.direction,
    required this.unit,
    required this.select,
    required this.value,
    required this.noHistory,
  });

  final int direction;
  final int unit;
  final bool select;
  final num value;
  final bool noHistory;
}
