// Semantic-highlighting enablement rules.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//   `src/vs/editor/contrib/semanticTokens/common/semanticTokensConfig.ts`:
//
//     export const SEMANTIC_HIGHLIGHTING_SETTING_ID = 'editor.semanticHighlighting';
//     export interface IEditorSemanticHighlightingOptions {
//         enabled: true | false | 'configuredByTheme';
//     }
//     export function isSemanticColoringEnabled(model, themeService, configurationService): boolean {
//         const setting = configurationService.getValue(SEMANTIC_HIGHLIGHTING_SETTING_ID, {
//             overrideIdentifier: model.getLanguageId(), resource: model.uri
//         })?.enabled;
//         if (typeof setting === 'boolean') {
//             return setting;
//         }
//         return themeService.getColorTheme().semanticHighlighting;
//     }
//
// The port has no configuration service or URI-keyed override, so the resolved
// per-language setting is passed in directly. The rule itself is unchanged: an
// explicit `true`/`false` wins, anything else (`'configuredByTheme'`, unset)
// defers to the theme's own `semanticHighlighting` flag — which is why a theme
// change can switch semantic highlighting on or off for a model.

/// 1:1: `editor.semanticHighlighting.enabled` values
/// (`editorConfigurationSchema.ts:79`, `IEditorSemanticHighlightingOptions`).
enum SemanticHighlightingSetting {
  /// `true` — semantic tokens are always fetched.
  enabled,

  /// `false` — semantic tokens are never fetched.
  disabled,

  /// `'configuredByTheme'` (upstream's default) — the theme decides.
  configuredByTheme,
}

/// 1:1: `SEMANTIC_HIGHLIGHTING_SETTING_ID`.
const String semanticHighlightingSettingId = 'editor.semanticHighlighting';

/// 1:1: `isSemanticColoringEnabled`.
///
/// [setting] is the value resolved for the model's language (upstream's
/// `overrideIdentifier: model.getLanguageId()`); [themeSemanticHighlighting] is
/// `getColorTheme().semanticHighlighting`.
bool isSemanticColoringEnabled({
  required SemanticHighlightingSetting setting,
  required bool themeSemanticHighlighting,
}) {
  switch (setting) {
    case SemanticHighlightingSetting.enabled:
      return true;
    case SemanticHighlightingSetting.disabled:
      return false;
    case SemanticHighlightingSetting.configuredByTheme:
      return themeSemanticHighlighting;
  }
}
