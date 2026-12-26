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
//   document links      -> findDocumentLinks / findDocumentLinks2
//   reference resolution -> resolveReference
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
// (see `css_diagnostics.dart` for exact coverage; the SCSS/LESS validation
// reference is 614/614 `covered: true` after wave139).
// SCSS/LESS document symbols (`findDocumentSymbols2` / the flat
// `findDocumentSymbols`) and folding ranges (`getFoldingRanges`) are ported
// in wave140 over the same `css_scss_less_parser.dart` AST, matching the
// SCSS/LESS symbol kinds, body hierarchy, parser-context rules and the
// `// #region` line-comment folding markers; the oracle lives in
// `reference/upstream_scss_less_symbols_folding_reference.json`
// (52 symbol cases, all covered parity after wave151 closed the keyframes
// parser deviations; 30 folding cases all covered). Wave141 adds SCSS/LESS document colors (full
// parity for the captured fixtures: map keys, parameter defaults, named
// arguments, guards, module `with`, `@content` args and `@media` /
// `@container` / `@supports` preludes) and a contained selection-range slice
// (parameter-list `Nodelist` wrappers, LESS `.mixin` inner identifiers,
// mixin/function/`@include ... using` shapes); the oracle is
// `reference/upstream_scss_less_selection_colors_reference.json` (wave150:
// all 217 color cases are `covered:true` parity; wave153 adds six selection
// fixtures for SCSS `@at-root` interpolation / selector lists, LESS
// selector-level guards and SCSS module preludes / `@include module.mixin`,
// bringing the selection oracle to all 62 cases `covered:true`; wave148 +
// wave150 closed every parser-shape deviation). Wave142 ports
// SCSS/LESS hover over the
// same parser AST: `CssHoverComputer` (`css_hover.dart`) and
// `css_selector_printing.dart` now match upstream's shared `CSSHover` for
// declarations (nested property full names), selector printing (nesting
// suffixes, placeholders, interpolation, attribute selectors, LESS
// `:extend`), SCSS `@at-root` selectors, `@extend` targets, `@supports`
// condition declarations and keyframe-selector nulls; the oracle is
// `reference/upstream_scss_less_hover_reference.json` (835 cases, all covered
// parity after wave158; wave151 verified the upstream `PseudoSelector` hover
// data branch is unreachable dead code; wave158 adds the invalid
// multi-condition `@at-root` header / malformed query full-position sweeps),
// and the parser's at-rule
// prelude scan now skips `#{...}`/`@{...}` interpolation braces. Wave143 ports
// SCSS/LESS navigation (`css_navigation.dart` / `css_navigation_ast.dart`)
// over the same parser AST: variables, mixins, functions, parameters, named
// arguments, `@for`/`@each` bindings, placeholders/`@extend` targets,
// interpolation, nested properties, `@at-root`, `@media`/`@supports`
// preludes, `@import`/`@use`/`@forward` shapes and module namespaces for SCSS,
// plus LESS variables/mixins/functions/imports, guards, namespace chains,
// lookups and selector-level `:extend`; the oracle is
// `reference/upstream_scss_less_navigation_reference.json` (37 fixtures /
// 3,446 positions, all covered parity after wave147 closed the LESS
// block-level `&:extend(...)` deviation). Formatting is shared by CSS / SCSS
// / LESS: upstream `getCSSLanguageService` / `getSCSSLanguageService` /
// `getLESSLanguageService` all expose the same AST-independent `format`
// (`cssFormatter.js` + `beautify-css.js`), and [format]/[formatRange] run
// that same `CssFormatter` regardless of `languageId`; wave153 pins the
// SCSS/LESS document + range formatting fixtures in
// `reference/upstream_scss_less_formatting_reference.json`. See
// `css_completion.dart` for the completion surface and gaps.
//
// Wave145 ports document links and file-import resolution
// (`css_document_links.dart` / `css_uri.dart`): CSS `url()` + `@import`
// strings, SCSS `@import` / `@use` / `@forward` with raw-link path variations
// (`toPathVariations`: `.scss` / `_partial.scss` / `index.scss` /
// `_index.scss` / `.css`), `sass:` short-circuit, LESS `@import` /
// `url()`, `~module` / bare-module resolution through `node_modules`, and
// `importAliases`; the oracle is
// `reference/upstream_css_document_links_reference.json` (19 sync + 20 async
// fixtures, 22 `toPathVariations` cases). Sync `findDocumentLinks` resolves
// only through a `CssDocumentContext`; async `findDocumentLinks2` also uses
// the injected [CssFileSystemProvider] (oracle `stat` order included).
//
// Not in this slice: code actions, on-type formatting, worker/isolate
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
import 'css_document_links.dart';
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
    this.fileSystemProvider,
    this.importAliases = const <String, String>{},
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

  /// Optional upstream `fileSystemProvider` used by [findDocumentLinks2]
  /// (`stat`-only; `null` means no file exists, like upstream without a
  /// provider).
  final CssFileSystemProvider? fileSystemProvider;

  /// Upstream `configure({ importAliases })` settings used by
  /// [findDocumentLinks2] / [resolveReference] when a direct reference does
  /// not exist.
  final Map<String, String> importAliases;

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
  /// Returns upstream-style parse errors and the implemented lint rules. The
  /// CSS language id additionally reports the `css-unclosedstring` /
  /// `css-unclosedcomment` lexical extensions; SCSS/LESS follow upstream's
  /// tolerant scanners instead (an unclosed string reports the declarations
  /// loop's `css-semicolonexpected` at EOF, an unclosed block comment is
  /// silent). See `css_diagnostics.dart` for the exact coverage.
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
  /// string. With `languageId: 'scss'` / `'less'` the same shared hover runs
  /// on the SCSS/LESS parser AST: nested property full names, nesting
  /// selector suffixes, placeholders, selector interpolation, attribute
  /// selectors, SCSS `@at-root` selectors, `@extend` targets, `@supports`
  /// condition declarations, LESS `:extend(...)`, and keyframe selectors
  /// (null); see `css_hover.dart` for the coverage (835/835 reference cases
  /// covered after wave158; wave151 verified the upstream `PseudoSelector`
  /// hover data branch is unreachable dead code).
  CssHover? hover(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return const CssHoverComputer().compute(parsed ?? parse(text), position);
  }

  /// Hierarchical document symbols (`findDocumentSymbols2` upstream).
  ///
  /// CSS, SCSS and LESS use their language parser (`parse`): SCSS/LESS emit
  /// variables (Variable), mixins (Method), functions (Function), rules and
  /// `@at-root` (Class), keyframes/font-face (Class) and media (Module) with
  /// the upstream body hierarchy and parser-context rules; see
  /// `css_document_symbols.dart` and the wave140
  /// `upstream_scss_less_symbols_folding_reference.json` capture.
  List<CssDocumentSymbol> documentSymbols(String text, {CssParseResult? parsed}) {
    return CssDocumentSymbols.find(parsed ?? parse(text));
  }

  /// Flat symbol information (`findDocumentSymbols` upstream worker output):
  /// the same entries/order as [documentSymbols] without hierarchy, for CSS
  /// and SCSS/LESS.
  List<CssSymbolInformation> symbolInformations(
    String text, {
    CssParseResult? parsed,
  }) {
    return CssDocumentSymbols.findFlat(parsed ?? parse(text));
  }

  /// Folding ranges with 1-based inclusive lines.
  ///
  /// CSS, SCSS and LESS use their language scanner: braces (including the
  /// SCSS `#{` interpolation token), block comments, `#region` markers, and
  /// for SCSS/LESS `// #region` / `// #endregion` line comments; see
  /// `css_folding.dart`.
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
  ///
  /// With `languageId: 'scss'` / `'less'` this walks the SCSS/LESS parser
  /// AST (`css_scss_less_parser.dart`); covered constructs are listed in
  /// `reference/upstream_scss_less_selection_colors_reference.json` (all 62
  /// captured fixtures are `covered:true` parity after wave153: rules,
  /// selectors, declarations, values, variables, mixin/function parameter
  /// lists, `@include` arguments, nested rules, comments, `@content` blocks,
  /// SCSS map/list entries and `@if`/`@else`, SCSS/LESS media preludes, LESS
  /// namespaces, guards, detached-ruleset mixin references and lookups).
  List<CssSelectionRange> selectionRanges(
    String text,
    List<Position> positions, {
    CssParseResult? parsed,
  }) {
    return CssSelectionRanges.find(parsed ?? parse(text), positions);
  }

  /// Document colors found in declaration values (hex, rgb/rgba, hsl/hsla,
  /// hwb, named colors).
  ///
  /// For `languageId: 'scss'` / `'less'` this mirrors the language-specific
  /// upstream parser: SCSS/LESS variable values, map entries (named map keys
  /// are skipped, hex keys reported), parameter defaults, named arguments,
  /// LESS guards, module `with (...)` config values, `@content(...)` args,
  /// `@media` / `@container` / `@supports` prelude values and unquoted
  /// attribute-selector values all report the same colors/ranges as
  /// upstream `findDocumentColors`. See
  /// `reference/upstream_scss_less_selection_colors_reference.json`.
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
  /// Resolves the symbol at the position through the upstream scope and
  /// returns the declaring range. For plain CSS this is rule selectors,
  /// `@keyframes` names and `--custom-property` declarations; for `scss` /
  /// `less` (parsed by `css_scss_less_parser.dart`) it also resolves
  /// variables (`$name` / `@name`), `@mixin` / `.mixin` / `@function`
  /// declarations, function/mixin parameters, `@for` / `@each` loop bindings,
  /// placeholder and `@extend` targets, and mixin/function call identifiers
  /// (including named function-call arguments redirected into the called
  /// function's body scope). Upstream quirks apply: `.class` and `#id`
  /// selectors resolve rule symbols only when the node under the cursor is
  /// the selector node itself (not its name identifier); declarations and
  /// values return null unless they reference a variable, custom property, a
  /// keyframe name, a function, or a rule. `CssLocation.uri` is always null.
  /// See `css_navigation.dart`.
  CssLocation? definition(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return CssNavigation(parsed ?? parse(text)).findDefinition(position);
  }

  /// References at [position] (upstream `findReferences`).
  ///
  /// Upstream derives references from document highlights (CSS and SCSS/LESS
  /// alike), so the declaring occurrence is always included.
  List<CssLocation> references(
    String text,
    Position position, {
    CssParseResult? parsed,
  }) {
    return CssNavigation(parsed ?? parse(text)).findReferences(position);
  }

  /// Document highlights at [position] (upstream `findDocumentHighlights`).
  ///
  /// CSS, SCSS and LESS share the upstream highlight algorithm (resolved
  /// symbol identity, else same node type + text) over the language-specific
  /// parser AST.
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

  // -------------------------------------------------------------------------
  // Document links / import resolution (wave145).
  // -------------------------------------------------------------------------

  /// Document links (`findDocumentLinks` upstream, the synchronous
  /// context-only path).
  ///
  /// Collects CSS `url(...)` / `@import` strings, SCSS `@import` / `@use` /
  /// `@forward` strings (and `url()` variants) and LESS `@import` literals,
  /// then resolves each non-`data:`, non-scheme target through
  /// [documentContext] (default: [CssWorkspaceDocumentContext] built from
  /// [documentUri] + [workspaceFolders], the VS Code `getDocumentContext`
  /// port). This sync path ignores [fileSystemProvider], SCSS path variations
  /// and the `sass:` short-circuit, exactly like upstream `findDocumentLinks`.
  ///
  /// Ranges include quotes for quoted targets; unquoted `url(...)` ranges
  /// cover only the unquoted argument. See `css_document_links.dart` for the
  /// full surface and documented gaps.
  List<CssDocumentLink> findDocumentLinks(
    String text, {
    required String documentUri,
    List<String> workspaceFolders = const <String>[],
    CssDocumentContext? documentContext,
    CssParseResult? parsed,
  }) {
    return _documentLinks(parsed ?? parse(text)).findDocumentLinks(
      documentUri: documentUri,
      workspaceFolders: workspaceFolders,
      documentContext: documentContext,
    );
  }

  /// Document links (`findDocumentLinks2` upstream, the VS Code server path).
  ///
  /// Adds SCSS raw-link `toPathVariations` probing (partials / index files /
  /// `.scss` / `.css`), the `sass:` short-circuit (dropped links), module
  /// resolution through `node_modules` for SCSS/LESS, CSS/LESS `~` module
  /// imports, and `importAliases`; file existence is probed through
  /// [fileSystemProvider] (no provider means every `fileExists` is false).
  /// Targets whose resolution returns `null` are dropped.
  Future<List<CssDocumentLink>> findDocumentLinks2(
    String text, {
    required String documentUri,
    List<String> workspaceFolders = const <String>[],
    CssDocumentContext? documentContext,
    CssParseResult? parsed,
  }) {
    return _documentLinks(parsed ?? parse(text)).findDocumentLinks2(
      documentUri: documentUri,
      workspaceFolders: workspaceFolders,
      documentContext: documentContext,
    );
  }

  /// Reference resolution for a single target (`resolveReference` upstream).
  ///
  /// Uses this service's language mode ([languageId]), [fileSystemProvider]
  /// and [importAliases]; [isRawLink] selects the SCSS raw-link path
  /// variations. A `null` result mirrors upstream `undefined` (`sass:`
  /// targets, unresolvable `~module` targets).
  Future<String?> resolveReference(
    String target, {
    required String documentUri,
    List<String> workspaceFolders = const <String>[],
    CssDocumentContext? documentContext,
    bool isRawLink = false,
  }) {
    final CssDocumentContext context =
        documentContext ??
        CssWorkspaceDocumentContext(
          documentUri: documentUri,
          workspaceFolders: workspaceFolders,
        );
    return _documentLinks(parse('')).resolveReference(
      target,
      documentUri,
      context,
      isRawLink: isRawLink,
    );
  }

  CssDocumentLinks _documentLinks(CssParseResult parsed) {
    return CssDocumentLinks(
      parsed,
      fileSystemProvider: fileSystemProvider,
      importAliases: importAliases,
    );
  }

  /// Color presentations for a color/range pair (rgb, hex, hsl, hwb); the
  /// helper is language independent (upstream `CSSNavigation` serves all
  /// three language services).
  List<CssColorPresentation> colorPresentations(
    CssColor color,
    Range range,
  ) {
    return CssDocumentColors.presentations(color, range);
  }
}
