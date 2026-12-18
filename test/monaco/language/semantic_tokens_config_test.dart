// Upstream-derived tests for the semantic-highlighting enablement rule.
//
// Upstream: VS Code `bfbf12b35b9`
//   `src/vs/editor/contrib/semanticTokens/common/semanticTokensConfig.ts`
//   (`SEMANTIC_HIGHLIGHTING_SETTING_ID`, `isSemanticColoringEnabled`):
//
//     const setting = configurationService.getValue(...)?.enabled;
//     if (typeof setting === 'boolean') return setting;
//     return themeService.getColorTheme().semanticHighlighting;
//
// Dart target: `lib/src/monaco/language/semantic_tokens_config.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_config.dart';

void main() {
  test('the setting id matches upstream', () {
    expect(semanticHighlightingSettingId, 'editor.semanticHighlighting');
  });

  test('an explicit true enables semantic colouring regardless of the theme', () {
    expect(
      isSemanticColoringEnabled(
        setting: SemanticHighlightingSetting.enabled,
        themeSemanticHighlighting: false,
      ),
      isTrue,
    );
  });

  test('an explicit false disables semantic colouring regardless of the theme', () {
    expect(
      isSemanticColoringEnabled(
        setting: SemanticHighlightingSetting.disabled,
        themeSemanticHighlighting: true,
      ),
      isFalse,
    );
  });

  test('configuredByTheme defers to the theme flag', () {
    // The theme-driven default: `semanticHighlighting: true` themes highlight,
    // others do not.
    expect(
      isSemanticColoringEnabled(
        setting: SemanticHighlightingSetting.configuredByTheme,
        themeSemanticHighlighting: true,
      ),
      isTrue,
    );
    expect(
      isSemanticColoringEnabled(
        setting: SemanticHighlightingSetting.configuredByTheme,
        themeSemanticHighlighting: false,
      ),
      isFalse,
    );
  });
}
