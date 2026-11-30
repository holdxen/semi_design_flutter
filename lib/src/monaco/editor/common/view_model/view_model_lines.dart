// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/viewModel/viewModelLines.ts (1287 lines)
// @bfbf12b. Translated 1:1. Do not refactor.
//
// Adaptations:
//  * `ITextModel` / `ISimpleModel` are carried as `dynamic` (repo convention for
//    erased interfaces); every call site mirrors the TS member access.
//  * `ILineBreaksComputerContext` is a class in the port, so the default context
//    is an instance of it instead of an object literal.
//  * `onModelLineChanged` returns a Dart record instead of a 4-tuple.
//  * `getViewLinesData` uses the ported `List<ViewLineData?>` signature.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;
import '../config/font_info.dart' show FontInfo;
import '../coordinates_converter.dart'
    show ICoordinatesConverter, IdentityCoordinatesConverter;
import '../core/position.dart' show IPosition, Position;
import '../core/range.dart' show Range;
import '../model.dart' show PositionAffinity;
import '../model/prefix_sum_computer.dart'
    show ConstantTimePrefixSumComputer, PrefixSumIndexOfResult;
import '../model/text_model.dart'
    show IModelDeltaDecoration, ModelDecorationOptions;
import '../model_line_projection_data.dart'
    show
        ILineBreaksComputer,
        ILineBreaksComputerContext,
        ILineBreaksComputerFactory,
        InjectedText,
        ModelLineProjectionData;
import '../text_model_events.dart' show LineInjectedText;
import '../text_model_guides.dart'
    show
        BracketGuideOptions,
        IActiveIndentGuideInfo,
        IndentGuide,
        IndentGuideHorizontalLine;
import '../view_events.dart' as viewEvents;
import '../view_model.dart' show ViewLineData;
import '../viewModel/model_line_projection.dart'
    show IModelLineProjection, createModelLineProjection;

/// 1:1: `interface IViewModelLines extends IDisposable`.
abstract class IViewModelLines implements IDisposable {
  ICoordinatesConverter createCoordinatesConverter();

  bool setWrappingSettings(
      FontInfo fontInfo,
      String wrappingStrategy,
      int wrappingColumn,
      int wrappingIndent,
      String wordBreak,
      bool useTwoCellFullwidthCharacters);
  bool setTabSize(int newTabSize);
  List<Range> getHiddenAreas();
  bool setHiddenAreas(List<Range> ranges);

  ILineBreaksComputer createLineBreaksComputer(
      [ILineBreaksComputerContext? context]);
  void onModelFlushed();
  viewEvents.ViewLinesDeletedEvent? onModelLinesDeleted(
      int? versionId, int fromLineNumber, int toLineNumber);
  viewEvents.ViewLinesInsertedEvent? onModelLinesInserted(int? versionId,
      int fromLineNumber, int toLineNumber, List<ModelLineProjectionData?> lineBreaks);
  ({
    bool lineMappingChanged,
    viewEvents.ViewLinesChangedEvent? viewLinesChangedEvent,
    viewEvents.ViewLinesInsertedEvent? viewLinesInsertedEvent,
    viewEvents.ViewLinesDeletedEvent? viewLinesDeletedEvent
  }) onModelLineChanged(
      int? versionId, int lineNumber, ModelLineProjectionData? lineBreakData);
  void acceptVersionId(int versionId);

  int getViewLineCount();
  IActiveIndentGuideInfo getActiveIndentGuide(
      int viewLineNumber, int minLineNumber, int maxLineNumber);
  List<int> getViewLinesIndentGuides(
      int viewStartLineNumber, int viewEndLineNumber);
  List<List<IndentGuide>> getViewLinesBracketGuides(int startLineNumber,
      int endLineNumber, IPosition? activePosition, BracketGuideOptions options);
  String getViewLineContent(int viewLineNumber);
  int getViewLineLength(int viewLineNumber);
  int getViewLineMinColumn(int viewLineNumber);
  int getViewLineMaxColumn(int viewLineNumber);
  bool getViewLineContinuesWithWrappedLine(int viewLineNumber);
  ViewLineData getViewLineData(int viewLineNumber);
  List<ViewLineData?> getViewLinesData(
      int viewStartLineNumber, int viewEndLineNumber, List<bool> needed);

  List<Object?> getDecorationsInRange(
      Range range,
      int ownerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      bool onlyMinimapDecorations,
      bool onlyMarginDecorations);

  InjectedText? getInjectedTextAt(Position viewPosition);

  Position normalizePosition(Position position, int affinity);
  int getLineIndentColumn(int lineNumber);
}

/// 1:1: `export class ViewModelLinesFromProjectedModel`.
class ViewModelLinesFromProjectedModel implements IViewModelLines {
  final int _editorId;
  final dynamic model;
  int _validModelVersionId;

  final ILineBreaksComputerFactory _domLineBreaksComputerFactory;
  final ILineBreaksComputerFactory _monospaceLineBreaksComputerFactory;

  FontInfo fontInfo;
  int tabSize;
  int wrappingColumn;
  int wrappingIndent;
  String wordBreak;
  String wrappingStrategy;
  bool wrapOnEscapedLineFeeds;
  bool useTwoCellFullwidthCharacters;

  late List<IModelLineProjection> modelLineProjections;

  /// Reflects the sum of the line counts of all projected model lines.
  late ConstantTimePrefixSumComputer projectedModelLineLineCounts;

  List<String> hiddenAreasDecorationIds = <String>[];

  ViewModelLinesFromProjectedModel(
    this._editorId,
    this.model,
    this._domLineBreaksComputerFactory,
    this._monospaceLineBreaksComputerFactory,
    this.fontInfo,
    this.tabSize,
    this.wrappingStrategy,
    this.wrappingColumn,
    this.wrappingIndent,
    this.wordBreak,
    this.wrapOnEscapedLineFeeds,
    this.useTwoCellFullwidthCharacters,
  ) : _validModelVersionId = -1 {
    _constructLines(/*resetHiddenAreas*/ true, null);
  }

  @override
  void dispose() {
    hiddenAreasDecorationIds = model.deltaDecorations(
        hiddenAreasDecorationIds, <IModelDeltaDecoration>[]);
  }

  @override
  ICoordinatesConverter createCoordinatesConverter() {
    return CoordinatesConverter(this);
  }

  void _constructLines(
      bool resetHiddenAreas, List<ModelLineProjectionData?>? previousLineBreaks) {
    modelLineProjections = <IModelLineProjection>[];

    if (resetHiddenAreas) {
      hiddenAreasDecorationIds = model.deltaDecorations(
          hiddenAreasDecorationIds, <IModelDeltaDecoration>[]);
    }

    final List<String> linesContent = (model.getLinesContent() as List)
        .cast<String>();
    final int lineCount = linesContent.length;
    final ILineBreaksComputer lineBreaksComputer = createLineBreaksComputer();

    for (int i = 0; i < lineCount; i++) {
      lineBreaksComputer.addRequest(
          i + 1, previousLineBreaks != null ? previousLineBreaks[i] : null);
    }
    final List<ModelLineProjectionData?> linesBreaks =
        lineBreaksComputer.finalize();

    final List<int> values = List<int>.filled(lineCount, 0);

    final List<Range> hiddenAreas = hiddenAreasDecorationIds
        .map<Range>((String areaId) =>
            model.getDecorationRange(areaId) as Range)
        .toList()
      ..sort(Range.compareRangesUsingStarts);
    int hiddenAreaStart = 1, hiddenAreaEnd = 0;
    int hiddenAreaIdx = -1;
    int nextLineNumberToUpdateHiddenArea =
        (hiddenAreaIdx + 1 < hiddenAreas.length) ? hiddenAreaEnd + 1 : lineCount + 2;

    for (int i = 0; i < lineCount; i++) {
      final int lineNumber = i + 1;

      if (lineNumber == nextLineNumberToUpdateHiddenArea) {
        hiddenAreaIdx++;
        hiddenAreaStart = hiddenAreas[hiddenAreaIdx].startLineNumber;
        hiddenAreaEnd = hiddenAreas[hiddenAreaIdx].endLineNumber;
        nextLineNumberToUpdateHiddenArea =
            (hiddenAreaIdx + 1 < hiddenAreas.length)
                ? hiddenAreaEnd + 1
                : lineCount + 2;
      }

      final bool isInHiddenArea =
          (lineNumber >= hiddenAreaStart && lineNumber <= hiddenAreaEnd);
      final IModelLineProjection line =
          createModelLineProjection(linesBreaks[i], !isInHiddenArea);
      values[i] = line.getViewLineCount();
      modelLineProjections.add(line);
    }

    _validModelVersionId = model.getVersionId() as int;

    projectedModelLineLineCounts = ConstantTimePrefixSumComputer(values);

    _ensureAtLeastOneVisibleLine();
  }

