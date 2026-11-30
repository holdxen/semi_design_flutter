// Port of vscode/src/vs/editor/contrib/colorPicker/browser/standaloneColorPicker/standaloneColorPickerParticipant.ts @bfbf12b (139 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor`, `IActiveCodeEditor`, `IThemeService`,
//     `DocumentColorProvider`, `LanguageFeatureRegistry` and DOM carriers are
//     opaque dynamic objects supplied by the host.
//   - `ColorDetector.get`, `getColors`, `createColorHover`,
//     `updateColorPresentations`, `updateEditorModel`, `ColorPickerWidget` and
//     `Dimension` go through the injectable
//     [StandaloneColorPickerParticipantEnvironment] so the flow can be replayed
//     headlessly.
//   - Erased TS interfaces (`BaseColor`, `IColorInformation`) become local
//     carriers; `Disposable._register` is the real port's `register`.
//   - Registration/lazy init: the source has no top-level registration
//     statements; Dart top-level initializers (the injected environment) are
//     lazy by language semantics.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' show Dimension;
import '../../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../../base/common/color.dart' show Color;
import '../../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/range.dart' show IRange, Range;
import '../../../../common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
import '../../../../common/languages/default_document_colors_computer.dart'
    show IColorInformation;
import '../../../hover/browser/hover_types.dart'
    show IEditorHoverRenderContext;
import '../color.dart' show DocumentColorProvider, IColorData;
import '../color.dart' as color show getColors;
import '../../../colorPicker/browser/color_detector.dart' show ColorDetector;
import '../../../colorPicker/browser/color_picker_model.dart' show ColorPickerModel;
import '../../../colorPicker/browser/color_picker_participant_utils.dart'
    show BaseColor, ColorPickerWidgetType;
import '../../../colorPicker/browser/color_picker_participant_utils.dart' as utils;
import '../../../colorPicker/browser/color_picker_widget.dart' show ColorPickerWidget;

/// 1:1: `ColorDetector.get(editor)` seam.
typedef StandaloneColorPickerGetColorDetector = Object? Function(Object editor);

/// 1:1: `getColors(colorProviderRegistry, model, CancellationToken.None)` seam.
typedef StandaloneColorPickerGetColors = Future<List<IColorData>> Function(
  Object colorProviderRegistry,
  Object model,
  CancellationToken token,
);

/// 1:1: `createColorHover(model, colorInfo, provider)` seam.
typedef StandaloneColorPickerCreateColorHover = Future<BaseColor> Function(
  Object editorModel,
  IColorInformation colorInfo,
  DocumentColorProvider provider,
);

/// 1:1: `updateColorPresentations(editorModel, model, color, range, colorHover)` seam.
typedef StandaloneColorPickerUpdateColorPresentations = Future<void> Function(
  Object editorModel,
  ColorPickerModel model,
  Color color,
  Range range,
  BaseColor colorHover,
);

/// 1:1: `updateEditorModel(editor, range, model, insertionRanges)` seam.
typedef StandaloneColorPickerUpdateEditorModel = Range Function(
  Object editor,
  Range range,
  ColorPickerModel model,
  List<IRange>? insertionRanges,
);

/// 1:1: `new ColorPickerWidget(fragment, model, pixelRatio, themeService, Standalone)` seam.
typedef StandaloneColorPickerCreateWidget = Object Function(
  Object container,
  ColorPickerModel model,
  double pixelRatio,
  Object themeService,
  String type,
);

/// 1:1: `new Dimension(width, height)` seam.
typedef StandaloneColorPickerCreateDimension = Object Function(
  num width,
  num height,
);

/// 1:1: module environment (host may inject headless fakes).
class StandaloneColorPickerParticipantEnvironment {
  StandaloneColorPickerParticipantEnvironment({
    required this.getColorDetector,
    required this.getColors,
    required this.createColorHover,
    required this.updateColorPresentations,
    required this.updateEditorModel,
    required this.createColorPickerWidget,
    required this.createDimension,
  });

