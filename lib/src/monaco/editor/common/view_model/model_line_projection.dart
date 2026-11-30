// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/viewModel/modelLineProjection.ts
// (438 lines). Translated 1:1. Do not refactor.
// Adaptations: `ISimpleModel` and view-line data are dynamic carriers.
//  * `getViewLineData` pre-sizes its result list (JS arrays grow, Dart lists do
//    not).
// ---------------------------------------------------------------------------

import '../core/position.dart' show Position;
import '../model.dart' show PositionAffinity;
import '../model_line_projection_data.dart'
    show InjectedText, ModelLineProjectionData, OutputPosition;
import '../model/text_model.dart' show getLineTokensWithInjections;
import '../text_model_events.dart' show LineInjectedText;
import '../tokens/line_tokens.dart' show LineTokens;
import '../view_model.dart' show ViewLineData;
import '../viewModel/inline_decorations.dart' as inlineDecorations;

String _spaces(num count) => ' ' * count.toInt();

/// 1:1: `IModelLineProjection`.
abstract class IModelLineProjection {
  bool isVisible();
  IModelLineProjection setVisible(bool isVisible);
  ModelLineProjectionData? getProjectionData();
  int getViewLineCount();
  String getViewLineContent(Object model, int modelLineNumber, int outputLineIndex);
  int getViewLineLength(Object model, int modelLineNumber, int outputLineIndex);
  int getViewLineMinColumn(Object model, int modelLineNumber, int outputLineIndex);
  int getViewLineMaxColumn(Object model, int modelLineNumber, int outputLineIndex);
  bool getViewLineContinuesWithWrappedLine(int outputLineIndex);
  int getModelColumnOfViewPosition(int outputLineIndex, int outputColumn);
  Position getViewPositionOfModelPosition(int deltaLineNumber, int inputColumn,
      [int affinity = PositionAffinity.None]);
  int getViewLineNumberOfModelPosition(int deltaLineNumber, int inputColumn);
  Position normalizePosition(
      int outputLineIndex, Position outputPosition, int affinity);
  InjectedText? getInjectedTextAt(int outputLineIndex, int outputColumn);
  ViewLineData getViewLineData(
      Object model, int modelLineNumber, int outputLineIndex,
      int baseViewLineNumber);
  void getViewLinesData(
      Object model,
      int modelLineNumber,
      int outputLineIdx,
      int lineCount,
      int baseViewLineNumber,
      int globalStartIndex,
      List<bool> needed,
      List<ViewLineData?> result);
}

/// 1:1: `createModelLineProjection`.
IModelLineProjection createModelLineProjection(
        ModelLineProjectionData? lineBreakData, bool isVisible) =>
    lineBreakData == null
        ? (isVisible
            ? IdentityModelLineProjection.INSTANCE
            : HiddenModelLineProjection.INSTANCE)
        : ModelLineProjection(lineBreakData, isVisible);

/// 1:1: `ModelLineProjection`.
class ModelLineProjection implements IModelLineProjection {
  ModelLineProjection(this._projectionData, this._isVisible);

  final ModelLineProjectionData _projectionData;
  bool _isVisible;

  void _assertVisible() {
    if (!_isVisible) throw StateError('Not supported');
  }

  @override
  bool isVisible() => _isVisible;

  @override
  IModelLineProjection setVisible(bool isVisible) {
    _isVisible = isVisible;
    return this;
  }

  @override
  ModelLineProjectionData? getProjectionData() => _projectionData;

  @override
  int getViewLineCount() => _isVisible ? _projectionData.getOutputLineCount() : 0;

  @override
  String getViewLineContent(
      Object model, int modelLineNumber, int outputLineIndex) {
    _assertVisible();
    final int start = outputLineIndex > 0
        ? _projectionData.breakOffsets[outputLineIndex - 1]
        : 0;
    final int end = _projectionData.breakOffsets[outputLineIndex];
    late String r;
    final List<int>? offsets = _projectionData.injectionOffsets;
    if (offsets != null) {
      final List<Map<String, dynamic>> options =
          _projectionData.injectionOptions!;
      final List<LineInjectedText> injectedTexts = <LineInjectedText>[
        for (int i = 0; i < offsets.length; i++)
          LineInjectedText(0, 0, offsets[i] + 1, options[i], 0),
      ];
      final String lineWithInjections = LineInjectedText.applyInjectedText(
          (model as dynamic).getLineContent(modelLineNumber) as String,
          injectedTexts);
      r = lineWithInjections.substring(start, end);
    } else {
      r = (model as dynamic).getValueInRange(<String, Object?>{
        'startLineNumber': modelLineNumber,
        'startColumn': start + 1,
        'endLineNumber': modelLineNumber,
        'endColumn': end + 1,
      }) as String;
    }
    if (outputLineIndex > 0) {
      r = _spaces(_projectionData.wrappedTextIndentLength) + r;
    }
    return r;
  }