  @override
  List<Range> getHiddenAreas() {
    return hiddenAreasDecorationIds
        .map<Range>((String decId) => model.getDecorationRange(decId) as Range)
        .toList();
  }

  @override
  bool setHiddenAreas(List<Range> _ranges) {
    final List<Range> validatedRanges =
        _ranges.map<Range>((Range r) => model.validateRange(r) as Range).toList();
    final List<Range> newRanges = normalizeLineRanges(validatedRanges);

    // TODO@Martin: Please stop calling this method on each model change!

    // This checks if there really was a change
    final List<Range> oldRanges = hiddenAreasDecorationIds
        .map<Range>((String areaId) =>
            model.getDecorationRange(areaId) as Range)
        .toList()
      ..sort(Range.compareRangesUsingStarts);
    if (newRanges.length == oldRanges.length) {
      bool hasDifference = false;
      for (int i = 0; i < newRanges.length; i++) {
        if (!newRanges[i].equalsRange(oldRanges[i])) {
          hasDifference = true;
          break;
        }
      }
      if (!hasDifference) {
        return false;
      }
    }

    final List<IModelDeltaDecoration> newDecorations =
        newRanges.map<IModelDeltaDecoration>((Range r) =>
            IModelDeltaDecoration(r, ModelDecorationOptions.EMPTY)).toList();

    hiddenAreasDecorationIds =
        model.deltaDecorations(hiddenAreasDecorationIds, newDecorations);

    final List<Range> hiddenAreas = newRanges;
    int hiddenAreaStart = 1, hiddenAreaEnd = 0;
    int hiddenAreaIdx = -1;
    int nextLineNumberToUpdateHiddenArea =
        (hiddenAreaIdx + 1 < hiddenAreas.length)
            ? hiddenAreaEnd + 1
            : modelLineProjections.length + 2;

    bool hasVisibleLine = false;
    for (int i = 0; i < modelLineProjections.length; i++) {
      final int lineNumber = i + 1;

      if (lineNumber == nextLineNumberToUpdateHiddenArea) {
        hiddenAreaIdx++;
        hiddenAreaStart = hiddenAreas[hiddenAreaIdx].startLineNumber;
        hiddenAreaEnd = hiddenAreas[hiddenAreaIdx].endLineNumber;
        nextLineNumberToUpdateHiddenArea =
            (hiddenAreaIdx + 1 < hiddenAreas.length)
                ? hiddenAreaEnd + 1
                : modelLineProjections.length + 2;
      }

      bool lineChanged = false;
      if (lineNumber >= hiddenAreaStart && lineNumber <= hiddenAreaEnd) {
        // Line should be hidden
        if (modelLineProjections[i].isVisible()) {
          modelLineProjections[i] = modelLineProjections[i].setVisible(false);
          lineChanged = true;
        }
      } else {
        hasVisibleLine = true;
        // Line should be visible
        if (!modelLineProjections[i].isVisible()) {
          modelLineProjections[i] = modelLineProjections[i].setVisible(true);
          lineChanged = true;
        }
      }
      if (lineChanged) {
        final int newOutputLineCount =
            modelLineProjections[i].getViewLineCount();
        projectedModelLineLineCounts.setValue(i, newOutputLineCount);
      }
    }

    if (!hasVisibleLine) {
      // Cannot have everything be hidden => reveal everything!
      setHiddenAreas(<Range>[]);
    }

    return true;
  }

  bool modelPositionIsVisible(int modelLineNumber, int _modelColumn) {
    if (modelLineNumber < 1 ||
        modelLineNumber > modelLineProjections.length) {
      // invalid arguments
      return false;
    }
    return modelLineProjections[modelLineNumber - 1].isVisible();
  }

  int getModelLineViewLineCount(int modelLineNumber) {
    if (modelLineNumber < 1 ||
        modelLineNumber > modelLineProjections.length) {
      // invalid arguments
      return 1;
    }
    return modelLineProjections[modelLineNumber - 1].getViewLineCount();
  }

  @override
  bool setTabSize(int newTabSize) {
    if (tabSize == newTabSize) {
      return false;
    }
    tabSize = newTabSize;

    _constructLines(/*resetHiddenAreas*/ false, null);

    return true;
  }

  @override
  bool setWrappingSettings(
      FontInfo fontInfo,
      String wrappingStrategy,
      int wrappingColumn,
      int wrappingIndent,
      String wordBreak,
      bool useTwoCellFullwidthCharacters) {
    final bool equalFontInfo = this.fontInfo.equals(fontInfo);
    final bool equalWrappingStrategy =
        (this.wrappingStrategy == wrappingStrategy);
    final bool equalWrappingColumn = (this.wrappingColumn == wrappingColumn);
    final bool equalWrappingIndent = (this.wrappingIndent == wrappingIndent);
    final bool equalWordBreak = (this.wordBreak == wordBreak);
    final bool equalUseTwoCellFullwidthCharacters =
        (this.useTwoCellFullwidthCharacters ==
            useTwoCellFullwidthCharacters);
    if (equalFontInfo &&
        equalWrappingStrategy &&
        equalWrappingColumn &&
        equalWrappingIndent &&
        equalWordBreak &&
        equalUseTwoCellFullwidthCharacters) {
      return false;
    }

    final bool onlyWrappingColumnChanged = (equalFontInfo &&
        equalWrappingStrategy &&
        !equalWrappingColumn &&
        equalWrappingIndent &&
        equalWordBreak &&
        equalUseTwoCellFullwidthCharacters);

    this.fontInfo = fontInfo;
    this.wrappingStrategy = wrappingStrategy;
    this.wrappingColumn = wrappingColumn;
    this.wrappingIndent = wrappingIndent;
    this.wordBreak = wordBreak;
    this.useTwoCellFullwidthCharacters = useTwoCellFullwidthCharacters;

    List<ModelLineProjectionData?>? previousLineBreaks;
    if (onlyWrappingColumnChanged) {
      previousLineBreaks = <ModelLineProjectionData?>[];
      for (int i = 0, len = modelLineProjections.length; i < len; i++) {
        previousLineBreaks.add(modelLineProjections[i].getProjectionData());
      }
    }

    _constructLines(/*resetHiddenAreas*/ false, previousLineBreaks);

    return true;
  }

  @override
  ILineBreaksComputer createLineBreaksComputer(
      [ILineBreaksComputerContext? _context]) {
    final ILineBreaksComputerFactory lineBreaksComputerFactory =
        (wrappingStrategy == 'advanced')
            ? _domLineBreaksComputerFactory
            : _monospaceLineBreaksComputerFactory;
    final ILineBreaksComputerContext context = _context ??
        LineBreaksComputerContext(
          (int lineNumber) => model.getLineContent(lineNumber) as String,
          (int lineNumber) => (model.getLineInjectedText(
                      lineNumber, _editorId) as List)
                  .cast<LineInjectedText>()
                  .toList(),
        );
    return lineBreaksComputerFactory.createLineBreaksComputer(
        context,
        fontInfo,
        tabSize,
        wrappingColumn,
        wrappingIndent,
        wordBreak,
        wrapOnEscapedLineFeeds,
        useTwoCellFullwidthCharacters);
  }

