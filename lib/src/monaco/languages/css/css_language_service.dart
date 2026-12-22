// CssLanguageService: the pure-Dart CSS language core.
//
// Mirrors the CSS worker surface Monaco's CSS feature delegates to
// `vscode-css-languageservice` (`src/languages/features/css/cssWorker.ts`):
//
//   validation          -> validate / validateMarkers
//   completion          -> completion (CSS; plus the SCSS/LESS completion
//                          surface when `languageId` is `scss` / `less`)
//   hover               -> hover
//   formatting          -> format
//   range formatting    -> formatRange
//   document symbols    -> documentSymbols (hierarchical) / symbolInformations
//   folding ranges      -> foldingRanges
//   selection ranges    -> selectionRanges
//   document colors     -> documentColors
//   color presentations -> colorPresentations
//   definitions         -> definition
//   references          -> references
//   document highlights -> documentHighlights
//   rename              -> prepareRename / rename
//
// SCSS / LESS: upstream exposes `getSCSSLanguageService` /
// `getLESSLanguageService` over the same completion engine, selected by
// Monaco's CSS worker from the model's languageId. This slice ports their
// completion surface: `CssLanguageService(languageId: 'scss' | 'less')` parses
// with `css_scss_less_parser.dart` and completion applies the SCSS/LESS rules
// (`$name`/`@name` variables + scopes, `#{...}`/`@{...}` interpolation,
// `@mixin`/`@include`/`@function`/`@extend`, `.mixin()`/`#mixin()`, SCSS/LESS
// built-in/color/selector functions, SCSS at-directives + module loaders,
// property/top-level/selector lists) captured in the `scssCompletion` /
// `lessCompletion` reference sections. SCSS/LESS validation is a contained
// slice over the same parser: upstream's shared `CSSValidation` pipeline with
// language-aware lint (`source` = `scss`/`less`) plus the SCSS/LESS syntax
// errors captured in `reference/upstream_scss_less_validation_reference.json`
// (see `css_diagnostics.dart` for exact coverage and known deviations).
// SCSS/LESS formatting, symbols, folding, selection, colors, hover and
// navigation are NOT ported here (they still run the CSS surface / are not
// claimed); see `css_completion.dart` for the completion surface and gaps.
//
// Not in this slice: code actions, links, on-type formatting, worker/isolate
// transport, diagnostics debounce binding (the provider binding exposes a synchronous publisher; a caller can
// debounce around it). Tokenization already lives in
// `lib/src/monaco/languages/css_tokenizer.dart`.
//
// The service takes plain `String` text and returns pure-Dart value objects
// (this package's `Range`/`Position`/`MarkerData` plus the `Css*` types in
// this directory). It never touches `Document`, the controller, Flutter or a
// worker, so it can run inside an isolate and be bound to the existing
// provider registries (see `css_provider_bindings.dart`).
//
// Deviations from upstream: see `css_diagnostics.dart` (validation covered /
// not covered), `css_formatter.dart` (ported upstream formatter), and
// `css_document_symbols.dart` (hierarchical symbols while the upstream CSS
// worker returns flat SymbolInformation).

import '../../language/marker_service.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_colors.dart';
import 'css_completion.dart';
import 'css_diagnostics.dart';
import 'css_document_symbols.dart';
import 'css_folding.dart';
import 'css_formatter.dart';
import 'css_hover.dart';
import 'css_language_metadata.dart';
import 'css_language_mode.dart';
import 'css_navigation.dart';
import 'css_parser.dart';
import 'css_scss_less_parser.dart';
import 'css_selection_ranges.dart';
import 'css_validator.dart';

class CssLanguageService {
  CssLanguageService({
    this.languageId = 'css',
    this.diagnosticsOptions = const CssDiagnosticsOptions(),
    this.formattingOptions = const CssFormattingOptions(),
    this.completionOptions = const CssCompletionOptions(),
  });

  /// Language id used as diagnostic source (`css`).
  final String languageId;

  /// Default diagnostics options; per-call overrides can be passed to
  /// [validate].
  final CssDiagnosticsOptions diagnosticsOptions;

  /// Default formatting options.
  final CssFormattingOptions formattingOptions;

  /// Default completion document settings (upstream
  /// `triggerPropertyValueCompletion` / `completePropertyWithSemicolon`).
  final CssCompletionOptions completionOptions;

  /// Registration metadata for [languageId]; unknown ids fall back to `css`.
  CssLanguageDefinition get language =>
      cssLanguageDefinitionFor(languageId) ?? cssLanguage;

