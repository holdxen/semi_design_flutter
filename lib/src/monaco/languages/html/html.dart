// HTML built-in language core (WP8-L, first slice).
//
// Pure-Dart language features for `html`, independent of the controller, UI and
// worker:
//
//   html_language_metadata.dart  registration metadata + LanguageConfiguration
//   html_data.dart               void elements + path-attribute facts
//   html_scanner.dart            upstream HTML tokenizer (tokens/states)
//   html_parser.dart             tolerant node tree (parseHTMLDocument)
//   html_text_document.dart      offset <-> position helpers
//   html_uri.dart                vscode-uri subset for link targets
//   html_document_context.dart    VS Code server `getDocumentContext` port
//   html_document_links.dart     document links (href/src, base, #id)
//   html_document_symbols.dart   hierarchical + flat document symbols
//   html_folding.dart            folding ranges (elements/comments/regions)
//   html_validation.dart         validation (documented Dart extension)
//   html_language_service.dart   facade over the above (text in, values out)
//   html_provider_bindings.dart  adapters to the existing provider interfaces,
//                                MarkerService and debounced diagnostics
//   html_bindings.dart           explicit integration import
//
// This barrel is pure Dart (no `package:flutter`, no controller, no
// `Document`): the scanner, parser, symbols, folding, links and validation
// operate on plain `String` text and 1-based `Range`/`Position` values.
// `html_provider_bindings.dart` is the integration seam that adapts results to
// the existing provider types; import `html_bindings.dart` explicitly so the
// pure core stays isolate-safe without Flutter/Document.
//
// Upstream baseline: Monaco 0.57.0 `src/languages/features/html` +
// `src/languages/definitions/html` + `vscode-html-languageservice@5.2.0` (the
// package in the Monaco checkout's node_modules, used by both the Monaco HTML
// worker and VS Code's `extensions/html-language-features/server`) + VS Code
// `extensions/html/language-configuration.json`. Canonical expectations
// captured from that implementation live in
// `test/monaco/languages/html/reference/upstream_html_reference.json`
// (regenerate with `test/monaco/languages/html/tools/capture_upstream.mjs`).
//
// Not in this slice: completion, hover, document highlights, rename,
// selection ranges, linked editing, `findMatchingTagPosition`, formatting
// (js-beautify; upstream format defaults are recorded in
// `html_language_metadata.dart`), document colors (upstream HTML has none),
// custom data providers, a real worker/isolate transport, and
// controller/UI wiring. Validation is a documented extension: upstream HTML
// has no `doValidation` (see `html_validation.dart`).

export 'html_data.dart';
export 'html_document_context.dart';
export 'html_document_links.dart';
export 'html_document_symbols.dart';
export 'html_folding.dart';
export 'html_language_metadata.dart';
export 'html_language_service.dart';
export 'html_parser.dart';
export 'html_scanner.dart';
export 'html_text_document.dart';
export 'html_uri.dart';
export 'html_validation.dart';