  @override
  void onModelFlushed() {
    _constructLines(/*resetHiddenAreas*/ true, null);
  }

  @override
  viewEvents.ViewLinesDeletedEvent? onModelLinesDeleted(
      int? versionId, int fromLineNumber, int toLineNumber) {
    if (versionId == null || versionId <= _validModelVersionId) {
      // Here we check for versionId in case the lines were reconstructed in the
      // meantime. We don't want to apply stale change events on top of a newer
      // read model state.
      return null;
    }

    final int outputFromLineNumber = (fromLineNumber == 1
        ? 1
        : projectedModelLineLineCounts.getPrefixSum(fromLineNumber - 1) + 1);
    final int outputToLineNumber =
        projectedModelLineLineCounts.getPrefixSum(toLineNumber);

    // TS `splice(fromLineNumber - 1, deleteCount)`; Dart `removeRange` takes
    // an exclusive END index instead of the delete count.
    modelLineProjections.removeRange(fromLineNumber - 1, toLineNumber);
    projectedModelLineLineCounts.removeValues(
        fromLineNumber - 1, toLineNumber - fromLineNumber + 1);

    return viewEvents.ViewLinesDeletedEvent(
        outputFromLineNumber, outputToLineNumber);
  }

  @override
  viewEvents.ViewLinesInsertedEvent? onModelLinesInserted(int? versionId,
      int fromLineNumber, int _toLineNumber,
      List<ModelLineProjectionData?> lineBreaks) {
    if (versionId == null || versionId <= _validModelVersionId) {
      // Here we check for versionId in case the lines were reconstructed in the
      // meantime. We don't want to apply stale change events on top of a newer
      // read model state.
      return null;
    }

    // cannot use this.getHiddenAreas() because those decorations have already
    // seen the effect of this model change
    final bool isInHiddenArea = (fromLineNumber > 2 &&
        !modelLineProjections[fromLineNumber - 2].isVisible());

    final int outputFromLineNumber = (fromLineNumber == 1
        ? 1
        : projectedModelLineLineCounts.getPrefixSum(fromLineNumber - 1) + 1);

    int totalOutputLineCount = 0;
    final List<IModelLineProjection> insertLines = <IModelLineProjection>[];
    final List<int> insertPrefixSumValues = List<int>.filled(
        lineBreaks.length, 0);

    for (int i = 0, len = lineBreaks.length; i < len; i++) {
      final IModelLineProjection line =
          createModelLineProjection(lineBreaks[i], !isInHiddenArea);
      insertLines.add(line);

      final int outputLineCount = line.getViewLineCount();
      totalOutputLineCount += outputLineCount;
      insertPrefixSumValues[i] = outputLineCount;
    }

    modelLineProjections = <IModelLineProjection>[
      ...modelLineProjections.sublist(0, fromLineNumber - 1),
      ...insertLines,
      ...modelLineProjections.sublist(fromLineNumber - 1),
    ];

    projectedModelLineLineCounts.insertValues(
        fromLineNumber - 1, insertPrefixSumValues);

    return viewEvents.ViewLinesInsertedEvent(
        outputFromLineNumber, outputFromLineNumber + totalOutputLineCount - 1);
  }

  @override
  ({
    bool lineMappingChanged,
    viewEvents.ViewLinesChangedEvent? viewLinesChangedEvent,
    viewEvents.ViewLinesInsertedEvent? viewLinesInsertedEvent,
    viewEvents.ViewLinesDeletedEvent? viewLinesDeletedEvent
  }) onModelLineChanged(int? versionId, int lineNumber,
      ModelLineProjectionData? lineBreakData) {
    if (versionId != null && versionId <= _validModelVersionId) {
      // Here we check for versionId in case the lines were reconstructed in the
      // meantime. We don't want to apply stale change events on top of a newer
      // read model state.
      return (
        lineMappingChanged: false,
        viewLinesChangedEvent: null,
        viewLinesInsertedEvent: null,
        viewLinesDeletedEvent: null
      );
    }

    final int lineIndex = lineNumber - 1;

    final int oldOutputLineCount =
        modelLineProjections[lineIndex].getViewLineCount();
    final bool isVisible = modelLineProjections[lineIndex].isVisible();
    final IModelLineProjection line =
        createModelLineProjection(lineBreakData, isVisible);
    modelLineProjections[lineIndex] = line;
    final int newOutputLineCount =
        modelLineProjections[lineIndex].getViewLineCount();

    bool lineMappingChanged = false;
    int changeFrom = 0;
    int changeTo = -1;
    int insertFrom = 0;
    int insertTo = -1;
    int deleteFrom = 0;
    int deleteTo = -1;

    if (oldOutputLineCount > newOutputLineCount) {
      changeFrom =
          projectedModelLineLineCounts.getPrefixSum(lineNumber - 1) + 1;
      changeTo = changeFrom + newOutputLineCount - 1;
      deleteFrom = changeTo + 1;
      deleteTo = deleteFrom + (oldOutputLineCount - newOutputLineCount) - 1;
      lineMappingChanged = true;
    } else if (oldOutputLineCount < newOutputLineCount) {
      changeFrom =
          projectedModelLineLineCounts.getPrefixSum(lineNumber - 1) + 1;
      changeTo = changeFrom + oldOutputLineCount - 1;
      insertFrom = changeTo + 1;
      insertTo = insertFrom + (newOutputLineCount - oldOutputLineCount) - 1;
      lineMappingChanged = true;
    } else {
      changeFrom =
          projectedModelLineLineCounts.getPrefixSum(lineNumber - 1) + 1;
      changeTo = changeFrom + newOutputLineCount - 1;
    }

    projectedModelLineLineCounts.setValue(lineIndex, newOutputLineCount);

    final viewEvents.ViewLinesChangedEvent? viewLinesChangedEvent =
        (changeFrom <= changeTo)
            ? viewEvents.ViewLinesChangedEvent(
                changeFrom, changeTo - changeFrom + 1)
            : null;
    final viewEvents.ViewLinesInsertedEvent? viewLinesInsertedEvent =
        (insertFrom <= insertTo)
            ? viewEvents.ViewLinesInsertedEvent(insertFrom, insertTo)
            : null;
    final viewEvents.ViewLinesDeletedEvent? viewLinesDeletedEvent =
        (deleteFrom <= deleteTo)
            ? viewEvents.ViewLinesDeletedEvent(deleteFrom, deleteTo)
            : null;

    return (
      lineMappingChanged: lineMappingChanged,
      viewLinesChangedEvent: viewLinesChangedEvent,
      viewLinesInsertedEvent: viewLinesInsertedEvent,
      viewLinesDeletedEvent: viewLinesDeletedEvent
    );
  }

  @override
  void acceptVersionId(int versionId) {
    _validModelVersionId = versionId;
    _ensureAtLeastOneVisibleLine();
  }

  void _ensureAtLeastOneVisibleLine() {
    if (getViewLineCount() == 0 && modelLineProjections.length > 0) {
      modelLineProjections[0] = modelLineProjections[0].setVisible(true);
      projectedModelLineLineCounts.setValue(
          0, modelLineProjections[0].getViewLineCount());
    }
  }

  @override
  int getViewLineCount() {
    return projectedModelLineLineCounts.getTotalSum();
  }

  int _toValidViewLineNumber(int viewLineNumber) {
    if (viewLineNumber < 1) {
      return 1;
    }
    final int viewLineCount = getViewLineCount();
    if (viewLineNumber > viewLineCount) {
      return viewLineCount;
    }
    return viewLineNumber.toInt();
  }

