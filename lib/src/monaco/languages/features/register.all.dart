// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/register.all.ts
// (8 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

/// 1:1: language feature namespace aggregation.
class LanguageFeaturesRegistration {
  LanguageFeaturesRegistration({
    required this.css,
    required this.html,
    required this.json,
    required this.typescript,
  });

  final Object css;
  final Object html;
  final Object json;
  final Object typescript;
}

/// 1:1: import/re-export seam.
typedef LanguageFeatureImporter = Object Function(String path);

/// 1:1: side-effect modules in source order, then the exported namespaces.
LanguageFeaturesRegistration registerAllLanguageFeatures(
    LanguageFeatureImporter load) {
  final Object css = load('languages/features/css/register.ts');
  final Object html = load('languages/features/html/register.ts');
  final Object json = load('languages/features/json/register.ts');
  final Object typescript = load('languages/features/typescript/register.ts');
  return LanguageFeaturesRegistration(
    css: css,
    html: html,
    json: json,
    typescript: typescript,
  );
}
