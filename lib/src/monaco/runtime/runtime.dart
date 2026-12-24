// Language runtime barrel: wire built-in JSON/JSONC modes and LSP clients into
// the existing controller + language services.
//
// The root package barrel (`monaco_editor.dart`) is outside this layer's write
// scope; a future UI integration can either export this file from there or
// import it directly:
//
//   import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
//
// `MonacoLanguageRuntime.createController(...)` builds a controller with the
// runtime's formatting/range-formatting/marker services already wired;
// `attachTo(controller, ...)` attaches an existing controller in one line.

export 'language_runtime_options.dart';
export 'language_runtime_services.dart';
export 'lsp_runtime_bridge.dart';
export 'monaco_language_runtime.dart';
export 'css_document_links_runtime.dart';