  @override
  IActiveIndentGuideInfo getActiveIndentGuide(
      int viewLineNumber, int minLineNumber, int maxLineNumber) {
    viewLineNumber = _toValidViewLineNumber(viewLineNumber);
    minLineNumber = _toValidViewLineNumber(minLineNumber);
    maxLineNumber = _toValidViewLineNumber(maxLineNumber);

    final Position modelPosition = convertViewPositionToModelPosition(
        viewLineNumber, getViewLineMinColumn(viewLineNumber));
    final Position modelMinPosition = convertViewPositionToModelPosition(
        minLineNumber, getViewLineMinColumn(minLineNumber));
    final Position modelMaxPosition = convertViewPositionToModelPosition(
        maxLineNumber, getViewLineMinColumn(maxLineNumber));
    final IActiveIndentGuideInfo result = model.guides.getActiveIndentGuide(
            modelPosition.lineNumber, modelMinPosition.lineNumber,
            modelMaxPosition.lineNumber)
        as IActiveIndentGuideInfo;

    final Position viewStartPosition = convertModelPositionToViewPosition(
        result.startLineNumber, 1);
    final Position viewEndPosition = convertModelPositionToViewPosition(
        result.endLineNumber, model.getLineMaxColumn(result.endLineNumber));
    return IActiveIndentGuideInfo(
        startLineNumber: viewStartPosition.lineNumber,
        endLineNumber: viewEndPosition.lineNumber,
        indent: result.indent);
  }

  // #region ViewLineInfo

  ViewLineInfo getViewLineInfo(int viewLineNumber) {
    viewLineNumber = _toValidViewLineNumber(viewLineNumber);
    final PrefixSumIndexOfResult r =
        projectedModelLineLineCounts.getIndexOf(viewLineNumber - 1);
    final int lineIndex = r.index;
    final int remainder = r.remainder;
    return ViewLineInfo(lineIndex + 1, remainder);
  }

  int getMinColumnOfViewLine(ViewLineInfo viewLineInfo) {
    return modelLineProjections[viewLineInfo.modelLineNumber - 1]
        .getViewLineMinColumn(model, viewLineInfo.modelLineNumber,
            viewLineInfo.modelLineWrappedLineIdx);
  }

  int getMaxColumnOfViewLine(ViewLineInfo viewLineInfo) {
    return modelLineProjections[viewLineInfo.modelLineNumber - 1]
        .getViewLineMaxColumn(model, viewLineInfo.modelLineNumber,
            viewLineInfo.modelLineWrappedLineIdx);
  }

  Position getModelStartPositionOfViewLine(ViewLineInfo viewLineInfo) {
    final IModelLineProjection line =
        modelLineProjections[viewLineInfo.modelLineNumber - 1];
    final int minViewColumn = line.getViewLineMinColumn(model,
        viewLineInfo.modelLineNumber, viewLineInfo.modelLineWrappedLineIdx);
    final int column = line.getModelColumnOfViewPosition(
        viewLineInfo.modelLineWrappedLineIdx, minViewColumn);
    return Position(viewLineInfo.modelLineNumber, column);
  }

  Position getModelEndPositionOfViewLine(ViewLineInfo viewLineInfo) {
    final IModelLineProjection line =
        modelLineProjections[viewLineInfo.modelLineNumber - 1];
    final int maxViewColumn = line.getViewLineMaxColumn(model,
        viewLineInfo.modelLineNumber, viewLineInfo.modelLineWrappedLineIdx);
    final int column = line.getModelColumnOfViewPosition(
        viewLineInfo.modelLineWrappedLineIdx, maxViewColumn);
    return Position(viewLineInfo.modelLineNumber, column);
  }

  List<ViewLineInfoGroupedByModelRange> getViewLineInfosGroupedByModelRanges(
      int viewStartLineNumber, int viewEndLineNumber) {
    final ViewLineInfo startViewLine = getViewLineInfo(viewStartLineNumber);
    final ViewLineInfo endViewLine = getViewLineInfo(viewEndLineNumber);

    final List<ViewLineInfoGroupedByModelRange> result =
        <ViewLineInfoGroupedByModelRange>[];
    Position? lastVisibleModelPos =
        getModelStartPositionOfViewLine(startViewLine);
    List<ViewLineInfo> viewLines = <ViewLineInfo>[];

    for (int curModelLine = startViewLine.modelLineNumber;
        curModelLine <= endViewLine.modelLineNumber;
        curModelLine++) {
      final IModelLineProjection line =
          modelLineProjections[curModelLine - 1];

      if (line.isVisible()) {
        final int startOffset =
            curModelLine == startViewLine.modelLineNumber
                ? startViewLine.modelLineWrappedLineIdx
                : 0;

        final int endOffset = curModelLine == endViewLine.modelLineNumber
            ? endViewLine.modelLineWrappedLineIdx + 1
            : line.getViewLineCount();

        for (int i = startOffset; i < endOffset; i++) {
          viewLines.add(ViewLineInfo(curModelLine, i));
        }
      }

      if (!line.isVisible() && lastVisibleModelPos != null) {
        final Position lastVisibleModelPos2 = Position(curModelLine - 1,
            (model.getLineMaxColumn(curModelLine - 1) as int) + 1);

        final Range modelRange = Range.fromPositions(lastVisibleModelPos,
            end: lastVisibleModelPos2);
        result.add(ViewLineInfoGroupedByModelRange(modelRange, viewLines));
        viewLines = <ViewLineInfo>[];

        lastVisibleModelPos = null;
      } else if (line.isVisible() && lastVisibleModelPos == null) {
        lastVisibleModelPos = Position(curModelLine, 1);
      }
    }

    if (lastVisibleModelPos != null) {
      final Range modelRange = Range.fromPositions(lastVisibleModelPos,
          end: getModelEndPositionOfViewLine(endViewLine));
      result.add(ViewLineInfoGroupedByModelRange(modelRange, viewLines));
    }

    return result;
  }

  // #endregion

  @override
  List<List<IndentGuide>> getViewLinesBracketGuides(int viewStartLineNumber,
      int viewEndLineNumber,
      IPosition? activeViewPosition,
      BracketGuideOptions options) {
    final Position? modelActivePosition = activeViewPosition != null
        ? convertViewPositionToModelPosition(
            activeViewPosition.lineNumber, activeViewPosition.column)
        : null;
    final List<List<IndentGuide>> resultPerViewLine =
        <List<IndentGuide>>[];

    for (final ViewLineInfoGroupedByModelRange group
        in getViewLineInfosGroupedByModelRanges(
            viewStartLineNumber, viewEndLineNumber)) {
      final int modelRangeStartLineNumber = group.modelRange.startLineNumber;

      final List<List<IndentGuide>> bracketGuidesPerModelLine =
          (model.guides.getLinesBracketGuides(
                      modelRangeStartLineNumber,
                      group.modelRange.endLineNumber,
                      modelActivePosition,
                      options) as List)
                  .cast<List<IndentGuide>>()
                  .toList();

      for (final ViewLineInfo viewLineInfo in group.viewLines) {
        final List<IndentGuide> bracketGuides = bracketGuidesPerModelLine[
            viewLineInfo.modelLineNumber - modelRangeStartLineNumber];

        // visibleColumns stay as they are (this is a bug and needs to be
        // fixed, but it is not a regression) model-columns must be converted
        // to view-model columns.
        final List<IndentGuide?> result = bracketGuides.map<IndentGuide?>((IndentGuide g) {
          if (g.forWrappedLinesAfterColumn != -1) {
            final Position p = modelLineProjections[
                    viewLineInfo.modelLineNumber - 1]
                .getViewPositionOfModelPosition(
                    0, g.forWrappedLinesAfterColumn);
            if (p.lineNumber >= viewLineInfo.modelLineWrappedLineIdx) {
              return null;
            }
          }

          if (g.forWrappedLinesBeforeOrAtColumn != -1) {
            final Position p = modelLineProjections[
                    viewLineInfo.modelLineNumber - 1]
                .getViewPositionOfModelPosition(
                    0, g.forWrappedLinesBeforeOrAtColumn);
            if (p.lineNumber < viewLineInfo.modelLineWrappedLineIdx) {
              return null;
            }
          }

          if (g.horizontalLine == null) {
            return g;
          }

          int column = -1;
          if (g.column != -1) {
            final Position p = modelLineProjections[
                    viewLineInfo.modelLineNumber - 1]
                .getViewPositionOfModelPosition(0, g.column);
            if (p.lineNumber == viewLineInfo.modelLineWrappedLineIdx) {
              column = p.column;
            } else if (p.lineNumber <
                viewLineInfo.modelLineWrappedLineIdx) {
              column = getMinColumnOfViewLine(viewLineInfo);
            } else if (p.lineNumber >
                viewLineInfo.modelLineWrappedLineIdx) {
              return null;
            }
          }

          final Position viewPosition = convertModelPositionToViewPosition(
              viewLineInfo.modelLineNumber, g.horizontalLine!.endColumn);
          final Position p = modelLineProjections[
                  viewLineInfo.modelLineNumber - 1]
              .getViewPositionOfModelPosition(
                  0, g.horizontalLine!.endColumn);
          if (p.lineNumber == viewLineInfo.modelLineWrappedLineIdx) {
            return IndentGuide(g.visibleColumn, column, g.className,
                IndentGuideHorizontalLine(
                    g.horizontalLine!.top, viewPosition.column),
                -1, -1);
          } else if (p.lineNumber <
              viewLineInfo.modelLineWrappedLineIdx) {
            return null;
          } else {
            if (g.visibleColumn != -1) {
              // Don't repeat horizontal lines that use visibleColumn for
              // unrelated lines.
              return null;
            }
            return IndentGuide(g.visibleColumn, column, g.className,
                IndentGuideHorizontalLine(g.horizontalLine!.top,
                    getMaxColumnOfViewLine(viewLineInfo)),
                -1, -1);
          }
        }).toList();
        resultPerViewLine.add(result.whereType<IndentGuide>().toList());
      }
    }

    return resultPerViewLine;
  }