  @override
  int getViewLineLength(
      Object model, int modelLineNumber, int outputLineIndex) {
    _assertVisible();
    return _projectionData.getLineLength(outputLineIndex);
  }

  @override
  int getViewLineMinColumn(
      Object model, int modelLineNumber, int outputLineIndex) {
    _assertVisible();
    return _projectionData.getMinOutputOffset(outputLineIndex) + 1;
  }

  @override
  int getViewLineMaxColumn(
      Object model, int modelLineNumber, int outputLineIndex) {
    _assertVisible();
    return _projectionData.getMaxOutputOffset(outputLineIndex) + 1;
  }

  @override
  bool getViewLineContinuesWithWrappedLine(int outputLineIndex) =>
      outputLineIndex + 1 < getViewLineCount();

  @override
  ViewLineData getViewLineData(Object model, int modelLineNumber,
      int outputLineIndex, int baseViewLineNumber) {
    final List<ViewLineData?> arr = List<ViewLineData?>.filled(1, null);
    getViewLinesData(model, modelLineNumber, outputLineIndex, 1,
        baseViewLineNumber, 0, <bool>[true], arr);
    return arr[0]!;
  }

  @override
  void getViewLinesData(
      Object model,
      int modelLineNumber,
      int outputLineIdx,
      int lineCount,
      int baseViewLineNumber,
      int globalStartIndex,
      List<bool> needed,
      List<ViewLineData?> result) {
    _assertVisible();

    final ModelLineProjectionData lineBreakData = _projectionData;

    final List<int>? injectionOffsets = lineBreakData.injectionOffsets;
    final List<Map<String, dynamic>>? injectionOptions =
        lineBreakData.injectionOptions;

    final inlineDecorations.IInjectedTextContext context =
        _InjectedTextContextView(
        injectionOptions,
        injectionOffsets,
        lineBreakData.breakOffsets,
        lineBreakData.wrappedTextIndentLength.toInt(),
        baseViewLineNumber);
    final inlineDecorations.InjectedTextInlineDecorationsComputer computer =
        inlineDecorations.InjectedTextInlineDecorationsComputer(context);
    final List<List<inlineDecorations.InlineDecoration>> lineInlineDecorations =
        computer.getInlineDecorations(modelLineNumber);
    final LineTokens lineTokens =
        (model as dynamic).tokenization.getLineTokens(modelLineNumber)
            as LineTokens;
    final LineTokens lineWithInjections = getLineTokensWithInjections(
        lineTokens, injectionOptions, injectionOffsets);

    for (int outputLineIndex = outputLineIdx;
        outputLineIndex < outputLineIdx + lineCount;
        outputLineIndex++) {
      final int globalIndex = globalStartIndex + outputLineIndex - outputLineIdx;
      if (!needed[globalIndex]) {
        result[globalIndex] = null;
        continue;
      }
      result[globalIndex] = _getViewLineData(
          lineWithInjections,
          outputLineIndex < lineInlineDecorations.length
              ? lineInlineDecorations[outputLineIndex]
              : null,
          outputLineIndex);
    }
  }

  ViewLineData _getViewLineData(LineTokens lineWithInjections,
      List<inlineDecorations.InlineDecoration>? inlineDecorations,
      int outputLineIndex) {
    _assertVisible();
    final ModelLineProjectionData lineBreakData = _projectionData;
    final int deltaStartIndex =
        (outputLineIndex > 0 ? lineBreakData.wrappedTextIndentLength.toInt() : 0);

    final int lineStartOffsetInInputWithInjections = outputLineIndex > 0
        ? lineBreakData.breakOffsets[outputLineIndex - 1].toInt()
        : 0;
    final int lineEndOffsetInInputWithInjections =
        lineBreakData.breakOffsets[outputLineIndex].toInt();
    final tokens = lineWithInjections.sliceAndInflate(
        lineStartOffsetInInputWithInjections,
        lineEndOffsetInInputWithInjections,
        deltaStartIndex);

    String lineContent = tokens.getLineContent();
    if (outputLineIndex > 0) {
      lineContent =
          _spaces(lineBreakData.wrappedTextIndentLength) + lineContent;
    }

    final int minColumn =
        _projectionData.getMinOutputOffset(outputLineIndex) + 1;
    final int maxColumn = lineContent.length + 1;
    final bool continuesWithWrappedLine =
        getViewLineContinuesWithWrappedLine(outputLineIndex);
    final int startVisibleColumn = (outputLineIndex == 0
        ? 0
        : lineBreakData
            .breakOffsetsVisibleColumn[outputLineIndex - 1]
            .toInt());

    return ViewLineData(lineContent, continuesWithWrappedLine, minColumn,
        maxColumn, startVisibleColumn, tokens, inlineDecorations);
  }

