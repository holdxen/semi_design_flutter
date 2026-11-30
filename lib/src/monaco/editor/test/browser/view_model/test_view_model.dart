// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/view_model/testViewModel.ts
// (35 lines). Translated 1:1. Do not refactor.
//
// Adaptations: editor services are injected as narrow carriers.
// ---------------------------------------------------------------------------

/// 1:1: environment for the test editor stack.
class TestViewModelEnvironment {
  TestViewModelEnvironment({
    required this.createConfiguration,
    required this.createTextModel,
    required this.createLineBreaksFactory,
    required this.createViewModel,
    required this.createLanguageConfigurationService,
    required this.createThemeService,
  });
  final Object Function(Map<String, Object?> options) createConfiguration;
  final Object Function(String text) createTextModel;
  final Object Function(Object options) createLineBreaksFactory;
  final Object Function(int editorId, Object configuration, Object model,
      Object factory, Object languageConfigService, Object themeService)
      createViewModel;
  final Object Function() createLanguageConfigurationService;
  final Object Function() createThemeService;
}

/// 1:1: `testViewModel(...)`.
void testViewModel(
  List<String> text,
  Map<String, Object?> options,
  void Function(Object viewModel, Object model, Object configuration) callback,
  TestViewModelEnvironment env,
) {
  const int editorId = 1;
  final Object configuration = env.createConfiguration(options);
  final Object model = env.createTextModel(text.join('\n'));
  final Object factory = env.createLineBreaksFactory(
      (configuration as dynamic).options as Object);
  final Object languageConfigService = env.createLanguageConfigurationService();
  final Object themeService = env.createThemeService();
  final Object viewModel = env.createViewModel(editorId, configuration, model,
      factory, languageConfigService, themeService);

  callback(viewModel, model, configuration);

  (viewModel as dynamic).dispose();
  (model as dynamic).dispose();
  (configuration as dynamic).dispose();
  (languageConfigService as dynamic).dispose();
}