  /// The completion/parser flavour selected by [languageId]: `scss` / `less`
  /// use the SCSS/LESS completion parser, every other id keeps plain CSS.
  CssLanguage get completionLanguage {
    switch (languageId) {
      case 'scss':
        return CssLanguage.scss;
      case 'less':
        return CssLanguage.less;
      default:
        return CssLanguage.css;
    }
  }

  /// Parses [text] into the tolerant AST plus lexical/parse errors.
  ///
  /// For `languageId` `scss` / `less` this is the SCSS/LESS parser
  /// (`css_scss_less_parser.dart`): it models variables, interpolation,
  /// mixins/functions, control at-rules and declarations for completion and
  /// reports the contained syntax-error subset documented in
  /// `css_diagnostics.dart` (line comments and upstream-shaped error ranges).
  /// The CSS language ids keep using the shared CSS parser.
  CssParseResult parse(String text) {
    final CssLanguage mode = completionLanguage;
    if (mode == CssLanguage.css) return CssParser(text).parse();
    return CssScssLessParser(text, mode).parse();
  }

  // -------------------------------------------------------------------------
  // Validation.
  // -------------------------------------------------------------------------

  /// Validates [text], mirroring upstream `CSSWorker.doValidation`.
  ///
  /// Returns lexical extensions (`css-unclosedstring`, `css-unclosedcomment`),
  /// upstream-style parse errors and the implemented lint rules. See
  /// `css_diagnostics.dart` for the exact coverage.
  List<CssDiagnostic> validate(
    String text, {
    CssDiagnosticsOptions? options,
    CssParseResult? parsed,
  }) {
    final CssDiagnosticsOptions effective = options ?? diagnosticsOptions;
    if (!effective.validate) return <CssDiagnostic>[];
    final CssParseResult parseResult = parsed ?? parse(text);
    // Upstream `Diagnostic.source` is `document.languageId`; validation runs
    // through the language-specific parser selected by [languageId].
    return CssValidator.validate(
      parseResult,
      options: effective,
      languageId: languageId,
    );
  }

  /// [validate] converted to [MarkerData] the way Monaco's diagnostics adapter
  /// does (string codes are kept as-is, ranges stay 1-based).
  List<MarkerData> validateMarkers(
    String text, {
    CssDiagnosticsOptions? options,
    CssParseResult? parsed,
  }) {
    return <MarkerData>[
      for (final CssDiagnostic diagnostic in validate(
        text,
        options: options,
        parsed: parsed,
      ))
        diagnostic.toMarkerData(),
    ];
  }

  // -------------------------------------------------------------------------
  // Formatting.
  // -------------------------------------------------------------------------

  /// Formats the whole document (upstream `format(uri, null, options)`).
  List<CssTextEdit> format(String text, {CssFormattingOptions? options}) {
    return CssFormatter.format(
      text,
      options: options ?? formattingOptions,
    );
  }

  /// Formats the lines touched by [range] (upstream `format(uri, range,
  /// options)`).
  List<CssTextEdit> formatRange(
    String text,
    Range range, {
    CssFormattingOptions? options,
  }) {
    return CssFormatter.formatRange(
      text,
      range,
      options: options ?? formattingOptions,
    );
  }

  // -------------------------------------------------------------------------
  // Language features.
  // -------------------------------------------------------------------------

  /// Completion at [position] (upstream `CSSWorker.doComplete`).
  ///
  /// Returns property/value/at-rule/pseudo-class/pseudo-element proposals and
  /// `itemDefaults.editRange` from `css_completion.dart`; documentation is
  /// markdown from the upstream data provider. CSS custom-property variables
  /// are proposed as `var(--name)` declaration values and as bare `--name`
  /// items in the first argument of `var()`, as in upstream.
  ///
  /// With `languageId: 'scss'` / `'less'` the SCSS/LESS completion rules of
  /// `scssCompletion.js` / `lessCompletion.js` apply: `$name` / `@name`
  /// variables (scope-aware, mixin/function parameters with
  /// `argument from '<mixin>'` detail), `#{...}` / `@{...}` interpolation,
  /// `@mixin`/`@include` and
  /// `@function` proposals, SCSS `@extend` rule symbols, SCSS built-in /
  /// color / selector functions, LESS built-in / color functions, and the
  /// SCSS/LESS property / top-level / selector lists (`scssAtDirectives`,
  /// `@use`/`@forward` module loaders, LESS selector completions), SCSS
  /// `@for`/`@each` loop bindings in the body scope, `@use`/`@forward`
  /// string-literal import paths (`sass:math` …), and `@include ... using
  /// (...)` content-block parameters. Callers must
  /// pass the [parse] result produced by the same service (or let
  /// [completion] parse the text itself) so the tree carries the matching
  /// language mode. See `css_completion.dart` for the exact surface and the
  /// documented deviations.
  CssCompletionList completion(
    String text,
    Position position, {
    CssParseResult? parsed,
    CssCompletionOptions? options,
  }) {
    return CssCompletion(options: options ?? completionOptions).complete(
      parsed ?? parse(text),
      position,
    );
  }