  @override
  int getModelColumnOfViewPosition(int outputLineIndex, int outputColumn) {
    _assertVisible();
    return _projectionData.translateToInputOffset(
            outputLineIndex, outputColumn - 1) +
        1;
  }

  @override
  Position getViewPositionOfModelPosition(int deltaLineNumber, int inputColumn,
      [int affinity = PositionAffinity.None]) {
    _assertVisible();
    final OutputPosition r = _projectionData.translateToOutputPosition(
        inputColumn - 1, affinity);
    return r.toPosition(deltaLineNumber);
  }

  @override
  int getViewLineNumberOfModelPosition(int deltaLineNumber, int inputColumn) {
    _assertVisible();
    final OutputPosition r =
        _projectionData.translateToOutputPosition(inputColumn - 1);
    return deltaLineNumber + r.outputLineIndex;
  }

  @override
  Position normalizePosition(
      int outputLineIndex, Position outputPosition, int affinity) {
    final int baseViewLineNumber = outputPosition.lineNumber - outputLineIndex;
    final OutputPosition r = _projectionData.normalizeOutputPosition(
        outputLineIndex, outputPosition.column - 1, affinity);
    return r.toPosition(baseViewLineNumber);
  }

  @override
  InjectedText? getInjectedTextAt(int outputLineIndex, int outputColumn) =>
      _projectionData.getInjectedText(outputLineIndex, outputColumn - 1);
}

/// 1:1: `IdentityModelLineProjection`.
class IdentityModelLineProjection implements IModelLineProjection {
  static final IdentityModelLineProjection INSTANCE =
      IdentityModelLineProjection._();
  IdentityModelLineProjection._();

  @override
  bool isVisible() => true;
  @override
  IModelLineProjection setVisible(bool isVisible) => isVisible
      ? this
      : HiddenModelLineProjection.INSTANCE;
  @override
  ModelLineProjectionData? getProjectionData() => null;
  @override
  int getViewLineCount() => 1;
  @override
  String getViewLineContent(Object model, int modelLineNumber, int i) =>
      (model as dynamic).getLineContent(modelLineNumber) as String;
  @override
  int getViewLineLength(Object model, int modelLineNumber, int i) =>
      (model as dynamic).getLineLength(modelLineNumber) as int;
  @override
  int getViewLineMinColumn(Object model, int modelLineNumber, int i) =>
      (model as dynamic).getLineMinColumn(modelLineNumber) as int;
  @override
  int getViewLineMaxColumn(Object model, int modelLineNumber, int i) =>
      (model as dynamic).getLineMaxColumn(modelLineNumber) as int;
  @override
  bool getViewLineContinuesWithWrappedLine(int i) => false;
  @override
  ViewLineData getViewLineData(Object model, int modelLineNumber,
      int outputLineIndex, int baseViewLineNumber) {
    final LineTokens lineTokens =
        (model as dynamic).tokenization.getLineTokens(modelLineNumber)
            as LineTokens;
    final String lineContent = lineTokens.getLineContent();
    return ViewLineData(lineContent, false, 1, lineContent.length + 1, 0,
        lineTokens.inflate(), null);
  }

  @override
  void getViewLinesData(
      Object model,
      int modelLineNumber,
      int fromOutputLineIndex,
      int toOutputLineIndex,
      int baseViewLineNumber,
      int globalStartIndex,
      List<bool> needed,
      List<ViewLineData?> result) {
    if (!needed[globalStartIndex]) {
      result[globalStartIndex] = null;
      return;
    }
    result[globalStartIndex] =
        getViewLineData(model, modelLineNumber, 0, baseViewLineNumber);
  }

