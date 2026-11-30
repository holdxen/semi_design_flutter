// Port of vscode/src/vs/editor/contrib/colorPicker/browser/hoverColorPicker/hoverColorPickerParticipant.ts @bfbf12b (171 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor`, `IThemeService`, `DocumentColorProvider`, hover anchors and
//     DOM carriers are opaque dynamic objects supplied by the host.
//   - `ColorDetector.get`, `createColorHover`, `updateColorPresentations`,
//     `updateEditorModel`, `ColorPickerWidget`, `DisposableStore` and `Dimension`
//     go through the injectable [HoverColorPickerParticipantEnvironment] so the
//     flow can be replayed headlessly.
//   - Erased TS interfaces (`BaseColor`, `IRenderedHoverPart`) become local
//     carriers; `RenderedHoverParts` is reused from the real port.
//   - Registration/lazy init: the source has no top-level registration
//     statements; Dart top-level initializers (the injected environment) are
//     lazy by language semantics.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' show Dimension;
import '../../../../../base/common/async.dart' show AsyncIterableProducer;
import '../../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../../base/common/color.dart' show Color;
import '../../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import '../../../../../nls.dart' as nls;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/languages/default_document_colors_computer.dart'
    show IColorInformation;
import '../../../hover/browser/hover_operation.dart' show HoverStartSource;
import '../../../hover/browser/hover_types.dart'
    show
        HoverAnchor,
        HoverAnchorType,
        IEditorHoverRenderContext,
        IHoverPart,
        IRenderedHoverPart,
        IRenderedHoverParts,
        RenderedHoverParts;
import '../color.dart' show DocumentColorProvider;
import '../../../colorPicker/browser/color_detector.dart' show ColorDetector;
import '../../../colorPicker/browser/color_picker_model.dart' show ColorPickerModel;
import '../../../colorPicker/browser/color_picker_participant_utils.dart'
    show BaseColor, ColorPickerWidgetType;
import '../../../colorPicker/browser/color_picker_participant_utils.dart' as utils;
import '../../../colorPicker/browser/color_picker_widget.dart' show ColorPickerWidget;

/// 1:1: `ColorDetector.get(editor)` seam.
typedef HoverColorPickerGetColorDetector = Object? Function(Object editor);

/// 1:1: `createColorHover(model, colorInfo, provider)` seam.
typedef HoverColorPickerCreateColorHover = Future<BaseColor> Function(
  Object editorModel,
  IColorInformation colorInfo,
  DocumentColorProvider provider,
);

/// 1:1: `updateColorPresentations(editorModel, model, color, range, colorHover)` seam.
typedef HoverColorPickerUpdateColorPresentations = Future<void> Function(
  Object editorModel,
  ColorPickerModel model,
  Color color,
  Range range,
  BaseColor colorHover,
);

/// 1:1: `updateEditorModel(editor, range, model)` seam.
typedef HoverColorPickerUpdateEditorModel = Range Function(
  Object editor,
  Range range,
  ColorPickerModel model,
);

/// 1:1: `new ColorPickerWidget(fragment, model, pixelRatio, themeService, Hover)` seam.
typedef HoverColorPickerCreateWidget = Object Function(
  Object container,
  ColorPickerModel model,
  double pixelRatio,
  Object themeService,
  String type,
);

/// 1:1: `new DisposableStore()` seam.
abstract class HoverColorPickerDisposableStore {
  T add<T extends IDisposable>(T disposable);

  void dispose();
}

/// 1:1: `new Dimension(width, height)` seam.
typedef HoverColorPickerCreateDimension = Object Function(num width, num height);

/// 1:1: `nls.localize(key, message)` seam.
typedef HoverColorPickerLocalize = String Function(String key, String message);

/// 1:1: module environment (host may inject headless fakes).
class HoverColorPickerParticipantEnvironment {
  HoverColorPickerParticipantEnvironment({
    required this.getColorDetector,
    required this.createColorHover,
    required this.updateColorPresentations,
    required this.updateEditorModel,
    required this.createColorPickerWidget,
    required this.createDisposableStore,
    required this.createDimension,
    required this.localize,
  });

  factory HoverColorPickerParticipantEnvironment.defaultEnvironment() =>
      HoverColorPickerParticipantEnvironment(
        getColorDetector: (Object editor) => ColorDetector.get(editor),
        createColorHover: (Object editorModel, IColorInformation colorInfo,
                DocumentColorProvider provider) =>
            utils.createColorHover(editorModel, colorInfo, provider),
        updateColorPresentations: (Object editorModel, ColorPickerModel model,
                Color color, Range range, BaseColor colorHover) =>
            utils.updateColorPresentations(
                editorModel, model, color, range, colorHover),
        updateEditorModel: (Object editor, Range range, ColorPickerModel model) =>
            utils.updateEditorModel(editor, range, model),
        createColorPickerWidget: (Object container, ColorPickerModel model,
                double pixelRatio, Object themeService, String type) =>
            ColorPickerWidget(container, model, pixelRatio,
                themeService as dynamic, type),
        createDisposableStore: () => _RealHoverColorPickerDisposableStore(),
        createDimension: (num width, num height) => Dimension(width, height),
        localize: (String key, String message) => nls.localize(key, message),
      );