  /// Hover at [position] (upstream `CSSWorker.doHover`).
  ///
  /// Markdown documentation for declaration properties and `UnknownAtRule`
  /// at-rules; selector hovers return upstream marked strings (HTML skeleton +
  /// specificity) which [CssHover.toMarkdownString] renders as one markdown
  /// string. See `css_hover.dart` for the documented deviations.
  CssHover? hover(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return const CssHoverComputer().compute(parsed ?? parse(text), position);
  }

  /// Hierarchical document symbols (`findDocumentSymbols2` upstream).
  List<CssDocumentSymbol> documentSymbols(String text, {CssParseResult? parsed}) {
    return CssDocumentSymbols.find(parsed ?? parse(text));
  }

  /// Flat symbol information (`findDocumentSymbols` upstream worker output).
  List<CssSymbolInformation> symbolInformations(
    String text, {
    CssParseResult? parsed,
  }) {
    return CssDocumentSymbols.findFlat(parsed ?? parse(text));
  }

  /// Folding ranges with 1-based inclusive lines.
  List<CssFoldingRange> foldingRanges(
    String text, {
    int? rangeLimit,
    CssParseResult? parsed,
  }) {
    return CssFoldingRangeComputer.compute(
      parsed ?? parse(text),
      rangeLimit: rangeLimit,
    );
  }

  /// Selection-range chains, one per queried position (innermost first).
  List<CssSelectionRange> selectionRanges(
    String text,
    List<Position> positions, {
    CssParseResult? parsed,
  }) {
    return CssSelectionRanges.find(parsed ?? parse(text), positions);
  }

  /// Document colors found in declaration values (hex, rgb/rgba, hsl/hsla,
  /// hwb, named colors).
  List<CssColorInformation> documentColors(
    String text, {
    CssParseResult? parsed,
  }) {
    return CssDocumentColors.find(parsed ?? parse(text));
  }

  // -------------------------------------------------------------------------
  // Navigation (definitions / references / highlights / rename).
  // -------------------------------------------------------------------------

  /// Go-to-definition at [position] (upstream `findDefinition`).
  ///
  /// Resolves the symbol at the position through the upstream scope (rule
  /// selectors, `@keyframes` names and `--custom-property` declarations) and
  /// returns the declaring range. Upstream quirks apply: `.class` and
  /// `#id` selectors resolve rule symbols only when the node under the cursor
  /// is the selector node itself (not its name identifier); declarations and
  /// values return null unless they reference a custom property, a keyframe
  /// name or a rule. See `css_navigation.dart`.
  CssLocation? definition(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return CssNavigation(parsed ?? parse(text)).findDefinition(position);
  }

  /// References at [position] (upstream `findReferences`).
  ///
  /// Upstream derives references from document highlights, so the declaring
  /// occurrence is always included.
  List<CssLocation> references(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return CssNavigation(parsed ?? parse(text)).findReferences(position);
  }

  /// Document highlights at [position] (upstream `findDocumentHighlights`).
  List<CssDocumentHighlight> documentHighlights(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return CssNavigation(parsed ?? parse(text)).findDocumentHighlights(
      position,
    );
  }

  /// Rename target range (upstream `prepareRename`).
  Range? prepareRename(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return CssNavigation(parsed ?? parse(text)).prepareRename(position);
  }

  /// Rename edits (upstream `doRename` as single-document edits): every
  /// highlighted range replaced with [newName].
  List<CssTextEdit> rename(
    String text,
    Position position,
    String newName, {
    CssParseResult? parsed,
  }) {
    return CssNavigation(parsed ?? parse(text)).doRename(position, newName);
  }

  /// Color presentations for a color/range pair (rgb, hex, hsl, hwb).
  List<CssColorPresentation> colorPresentations(
    CssColor color,
    Range range,
  ) {
    return CssDocumentColors.presentations(color, range);
  }
}