  @override
  List<int> getViewLinesIndentGuides(
      int viewStartLineNumber, int viewEndLineNumber) {
    // TODO: Use the same code as in `getViewLinesBracketGuides`.
    // Future TODO: Merge with `getViewLinesBracketGuides`.
    // However, this requires more refactoring of indent guides.
    viewStartLineNumber = _toValidViewLineNumber(viewStartLineNumber);
    viewEndLineNumber = _toValidViewLineNumber(viewEndLineNumber);

    final Position modelStart = convertViewPositionToModelPosition(
        viewStartLineNumber, getViewLineMinColumn(viewStartLineNumber));
    final Position modelEnd = convertViewPositionToModelPosition(
        viewEndLineNumber, getViewLineMaxColumn(viewEndLineNumber));

    List<int> result = <int>[];
    final List<int> resultRepeatCount = <int>[];
    final List<int> resultRepeatOption = <int>[];
    final int modelStartLineIndex = modelStart.lineNumber - 1;
    final int modelEndLineIndex = modelEnd.lineNumber - 1;

    Position? reqStart;
    for (int modelLineIndex = modelStartLineIndex;
        modelLineIndex <= modelEndLineIndex;
        modelLineIndex++) {
      final IModelLineProjection line =
          modelLineProjections[modelLineIndex];
      if (line.isVisible()) {
        final int viewLineStartIndex = line.getViewLineNumberOfModelPosition(
            0,
            modelLineIndex == modelStartLineIndex ? modelStart.column : 1);
        final int viewLineEndIndex = line.getViewLineNumberOfModelPosition(
            0, model.getLineMaxColumn(modelLineIndex + 1) as int);
        final int count = viewLineEndIndex - viewLineStartIndex + 1;
        int option = IndentGuideRepeatOption.BlockNone;
        if (count > 1 &&
            line.getViewLineMinColumn(
                    model, modelLineIndex + 1, viewLineEndIndex) ==
                1) {
          // wrapped lines should block indent guides
          option = (viewLineStartIndex == 0
              ? IndentGuideRepeatOption.BlockSubsequent
              : IndentGuideRepeatOption.BlockAll);
        }
        resultRepeatCount.add(count);
        resultRepeatOption.add(option);
        // merge into previous request
        if (reqStart == null) {
          reqStart = Position(modelLineIndex + 1, 0);
        }
      } else {
        // hit invisible line => flush request
        if (reqStart != null) {
          result = <int>[
            ...result,
            ...((model.guides.getLinesIndentGuides(
                        reqStart.lineNumber, modelLineIndex) as List)
                    .cast<int>()
                    .toList())
          ];
          reqStart = null;
        }
      }
    }

    if (reqStart != null) {
      result = <int>[
        ...result,
        ...((model.guides.getLinesIndentGuides(
                    reqStart.lineNumber, modelEnd.lineNumber) as List)
                .cast<int>()
                .toList())
      ];
      reqStart = null;
    }

    final int viewLineCount = viewEndLineNumber - viewStartLineNumber + 1;
    final List<int> viewIndents = List<int>.filled(viewLineCount, 0);
    int currIndex = 0;
    for (int i = 0, len = result.length; i < len; i++) {
      int value = result[i];
      final int count =
          mathMin(viewLineCount - currIndex, resultRepeatCount[i]);
      final int option = resultRepeatOption[i];
      late int blockAtIndex;
      if (option == IndentGuideRepeatOption.BlockAll) {
        blockAtIndex = 0;
      } else if (option == IndentGuideRepeatOption.BlockSubsequent) {
        blockAtIndex = 1;
      } else {
        blockAtIndex = count;
      }
      for (int j = 0; j < count; j++) {
        if (j == blockAtIndex) {
          value = 0;
        }
        viewIndents[currIndex++] = value;
      }
    }
    return viewIndents;
  }

  @override
  String getViewLineContent(int viewLineNumber) {
    final ViewLineInfo info = getViewLineInfo(viewLineNumber);
    return modelLineProjections[info.modelLineNumber - 1].getViewLineContent(
        model, info.modelLineNumber, info.modelLineWrappedLineIdx);
  }

  @override
  int getViewLineLength(int viewLineNumber) {
    final ViewLineInfo info = getViewLineInfo(viewLineNumber);
    return modelLineProjections[info.modelLineNumber - 1].getViewLineLength(
        model, info.modelLineNumber, info.modelLineWrappedLineIdx);
  }

  @override
  int getViewLineMinColumn(int viewLineNumber) {
    final ViewLineInfo info = getViewLineInfo(viewLineNumber);
    return modelLineProjections[info.modelLineNumber - 1].getViewLineMinColumn(
        model, info.modelLineNumber, info.modelLineWrappedLineIdx);
  }

  @override
  int getViewLineMaxColumn(int viewLineNumber) {
    final ViewLineInfo info = getViewLineInfo(viewLineNumber);
    return modelLineProjections[info.modelLineNumber - 1].getViewLineMaxColumn(
        model, info.modelLineNumber, info.modelLineWrappedLineIdx);
  }

  @override
  bool getViewLineContinuesWithWrappedLine(int viewLineNumber) {
    final ViewLineInfo info = getViewLineInfo(viewLineNumber);
    return modelLineProjections[info.modelLineNumber - 1]
        .getViewLineContinuesWithWrappedLine(info.modelLineWrappedLineIdx);
  }

  @override
  ViewLineData getViewLineData(int viewLineNumber) {
    final ViewLineInfo info = getViewLineInfo(viewLineNumber);
    final int baseViewLineNumber =
        projectedModelLineLineCounts.getPrefixSum(info.modelLineNumber - 1) + 1;
    return modelLineProjections[info.modelLineNumber - 1].getViewLineData(
        model,
        info.modelLineNumber,
        info.modelLineWrappedLineIdx,
        baseViewLineNumber);
  }

