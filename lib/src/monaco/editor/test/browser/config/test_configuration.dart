// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/config/testConfiguration.ts
// (53 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../platform/accessibility/common/accessibility.dart'
    show AccessibilitySupport;
import '../../../../platform/accessibility/test/common/test_accessibility_service.dart'
    show TestAccessibilityService;
import '../../../../platform/actions/common/actions.dart' show MenuId;
import '../../../browser/config/editor_configuration.dart'
    show EditorConfiguration, IEditorConstructionOptions, IEnvConfiguration;
import '../../../common/config/editor_options.dart'
    show EditorFontLigatures, EditorFontVariations;
import '../../../common/config/font_info.dart' show BareFontInfo, FontInfo, FontInfoOptions;

/// Test-only construction options carrier (`TestCodeEditorCreationOptions` is
// not ported yet; the env fields are the ones read by this class).
class TestCodeEditorCreationOptions extends IEditorConstructionOptions {
  TestCodeEditorCreationOptions([this.envConfig]);

  final TestEnvConfiguration? envConfig;
}

/// 1:1: `envConfig` shape used by the upstream tests.
class TestEnvConfiguration {
  TestEnvConfiguration({
    this.extraEditorClassName,
    this.outerWidth,
    this.outerHeight,
    this.emptySelectionClipboard,
    this.pixelRatio,
    this.accessibilitySupport,
  });

  final String? extraEditorClassName;
  final num? outerWidth;
  final num? outerHeight;
  final bool? emptySelectionClipboard;
  final num? pixelRatio;
  final int? accessibilitySupport;
}

/// 1:1: `export class TestConfiguration extends EditorConfiguration`.
class TestConfiguration extends EditorConfiguration {
  TestConfiguration(TestCodeEditorCreationOptions opts)
      : _opts = opts,
        super(false, MenuId.EditorContext, opts, null, TestAccessibilityService());

  final TestCodeEditorCreationOptions _opts;

  @override
  IEnvConfiguration readEnvConfiguration() {
    final TestEnvConfiguration? envConfig = _opts.envConfig;
    return IEnvConfiguration(
      extraEditorClassName: envConfig?.extraEditorClassName ?? '',
      outerWidth: envConfig?.outerWidth ?? 100,
      outerHeight: envConfig?.outerHeight ?? 100,
      emptySelectionClipboard: envConfig?.emptySelectionClipboard ?? true,
      pixelRatio: envConfig?.pixelRatio ?? 1,
      accessibilitySupport:
          envConfig?.accessibilitySupport ?? AccessibilitySupport.Unknown,
      editContextSupported: true,
    );
  }

  @override
  FontInfo readFontInfo(BareFontInfo styling) => FontInfo(
        FontInfoOptions(
          pixelRatio: 1,
          fontFamily: 'mockFont',
          fontWeight: 'normal',
          fontSize: 14,
          fontFeatureSettings: EditorFontLigatures.OFF,
          fontVariationSettings: EditorFontVariations.OFF,
          lineHeight: 19,
          letterSpacing: 1.5,
          isMonospace: true,
          typicalHalfwidthCharacterWidth: 10,
          typicalFullwidthCharacterWidth: 20,
          canUseHalfwidthRightwardsArrow: true,
          spaceWidth: 10,
          middotWidth: 10,
          wsmiddotWidth: 10,
          maxDigitWidth: 10,
        ),
        true,
      );
}