  factory StandaloneColorPickerParticipantEnvironment.defaultEnvironment() =>
      StandaloneColorPickerParticipantEnvironment(
        getColorDetector: (Object editor) => ColorDetector.get(editor),
        getColors: (Object colorProviderRegistry, Object model,
                CancellationToken token) =>
            color.getColors(
                colorProviderRegistry
                    as LanguageFeatureRegistry<DocumentColorProvider>,
                model,
                token),
        createColorHover: (Object editorModel, IColorInformation colorInfo,
                DocumentColorProvider provider) =>
            utils.createColorHover(editorModel, colorInfo, provider),
        updateColorPresentations: (Object editorModel, ColorPickerModel model,
                Color color, Range range, BaseColor colorHover) =>
            utils.updateColorPresentations(
                editorModel, model, color, range, colorHover),
        updateEditorModel: (Object editor, Range range, ColorPickerModel model,
                List<IRange>? insertionRanges) =>
            utils.updateEditorModel(
                editor, range, model, insertionRanges),
        createColorPickerWidget: (Object container, ColorPickerModel model,
                double pixelRatio, Object themeService, String type) =>
            ColorPickerWidget(container, model, pixelRatio,
                themeService as dynamic, type),
        createDimension: (num width, num height) => Dimension(width, height),
      );

  final StandaloneColorPickerGetColorDetector getColorDetector;
  final StandaloneColorPickerGetColors getColors;
  final StandaloneColorPickerCreateColorHover createColorHover;
  final StandaloneColorPickerUpdateColorPresentations
      updateColorPresentations;
  final StandaloneColorPickerUpdateEditorModel updateEditorModel;
  final StandaloneColorPickerCreateWidget createColorPickerWidget;
  final StandaloneColorPickerCreateDimension createDimension;
}

/// 1:1: module environment (mutable seam used by truth replay). Dart top-level
/// initializers are lazy, so this mirrors the TS module-level import bindings.
StandaloneColorPickerParticipantEnvironment
    standaloneColorPickerParticipantEnvironment =
        StandaloneColorPickerParticipantEnvironment.defaultEnvironment();

/// 1:1: `export class StandaloneColorPickerHover implements BaseColor`.
class StandaloneColorPickerHover implements BaseColor {
  StandaloneColorPickerHover(
    this.owner,
    this.range,
    this.model,
    this.provider,
  );

  /// 1:1: `public readonly owner`.
  final Object owner;

  /// 1:1: `public readonly range`.
  @override
  final Range range;

  /// 1:1: `public readonly model`.
  @override
  final ColorPickerModel model;

  /// 1:1: `public readonly provider`.
  @override
  final DocumentColorProvider provider;

  /// 1:1: `public static fromBaseColor(owner, color)`.
  static StandaloneColorPickerHover fromBaseColor(
          Object owner, BaseColor color) =>
      StandaloneColorPickerHover(owner, color.range, color.model, color.provider);
}

/// 1:1: `export class StandaloneColorPickerRenderedParts extends Disposable`.
class StandaloneColorPickerRenderedParts extends Disposable {
  StandaloneColorPickerRenderedParts(
    this._editor,
    IEditorHoverRenderContext context,
    StandaloneColorPickerHover colorHover,
    this._themeService,
  ) {
    final Object editorModel = (_editor as dynamic).getModel();
    final ColorPickerModel colorPickerModel = colorHover.model;

    color = colorHover.model.color;
    colorPicker = register(
      standaloneColorPickerParticipantEnvironment.createColorPickerWidget(
        context.fragment,
        colorPickerModel,
        ((_editor as dynamic).getOption(EditorOption.pixelRatio) as num)
            .toDouble(),
        _themeService,
        ColorPickerWidgetType.Standalone,
      ) as IDisposable,
    );

    register(colorPickerModel.onColorFlushed((Color color) {
      this.color = color;
    }));
    register(colorPickerModel.onDidChangeColor((Color color) {
      standaloneColorPickerParticipantEnvironment.updateColorPresentations(
          editorModel, colorPickerModel, color, colorHover.range, colorHover);
    }));
    bool editorUpdatedByColorPicker = false;
    register((_editor as dynamic).onDidChangeModelContent((Object e) {
      if (editorUpdatedByColorPicker) {
        editorUpdatedByColorPicker = false;
      } else {
        context.hide();
        (_editor as dynamic).focus();
      }
    }) as IDisposable);

    standaloneColorPickerParticipantEnvironment.updateColorPresentations(
        editorModel, colorPickerModel, color, colorHover.range, colorHover);
  }

  /// 1:1: `public color: Color`.
  late Color color;

  /// 1:1: `public colorPicker: ColorPickerWidget`.
  late Object colorPicker;