  @override
  List<ViewLineData?> getViewLinesData(
      int viewStartLineNumber, int viewEndLineNumber, List<bool> needed) {
    viewStartLineNumber = _toValidViewLineNumber(viewStartLineNumber);
    viewEndLineNumber = _toValidViewLineNumber(viewEndLineNumber);

    final PrefixSumIndexOfResult start =
        projectedModelLineLineCounts.getIndexOf(viewStartLineNumber - 1);
    int viewLineNumber = viewStartLineNumber;
    final int startModelLineIndex = start.index;
    final int startRemainder = start.remainder;

    final List<ViewLineData?> result = List<ViewLineData?>.filled(
        needed.length, null);
    for (int modelLineIndex = startModelLineIndex,
            len = model.getLineCount() as int;
        modelLineIndex < len;
        modelLineIndex++) {
      final IModelLineProjection line = modelLineProjections[modelLineIndex];
      if (!line.isVisible()) {
        continue;
      }
      final int fromViewLineIndex =
          (modelLineIndex == startModelLineIndex ? startRemainder : 0);
      int remainingViewLineCount =
          line.getViewLineCount() - fromViewLineIndex;

      bool lastLine = false;
      if (viewLineNumber + remainingViewLineCount > viewEndLineNumber) {
        lastLine = true;
        remainingViewLineCount = viewEndLineNumber - viewLineNumber + 1;
      }
      final int baseViewLineNumber =
          projectedModelLineLineCounts.getPrefixSum(modelLineIndex) + 1;
      line.getViewLinesData(
          model,
          modelLineIndex + 1,
          fromViewLineIndex,
          remainingViewLineCount,
          baseViewLineNumber,
          viewLineNumber - viewStartLineNumber,
          needed,
          result);

      viewLineNumber += remainingViewLineCount;

      if (lastLine) {
        break;
      }
    }

    return result;
  }

  Position validateViewPosition(int viewLineNumber, int viewColumn,
      Position expectedModelPosition) {
    viewLineNumber = _toValidViewLineNumber(viewLineNumber);

    final PrefixSumIndexOfResult r =
        projectedModelLineLineCounts.getIndexOf(viewLineNumber - 1);
    final int lineIndex = r.index;
    final int remainder = r.remainder;

    final IModelLineProjection line = modelLineProjections[lineIndex];

    final int minColumn =
        line.getViewLineMinColumn(model, lineIndex + 1, remainder);
    final int maxColumn =
        line.getViewLineMaxColumn(model, lineIndex + 1, remainder);
    if (viewColumn < minColumn) {
      viewColumn = minColumn;
    }
    if (viewColumn > maxColumn) {
      viewColumn = maxColumn;
    }

    final int computedModelColumn =
        line.getModelColumnOfViewPosition(remainder, viewColumn);
    final Position computedModelPosition = model
        .validatePosition(Position(lineIndex + 1, computedModelColumn)) as Position;

    if (computedModelPosition.equals(expectedModelPosition)) {
      return Position(viewLineNumber, viewColumn);
    }

    return convertModelPositionToViewPosition(
        expectedModelPosition.lineNumber, expectedModelPosition.column);
  }

  Range validateViewRange(Range viewRange, Range expectedModelRange) {
    final Position validViewStart = validateViewPosition(viewRange.startLineNumber,
        viewRange.startColumn, expectedModelRange.getStartPosition());
    final Position validViewEnd = validateViewPosition(viewRange.endLineNumber,
        viewRange.endColumn, expectedModelRange.getEndPosition());
    return Range(validViewStart.lineNumber, validViewStart.column,
        validViewEnd.lineNumber, validViewEnd.column);
  }

  Position convertViewPositionToModelPosition(
      int viewLineNumber, int viewColumn) {
    final ViewLineInfo info = getViewLineInfo(viewLineNumber);

    final int inputColumn = modelLineProjections[info.modelLineNumber - 1]
        .getModelColumnOfViewPosition(
            info.modelLineWrappedLineIdx, viewColumn);
    return model.validatePosition(
        Position(info.modelLineNumber, inputColumn)) as Position;
  }

  Range convertViewRangeToModelRange(Range viewRange) {
    final Position start = convertViewPositionToModelPosition(
        viewRange.startLineNumber, viewRange.startColumn);
    final Position end = convertViewPositionToModelPosition(
        viewRange.endLineNumber, viewRange.endColumn);
    return Range(start.lineNumber, start.column, end.lineNumber, end.column);
  }

  Position convertModelPositionToViewPosition(
      int _modelLineNumber, int _modelColumn,
      [int affinity = PositionAffinity.None,
      bool allowZeroLineNumber = false,
      bool belowHiddenRanges = false]) {
    final Position validPosition =
        model.validatePosition(Position(_modelLineNumber, _modelColumn))
            as Position;
    final int inputLineNumber = validPosition.lineNumber;
    final int inputColumn = validPosition.column;

    int lineIndex = inputLineNumber - 1;
    bool lineIndexChanged = false;
    if (belowHiddenRanges) {
      while (lineIndex < modelLineProjections.length &&
          !modelLineProjections[lineIndex].isVisible()) {
        lineIndex++;
        lineIndexChanged = true;
      }
    } else {
      while (lineIndex > 0 &&
          !modelLineProjections[lineIndex].isVisible()) {
        lineIndex--;
        lineIndexChanged = true;
      }
    }
    if (lineIndex == 0 && !modelLineProjections[lineIndex].isVisible()) {
      // Could not reach a real line
      return Position(allowZeroLineNumber ? 0 : 1, 1);
    }
    final int deltaLineNumber =
        1 + projectedModelLineLineCounts.getPrefixSum(lineIndex);

    late Position r;
    if (lineIndexChanged) {
      if (belowHiddenRanges) {
        r = modelLineProjections[lineIndex]
            .getViewPositionOfModelPosition(deltaLineNumber, 1, affinity);
      } else {
        r = modelLineProjections[lineIndex].getViewPositionOfModelPosition(
            deltaLineNumber,
            model.getLineMaxColumn(lineIndex + 1) as int,
            affinity);
      }
    } else {
      r = modelLineProjections[inputLineNumber - 1]
          .getViewPositionOfModelPosition(
              deltaLineNumber, inputColumn, affinity);
    }

    return r;
  }

  /// The affinity in case of an empty range. Has no effect for non-empty ranges.
  Range convertModelRangeToViewRange(Range modelRange,
      [int affinity = PositionAffinity.Left]) {
    if (modelRange.isEmpty()) {
      final Position start = convertModelPositionToViewPosition(
          modelRange.startLineNumber, modelRange.startColumn, affinity);
      return Range.fromPositions(start);
    } else {
      final Position start = convertModelPositionToViewPosition(
          modelRange.startLineNumber,
          modelRange.startColumn,
          PositionAffinity.Right);
      final Position end = convertModelPositionToViewPosition(
          modelRange.endLineNumber,
          modelRange.endColumn,
          PositionAffinity.Left);
      return Range(start.lineNumber, start.column, end.lineNumber, end.column);
    }
  }

  int getViewLineNumberOfModelPosition(int modelLineNumber, int modelColumn) {
    int lineIndex = modelLineNumber - 1;
    if (modelLineProjections[lineIndex].isVisible()) {
      // this model line is visible
      final int deltaLineNumber =
          1 + projectedModelLineLineCounts.getPrefixSum(lineIndex);
      return modelLineProjections[lineIndex]
          .getViewLineNumberOfModelPosition(deltaLineNumber, modelColumn);
    }

    // this model line is not visible
    while (lineIndex > 0 && !modelLineProjections[lineIndex].isVisible()) {
      lineIndex--;
    }
    if (lineIndex == 0 && !modelLineProjections[lineIndex].isVisible()) {
      // Could not reach a real line
      return 1;
    }
    final int deltaLineNumber =
        1 + projectedModelLineLineCounts.getPrefixSum(lineIndex);
    return modelLineProjections[lineIndex].getViewLineNumberOfModelPosition(
        deltaLineNumber, model.getLineMaxColumn(lineIndex + 1) as int);
  }

