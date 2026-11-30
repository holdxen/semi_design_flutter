// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/browser/colorPickerParticipantUtils.ts
// (76 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `const enum` -> class with static const String; erased TS
// interfaces -> local carriers; `IActiveCodeEditor`/`ITextModel` are read via
// `as dynamic`; `CancellationToken.None` -> `CancellationToken.none`.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/color.dart' show Color, RGBA;
import '../../../common/core/edit_operation.dart' show ISingleEditOperation;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/languages/default_document_colors_computer.dart'
    show IColor, IColorInformation;
import '../../../common/model.dart' show TrackedRangeStickiness;
import './color.dart' show DocumentColorProvider, getColorPresentations;
import '../../colorPicker/browser/color_picker_model.dart' show ColorPickerModel, IColorPresentation;

/// 1:1: `export const enum ColorPickerWidgetType` (const enum -> static const).
class ColorPickerWidgetType {
  const ColorPickerWidgetType._();
  static const String Hover = 'hover';
  static const String Standalone = 'standalone';
}

/// 1:1: `export interface BaseColor` (erased carrier).
class BaseColor {
  BaseColor(this.range, this.model, this.provider);

  final Range range;
  final ColorPickerModel model;
  final DocumentColorProvider provider;
}

/// 1:1: `export async function createColorHover`.
Future<BaseColor> createColorHover(
  Object editorModel,
  IColorInformation colorInfo,
  DocumentColorProvider provider,
) async {
  final String originalText =
      (editorModel as dynamic).getValueInRange(colorInfo.range) as String;
  final num red = colorInfo.color.red;
  final num green = colorInfo.color.green;
  final num blue = colorInfo.color.blue;
  final num alpha = colorInfo.color.alpha;
  final RGBA rgba = RGBA(
    (red * 255).round(),
    (green * 255).round(),
    (blue * 255).round(),
    alpha,
  );
  final Color color = Color(rgba);

  final List<IColorPresentation>? colorPresentations = await getColorPresentations(
    editorModel,
    colorInfo,
    provider,
    CancellationToken.none,
  );
  final ColorPickerModel model = ColorPickerModel(color, <IColorPresentation>[], 0);
  model.colorPresentations = colorPresentations ?? <IColorPresentation>[];
  model.guessColorPresentation(color, originalText);

  return BaseColor(Range.lift(colorInfo.range)!, model, provider);
}

/// 1:1: `ITextModel._setTrackedRange`/`_getTrackedRange`. Dart private names
/// are library-scoped, so the TS private methods are exposed through this
/// public carrier instead.
abstract class IColorPickerTrackedRangeModel {
  Object setTrackedRange(Object? id, IRange range, int stickiness);
  IRange? getTrackedRange(Object id);
}

/// 1:1: `export function updateEditorModel`.
Range updateEditorModel(
  Object editor,
  Range range,
  ColorPickerModel model, [
  List<IRange>? insertionRanges,
]) {
  final List<ISingleEditOperation> textEdits = <ISingleEditOperation>[];
  final ISingleEditOperation edit = model.presentation.textEdit ??
      ISingleEditOperation(range, model.presentation.label,
          forceMoveMarkers: false);

  if (model.presentation.additionalTextEdits != null) {
    textEdits.addAll(model.presentation.additionalTextEdits!);
  }
  final Range replaceRange = Range.lift(edit.range)!;
  final IColorPickerTrackedRangeModel editorModel =
      (editor as dynamic).getModel() as IColorPickerTrackedRangeModel;
  final Object trackedRange = editorModel.setTrackedRange(
      null, replaceRange, TrackedRangeStickiness.GrowsOnlyWhenTypingAfter);
  if (insertionRanges != null) {
    textEdits.addAll(insertionRanges.map((IRange insertionRange) =>
        ISingleEditOperation(insertionRange, edit.text,
            forceMoveMarkers: false)));
  } else {
    textEdits.add(edit);
  }
  (editor as dynamic).executeEdits('colorpicker', textEdits);
  (editor as dynamic).pushUndoStop();
  return Range.lift(editorModel.getTrackedRange(trackedRange)) ?? replaceRange;
}

/// 1:1: `export async function updateColorPresentations`.
Future<void> updateColorPresentations(
  Object editorModel,
  ColorPickerModel colorPickerModel,
  Color color,
  Range range,
  BaseColor colorHover,
) async {
  final List<IColorPresentation>? colorPresentations =
      await getColorPresentations(
    editorModel,
    IColorInformation(
      range,
      IColor(
        color.rgba.r / 255,
        color.rgba.g / 255,
        color.rgba.b / 255,
        color.rgba.a,
      ),
    ),
    colorHover.provider,
    CancellationToken.none,
  );
  colorPickerModel.colorPresentations =
      colorPresentations ?? <IColorPresentation>[];
}