  @override
  int getModelColumnOfViewPosition(int i, int outputColumn) => outputColumn;
  @override
  Position getViewPositionOfModelPosition(int delta, int inputColumn,
          [int affinity = PositionAffinity.None]) =>
      Position(delta, inputColumn);
  @override
  int getViewLineNumberOfModelPosition(int delta, int inputColumn) => delta;
  @override
  Position normalizePosition(int i, Position p, int affinity) => p;
  @override
  InjectedText? getInjectedTextAt(int i, int column) => null;
}

/// Adaptation: `IInjectedTextInlineDecorationsComputerContext` over the
/// structurally-carried projection data.
class _InjectedTextContextView implements inlineDecorations.IInjectedTextContext {
  _InjectedTextContextView(this._injectionOptions, this._injectionOffsets,
      this._breakOffsets, this._wrappedTextIndentLength,
      this._baseViewLineNumber);

  final List<Map<String, dynamic>>? _injectionOptions;
  final List<int>? _injectionOffsets;
  final List<int> _breakOffsets;
  final int _wrappedTextIndentLength;
  final int _baseViewLineNumber;

  @override
  List<inlineDecorations.InjectedTextOptions>? getInjectionOptions(
      int modelLineNumber) {
    final List<Map<String, dynamic>>? options = _injectionOptions;
    if (options == null) return null;
    return options
        .map<inlineDecorations.InjectedTextOptions>(
            (Map<String, dynamic> m) => _MappedInjectedTextOptions(m))
        .toList();
  }

  @override
  List<int>? getInjectionOffsets(int modelLineNumber) => _injectionOffsets;

  @override
  List<int> getBreakOffsets(int modelLineNumber) => _breakOffsets;

  @override
  int getWrappedTextIndentLength(int modelLineNumber) =>
      _wrappedTextIndentLength;

  @override
  int getBaseViewLineNumber(int modelLineNumber) => _baseViewLineNumber;
}

class _MappedInjectedTextOptions
    implements inlineDecorations.InjectedTextOptions {
  _MappedInjectedTextOptions(this._map);
  final Map<String, dynamic> _map;

  @override
  String get content => _map['content'] as String? ?? '';

  @override
  num? get widthInEm => _map['widthInEm'] as num?;

  @override
  String? get inlineClassName => _map['inlineClassName'] as String?;

  @override
  bool? get inlineClassNameAffectsLetterSpacing =>
      _map['inlineClassNameAffectsLetterSpacing'] as bool?;
}

/// 1:1: `HiddenModelLineProjection`.
class HiddenModelLineProjection implements IModelLineProjection {
  static final HiddenModelLineProjection INSTANCE =
      HiddenModelLineProjection._();
  HiddenModelLineProjection._();

  @override
  bool isVisible() => false;
  @override
  IModelLineProjection setVisible(bool isVisible) => isVisible
      ? IdentityModelLineProjection.INSTANCE
      : this;
  @override
  ModelLineProjectionData? getProjectionData() => null;
  @override
  int getViewLineCount() => 0;
  @override
  String getViewLineContent(Object model, int n, int i) =>
      throw StateError('Not supported');
  @override
  int getViewLineLength(Object model, int n, int i) =>
      throw StateError('Not supported');
  @override
  int getViewLineMinColumn(Object model, int n, int i) =>
      throw StateError('Not supported');
  @override
  int getViewLineMaxColumn(Object model, int n, int i) =>
      throw StateError('Not supported');
  @override
  ViewLineData getViewLineData(Object model, int modelLineNumber,
          int outputLineIndex, int baseViewLineNumber) =>
      throw StateError('Not supported');
  @override
  void getViewLinesData(
          Object model,
          int modelLineNumber,
          int fromOutputLineIndex,
          int toOutputLineIndex,
          int baseViewLineNumber,
          int globalStartIndex,
          List<bool> needed,
          List<ViewLineData?> result) =>
      throw StateError('Not supported');
  @override
  bool getViewLineContinuesWithWrappedLine(int i) =>
      throw StateError('Not supported');
  @override
  int getModelColumnOfViewPosition(int i, int c) =>
      throw StateError('Not supported');
  @override
  Position getViewPositionOfModelPosition(int d, int c,
          [int affinity = PositionAffinity.None]) =>
      throw StateError('Not supported');
  @override
  int getViewLineNumberOfModelPosition(int d, int c) =>
      throw StateError('Not supported');
  @override
  Position normalizePosition(int i, Position p, int a) =>
      throw StateError('Not supported');
  @override
  InjectedText? getInjectedTextAt(int i, int c) =>
      throw StateError('Not supported');
}