  final HoverColorPickerGetColorDetector getColorDetector;
  final HoverColorPickerCreateColorHover createColorHover;
  final HoverColorPickerUpdateColorPresentations updateColorPresentations;
  final HoverColorPickerUpdateEditorModel updateEditorModel;
  final HoverColorPickerCreateWidget createColorPickerWidget;
  final HoverColorPickerDisposableStore Function() createDisposableStore;
  final HoverColorPickerCreateDimension createDimension;
  final HoverColorPickerLocalize localize;
}

class _RealHoverColorPickerDisposableStore
    implements HoverColorPickerDisposableStore {
  final DisposableStore _store = DisposableStore();

  @override
  T add<T extends IDisposable>(T disposable) => _store.add(disposable);

  @override
  void dispose() => _store.dispose();
}

/// 1:1: module environment (mutable seam used by truth replay). Dart top-level
/// initializers are lazy, so this mirrors the TS module-level import bindings.
HoverColorPickerParticipantEnvironment hoverColorPickerParticipantEnvironment =
    HoverColorPickerParticipantEnvironment.defaultEnvironment();

/// 1:1: `export class ColorHover implements IHoverPart, BaseColor`.
class ColorHover extends BaseColor implements IHoverPart {
  ColorHover(
    this.owner,
    Range range,
    ColorPickerModel model,
    DocumentColorProvider provider,
  ) : super(range, model, provider);

  /// 1:1: `public readonly owner`.
  @override
  final Object owner;

  /// 1:1: `public readonly forceShowAtRange = true`.
  @override
  bool? get forceShowAtRange => true;

  @override
  bool? get isBeforeContent => null;

  /// 1:1: `public isValidForHoverAnchor(anchor)`.
  @override
  bool isValidForHoverAnchor(HoverAnchor anchor) =>
      anchor.type == HoverAnchorType.Range &&
      range.startColumn <= anchor.range.startColumn &&
      range.endColumn >= anchor.range.endColumn;

  /// 1:1: `public static fromBaseColor(owner, color)`.
  static ColorHover fromBaseColor(Object owner, BaseColor color) =>
      ColorHover(owner, color.range, color.model, color.provider);
}

/// 1:1: the anonymous rendered-part object created inside `renderHoverParts`.
class _RenderedColorHoverPart implements IRenderedHoverPart<ColorHover> {
  _RenderedColorHoverPart(this.hoverPart, this.hoverElement, this._disposeFn);

  @override
  final ColorHover hoverPart;
  @override
  final Object hoverElement;
  final void Function() _disposeFn;

  @override
  void dispose() => _disposeFn();
}

/// 1:1: `export class HoverColorPickerParticipant`.
class HoverColorPickerParticipant {
  HoverColorPickerParticipant(this._editor, this._themeService);

  /// 1:1: `public readonly hoverOrdinal = 2`.
  final int hoverOrdinal = 2;

  /// 1:1: `private _colorPicker: ColorPickerWidget | undefined`.
  Object? _colorPicker;

  final Object _editor;
  final Object _themeService;

  /// 1:1: `public computeSync(...): ColorHover[]`.
  List<ColorHover> computeSync(
          HoverAnchor anchor, List<Object> lineDecorations, Object source) =>
      <ColorHover>[];

  /// 1:1: `public computeAsync(...)`.
  AsyncIterableProducer<ColorHover> computeAsync(
    HoverAnchor anchor,
    List<Object> lineDecorations,
    Object source,
    CancellationToken token,
  ) =>
      AsyncIterableProducer.fromPromise<ColorHover>(
          _computeAsync(anchor, lineDecorations, source));

