// HtmlLanguageService: the pure-Dart HTML language core.
//
// Mirrors the surface Monaco's HTML feature delegates to
// `vscode-html-languageservice@5.2.0` (`src/languages/features/html/
// htmlWorker.ts`):
//
//   scanner              -> createScanner / scan
//   parseHTMLDocument    -> parseDocument
//   findDocumentSymbols  -> symbolInformations
//   findDocumentSymbols2 -> documentSymbols
//   getFoldingRanges     -> foldingRanges
//   findDocumentLinks    -> documentLinks
//   doComplete           -> completion
//   doHover              -> hover
//   format               -> format (conservative re-indenter, see
//                           `html_formatter.dart` for the documented deviations
//                           from js-beautify)
//
// Not in this slice (upstream surface left for later slices): document
// highlights, rename, selection ranges, linked editing,
// `findMatchingTagPosition`, `doQuoteComplete`/`doTagComplete` (VS Code server
// entry points; the Monaco HTML worker exposes no such methods), path
// completion (`doComplete2` with a file system provider), and document colors
// (upstream HTML has no color provider). Validation is a documented Dart
// extension (see `html_validation.dart`; upstream HTML has no `doValidation`).
//
// The service takes plain `String` text and returns pure-Dart value objects
// (this package's `Range`/`Position` plus the `Html*` types in this directory).
// It never touches `Document`, the controller, Flutter or a worker, so it can
// run inside an isolate and be bound to the existing provider registries (see
// `html_provider_bindings.dart`).

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'html_data.dart';
import 'html_completion.dart';
import 'html_document_context.dart';
import 'html_document_links.dart';
import 'html_document_symbols.dart';
import 'html_documentation.dart';
import 'html_folding.dart';
import 'html_formatter.dart';
import 'html_hover.dart';
import 'html_language_metadata.dart';
import 'html_parser.dart';
import 'html_scanner.dart';
import 'html_text_document.dart';
import 'html_validation.dart';

class HtmlLanguageService {
  HtmlLanguageService({
    this.languageId = 'html',
    this.data = HtmlData.defaults,
    this.validationOptions = const HtmlValidationOptions(),
    this.supportsMarkdown = true,
  });

  /// Language id used for registration and for the `handlebars` link rule.
  final String languageId;

  /// Default data provider data (void elements, path attributes, tags,
  /// attributes, value sets and entities).
  final HtmlData data;

  /// Default validation options; per-call overrides can be passed to
  /// [validate].
  final HtmlValidationOptions validationOptions;

  /// Client markdown capability (`doesSupportMarkdown()` upstream). The Monaco
  /// HTML worker and VS Code's server both advertise markdown, hence the
  /// default.
  final bool supportsMarkdown;

  /// Registration metadata for [languageId]; unknown ids fall back to `html`.
  HtmlLanguageDefinition get language =>
      htmlLanguageDefinitionFor(languageId) ?? htmlLanguage;

  /// Creates the text snapshot used by the other helpers.
  HtmlTextDocument textDocument(String text) => HtmlTextDocument(text);

  /// Upstream `createScanner(text, initialOffset, initialState,
  /// emitPseudoCloseTags)`.
  HtmlScanner createScanner(
    String text, {
    int initialOffset = 0,
    HtmlScannerState initialState = HtmlScannerState.withinContent,
    bool emitPseudoCloseTags = false,
  }) {
    return HtmlScanner.create(
      text,
      initialOffset: initialOffset,
      initialState: initialState,
      emitPseudoCloseTags: emitPseudoCloseTags,
    );
  }

  /// Upstream `parseHTMLDocument(document)` (`emitPseudoCloseTags: true`).
  HtmlDocument parseDocument(String text) =>
      HtmlParser(data: data).parse(text, data.voidElements);

  /// Parses [document] (upstream `parseHTMLDocument` takes a `TextDocument`).
  HtmlDocument parseTextDocument(HtmlTextDocument document) =>
      HtmlParser(data: data).parseDocument(document);

  // -------------------------------------------------------------------------
  // Validation (documented Dart extension; upstream HTML has none).
  // -------------------------------------------------------------------------

  /// Validates [text] with the rules documented in `html_validation.dart`.
  List<HtmlDiagnostic> validate(
    String text, {
    HtmlValidationOptions? options,
    HtmlDocument? parsed,
    HtmlTextDocument? document,
  }) {
    return HtmlValidator.validate(
      text,
      data: data,
      options: options ?? validationOptions,
      parsed: parsed,
      document: document,
    );
  }

  // -------------------------------------------------------------------------
  // Language features.
  // -------------------------------------------------------------------------

