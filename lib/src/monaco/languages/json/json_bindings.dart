// Integration surface for the JSON language core: provider/MarkerService
// adapters, the executor layer and the registerable `JsonLanguageMode`. Import
// this only where the existing editor provider types are available; importing
// `json.dart` alone keeps the pure-Dart core free of Flutter/controller
// dependencies.

export 'json_executor.dart';
export 'json_language_mode.dart';
export 'json_provider_bindings.dart';