  /// 1:1: `private async _computeAsync(...)`.
  Future<List<ColorHover>> _computeAsync(
    HoverAnchor anchor,
    List<Object> lineDecorations,
    Object source,
  ) async {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return <ColorHover>[];
    }
    if (!_isValidRequest(source)) {
      return <ColorHover>[];
    }
    final Object? colorDetector =
        hoverColorPickerParticipantEnvironment.getColorDetector(_editor);
    if (colorDetector == null) {
      return <ColorHover>[];
    }
    for (final Object d in lineDecorations) {
      if (!((colorDetector as dynamic).isColorDecoration(d) as bool)) {
        continue;
      }

      final Object? colorData = (colorDetector as dynamic)
          .getColorData(((d as dynamic).range as Range).getStartPosition());
      if (colorData != null) {
        final dynamic data = colorData;
        final BaseColor baseColor =
            await hoverColorPickerParticipantEnvironment.createColorHover(
          (_editor as dynamic).getModel(),
          data.colorInfo as IColorInformation,
          data.provider as DocumentColorProvider,
        );
        return <ColorHover>[ColorHover.fromBaseColor(this, baseColor)];
      }
    }
    return <ColorHover>[];
  }

  /// 1:1: `private _isValidRequest(source)`.
  bool _isValidRequest(Object source) {
    final Object decoratorActivatedOn =
        (_editor as dynamic).getOption(EditorOption.colorDecoratorsActivatedOn);
    switch (source) {
      case HoverStartSource.Mouse:
        return decoratorActivatedOn == 'hover' ||
            decoratorActivatedOn == 'clickAndHover';
      case HoverStartSource.Click:
        return decoratorActivatedOn == 'click' ||
            decoratorActivatedOn == 'clickAndHover';
      case HoverStartSource.Keyboard:
        return true;
      default:
        return false;
    }
  }

  /// 1:1: `public renderHoverParts(context, hoverParts)`.
  IRenderedHoverParts<ColorHover> renderHoverParts(
    IEditorHoverRenderContext context,
    List<ColorHover> hoverParts,
  ) {
    final Object editor = _editor;
    if (hoverParts.isEmpty || !((editor as dynamic).hasModel() as bool)) {
      return RenderedHoverParts<ColorHover>(
          <IRenderedHoverPart<ColorHover>>[]);
    }
    final num minimumHeight =
        ((editor as dynamic).getOption(EditorOption.lineHeight) as num) + 8;
    context.setMinimumDimensions(
        hoverColorPickerParticipantEnvironment.createDimension(302, minimumHeight));

    final HoverColorPickerDisposableStore disposables =
        hoverColorPickerParticipantEnvironment.createDisposableStore();
    final ColorHover colorHover = hoverParts[0];
    final Object editorModel = (editor as dynamic).getModel();
    final ColorPickerModel model = colorHover.model;
    _colorPicker = disposables.add(
      hoverColorPickerParticipantEnvironment.createColorPickerWidget(
        context.fragment,
        model,
        ((editor as dynamic).getOption(EditorOption.pixelRatio) as num)
            .toDouble(),
        _themeService,
        ColorPickerWidgetType.Hover,
      ) as IDisposable,
    );

    bool editorUpdatedByColorPicker = false;
    Range range = Range(
      colorHover.range.startLineNumber,
      colorHover.range.startColumn,
      colorHover.range.endLineNumber,
      colorHover.range.endColumn,
    );

    disposables.add(model.onColorFlushed((Color color) async {
      await hoverColorPickerParticipantEnvironment.updateColorPresentations(
          editorModel, model, color, range, colorHover);
      editorUpdatedByColorPicker = true;
      range = hoverColorPickerParticipantEnvironment.updateEditorModel(
          editor, range, model);
    }));
    disposables.add(model.onDidChangeColor((Color color) {
      hoverColorPickerParticipantEnvironment.updateColorPresentations(
          editorModel, model, color, range, colorHover);
    }));
    disposables.add((editor as dynamic).onDidChangeModelContent((Object e) {
      if (editorUpdatedByColorPicker) {
        editorUpdatedByColorPicker = false;
      } else {
        context.hide();
        (editor as dynamic).focus();
      }
    }) as IDisposable);

    final IRenderedHoverPart<ColorHover> renderedHoverPart =
        _RenderedColorHoverPart(
      ColorHover.fromBaseColor(this, colorHover),
      (_colorPicker as dynamic).domNode as Object,
      () {
        disposables.dispose();
      },
    );
    return RenderedHoverParts<ColorHover>(
        <IRenderedHoverPart<ColorHover>>[renderedHoverPart]);
  }

  /// 1:1: `public getAccessibleContent(hoverPart)`.
  String getAccessibleContent(ColorHover hoverPart) =>
      hoverColorPickerParticipantEnvironment.localize(
          'hoverAccessibilityColorParticipant', 'There is a color picker here.');

  /// 1:1: `public handleResize()`.
  void handleResize() {
    (_colorPicker as dynamic)?.layout();
  }

  /// 1:1: `public handleContentsChanged()`.
  void handleContentsChanged() {
    (_colorPicker as dynamic)?.layout();
  }

  /// 1:1: `public handleHide()`.
  void handleHide() {
    (_colorPicker as dynamic)?.dispose();
    _colorPicker = null;
  }

  /// 1:1: `public isColorPickerVisible()`.
  bool isColorPickerVisible() => _colorPicker != null;
}