  /// Hierarchical document symbols (`findDocumentSymbols2` upstream).
  List<HtmlDocumentSymbol> documentSymbols(
    String text, {
    HtmlDocument? parsed,
    HtmlTextDocument? document,
  }) {
    final HtmlTextDocument textDocument = document ?? textDocumentOf(text);
    final HtmlDocument htmlDocument =
        parsed ?? parseTextDocument(textDocument);
    return HtmlDocumentSymbols.find(htmlDocument, textDocument);
  }

  /// Flat symbol information (`findDocumentSymbols` upstream worker output).
  List<HtmlSymbolInformation> symbolInformations(
    String text, {
    HtmlDocument? parsed,
    HtmlTextDocument? document,
  }) {
    final HtmlTextDocument textDocument = document ?? textDocumentOf(text);
    final HtmlDocument htmlDocument =
        parsed ?? parseTextDocument(textDocument);
    return HtmlDocumentSymbols.findFlat(htmlDocument, textDocument);
  }

  /// Folding ranges with 1-based inclusive lines (`getFoldingRanges`).
  List<HtmlFoldingRange> foldingRanges(String text, {int? rangeLimit}) {
    return HtmlFoldingRangeComputer.compute(
      textDocumentOf(text),
      data: data,
      rangeLimit: rangeLimit,
    );
  }

  /// Document links (`findDocumentLinks`).
  ///
  /// [documentUri] defaults to `file:///untitled.html`; the Monaco HTML worker
  /// passes `null` for `documentContext`, VS Code's server passes a
  /// `getDocumentContext(...)` resolver.
  List<HtmlDocumentLink> documentLinks(
    String text, {
    String documentUri = 'file:///untitled.html',
    HtmlDocumentContext? context,
  }) {
    return HtmlDocumentLinks.find(
      textDocumentOf(text),
      documentUri: documentUri,
      context: context,
      languageId: languageId,
      data: data,
    );
  }

  // -------------------------------------------------------------------------
  // Completion / hover / formatting.
  // -------------------------------------------------------------------------

  /// Completion (`doComplete`, the entry the Monaco HTML worker calls; there is
  /// no `fileSystemProvider`, so no path completion).
  HtmlCompletionList completion(
    String text,
    Position position, {
    HtmlCompletionOptions options = const HtmlCompletionOptions(),
    HtmlDocument? parsed,
    HtmlTextDocument? document,
  }) {
    final HtmlTextDocument textDocument = document ?? textDocumentOf(text);
    final HtmlDocument htmlDocument =
        parsed ?? parseTextDocument(textDocument);
    return HtmlCompletion(
      data: data,
      options: options,
      supportsMarkdown: supportsMarkdown,
    ).complete(textDocument, position, htmlDocument: htmlDocument);
  }

  /// Hover (`doHover`).
  HtmlHover? hover(
    String text,
    Position position, {
    HtmlDocumentationOptions options = const HtmlDocumentationOptions(),
    HtmlDocument? parsed,
    HtmlTextDocument? document,
  }) {
    final HtmlTextDocument textDocument = document ?? textDocumentOf(text);
    final HtmlDocument htmlDocument =
        parsed ?? parseTextDocument(textDocument);
    return HtmlHoverComputer(
      data: data,
      options: options,
      supportsMarkdown: supportsMarkdown,
    ).compute(textDocument, position, htmlDocument: htmlDocument);
  }

  /// Formatting (`format`; see `html_formatter.dart` for the documented
  /// deviations from the upstream js-beautify pipeline).
  List<HtmlFormatEdit> format(
    String text, {
    Range? range,
    HtmlFormatOptions options = const HtmlFormatOptions(),
    HtmlTextDocument? document,
  }) {
    return HtmlFormatter(data: data).format(
      document ?? textDocumentOf(text),
      range: range,
      options: options,
    );
  }

  /// The node containing 1-based [position] (helper mirroring
  /// `htmlDocument.findNodeAt`).
  HtmlNode nodeAt(
    String text,
    Position position, {
    HtmlDocument? parsed,
    HtmlTextDocument? document,
  }) {
    final HtmlTextDocument textDocument = document ?? textDocumentOf(text);
    final HtmlDocument htmlDocument =
        parsed ?? parseTextDocument(textDocument);
    return htmlDocument.findNodeAt(textDocument.offsetAt(position));
  }

  /// Convenience: a snapshot for [text] (kept for symmetry with
  /// `HtmlTextDocument(text)`).
  HtmlTextDocument textDocumentOf(String text) => HtmlTextDocument(text);
}