  final Object _editor;
  final Object _themeService;
}

/// 1:1: `export class StandaloneColorPickerParticipant`.
class StandaloneColorPickerParticipant {
  StandaloneColorPickerParticipant(this._editor, this._themeService);

  /// 1:1: `public readonly hoverOrdinal = 2`.
  final int hoverOrdinal = 2;

  /// 1:1: `private _renderedParts: StandaloneColorPickerRenderedParts | undefined`.
  StandaloneColorPickerRenderedParts? _renderedParts;

  final Object _editor;
  final Object _themeService;

  /// 1:1: `public async createColorHover(defaultColorInfo, defaultColorProvider, colorProviderRegistry)`.
  Future<Map<String, Object?>?> createColorHover(
    IColorInformation defaultColorInfo,
    DocumentColorProvider defaultColorProvider,
    Object colorProviderRegistry,
  ) async {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return null;
    }
    final Object? colorDetector =
        standaloneColorPickerParticipantEnvironment.getColorDetector(_editor);
    if (colorDetector == null) {
      return null;
    }
    final Object editorModel = (_editor as dynamic).getModel();
    final List<IColorData> colors =
        await standaloneColorPickerParticipantEnvironment.getColors(
            colorProviderRegistry, editorModel, CancellationToken.none);
    IColorInformation? foundColorInfo;
    DocumentColorProvider? foundColorProvider;
    for (final IColorData colorData in colors) {
      final IColorInformation colorInfo = colorData.colorInfo;
      if (Range.containsRangeStatic(
          colorInfo.range as Range, defaultColorInfo.range as Range)) {
        foundColorInfo = colorInfo;
        foundColorProvider = colorData.provider;
      }
    }
    final IColorInformation colorInfo = foundColorInfo ?? defaultColorInfo;
    final DocumentColorProvider colorProvider =
        foundColorProvider ?? defaultColorProvider;
    final bool foundInEditor = foundColorInfo != null;
    final BaseColor baseColor =
        await standaloneColorPickerParticipantEnvironment.createColorHover(
            editorModel, colorInfo, colorProvider);
    final StandaloneColorPickerHover colorHover =
        StandaloneColorPickerHover.fromBaseColor(this, baseColor);
    return <String, Object?>{
      'colorHover': colorHover,
      'foundInEditor': foundInEditor,
    };
  }

  /// 1:1: `public async updateEditorModel(colorHoverData, insertionRanges?)`.
  Future<void> updateEditorModel(
    StandaloneColorPickerHover colorHoverData, [
    List<IRange>? insertionRanges,
  ]) async {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return;
    }
    final ColorPickerModel colorPickerModel = colorHoverData.model;
    Range range = Range(
      colorHoverData.range.startLineNumber,
      colorHoverData.range.startColumn,
      colorHoverData.range.endLineNumber,
      colorHoverData.range.endColumn,
    );
    final Color? color = _color;
    if (color != null) {
      await standaloneColorPickerParticipantEnvironment
          .updateColorPresentations((_editor as dynamic).getModel(),
              colorPickerModel, color, range, colorHoverData);
      range = standaloneColorPickerParticipantEnvironment.updateEditorModel(
          _editor, range, colorPickerModel, insertionRanges);
    }
  }

  /// 1:1: `public renderHoverParts(context, hoverParts)`.
  StandaloneColorPickerRenderedParts? renderHoverParts(
    IEditorHoverRenderContext context,
    List<StandaloneColorPickerHover> hoverParts,
  ) {
    if (hoverParts.isEmpty || !((_editor as dynamic).hasModel() as bool)) {
      return null;
    }
    _setMinimumDimensions(context);
    _renderedParts = StandaloneColorPickerRenderedParts(
        _editor, context, hoverParts[0], _themeService);
    return _renderedParts;
  }

  /// 1:1: `private _setMinimumDimensions(context)`.
  void _setMinimumDimensions(IEditorHoverRenderContext context) {
    final num minimumHeight =
        ((_editor as dynamic).getOption(EditorOption.lineHeight) as num) + 8;
    context.setMinimumDimensions(
        standaloneColorPickerParticipantEnvironment.createDimension(
            302, minimumHeight));
  }

  /// 1:1: `private get _color(): Color | undefined`.
  Color? get _color => _renderedParts?.color;
}
