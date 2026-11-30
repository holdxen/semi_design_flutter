// P2: build a real `ViewModel` for the component layer.
//
// The spike (`test/flutter_view_spike_test.dart`) proved this works headlessly:
// `EditorConfiguration` accepts a null container and falls back to the ported
// `mainWindow`, so no browser is involved. This file turns that spike wiring
// into production code so the component layer can read engine-computed
// geometry instead of monospace math.

import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/config/editor_configuration.dart'
    show
        EditorConfiguration,
        EditorOptionsByName,
        IEditorConstructionOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import 'package:semi_design_flutter/src/monaco/editor/common/model_line_projection_data.dart'
    show
        ILineBreaksComputer,
        ILineBreaksComputerContext,
        ILineBreaksComputerFactory,
        ModelLineProjectionData;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/monospace_line_breaks_computer.dart'
    show MonospaceLineBreaksComputerFactory;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_model_impl.dart'
    show ViewModel;
import 'package:semi_design_flutter/src/monaco/platform/accessibility/test/common/test_accessibility_service.dart'
    show TestAccessibilityService;
import 'package:semi_design_flutter/src/monaco/platform/actions/common/actions.dart'
    show MenuId;
import 'package:semi_design_flutter/src/monaco/platform/theme/common/theme_service.dart'
    show IThemeServiceType;
import 'package:semi_design_flutter/src/monaco/platform/theme/test/common/test_theme_service.dart'
    show TestThemeService;
import 'cursor_target.dart' show EditorCursorTarget, RealCursorTarget;
import 'render_target.dart' show EditorRenderTarget, RealRenderTarget;
import 'view_model_target.dart' show RealViewModelTarget;

/// Owns the `ViewModel` plus everything it needs to exist.
///
/// The engine's `ViewModel` is a `Disposable` that also holds the model, so this
/// object is the single disposal point for a P2-enabled editor.
class EngineViewModelHost {
  EngineViewModelHost._(this.configuration, this.viewModel, this.target,
      this.cursors, this.renderer);

  /// Builds a view model over [model].
  ///
  /// [measure] supplies the font metrics the wrapping computer needs; the
  /// component layer already computes them from its `TextStyle`.
  ///
  /// Throws [StateError] if the model has already been disposed.
  factory EngineViewModelHost.create({
    required TextModel model,
    required FontInfo fontInfo,
    required ILanguageConfigurationServiceForRegistry
        languageConfigurationService,
    IThemeServiceType? themeService,
    int tabSize = 4,
    String wordBreak = 'normal',
    bool wrapOnEscapedLineFeeds = false,
    bool useTwoCellFullwidthCharacters = false,
  }) {
    final IEditorConstructionOptions carrier = IEditorConstructionOptions();
    final Map<String, Object?> options = <String, Object?>{
      'fontFamily': fontInfo.fontFamily,
      'fontWeight': fontInfo.fontWeight,
      'fontSize': fontInfo.fontSize,
      'fontLigatures': fontInfo.fontFeatureSettings,
      'fontVariations': fontInfo.fontVariationSettings,
      'lineHeight': fontInfo.lineHeight,
      'letterSpacing': fontInfo.letterSpacing,
      'tabSize': tabSize,
      'wordBreak': wordBreak,
    };
    for (final MapEntry<String, Object?> entry in options.entries) {
      carrier.write(entry.key, entry.value);
    }

    // `container: null` is what the spike used: `getWindow(null)` resolves to
    // the ported `mainWindow`, so no DOM is touched during construction.
    final EditorConfiguration configuration = EditorConfiguration(
      false,
      MenuId.EditorContext,
      carrier,
      null,
      TestAccessibilityService(),
    );

    final MonospaceLineBreaksComputerFactory monospace =
        MonospaceLineBreaksComputerFactory.create(configuration.options);
    final _NoWrapLineBreaksFactory dom = _NoWrapLineBreaksFactory();

    final ViewModel viewModel = ViewModel(
      0,
      configuration,
      model,
      dom,
      monospace,
      (void Function() callback) {
        callback();
        return _Noop();
      },
      languageConfigurationService,
      themeService ?? TestThemeService(),
      _VisibleLinesSink(),
      null,
    );

    final RealViewModelTarget target = RealViewModelTarget(viewModel);
    return EngineViewModelHost._(
      configuration,
      viewModel,
      target,
      RealCursorTarget(viewModel.cursorController),
      RealRenderTarget(
          viewModel, (int v) => target.convertViewPositionToModelPosition(v, 1).lineNumber),
    );
  }

  final EditorConfiguration configuration;
  final ViewModel viewModel;

  /// The narrow seam the component layer talks to.
  final RealViewModelTarget target;

  /// The cursor collection, for P1's multi-cursor adoption.
  final EditorCursorTarget cursors;

  /// The render bridge the Flutter painter draws from (P3).
  final EditorRenderTarget renderer;

  void dispose() {
    viewModel.dispose();
    configuration.dispose();
  }
}

/// The `IAttachedView` the view model pushes visible-line ranges into.
class _VisibleLinesSink {
  List<IRange> visibleLines = const <IRange>[];
  bool stabilized = false;

  /// 1:1: `IAttachedView.setVisibleLines`.
  void setVisibleLines(List<IRange> ranges, bool stabilized) {
    visibleLines = ranges;
    this.stabilized = stabilized;
  }
}

/// A DOM line-breaks factory with no soft wrapping.
///
/// The component layer paints monospace text and asks the view model for
/// geometry; when word wrap is off, the DOM factory contributes nothing, which
/// is exactly the browser behaviour without a DOM measuring pass.
class _NoWrapLineBreaksFactory implements ILineBreaksComputerFactory {
  @override
  ILineBreaksComputer createLineBreaksComputer(
    ILineBreaksComputerContext context,
    FontInfo fontInfo,
    int tabSize,
    int wrappingColumn,
    int wrappingIndent,
    String wordBreak,
    bool wrapOnEscapedLineFeeds,
    bool useTwoCellFullwidthCharacters,
  ) =>
      _NoWrapLineBreaksComputer();
}

class _NoWrapLineBreaksComputer implements ILineBreaksComputer {
  final List<int> _requests = <int>[];

  @override
  void addRequest(
      int lineNumber, ModelLineProjectionData? previousLineBreakData) {
    _requests.add(lineNumber);
  }

  @override
  List<ModelLineProjectionData?> finalize() =>
      List<ModelLineProjectionData?>.filled(_requests.length, null);
}

class _Noop implements IDisposable {
  @override
  void dispose() {}
}