  @override
  List<Object?> getDecorationsInRange(
      Range range,
      int ownerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      bool onlyMinimapDecorations,
      bool onlyMarginDecorations) {
    final Position modelStart = convertViewPositionToModelPosition(
        range.startLineNumber, range.startColumn);
    final Position modelEnd = convertViewPositionToModelPosition(
        range.endLineNumber, range.endColumn);

    if (modelEnd.lineNumber - modelStart.lineNumber <=
        range.endLineNumber - range.startLineNumber) {
      // most likely there are no hidden lines => fast path
      // fetch decorations from column 1 to cover the case of wrapped lines
      // that have whole line decorations at column 1
      return (model.getDecorationsInRange(
              Range(modelStart.lineNumber, 1, modelEnd.lineNumber,
                  modelEnd.column),
              ownerId,
              filterOutValidation,
              filterFontDecorations,
              onlyMinimapDecorations,
              onlyMarginDecorations) as List)
          .cast<Object?>()
          .toList();
    }

    List<Object?> result = <Object?>[];
    final int modelStartLineIndex = modelStart.lineNumber - 1;
    final int modelEndLineIndex = modelEnd.lineNumber - 1;

    Position? reqStart;
    for (int modelLineIndex = modelStartLineIndex;
        modelLineIndex <= modelEndLineIndex;
        modelLineIndex++) {
      final IModelLineProjection line = modelLineProjections[modelLineIndex];
      if (line.isVisible()) {
        // merge into previous request
        if (reqStart == null) {
          reqStart = Position(modelLineIndex + 1,
              modelLineIndex == modelStartLineIndex ? modelStart.column : 1);
        }
      } else {
        // hit invisible line => flush request
        if (reqStart != null) {
          final int maxLineColumn =
              model.getLineMaxColumn(modelLineIndex) as int;
          result = <Object?>[
            ...result,
            ...((model.getDecorationsInRange(
                        Range(reqStart.lineNumber, reqStart.column,
                            modelLineIndex, maxLineColumn),
                        ownerId,
                        filterOutValidation,
                        filterFontDecorations,
                        onlyMinimapDecorations) as List)
                    .cast<Object?>()
                    .toList())
          ];
          reqStart = null;
        }
      }
    }

    if (reqStart != null) {
      result = <Object?>[
        ...result,
        ...((model.getDecorationsInRange(
                    Range(reqStart.lineNumber, reqStart.column,
                        modelEnd.lineNumber, modelEnd.column),
                    ownerId,
                    filterOutValidation,
                    filterFontDecorations,
                    onlyMinimapDecorations) as List)
                .cast<Object?>()
                .toList())
      ];
      reqStart = null;
    }

    result.sort((Object? a, Object? b) {
      final dynamic da = a;
      final dynamic db = b;
      final int res =
          Range.compareRangesUsingStarts(da.range as Range, db.range as Range);
      if (res == 0) {
        final String idA = da.id as String;
        final String idB = db.id as String;
        if (idA.compareTo(idB) < 0) {
          return -1;
        }
        if (idA.compareTo(idB) > 0) {
          return 1;
        }
        return 0;
      }
      return res;
    });

    // Eliminate duplicate decorations that might have intersected our visible
    // ranges multiple times
    final List<Object?> finalResult = <Object?>[];
    String? prevDecId;
    for (final Object? dec in result) {
      final String decId = (dec as dynamic).id as String;
      if (prevDecId == decId) {
        // skip
        continue;
      }
      prevDecId = decId;
      finalResult.add(dec);
    }

    return finalResult;
  }

  @override
  InjectedText? getInjectedTextAt(Position position) {
    final ViewLineInfo info = getViewLineInfo(position.lineNumber);
    return modelLineProjections[info.modelLineNumber - 1]
        .getInjectedTextAt(info.modelLineWrappedLineIdx, position.column);
  }

  @override
  Position normalizePosition(Position position, int affinity) {
    final ViewLineInfo info = getViewLineInfo(position.lineNumber);
    return modelLineProjections[info.modelLineNumber - 1]
        .normalizePosition(info.modelLineWrappedLineIdx, position, affinity);
  }

  @override
  int getLineIndentColumn(int lineNumber) {
    final ViewLineInfo info = getViewLineInfo(lineNumber);
    if (info.modelLineWrappedLineIdx == 0) {
      return model.getLineIndentColumn(info.modelLineNumber) as int;
    }

    // wrapped lines have no indentation.
    // We deliberately don't handle the case that indentation is wrapped
    // to avoid two view lines reporting indentation for the very same model
    // line.
    return 0;
  }
}

int mathMin(int a, int b) => a < b ? a : b;

/// 1:1: `function normalizeLineRanges(ranges)`.
List<Range> normalizeLineRanges(List<Range> ranges) {
  if (ranges.isEmpty) {
    return <Range>[];
  }

  final List<Range> sortedRanges = List<Range>.of(ranges);
  sortedRanges.sort(Range.compareRangesUsingStarts);

  final List<Range> result = <Range>[];
  int currentRangeStart = sortedRanges[0].startLineNumber;
  int currentRangeEnd = sortedRanges[0].endLineNumber;

  for (int i = 1, len = sortedRanges.length; i < len; i++) {
    final Range range = sortedRanges[i];

    if (range.startLineNumber > currentRangeEnd + 1) {
      result.add(Range(currentRangeStart, 1, currentRangeEnd, 1));
      currentRangeStart = range.startLineNumber;
      currentRangeEnd = range.endLineNumber;
    } else if (range.endLineNumber > currentRangeEnd) {
      currentRangeEnd = range.endLineNumber;
    }
  }
  result.add(Range(currentRangeStart, 1, currentRangeEnd, 1));
  return result;
}

/// 1:1: `class ViewLineInfo`.
class ViewLineInfo {
  ViewLineInfo(this.modelLineNumber, this.modelLineWrappedLineIdx);

  bool get isWrappedLineContinuation => modelLineWrappedLineIdx > 0;

  final int modelLineNumber;
  final int modelLineWrappedLineIdx;
}

/// 1:1: `class ViewLineInfoGroupedByModelRange`.
class ViewLineInfoGroupedByModelRange {
  ViewLineInfoGroupedByModelRange(this.modelRange, this.viewLines);
  final Range modelRange;
  final List<ViewLineInfo> viewLines;
}

/// 1:1: `class CoordinatesConverter implements ICoordinatesConverter`.
class CoordinatesConverter implements ICoordinatesConverter {
  CoordinatesConverter(this._lines);
  final ViewModelLinesFromProjectedModel _lines;

  // View -> Model conversion and related methods

  @override
  Position convertViewPositionToModelPosition(Position viewPosition) {
    return _lines.convertViewPositionToModelPosition(
        viewPosition.lineNumber, viewPosition.column);
  }

  @override
  Range convertViewRangeToModelRange(Range viewRange) {
    return _lines.convertViewRangeToModelRange(viewRange);
  }

  @override
  Position validateViewPosition(
      Position viewPosition, Position expectedModelPosition) {
    return _lines.validateViewPosition(
        viewPosition.lineNumber, viewPosition.column, expectedModelPosition);
  }

  @override
  Range validateViewRange(Range viewRange, Range expectedModelRange) {
    return _lines.validateViewRange(viewRange, expectedModelRange);
  }

  // Model -> View conversion and related methods

  @override
  Position convertModelPositionToViewPosition(Position modelPosition,
      {PositionAffinity? affinity,
      bool allowZeroLineNumber = false,
      bool belowHiddenRanges = false}) {
    return _lines.convertModelPositionToViewPosition(
        modelPosition.lineNumber,
        modelPosition.column,
        (affinity as dynamic) as int? ?? PositionAffinity.None,
        allowZeroLineNumber,
        belowHiddenRanges);
  }

  @override
  Range convertModelRangeToViewRange(Range modelRange,
      {PositionAffinity? affinity}) {
    return _lines.convertModelRangeToViewRange(
        modelRange, (affinity as dynamic) as int? ?? PositionAffinity.Left);
  }

  @override
  bool modelPositionIsVisible(Position modelPosition) {
    return _lines.modelPositionIsVisible(
        modelPosition.lineNumber, modelPosition.column);
  }

  @override
  int getModelLineViewLineCount(int modelLineNumber) {
    return _lines.getModelLineViewLineCount(modelLineNumber);
  }

  @override
  int getViewLineNumberOfModelPosition(int modelLineNumber, int modelColumn) {
    return _lines.getViewLineNumberOfModelPosition(modelLineNumber, modelColumn);
  }
}

/// 1:1: `const enum IndentGuideRepeatOption`.
class IndentGuideRepeatOption {
  static const int BlockNone = 0;
  static const int BlockSubsequent = 1;
  static const int BlockAll = 2;
  const IndentGuideRepeatOption._();
}

/// 1:1: `export class ViewModelLinesFromModelAsIs`.
class ViewModelLinesFromModelAsIs implements IViewModelLines {
  ViewModelLinesFromModelAsIs(this.model);

  final dynamic model;

  @override
  void dispose() {}

  @override
  ICoordinatesConverter createCoordinatesConverter() {
    return IdentityCoordinatesConverter(model);
  }

  @override
  List<Range> getHiddenAreas() => <Range>[];

  @override
  bool setHiddenAreas(List<Range> _ranges) => false;

  @override
  bool setTabSize(int _newTabSize) => false;

  @override
  bool setWrappingSettings(
      FontInfo _fontInfo,
      String _wrappingStrategy,
      int _wrappingColumn,
      int _wrappingIndent,
      String _wordBreak,
      bool _useTwoCellFullwidthCharacters) {
    return false;
  }

  @override
  ILineBreaksComputer createLineBreaksComputer(
      [ILineBreaksComputerContext? context]) {
    final List<ModelLineProjectionData?> result = <ModelLineProjectionData?>[];
    return _AsIsLineBreaksComputer(result);
  }

  @override
  void onModelFlushed() {}

  @override
  viewEvents.ViewLinesDeletedEvent? onModelLinesDeleted(
      int? _versionId, int fromLineNumber, int toLineNumber) {
    return viewEvents.ViewLinesDeletedEvent(fromLineNumber, toLineNumber);
  }

  @override
  viewEvents.ViewLinesInsertedEvent? onModelLinesInserted(int? _versionId,
      int fromLineNumber, int toLineNumber,
      List<ModelLineProjectionData?> lineBreaks) {
    return viewEvents.ViewLinesInsertedEvent(fromLineNumber, toLineNumber);
  }

  @override
  ({
    bool lineMappingChanged,
    viewEvents.ViewLinesChangedEvent? viewLinesChangedEvent,
    viewEvents.ViewLinesInsertedEvent? viewLinesInsertedEvent,
    viewEvents.ViewLinesDeletedEvent? viewLinesDeletedEvent
  }) onModelLineChanged(int? _versionId, int lineNumber,
      ModelLineProjectionData? lineBreakData) {
    return (
      lineMappingChanged: false,
      viewLinesChangedEvent: viewEvents.ViewLinesChangedEvent(lineNumber, 1),
      viewLinesInsertedEvent: null,
      viewLinesDeletedEvent: null
    );
  }

  @override
  void acceptVersionId(int _versionId) {}

  @override
  int getViewLineCount() => model.getLineCount() as int;

  @override
  IActiveIndentGuideInfo getActiveIndentGuide(
      int viewLineNumber, int _minLineNumber, int _maxLineNumber) {
    return IActiveIndentGuideInfo(
        startLineNumber: viewLineNumber,
        endLineNumber: viewLineNumber,
        indent: 0);
  }

  @override
  List<List<IndentGuide>> getViewLinesBracketGuides(int startLineNumber,
      int endLineNumber, IPosition? activePosition, BracketGuideOptions options) {
    return List<List<IndentGuide>>.generate(
        endLineNumber - startLineNumber + 1, (_) => <IndentGuide>[]);
  }

  @override
  List<int> getViewLinesIndentGuides(
      int viewStartLineNumber, int viewEndLineNumber) {
    final int viewLineCount = viewEndLineNumber - viewStartLineNumber + 1;
    return List<int>.filled(viewLineCount, 0);
  }

  @override
  String getViewLineContent(int viewLineNumber) =>
      model.getLineContent(viewLineNumber) as String;

  @override
  int getViewLineLength(int viewLineNumber) =>
      model.getLineLength(viewLineNumber) as int;

  @override
  int getViewLineMinColumn(int viewLineNumber) =>
      model.getLineMinColumn(viewLineNumber) as int;

  @override
  int getViewLineMaxColumn(int viewLineNumber) =>
      model.getLineMaxColumn(viewLineNumber) as int;

  @override
  bool getViewLineContinuesWithWrappedLine(int _viewLineNumber) => false;

  @override
  ViewLineData getViewLineData(int viewLineNumber) {
    final tokens = model.tokenization.getLineTokens(viewLineNumber) as dynamic;
    final String lineContent = tokens.getLineContent() as String;
    return ViewLineData(lineContent, false, 1, lineContent.length + 1, 0,
        tokens.inflate(), null);
  }

  @override
  List<ViewLineData?> getViewLinesData(
      int viewStartLineNumber, int viewEndLineNumber, List<bool> needed) {
    final int lineCount = model.getLineCount() as int;
    viewStartLineNumber =
        mathMin(_mathMax(1, viewStartLineNumber), lineCount);
    viewEndLineNumber = mathMin(_mathMax(1, viewEndLineNumber), lineCount);

    final List<ViewLineData?> result = <ViewLineData?>[];
    for (int lineNumber = viewStartLineNumber;
        lineNumber <= viewEndLineNumber;
        lineNumber++) {
      final int idx = lineNumber - viewStartLineNumber;
      result[idx] = needed[idx] ? getViewLineData(lineNumber) : null;
    }

    return result;
  }

  @override
  List<Object?> getDecorationsInRange(
      Range range,
      int ownerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      bool onlyMinimapDecorations,
      bool onlyMarginDecorations) {
    return (model.getDecorationsInRange(range, ownerId, filterOutValidation,
                filterFontDecorations, onlyMinimapDecorations,
                onlyMarginDecorations) as List)
        .cast<Object?>()
        .toList();
  }

  @override
  Position normalizePosition(Position position, int affinity) =>
      model.normalizePosition(position, affinity) as Position;

  @override
  int getLineIndentColumn(int lineNumber) =>
      model.getLineIndentColumn(lineNumber) as int;

  @override
  InjectedText? getInjectedTextAt(Position position) {
    // Identity lines collection does not support injected text.
    return null;
  }
}

int _mathMax(int a, int b) => a > b ? a : b;

class _AsIsLineBreaksComputer implements ILineBreaksComputer {
  _AsIsLineBreaksComputer(this.result);
  final List<ModelLineProjectionData?> result;

  @override
  void addRequest(int lineNumber, ModelLineProjectionData? previousLineBreakData) {
    result.add(null);
  }

  @override
  List<ModelLineProjectionData?> finalize() {
    return result;
  }
}

/// Adaptation: the ported `ILineBreaksComputerContext` is a class, not an
/// object literal.
class LineBreaksComputerContext implements ILineBreaksComputerContext {
  LineBreaksComputerContext(
      this._getLineContent, this._getLineInjectedText);

  final String Function(int lineNumber) _getLineContent;
  final List<LineInjectedText> Function(int lineNumber) _getLineInjectedText;

  @override
  String getLineContent(int lineNumber) => _getLineContent(lineNumber);

  @override
  List<LineInjectedText> getLineInjectedText(int lineNumber) =>
      _getLineInjectedText(lineNumber);
}


