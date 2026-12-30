// Standalone Monaco-style facade over the Flutter editor pieces.
//
// It owns global model/command/keybinding/theme/marker registration and creates
// controllers that inherit registered commands. Widgets still take an explicit
// controller, so the facade is optional (the `Monaco.instance` global exists
// for hosts that want the upstream singleton shape).
//
// The 38 upstream standalone exports are mapped as follows:
//   * create/createModel/createDiffEditor/... -> methods here;
//     `createModel` accepts a language id or mime type in `languageId`; when it
//     is omitted/empty the language is inferred from the model URI and first
//     line through the language metadata registry (built-ins plus dynamic
//     `monaco.languages.register` contributions, MON-CORE-01) instead of
//     defaulting to literal `plaintext`;
//   * onDid* events -> `MonacoEvent` fields;
//   * ICommandDescriptor / IKeybindingRule / ILinkOpener / ICodeEditorOpener ->
//     Dart value types (Dart has no TypeScript interface declarations);
//   * createWebWorker/colorizeElement (DOM-only hooks) -> explicit
//     UnsupportedError; colorize/tokenize return Dart tokens / HTML strings.
import 'dart:async' show FutureOr;
import 'dart:convert' show HtmlEscape;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, ValueListenable, ValueNotifier;

import '../commands/keybinding.dart';
import '../commands/context_key_service.dart' show ContextKeyService;
import '../controller/clipboard.dart';
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../diff/diff.dart' show ILinesDiffComputerOptions, LinesDiff;
import '../diff/diff_computer.dart' show ILineChange;
import '../diff/editor/diff_editor_options.dart'
    show
        DiffEditorLayoutController,
        DiffEditorOptions,
        DiffEditorOptionsHandle,
        DiffWordWrap,
        diffAccessibilityNavigationTip,
        isSimpleLineDiff;
import '../diff/editor/diff_content_size.dart';
import '../diff/editor/diff_editor_api.dart'
    show
        DiffComputationResult,
        revealFirstDiffCommandId,
        toLineChanges,
        translatePosition;
import '../diff/editor/diff_editor_view_model.dart'
    show DiffEditorModel, DiffEditorViewModel;
import '../diff/editor/diff_editor_context_keys.dart'
    show DiffEditorContextKeyValues, applyDiffEditorContextKeys;
import '../diff/editor/diff_editor_model_state.dart'
    show DiffEditorModelState, DiffEditorModelStateHandle;
import '../diff/editor/diff_moved_blocks.dart' show DiffMovedBlockCompareHandle;
import '../diff/editor/diff_revert.dart'
    show
        DiffRevertEdit,
        applyDiffRevertEdits,
        revertEditForMapping,
        revertEditsForFocusedRangeMappings,
        revertEditsForRangeMappings;
import '../diff/line_range.dart' show LineRange;
import '../diff/document_diff_provider.dart'
    show DiffTextModel, IDocumentDiffProvider;
import '../diff/document_diff_provider_impl.dart' show DocumentDiffProvider;
import '../diff/lines_diff_computer.dart' show MovedText;
import '../diff/lines_diff_computers.dart' show LinesDiffComputers;
import '../diff/range_mapping.dart' show DetailedLineRangeMapping, RangeMapping;
import '../editor_view/monaco_builtin_themes.dart'
    show MonacoTheme, MonacoThemes;
import '../editor_view/editor_scroll_state.dart' show EditorScrollState;
import '../editor_view/semi_code_editor.dart'
    show MonacoEditorViewState, MonacoRevealType, SemiCodeEditorHandle;
import '../editor_view/text_model.dart' show TextModel;
import '../editor_view/text_model_tokens.dart'
    show ModelLineEncodedTokens, TextModelTokenization;
import '../language/formatting.dart';
import '../language/language_configuration.dart';
import '../language/marker_service.dart';
import '../language/document_range_semantic_tokens.dart';
import '../language/semantic_tokens.dart';
import '../language/tokenization/tokenization.dart';
import '../languages/builtin_tokenizers.dart';
import '../languages/css/css_language_metadata.dart' show cssLanguage;
import '../languages/html/html_language_metadata.dart' show htmlLanguage;
import '../languages/json/json_language_metadata.dart'
    show jsoncLanguage, jsonLanguage;
import '../textbuffer/document.dart';
import '../textbuffer/model_types.dart' show startsWithUTF8BOM;
import '../textbuffer/position.dart' show Position;
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart' show Selection;
import '../textmate/textmate.dart' show RawTheme;
import '../theme/monaco_theme_service.dart' show MonacoThemeService;

export '../language/tokenization/tokenization.dart';
export '../languages/languages.dart';
export '../theme/monaco_theme_service.dart';
export '../diff/editor/diff_editor_api.dart';
export '../diff/document_diff_provider.dart'
    show
        DiffFallbackReason,
        DiffTextModel,
        DocumentDiff,
        IDocumentDiffProvider,
        IDocumentDiffProviderOptions,
        nullDocumentDiff;
export '../diff/document_diff_provider_impl.dart' show DocumentDiffProvider;
export '../diff/editor/diff_editor_view_model.dart'
    show DiffEditorModel, DiffEditorViewModel, DiffState;
export '../diff/lines_diff_with_fallback.dart'
    show ILinesDiffWithFallback, resolveLinesDiffComputerWithFallback;
export '../diff/verify_lines_diff.dart' show LinesDiffValidity, verifyLinesDiff;

/// A disposable returned by event subscriptions, command/keybinding/opener
/// registration and dynamic language registration.
class MonacoSubscription {
  MonacoSubscription(this._dispose);

  final void Function() _dispose;
  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _dispose();
  }
}

/// A tiny listenable event, mirroring Monaco's `IEvent<T>`.
class MonacoEvent<T> {
  final List<void Function(T)> _listeners = <void Function(T)>[];

  MonacoSubscription listen(void Function(T) listener) {
    _listeners.add(listener);
    return MonacoSubscription(() => _listeners.remove(listener));
  }

  void emit(T value) {
    for (final void Function(T) listener in List<void Function(T)>.of(
      _listeners,
    )) {
      listener(value);
    }
  }
}

/// A payload-less `Event<void>` notifier (`Emitter<void>` upstream).
///
/// Used for the diff facade's `onDidChangeModel` / `onDidUpdateDiff`
/// (`Listenable` so subscribers use `addListener` / `removeListener`, like
/// `onDidContentSizeChange`).
class _VoidNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}

/// Upstream `ICommandDescriptor` shape.
class MonacoCommandDescriptor {
  const MonacoCommandDescriptor({
    required this.id,
    required this.handler,
    this.allowReadOnly = false,
  });

  final String id;
  final MonacoEditorCommandHandler handler;
  final bool allowReadOnly;
}

/// Upstream `ILinkOpener` (Dart callback).
typedef MonacoLinkOpener = bool Function(String link);

/// Upstream `ICodeEditorOpener` (Dart callback).
typedef MonacoCodeEditorOpener = bool Function(
  MonacoModel source,
  MonacoModel target,
  Range? selection,
);

/// One opener registration entry, the port equivalent of the linked-list node
/// each upstream registration creates (`openerService.ts` `registerOpener` and
/// `abstractCodeEditorService.ts` `registerCodeEditorOpenHandler`).
///
/// Identity is per registration rather than per callback: registering the
/// same function twice creates two independent entries, so disposing one
/// subscription removes only that registration (upstream's `LinkedList.remove`
/// removes the node returned by the matching `unshift`/`push`).
class _OpenerRegistration<T> {
  _OpenerRegistration(this.opener);

  final T opener;
}

// ---------------------------------------------------------------------------
// Built-in language metadata registry and `createModel` language inference
// (MON-CORE-01).
// ---------------------------------------------------------------------------
//
// Upstream sources (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts:224-235`
//     (`createModel`: `getLanguageIdByMimeType(language) || language`, then
//     `createTextModel`);
//   * `src/vs/editor/standalone/browser/standaloneCodeEditor.ts:600-616`
//     (`createTextModel`: with no language id, split the first line and call
//     `languageService.createByFilepathOrFirstLine(uri || null, firstLine)`;
//     otherwise `createById`, which falls back to plaintext for unknown ids);
//   * `src/vs/editor/common/services/languageService.ts:95-130`
//     (`getLanguageIdByMimeType`, `createByFilepathOrFirstLine`,
//     `createById`'s plaintext fallback);
//   * `src/vs/editor/common/services/languagesRegistry.ts:178-272,343-366`
//     (merge by id, mime/name maps, `^` anchoring of `firstLine`, synthetic
//     `text/x-<id>` mime type when a contribution has none);
//   * `src/vs/editor/common/services/languagesAssociations.ts:81-270`
//     (URI scheme → path, filename/pattern/longest-extension precedence,
//     reverse registration order, first line after path match only, BOM strip);
//   * `src/vs/editor/common/languages/modesRegistry.ts:31-53,54-63`
//     (`EditorModesRegistry.registerLanguage`/`getLanguages`/disposable,
//     `plaintext`);
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:30-96`
//     (`register`, `getLanguages`, `getEncodedLanguageId` → languageIdCodec,
//     `onLanguage` → rich request, `onLanguageEncountered` → basic request);
//   * `src/vs/editor/common/services/languagesRegistry.ts:32-64`
//     (`LanguageIdCodec`: `nullLanguage`=0 / `plaintext`=1 seeds, first-come
//     `_nextLanguageId++`, encode unknown → `LanguageId.Null`, decode unknown
//     → `NULL_LANGUAGE_ID`; `:154-161` allocates on first resolution of each
//     language id and never unregisters);
//   * `src/vs/editor/common/encodedTokenAttributes.ts:9-12`
//     (`LanguageId.Null = 0`, `LanguageId.PlainText = 1`);
//   * `src/vs/editor/common/services/languageService.ts:20-24,133-150`
//     (`onDidRequestBasicLanguageFeatures`/`onDidRequestRichLanguageFeatures`,
//     `requestBasicLanguageFeatures` fires once per id,
//     `requestRichLanguageFeatures` requests basic first, then tokenizer
//     creation, then rich);
//   * `src/vs/editor/common/services/languagesRegistry.ts:111-152,70-71`
//     (`registerLanguage` → ModesRegistry, `_registerLanguages` rebuild from
//     `ModesRegistry.getLanguages()`, fast-path maps built in language
//     insertion order, `onDidChange`);
//   * `src/vs/editor/common/model/textModel.ts:406,2101`
//     (`requestRichLanguageFeatures` on construction and `setLanguage`).
//
// Language contributions:
//   * `json`/`jsonc`: the port's existing `jsonLanguage` / `jsoncLanguage`
//     metadata (`languages/json/json_language_metadata.dart`), plus the
//     json/jsonc contributions of VS Code
//     `extensions/typescript-basics/package.json` (`tsconfig.json` /
//     `jsconfig.json` and patterns → `jsonc`; `.tsbuildinfo` → `json`) that
//     the JSON metadata file does not record;
//   * `css`/`html`: `cssLanguage` / `htmlLanguage`;
//   * `javascript`: Monaco `languages/definitions/javascript/register.ts`
//     (`firstLine`, `jakefile`, `.jsx`) unioned with VS Code
//     `extensions/javascript/package.json` (`.pac`);
//   * `typescript`: Monaco `languages/definitions/typescript/register.ts`
//     (`.tsx`, `text/typescript`) unioned with VS Code
//     `extensions/typescript-basics/package.json` (`.cts`, `.mts`, firstLine
//     `deno|bun|ts-node`);
//   * `plaintext`: `modesRegistry` (`.txt`, `text`).
//
// Documented differences:
//   * Dynamic `Monaco.languages.register` / `getLanguages` / `onLanguage` are
//     modelled on `ModesRegistry` + `LanguagesRegistry` (see
//     [MonacoLanguageRegistry]); user-configured associations
//     (`registerConfiguredLanguageAssociation`) and the `configuration` /
//     `icon` extension-point fields are not modelled.
//   * Upstream `monaco.languages.register` returns `void`; the port returns a
//     [MonacoSubscription] whose `dispose` removes exactly that contribution
//     and re-resolves the registry immediately. Upstream's
//     `ModesRegistry.registerLanguage` returns a disposable that only removes
//     the definition from its array without firing `onDidChangeLanguages`
//     (`modesRegistry.ts:37-49`), so its language service keeps the old
//     resolution until the next registration change. The port reports every
//     rebuild (including disposal) through [MonacoLanguageRegistry.onDidChange].
//   * Upstream `monaco.languages.onLanguage` fires on the first
//     `ILanguageService.requestRichLanguageFeatures` for that id and
//     `monaco.languages.onLanguageEncountered` on the first
//     `ILanguageService.requestBasicLanguageFeatures`
//     (`standaloneLanguages.ts:61-96`, `monaco.d.ts:6673-6683`). The port
//     drives both from model creation / `setModelLanguage` / `createEditor`,
//     with rich requests asking for basic features first
//     (`languageService.ts:140-150`); like upstream, the first rich request
//     also starts a pending lazy tokenizer factory
//     (`TokenizationRegistry.getOrCreate`). Upstream also requests basic
//     features when tokenization encounters an embedded language
//     (`monarchLexer.ts:878-887`, `textMateTokenizationFeatureImpl.ts:327`);
//     the port's builtin HTML tokenizer embeds CSS/JavaScript/JSON without
//     notifying the language registry, so that trigger is not wired —
//     [MonacoLanguageRegistry.requestBasicLanguageFeatures] is public for
//     tokenizers to report such encounters. A subscription is single-shot and
//     self-disposes before invoking its callback, exactly like upstream.
//   * Encoded language ids (`getEncodedLanguageId` / [LanguageIdCodec]) are
//     allocated in the port's [builtinLanguageMetadata] order
//     (`plaintext`=1, `json`=2, `jsonc`=3, `javascript`=4, `typescript`=5,
//     `css`=6, `html`=7; duplicate contributions do not allocate a new id),
//     then dynamic registrations in registration order; upstream allocates in
//     `ModesRegistry.getLanguages()` contribution order. An unregistered id
//     encodes to `0` (`LanguageId.Null`), not `plaintext`; the table is
//     append-only, so disposing a dynamic registration leaves its number and
//     decode entry in place. Each [Monaco] facade owns its table (upstream's
//     `StandaloneServices` is global).
//   * `monaco.languages.setTokensProvider` / `registerTokensProviderFactory`
//     cover both upstream manual provider kinds: the typed `TokensProvider`
//     (`MonacoTokensProvider` -> `TokensProviderTokenizationSupport`) and the
//     binary-metadata `EncodedTokensProvider` (`MonacoEncodedTokensProvider` ->
//     `EncodedTokensProviderTokenizationSupport`, wave137), plus thenable
//     providers and `onLanguage`/rich-feature-triggered lazy factories. The
//     encoded metadata stream is reachable through
//     `monaco.tokenizers.encodedSupportFor` / `tokenizeEncodedLine` /
//     `safeTokenizeEncodedLine` and the editor `LineTokens` representation
//     (`EncodedLineTokens` with `convertToEndOffset`). Since wave141
//     `Monaco.colorize` / `colorizeModelLine` use the encoded path for every
//     registered support (`tokenizeEncoded` -> `convertToEndOffset` ->
//     `mtk<foreground>` + font classes): an `EncodedTokenizationSupport`
//     directly, or a classic support through the registry's
//     `ClassicEncodedTokenizationSupport` wrapper (upstream
//     `Colorizer._actualColorize` calls `tokenizeEncoded` for every support).
//     An unregistered language takes upstream `Colorizer._fakeColorize`
//     (`mtk1` default metadata; no port fallback class). `Monaco.tokenize` /
//     `tokenizeResult` stay the classic scoped path (`Monaco.tokenize` on an
//     encoded-only provider throws `UnsupportedError('Not supported!')`, like
//     upstream `monaco.editor.tokenize`). Since wave139 the model-level token
//     store (`TextModelTokenization`) also keeps an encoded store
//     (`ModelLineEncodedTokens`, end-offset pairs + end state) for encoded
//     supports; `MonacoModel.tokenization` owns one and
//     `Monaco.colorizeModelLine` reads it (`forceTokenization` then
//     `getLineEncodedTokens`) instead of re-tokenizing the prefix. Editor
//     rendering still consumes the typed `tokenizeLine` path only (the
//     classic `getLineTokens` stream). Wave140 ports the editor `TokenTheme`
//     (`token_theme.dart`), `_toBinaryTokens` and
//     `ClassicEncodedTokenizationSupport` (`classic_encoded_adapter.dart`):
//     with the theme installed (`_applyThemeTokenColorMap`) `encodedSupportFor`
//     wraps every classic support (typed builtins and classic manual
//     providers), and `tokenizeEncodedLine` / `safeTokenizeEncodedLine` emit
//     the themable metadata stream for them. Wave141 feeds that wrapper into
//     `TextModelTokenization` too: for a classic support with the registry
//     theme `hasEncodedTokenStore` is true, `forceTokenization` /
//     `getLineEncodedTokens` fill the encoded store through the wrapper, and
//     the same classic `tokenizeLine` call
//     (`tokenizeEncodedWithClassicResult`) fills the typed store the editor
//     renderer reads (one provider call per line, like upstream's single
//     `tokenizeEncoded`). The `LineTokens` helpers
//     (`inflate`, `sliceAndInflate`, `sliceZeroCopy`, `withInserted`,
//     `getTokensInRange`, `getPresentation`, `getInlineStyle`) are ported on
//     `EncodedLineTokens`. Feeding encoded metadata into the typed editor
//     renderer remains a recorded gap; `setMonarchTokensProvider`
//     (explicit `UnsupportedError` stub: no Monarch compiler/lexer in the
//     port) and the Monarch branch of a `TokensProviderFactory` remain
//     recorded gaps.
//   * Explicit language ids are not validated: upstream `createById` turns an
//     unregistered id into plaintext, while the port keeps it verbatim (e.g.
//     `languageId: 'dart'`) so custom tokenizer languages keep working, which
//     is the existing Dart API contract. An *inferred* (URI/first-line) id is
//     always a registered built-in and unknown inferences select plaintext.
//   * `typescript` contributes Monaco's `text/typescript` mime. VS Code
//     HEAD's typescript contribution declares no `mimetypes`, so VS Code's
//     registry would only map the synthetic `text/x-typescript`; the port's
//     metadata convention unions Monaco's registration with VS Code's
//     contribution, so `text/typescript` is kept.
//   * VS Code HEAD registers `.tsx` as `typescriptreact` and `.jsx` as
//     `javascriptreact`; those ids have no tokenizer in the port, so the union
//     follows Monaco's definitions (`.tsx` → `typescript`, `.jsx` →
//     `javascript`).
//   * `filenamePatterns` implements only the glob syntax the built-in
//     patterns use (`*`, `**`, `**/`, `?`); `{a,b}` alternation and `[...]`
//     character classes are not supported.
//   * `data:` URIs read the upstream `label:` metadata. A URI Dart cannot
//     parse, or a `vscode-notebook-cell:` URI, has no path and resolves to
//     plaintext without consulting the first line (upstream `if (!path)`
//     early return, `languagesAssociations.ts:160-162`).
//   * First lines are only consulted when the URI has a non-empty path (same
//     upstream early return), so `id: ''` cannot be inferred from a shebang.

/// Metadata for one language contribution (`ILanguageExtensionPoint`), either
/// a built-in ([builtinLanguageMetadata]) or a dynamic contribution passed to
/// [MonacoLanguageRegistry.register].
///
/// A subset of upstream `ILanguageExtensionPoint`
/// (`src/vs/editor/common/languages/language.ts`) covering what
/// [MonacoLanguageRegistry] uses for `createModel` inference and lookup:
/// `id`, `aliases`, `extensions`, `filenames`, `filenamePatterns`, `mimetypes`,
/// `firstLine`. `configuration` and `icon` are not modelled.
class MonacoLanguageMetadata {
  const MonacoLanguageMetadata({
    required this.id,
    this.aliases,
    this.extensions = const <String>[],
    this.filenames = const <String>[],
    this.filenamePatterns = const <String>[],
    this.mimetypes = const <String>[],
    this.firstLine,
  });

  /// Language id (upstream `ILanguageExtensionPoint.id`).
  final String id;

  /// Display aliases (upstream `aliases`, e.g. `['JSON', 'json']`). The id
  /// itself is always an alias; the first alias is the language name.
  ///
  /// `null` means the contribution did not declare aliases, so the id is the
  /// fallback name. An explicit empty list means "this language has no name"
  /// (upstream's `[null]` sentinel, `languagesRegistry.ts:234-262`): it
  /// contributes no display name and does not clear an existing one.
  final List<String>? aliases;

  /// Extensions including the leading dot (`.json`), matched with
  /// `endsWithIgnoreCase` on the lowercased filename.
  final List<String> extensions;

  /// Exact basenames (`composer.lock`), matched case-insensitively.
  final List<String> filenames;

  /// Glob basenames or paths (`tsconfig.*.json`), matched case-insensitively.
  final List<String> filenamePatterns;

  /// Mime types associated with the language (`text/css`).
  final List<String> mimetypes;

  /// Upstream `firstLine` regex source, matched against the model's first
  /// line after stripping a leading UTF-8 BOM. Anchored with `^` when the
  /// contribution does not start with one (`languagesRegistry.ts:218-232`).
  final String? firstLine;
}

/// Upstream `EnterAction.indentAction`
/// (`common/languages/languageConfiguration.ts:241-244`, `monaco.d.ts:7204`):
/// `None = 0`, `Indent = 1`, `IndentOutdent = 2`, `Outdent = 3`.
///
/// Dart's enum carries the names; [MonacoLanguageConfiguration.fromJson]
/// accepts both the JSON-config spelling (`action.indent`: `'indentOutdent'`)
/// and the runtime enum's numeric `indentAction` value.
enum MonacoIndentAction { none, indent, indentOutdent, outdent }

/// Upstream `EnterAction` (`common/languages/languageConfiguration.ts:251-271`,
/// `monaco.d.ts:7228`): the action of a [MonacoOnEnterRule].
class MonacoEnterAction {
  const MonacoEnterAction({
    required this.indentAction,
    this.appendText,
    this.removeText,
  });

  /// What to do with the new line's indentation.
  final MonacoIndentAction indentAction;

  /// Text appended after the new line and after its indentation.
  final String? appendText;

  /// Number of characters removed from the new line's indentation.
  final int? removeText;
}

/// Upstream `OnEnterRule` (`common/languages/languageConfiguration.ts:214-239`,
/// `monaco.d.ts:7152`).
///
/// Unlike the port-internal [OnEnterRule], the fields use the upstream names
/// (`beforeText`/`afterText`) and the action is a nested [MonacoEnterAction];
/// [MonacoLanguageConfiguration.toLanguageConfiguration] maps them to the
/// port's historically reversed `OnEnterRule.afterPattern`/`beforePattern`.
class MonacoOnEnterRule {
  const MonacoOnEnterRule({
    required this.beforeText,
    required this.action,
    this.afterText,
    this.previousLineText,
    this.beforeTextFlags = '',
    this.afterTextFlags = '',
    this.previousLineTextFlags = '',
  });

  /// Regex source matched against the text before the cursor.
  final String beforeText;

  /// JavaScript `RegExp.prototype.flags` string for [beforeText] (upstream
  /// `OnEnterRule.beforeText` is a `RegExp`).
  final String beforeTextFlags;

  /// Regex source matched against the text after the cursor. `null` means
  /// "always matches" (upstream's optional `afterText`).
  final String? afterText;

  /// JavaScript `RegExp.prototype.flags` string for [afterText].
  final String afterTextFlags;

  /// Regex source matched against the previous line's content.
  final String? previousLineText;

  /// JavaScript `RegExp.prototype.flags` string for [previousLineText].
  final String previousLineTextFlags;

  /// Action executed when the rule matches.
  final MonacoEnterAction action;
}

/// Dart value type for upstream `LanguageConfiguration`
/// (`common/languages/languageConfiguration.ts:48-124`, `monaco.d.ts:7038`)
/// accepted by `monaco.languages.setLanguageConfiguration`.
///
/// It covers the fields the port's [LanguageConfiguration] models: comments
/// (`lineComment`/`blockComment`), `brackets`, `autoClosingPairs` (including
/// the conditional `notIn`/`beforeText` data), `surroundingPairs`,
/// `wordPattern`, `indentationRules`, `onEnterRules`, `folding` (mapped to the
/// port's `foldingRules`) and `autoCloseBefore`. Regexes are source strings,
/// as everywhere else in the port (Dart has no first-class regex literal), and
/// their JS `flags` are carried next to the source: [wordPatternFlags],
/// [MonacoOnEnterRule]'s `*Flags`, [IndentationRules]'s `*Flags`,
/// [CharacterPair.beforeTextFlags] and [FoldingMarkers]'s
/// `startFlags`/`endFlags`.
///
/// Upstream's TypeScript `LanguageConfiguration` is generally obtained by
/// `JSON.parse`-ing a `language-configuration.json` (through the extension
/// handler's validation), so [fromJson] parses that JSON-like map shape:
/// pairs may be legacy `[open, close]` tuples or `{open, close}` objects,
/// `onEnterRules[].action` uses the JSON `indent` spelling, and regexes may be
/// strings or `{pattern, flags}` objects. Passing such a map directly to
/// `Monaco.languages.setLanguageConfiguration` runs the same parser.
///
/// Field coverage (documented on the fields below): `colorizedBracketPairs`
/// and the deprecated `__electricCharacterSupport` (`docComment` included)
/// are parsed and mapped to the port model; unknown keys are ignored.
/// `comments.lineComment` accepts both the string and the object
/// form; the object form's `noIndent` maps to
/// [CommentRule.lineCommentNoIndent] (`languageConfiguration.ts:14-40`,
/// `languageConfigurationRegistry.ts:459-468`) and is consumed by the line
/// comment command. `notIn`/`beforeText`
/// are consumed by the auto-closing helpers (`auto_closing.dart`,
/// `auto_closing_token_type.dart`, controller `canAutoClosePair`/
/// `_findAutoClosingPairOpen`).
///
/// Null list fields mean "not declared": the registry composition
/// (`combineLanguageConfigurations`) then falls back to a lower-priority
/// registration. An explicit empty list stays empty and overrides lower
/// registrations, matching upstream (`[]` is truthy in TypeScript).
class MonacoLanguageConfiguration {
  const MonacoLanguageConfiguration({
    this.comments,
    this.brackets,
    this.colorizedBracketPairs,
    this.autoClosingPairs,
    this.surroundingPairs,
    this.wordPattern,
    this.wordPatternFlags = '',
    this.indentationRules,
    this.onEnterRules,
    this.folding,
    this.autoCloseBefore,
    this.electricCharacterSupport,
  });

  /// Parses the JSON-like `language-configuration.json` shape.
  ///
  /// Unknown keys are ignored; `colorizedBracketPairs` and the deprecated
  /// `__electricCharacterSupport` (with its nested `docComment`) are
  /// parsed. Malformed values throw
  /// [FormatException] naming the
  /// path (`brackets[0]`, `onEnterRules[1].action.indent`, ...); the caller
  /// can then decide to fall back. Regex sources are *not* compiled or
  /// validated here: upstream's `setLanguageConfiguration` takes already
  /// compiled `RegExp`s, while the port stores regex source strings and lets
  /// consumers degrade on invalid syntax.
  factory MonacoLanguageConfiguration.fromJson(
    Map<Object?, Object?> json,
  ) {
    CommentRule? comments;
    final Object? rawComments = json['comments'];
    if (rawComments != null) {
      final Map<Object?, Object?> map = _configMap(rawComments, 'comments');
      String? lineComment;
      bool lineCommentNoIndent = false;
      final Object? rawLine = map['lineComment'];
      if (rawLine != null) {
        if (rawLine is String) {
          lineComment = rawLine;
        } else {
          // Upstream `CommentRule.lineComment` object form
          // (`common/languages/languageConfiguration.ts:14-40`):
          // `LineCommentConfig { comment: string; noIndent?: boolean }`;
          // `_handleComments` (`languageConfigurationRegistry.ts:459-468`)
          // sets `lineCommentToken = comment` and `lineCommentNoIndent =
          // noIndent` (an absent/undefined `noIndent` defaults to false).
          final Map<Object?, Object?> lineMap = _configMap(
            rawLine,
            'comments.lineComment',
          );
          lineComment = _configString(
            lineMap['comment'],
            'comments.lineComment.comment',
          );
          final Object? noIndent = lineMap['noIndent'];
          if (noIndent != null && noIndent is! bool) {
            throw FormatException(
              'comments.lineComment.noIndent: expected a boolean, got '
              '${noIndent.runtimeType}',
            );
          }
          lineCommentNoIndent = noIndent == true;
        }
      }
      BlockCommentConfig? blockComment;
      final Object? rawBlock = map['blockComment'];
      if (rawBlock != null) {
        final List<Object?> pair = _configList(
          rawBlock,
          'comments.blockComment',
        );
        if (pair.length != 2) {
          throw FormatException(
            'comments.blockComment: expected a two-string pair, got '
            '${pair.length} entries',
          );
        }
        blockComment = BlockCommentConfig(
          start: _configString(pair[0], 'comments.blockComment[0]'),
          end: _configString(pair[1], 'comments.blockComment[1]'),
        );
      }
      if (lineComment != null || blockComment != null) {
        comments = CommentRule(
          lineComment: lineComment,
          lineCommentNoIndent: lineCommentNoIndent,
          blockComment: blockComment,
        );
      }
    }

    List<CharacterPair>? brackets;
    final Object? rawBrackets = json['brackets'];
    if (rawBrackets != null) {
      final List<Object?> list = _configList(rawBrackets, 'brackets');
      brackets = <CharacterPair>[
        for (int i = 0; i < list.length; i++)
          _configCharacterPair(list[i], 'brackets[$i]'),
      ];
    }

    List<CharacterPair>? colorizedBracketPairs;
    final Object? rawColorizedBracketPairs = json['colorizedBracketPairs'];
    if (rawColorizedBracketPairs != null) {
      final List<Object?> list = _configList(
        rawColorizedBracketPairs,
        'colorizedBracketPairs',
      );
      colorizedBracketPairs = <CharacterPair>[
        for (int i = 0; i < list.length; i++)
          _configCharacterPair(list[i], 'colorizedBracketPairs[$i]'),
      ];
    }

    List<CharacterPair>? autoClosingPairs;
    final Object? rawAutoClosingPairs = json['autoClosingPairs'];
    if (rawAutoClosingPairs != null) {
      final List<Object?> list = _configList(
        rawAutoClosingPairs,
        'autoClosingPairs',
      );
      autoClosingPairs = <CharacterPair>[
        for (int i = 0; i < list.length; i++)
          _configAutoClosingPair(list[i], 'autoClosingPairs[$i]'),
      ];
    }

    List<CharacterPair>? surroundingPairs;
    final Object? rawSurroundingPairs = json['surroundingPairs'];
    if (rawSurroundingPairs != null) {
      final List<Object?> list = _configList(
        rawSurroundingPairs,
        'surroundingPairs',
      );
      surroundingPairs = <CharacterPair>[
        for (int i = 0; i < list.length; i++)
          _configCharacterPair(list[i], 'surroundingPairs[$i]'),
      ];
    }

    String? wordPattern;
    String wordPatternFlags = '';
    final Object? rawWordPattern = json['wordPattern'];
    if (rawWordPattern != null) {
      final _ConfigRegex pattern = _configRegex(rawWordPattern, 'wordPattern');
      wordPattern = pattern.pattern;
      wordPatternFlags = pattern.flags;
    }

    IndentationRules? indentationRules;
    final Object? rawIndentationRules = json['indentationRules'];
    if (rawIndentationRules != null) {
      final Map<Object?, Object?> map = _configMap(
        rawIndentationRules,
        'indentationRules',
      );
      final _ConfigRegex increaseIndent = _configRegex(
        map['increaseIndentPattern'],
        'indentationRules.increaseIndentPattern',
      );
      final _ConfigRegex decreaseIndent = _configRegex(
        map['decreaseIndentPattern'],
        'indentationRules.decreaseIndentPattern',
      );
      final _ConfigRegex? indentNextLine = map['indentNextLinePattern'] == null
          ? null
          : _configRegex(
              map['indentNextLinePattern'],
              'indentationRules.indentNextLinePattern',
            );
      final _ConfigRegex? unIndentedLine = map['unIndentedLinePattern'] == null
          ? null
          : _configRegex(
              map['unIndentedLinePattern'],
              'indentationRules.unIndentedLinePattern',
            );
      indentationRules = IndentationRules(
        increaseIndentPattern: increaseIndent.pattern,
        increaseIndentFlags: increaseIndent.flags,
        decreaseIndentPattern: decreaseIndent.pattern,
        decreaseIndentFlags: decreaseIndent.flags,
        indentNextLinePattern: indentNextLine?.pattern,
        indentNextLineFlags: indentNextLine?.flags ?? '',
        unIndentedLinePattern: unIndentedLine?.pattern,
        unIndentedLineFlags: unIndentedLine?.flags ?? '',
      );
    }

    List<MonacoOnEnterRule>? onEnterRules;
    final Object? rawOnEnterRules = json['onEnterRules'];
    if (rawOnEnterRules != null) {
      final List<Object?> list = _configList(
        rawOnEnterRules,
        'onEnterRules',
      );
      onEnterRules = <MonacoOnEnterRule>[
        for (int i = 0; i < list.length; i++)
          _configOnEnterRule(list[i], 'onEnterRules[$i]'),
      ];
    }

    FoldingRules? folding;
    final Object? rawFolding = json['folding'];
    if (rawFolding != null) {
      final Map<Object?, Object?> map = _configMap(rawFolding, 'folding');
      final Object? offSide = map['offSide'];
      if (offSide != null && offSide is! bool) {
        throw FormatException(
          'folding.offSide: expected a boolean, got ${offSide.runtimeType}',
        );
      }
      FoldingMarkers? markers;
      final Object? rawMarkers = map['markers'];
      if (rawMarkers != null) {
        final Map<Object?, Object?> markersMap = _configMap(
          rawMarkers,
          'folding.markers',
        );
        // Upstream `_parseRegex` compiles each marker into a `RegExp`; the
        // port's [FoldingMarkers] carries the source and the JS flag string
        // separately, so `pattern` and `flags` are both preserved.
        final _ConfigRegex start = _configRegex(
          markersMap['start'],
          'folding.markers.start',
        );
        final _ConfigRegex end = _configRegex(
          markersMap['end'],
          'folding.markers.end',
        );
        markers = FoldingMarkers(
          start: start.pattern,
          end: end.pattern,
          startFlags: start.flags,
          endFlags: end.flags,
        );
      }
      folding = FoldingRules(offSide: offSide == true, markers: markers);
    }

    String? autoCloseBefore;
    final Object? rawAutoCloseBefore = json['autoCloseBefore'];
    if (rawAutoCloseBefore != null) {
      autoCloseBefore = _configString(
        rawAutoCloseBefore,
        'autoCloseBefore',
      );
    }

    // Upstream `LanguageConfiguration.__electricCharacterSupport`
    // (`languageConfiguration.ts:101-107`, deprecated): the port models the
    // only member, `docComment` (`IDocComment.open` required,
    // `IDocComment.close` optional, `languageConfiguration.ts:194-203`).
    // `CharacterPairSupport` turns it into the legacy doc-comment
    // auto-closing pair (`characterPair.ts:27-31`).
    ElectricCharacterSupport? electricCharacterSupport;
    final Object? rawElectricCharacterSupport =
        json['__electricCharacterSupport'];
    if (rawElectricCharacterSupport != null) {
      final Map<Object?, Object?> electricMap = _configMap(
        rawElectricCharacterSupport,
        '__electricCharacterSupport',
      );
      DocComment? docComment;
      final Object? rawDocComment = electricMap['docComment'];
      if (rawDocComment != null) {
        final Map<Object?, Object?> docCommentMap = _configMap(
          rawDocComment,
          '__electricCharacterSupport.docComment',
        );
        docComment = DocComment(
          open: _configString(
            docCommentMap['open'],
            '__electricCharacterSupport.docComment.open',
          ),
          close: docCommentMap['close'] == null
              ? null
              : _configString(
                  docCommentMap['close'],
                  '__electricCharacterSupport.docComment.close',
                ),
        );
      }
      electricCharacterSupport = ElectricCharacterSupport(
        docComment: docComment,
      );
    }

    return MonacoLanguageConfiguration(
      comments: comments,
      brackets: brackets,
      colorizedBracketPairs: colorizedBracketPairs,
      autoClosingPairs: autoClosingPairs,
      surroundingPairs: surroundingPairs,
      wordPattern: wordPattern,
      wordPatternFlags: wordPatternFlags,
      indentationRules: indentationRules,
      onEnterRules: onEnterRules,
      folding: folding,
      autoCloseBefore: autoCloseBefore,
      electricCharacterSupport: electricCharacterSupport,
    );
  }

  /// Upstream `LanguageConfiguration.comments`: line/block comment tokens.
  final CommentRule? comments;

  /// Upstream `LanguageConfiguration.brackets`: bracket pairs that bracket
  /// matching, indentation and smart select use.
  final List<CharacterPair>? brackets;

  /// Upstream `LanguageConfiguration.colorizedBracketPairs`
  /// (`languageConfiguration.ts:85`): the bracket pairs colorized by nesting
  /// level when bracket pair colorization is enabled; `null` means not
  /// declared, so the registered configuration falls back to `brackets`
  /// minus `<`...`>` (`languageBracketsConfiguration.ts:51-57`).
  final List<CharacterPair>? colorizedBracketPairs;

  /// Upstream `LanguageConfiguration.autoClosingPairs`:
  /// `IAutoClosingPairConditional[]`. A `notIn` list and `beforeText` regex
  /// carried on a [CharacterPair] are preserved in the registered
  /// configuration but not yet consulted by the controller's auto-closing
  /// helpers (token guards gap).
  final List<CharacterPair>? autoClosingPairs;

  /// Upstream `LanguageConfiguration.surroundingPairs`: pairs used when typing
  /// an opening token over a selection. `null` falls back to the effective
  /// auto-closing pairs; an explicit empty list stays empty.
  final List<CharacterPair>? surroundingPairs;

  /// Upstream `LanguageConfiguration.wordPattern`: regex source used for
  /// word-based commands, smart select, linked editing and in-place replace.
  final String? wordPattern;

  /// JavaScript `RegExp.prototype.flags` string for [wordPattern] (upstream
  /// `LanguageConfiguration.wordPattern` is a `RegExp`).
  final String wordPatternFlags;

  /// Upstream `LanguageConfiguration.indentationRules`.
  final IndentationRules? indentationRules;

  /// Upstream `LanguageConfiguration.onEnterRules`: rules evaluated when
  /// pressing Enter at `autoIndent >= advanced`.
  final List<MonacoOnEnterRule>? onEnterRules;

  /// Upstream `LanguageConfiguration.folding`, mapped to the port's
  /// [LanguageConfiguration.foldingRules].
  final FoldingRules? folding;

  /// Upstream `LanguageConfiguration.autoCloseBefore`: characters allowed
  /// after the cursor for the `languageDefined` auto-closing strategy.
  /// Registered and composed, but not read by the port's auto-closing helper
  /// yet (tracked gap).
  final String? autoCloseBefore;

  /// Upstream `LanguageConfiguration.__electricCharacterSupport`
  /// (`languageConfiguration.ts:101-107`): the deprecated
  /// `{ docComment?: { open, close } }` object; `null` means not declared.
  ///
  /// Upstream's *JSON file* handler drops the key outright
  /// (`languageConfigurationExtensionPoint.ts:445` sets it to `undefined`),
  /// while `monaco.languages.setLanguageConfiguration` registers the typed
  /// configuration as-is (`standaloneLanguages.ts:103-110`, priority 100).
  /// The port's Map parsing is the adaptation of that typed path, so a host
  /// supplying the key through `setLanguageConfiguration` gets the upstream
  /// behavior (the doc-comment pair lands in `autoClosingPairs`).
  final ElectricCharacterSupport? electricCharacterSupport;

  /// Maps this standalone value to the port-internal [LanguageConfiguration]
  /// consumed by [LanguageConfigurationRegistry] and the editing commands.
  ///
  /// The only non-identity mapping is `onEnterRules`: upstream
  /// `beforeText`/`afterText` become the port's `OnEnterRule.afterPattern`/
  /// `beforePattern` (a historical reversed naming in the port), `afterText:
  /// null` becomes the empty port pattern ("always matches"), and the nested
  /// action's `indentAction` becomes the port [OnEnterAction] enum.
  LanguageConfiguration toLanguageConfiguration() => LanguageConfiguration(
    comments: comments,
    brackets: brackets,
    colorizedBracketPairs: colorizedBracketPairs,
    autoClosingPairs: autoClosingPairs,
    surroundingPairs: surroundingPairs,
    wordPattern: wordPattern,
    wordPatternFlags: wordPatternFlags,
    indentationRules: indentationRules,
    onEnterRules: onEnterRules == null
        ? null
        : <OnEnterRule>[
            for (final MonacoOnEnterRule rule in onEnterRules!)
              OnEnterRule(
                afterPattern: rule.beforeText,
                afterPatternFlags: rule.beforeTextFlags,
                beforePattern: rule.afterText ?? '',
                beforePatternFlags: rule.afterTextFlags,
                previousLineText: rule.previousLineText,
                previousLineFlags: rule.previousLineTextFlags,
                appendText: rule.action.appendText,
                removeText: rule.action.removeText,
                action: _onEnterActionFor(rule.action.indentAction),
              ),
          ],
    foldingRules: folding,
    autoCloseBefore: autoCloseBefore,
    electricCharacterSupport: electricCharacterSupport,
  );
}

OnEnterAction _onEnterActionFor(MonacoIndentAction action) =>
    switch (action) {
      MonacoIndentAction.none => OnEnterAction.none,
      MonacoIndentAction.indent => OnEnterAction.indent,
      MonacoIndentAction.indentOutdent => OnEnterAction.indentOutdent,
      MonacoIndentAction.outdent => OnEnterAction.outdent,
    };

Map<Object?, Object?> _configMap(Object? value, String path) {
  if (value is Map) return value;
  throw FormatException(
    '$path: expected an object, got ${value.runtimeType}',
  );
}

List<Object?> _configList(Object? value, String path) {
  if (value is List) return value;
  throw FormatException(
    '$path: expected an array, got ${value.runtimeType}',
  );
}

String _configString(Object? value, String path) {
  if (value is String) return value;
  throw FormatException(
    '$path: expected a string, got ${value.runtimeType}',
  );
}

/// One upstream JSON regex value: `RegExp | { pattern: string; flags?: string }`
/// (`languageConfigurationExtensionPoint.ts:21-27,460-477`) split into its
/// source and JavaScript flag string. A plain string has no flags (`''`).
typedef _ConfigRegex = ({String pattern, String flags});

/// Parses an upstream `RegExp | { pattern: string; flags?: string }` JSON
/// value. Invalid shapes throw [FormatException]; flag validity is checked by
/// consumers when the regex is compiled (the port accepts arbitrary regex
/// sources without compiling them at parse time, and invalid flags/sources
/// make the configured pattern "never match" in the editing helpers).
_ConfigRegex _configRegex(Object? value, String path) {
  if (value is String) return (pattern: value, flags: '');
  if (value is Map) {
    final String pattern = _configString(value['pattern'], '$path.pattern');
    final Object? flags = value['flags'];
    if (flags != null && flags is! String) {
      throw FormatException(
        '$path.flags: expected a string, got ${flags.runtimeType}',
      );
    }
    return (pattern: pattern, flags: flags is String ? flags : '');
  }
  throw FormatException(
    '$path: expected a regex source string or an object with a pattern, got '
    '${value.runtimeType}',
  );
}

CharacterPair _configCharacterPair(Object? value, String path) {
  if (value is List) {
    if (value.length != 2) {
      throw FormatException(
        '$path: expected a two-string pair, got ${value.length} entries',
      );
    }
    return CharacterPair(
      _configString(value[0], '$path[0]'),
      _configString(value[1], '$path[1]'),
    );
  }
  if (value is Map) {
    return CharacterPair(
      _configString(value['open'], '$path.open'),
      _configString(value['close'], '$path.close'),
    );
  }
  throw FormatException(
    '$path: expected a two-string pair or an object with open/close, got '
    '${value.runtimeType}',
  );
}

CharacterPair _configAutoClosingPair(Object? value, String path) {
  if (value is Map) {
    final String open = _configString(value['open'], '$path.open');
    final String close = _configString(value['close'], '$path.close');
    List<String>? notIn;
    final Object? rawNotIn = value['notIn'];
    if (rawNotIn != null) {
      final List<Object?> list = _configList(rawNotIn, '$path.notIn');
      notIn = <String>[
        for (int i = 0; i < list.length; i++)
          _configString(list[i], '$path.notIn[$i]'),
      ];
    }
    final Object? rawBeforeText = value['beforeText'];
    final _ConfigRegex? beforeText = rawBeforeText == null
        ? null
        : _configRegex(rawBeforeText, '$path.beforeText');
    return CharacterPair(
      open,
      close,
      notIn: notIn,
      beforeText: beforeText?.pattern,
      beforeTextFlags: beforeText?.flags ?? '',
    );
  }
  return _configCharacterPair(value, path);
}

MonacoOnEnterRule _configOnEnterRule(Object? value, String path) {
  final Map<Object?, Object?> map = _configMap(value, path);
  final _ConfigRegex beforeText = _configRegex(
    map['beforeText'],
    '$path.beforeText',
  );
  final _ConfigRegex? afterText = map['afterText'] == null
      ? null
      : _configRegex(map['afterText'], '$path.afterText');
  final _ConfigRegex? previousLineText = map['previousLineText'] == null
      ? null
      : _configRegex(map['previousLineText'], '$path.previousLineText');
  return MonacoOnEnterRule(
    beforeText: beforeText.pattern,
    beforeTextFlags: beforeText.flags,
    afterText: afterText?.pattern,
    afterTextFlags: afterText?.flags ?? '',
    previousLineText: previousLineText?.pattern,
    previousLineTextFlags: previousLineText?.flags ?? '',
    action: _configEnterAction(map['action'], '$path.action'),
  );
}

MonacoEnterAction _configEnterAction(Object? value, String path) {
  final Map<Object?, Object?> map = _configMap(value, path);
  final Object? rawIndent = map['indent'] ?? map['indentAction'];
  final MonacoIndentAction indentAction;
  if (rawIndent is String) {
    indentAction = switch (rawIndent) {
      'none' => MonacoIndentAction.none,
      'indent' => MonacoIndentAction.indent,
      'indentOutdent' => MonacoIndentAction.indentOutdent,
      'outdent' => MonacoIndentAction.outdent,
      _ => throw FormatException(
        '$path.indent: expected none, indent, indentOutdent or outdent, got '
        '"$rawIndent"',
      ),
    };
  } else if (rawIndent is int) {
    // Upstream `IndentAction` numeric enum (languageConfiguration.ts:224-244).
    indentAction = switch (rawIndent) {
      0 => MonacoIndentAction.none,
      1 => MonacoIndentAction.indent,
      2 => MonacoIndentAction.indentOutdent,
      3 => MonacoIndentAction.outdent,
      _ => throw FormatException(
        '$path.indentAction: expected 0..3, got $rawIndent',
      ),
    };
  } else {
    throw FormatException(
      '$path: expected the JSON "indent" spelling or an integer '
      '"indentAction", got ${rawIndent.runtimeType}',
    );
  }
  final Object? appendText = map['appendText'];
  if (appendText != null && appendText is! String) {
    throw FormatException(
      '$path.appendText: expected a string, got ${appendText.runtimeType}',
    );
  }
  final Object? removeText = map['removeText'];
  if (removeText != null && removeText is! int) {
    throw FormatException(
      '$path.removeText: expected an integer, got ${removeText.runtimeType}',
    );
  }
  return MonacoEnterAction(
    indentAction: indentAction,
    appendText: appendText as String?,
    removeText: removeText as int?,
  );
}

/// Built-in language metadata in registration order.
///
/// Registration order is significant: upstream consults filename/pattern/
/// extension associations in reverse registration order (the last registered
/// association wins, `languagesAssociations.ts:198-202`) and does the same for
/// `firstLine`. The order below reproduces VS Code's bundled-extension
/// outcomes: the `json` extension contributes `json` before `jsonc`, so an
/// extension shared by both (`.jshintrc`, `.babelrc`, `.eslintrc`) resolves
/// to `jsonc`; `javascript` is contributed before `typescript`, so the
/// overlapping `ts-node` shebang resolves to `typescript`; `css`, `html` and
/// `plaintext` share no association with the others. The `typescript-basics`
/// extras for `jsonc`/`json` are appended last so their filenames/patterns
/// (`tsconfig.json`, …) win over the plain `.json` extension.
final List<MonacoLanguageMetadata> builtinLanguageMetadata =
    List<MonacoLanguageMetadata>.unmodifiable(<MonacoLanguageMetadata>[
      const MonacoLanguageMetadata(
        id: 'plaintext',
        aliases: <String>['Plain Text', 'text'],
        extensions: <String>['.txt'],
        mimetypes: <String>['text'],
      ),
      MonacoLanguageMetadata(
        id: jsonLanguage.id,
        aliases: jsonLanguage.aliases,
        extensions: jsonLanguage.extensions,
        filenames: jsonLanguage.filenames,
        filenamePatterns: jsonLanguage.filenamePatterns,
        mimetypes: jsonLanguage.mimetypes,
      ),
      MonacoLanguageMetadata(
        id: jsoncLanguage.id,
        aliases: jsoncLanguage.aliases,
        extensions: jsoncLanguage.extensions,
        filenames: jsoncLanguage.filenames,
        filenamePatterns: jsoncLanguage.filenamePatterns,
        mimetypes: jsoncLanguage.mimetypes,
      ),
      const MonacoLanguageMetadata(
        id: 'javascript',
        aliases: <String>['JavaScript', 'javascript', 'js'],
        extensions: <String>['.js', '.es6', '.jsx', '.mjs', '.cjs', '.pac'],
        filenames: <String>['jakefile'],
        mimetypes: <String>['text/javascript'],
        firstLine: r'^#!.*\bnode',
      ),
      const MonacoLanguageMetadata(
        id: 'typescript',
        aliases: <String>['TypeScript', 'ts', 'typescript'],
        extensions: <String>['.ts', '.tsx', '.cts', '.mts'],
        mimetypes: <String>['text/typescript'],
        firstLine: r'^#!.*\b(deno|bun|ts-node)\b',
      ),
      MonacoLanguageMetadata(
        id: cssLanguage.id,
        aliases: cssLanguage.aliases,
        extensions: cssLanguage.extensions,
        mimetypes: cssLanguage.mimetypes,
      ),
      MonacoLanguageMetadata(
        id: htmlLanguage.id,
        aliases: htmlLanguage.aliases,
        extensions: htmlLanguage.extensions,
        mimetypes: htmlLanguage.mimetypes,
      ),
      // VS Code `extensions/typescript-basics/package.json` jsonc contribution
      // (filenames + filenamePatterns; there is no jsonc extension there).
      const MonacoLanguageMetadata(
        id: 'jsonc',
        filenames: <String>['tsconfig.json', 'jsconfig.json'],
        filenamePatterns: <String>[
          'tsconfig.*.json',
          'jsconfig.*.json',
          'tsconfig-*.json',
          'jsconfig-*.json',
        ],
      ),
      // VS Code `extensions/typescript-basics/package.json` json contribution.
      const MonacoLanguageMetadata(
        id: 'json',
        extensions: <String>['.tsbuildinfo'],
      ),
    ]);

/// 1:1 port of upstream `LanguageIdCodec`
/// (`src/vs/editor/common/services/languagesRegistry.ts:32-64`): the numeric
/// language-id table that encoded token metadata stores in its 8-bit language
/// slot (upstream `LanguageId` in `encodedTokenAttributes.ts:9-12`), exposed
/// through `monaco.languages.getEncodedLanguageId`
/// (`standaloneLanguages.ts:49-52`).
///
/// * `0` is upstream `LanguageId.Null` and decodes to [nullLanguageId]
///   (`'vs.editor.nullLanguage'`); `1` is `LanguageId.PlainText` and decodes
///   to [plaintextLanguageId] (`'plaintext'`). The constructor seeds both;
///   they are codec entries only, not language contributions.
/// * Every other id gets the next free number (`2`, `3`, ...) the first time
///   [register] sees it, in registration order. Registering an id again does
///   not consume a number or change its mapping.
/// * [encodeLanguageId] never throws: an unregistered id (including the
///   empty string) encodes to `0` (`LanguageId.Null`), mirroring upstream
///   `this._languageToLanguageId.get(languageId) || LanguageId.Null` — there
///   is no plaintext fallback. [decodeLanguageId] maps `0`, an unknown number
///   and any out-of-range number to [nullLanguageId], mirroring upstream
///   `this._languageIdToLanguage[languageId] || NULL_LANGUAGE_ID` (in
///   JavaScript an out-of-range index is `undefined`; Dart would throw, so
///   the bounds check is explicit).
/// * The table is append-only, exactly like upstream: there is no
///   unregister. A dynamic language keeps its number and decode entry after
///   its registration is disposed, and re-registering it reuses that number.
class LanguageIdCodec implements LanguageIdDecoder {
  LanguageIdCodec() {
    _register(nullLanguageId, nullEncodedLanguageId);
    _register(plaintextLanguageId, plaintextEncodedLanguageId);
  }

  /// Upstream `NULL_LANGUAGE_ID` (`languagesRegistry.ts:19`): the string
  /// returned when decoding `0` or an unknown number.
  static const String nullLanguageId = 'vs.editor.nullLanguage';

  /// Upstream `PLAINTEXT_LANGUAGE_ID` (`languages/modesRegistry.ts:54`).
  static const String plaintextLanguageId = 'plaintext';

  /// Upstream `LanguageId.Null` (`encodedTokenAttributes.ts:10`).
  static const int nullEncodedLanguageId = 0;

  /// Upstream `LanguageId.PlainText` (`encodedTokenAttributes.ts:11`).
  static const int plaintextEncodedLanguageId = 1;

  int _nextLanguageId = 2;
  final List<String?> _languageIdToLanguage = <String?>[];
  final Map<String, int> _languageToLanguageId = <String, int>{};

  void _register(String language, int languageId) {
    // Sparse-array semantics (`this._languageIdToLanguage[languageId] = ...`).
    while (_languageIdToLanguage.length <= languageId) {
      _languageIdToLanguage.add(null);
    }
    _languageIdToLanguage[languageId] = language;
    _languageToLanguageId[language] = languageId;
  }

  /// Upstream `LanguageIdCodec.register(language)`: assigns the next number
  /// (`_nextLanguageId++`) the first time [language] is seen and does nothing
  /// for an id already in the table. Because the `0`/`1` seeds are fixed, the
  /// first registered language gets `2`.
  void register(String language) {
    if (_languageToLanguageId.containsKey(language)) return;
    _register(language, _nextLanguageId++);
  }

  /// Upstream `LanguageIdCodec.encodeLanguageId(languageId)`: the number
  /// assigned by [register], or `0` ([nullEncodedLanguageId]) when
  /// [languageId] was never registered.
  int encodeLanguageId(String languageId) =>
      _languageToLanguageId[languageId] ?? nullEncodedLanguageId;

  /// Upstream `LanguageIdCodec.decodeLanguageId(languageId)`: the language
  /// id for a number assigned by [register]; `0` decodes to [nullLanguageId],
  /// and an unknown or out-of-range number (including a negative one, which
  /// Dart would otherwise index from the end of the list) decodes to
  /// [nullLanguageId] too.
  ///
  /// Implements [LanguageIdDecoder], the decoder half of upstream
  /// `ILanguageIdCodec` that editor `LineTokens` uses for
  /// [EncodedLineTokens.getLanguageId].
  @override
  String decodeLanguageId(int languageId) {
    if (languageId < 0 || languageId >= _languageIdToLanguage.length) {
      return nullLanguageId;
    }
    return _languageIdToLanguage[languageId] ?? nullLanguageId;
  }
}

/// Minimal port of upstream `LanguagesRegistry` / `ILanguageService`
/// (`languagesRegistry.ts`, `languageService.ts`) covering the language
/// metadata that standalone `createModel` reads: mime types, extensions,
/// filenames, filename patterns, first-line regexes and aliases.
///
/// The built-in definitions are [builtinLanguageMetadata] (available on
/// [Monaco.languages]). They are merged with dynamic contributions added
/// through [register] exactly like upstream `ModesRegistry` +
/// `LanguagesRegistry`: every contribution is kept in registration order and
/// the looked-up state is rebuilt from the full contribution list after a
/// registration change (`languagesRegistry.ts:111-152`). [getLanguages]
/// returns the raw contribution list (`modesRegistry.ts:46-48`).
///
/// Upstream `monaco.languages.register`/`getLanguages` are thin wrappers over
/// `ModesRegistry` (`standaloneLanguages.ts:34-46`); duplicate ids are not
/// rejected — contributions merge per `_mergeLanguage`: extensions, filenames,
/// patterns, mime types and aliases accumulate, the first mime type wins, a
/// later non-empty alias list renames the language, and later associations win
/// filename/pattern/extension ties because they are appended last.
///
/// Associations are resolved exactly like upstream
/// `languagesAssociations.ts`: path/filename first, then filename patterns,
/// then the longest matching extension, all case-insensitively; a first-line
/// regex is checked only when the path exists but none of the path
/// associations match. Ties are won by the last registered association.
///
/// Also covers upstream `LanguagesRegistry.onDidChange`
/// (`languagesRegistry.ts:70-71,151`) as [onDidChange],
/// `monaco.languages.onLanguage` (`standaloneLanguages.ts:65-76`) as
/// [onLanguage] via [requestRichLanguageFeatures],
/// `monaco.languages.onLanguageEncountered` (`standaloneLanguages.ts:85-96`)
/// as [onLanguageEncountered] via [requestBasicLanguageFeatures]
/// (`languageService.ts:133-150`), `monaco.languages.getEncodedLanguageId`
/// (`standaloneLanguages.ts:49-52`) as [getEncodedLanguageId] backed by
/// [languageIdCodec] (`languagesRegistry.ts:32-64`), and
/// `monaco.languages.setLanguageConfiguration`
/// (`standaloneLanguages.ts:103-113`) as [setLanguageConfiguration].
///
/// The token-provider namespace is covered as well:
/// `monaco.languages.setTokensProvider` (`standaloneLanguages.ts:434-438`) as
/// [setTokensProvider],
/// `monaco.languages.registerTokensProviderFactory`
/// (`standaloneLanguages.ts:408-421`) as [registerTokensProviderFactory], and
/// `monaco.languages.setMonarchTokensProvider`
/// (`standaloneLanguages.ts:446-456`) as an explicit UnsupportedError stub
/// [setMonarchTokensProvider] (the port has no Monarch compiler/lexer).
/// Those APIs write through the [LanguageTokenizationRegistry] attached to
/// this registry (`Monaco.tokenizers`); see [setTokensProvider] for the
/// manual-provider contract and the upstream adapter rules.
class MonacoLanguageRegistry {
  /// Creates a registry from [definitions] (upstream `ModesRegistry`
  /// contributions, in registration order).
  ///
  /// Definitions with the same [MonacoLanguageMetadata.id] are merged like
  /// upstream `LanguagesRegistry._mergeLanguage`: extensions, filenames,
  /// patterns, mime types and aliases accumulate, and each contribution's
  /// associations are appended in contribution order.
  ///
  /// [languageConfigurations] is the registry that
  /// [setLanguageConfiguration] writes to; it defaults to the
  /// standalone-global [defaultLanguageConfigurations] (the registry
  /// controllers use unless given one explicitly).
  MonacoLanguageRegistry(
    Iterable<MonacoLanguageMetadata> definitions, {
    LanguageConfigurationRegistry? languageConfigurations,
    LanguageTokenizationRegistry? tokenizers,
  }) : _builtinContributions = List<MonacoLanguageMetadata>.of(definitions),
       languageConfigurations =
           languageConfigurations ?? defaultLanguageConfigurations,
       _attachedTokenizers = tokenizers {
    _rebuildFromContributions();
  }

  /// The built-in registry used by [Monaco.languages].
  ///
  /// [tokenizers] is the tokenization registry that
  /// [setTokensProvider]/[registerTokensProviderFactory] write through and
  /// that [requestRichLanguageFeatures] asks to resolve a pending lazy
  /// factory. [Monaco] passes its own `tokenizers`; a registry constructed
  /// directly without one lazily creates a private registry so the lifecycle
  /// methods still work.
  factory MonacoLanguageRegistry.builtin({
    LanguageTokenizationRegistry? tokenizers,
  }) => MonacoLanguageRegistry(builtinLanguageMetadata, tokenizers: tokenizers);

  final List<MonacoLanguageMetadata> _builtinContributions;
  /// Registry passed to the constructor (the [Monaco] facade passes its
  /// `tokenizers`), or null when this metadata registry stands alone.
  final LanguageTokenizationRegistry? _attachedTokenizers;
  LanguageTokenizationRegistry? _fallbackTokenizers;

  /// The tokenization registry used by [setTokensProvider] /
  /// [registerTokensProviderFactory] / [requestRichLanguageFeatures].
  LanguageTokenizationRegistry get _tokenizers =>
      _attachedTokenizers ??
      (_fallbackTokenizers ??= LanguageTokenizationRegistry());

  /// Registry receiving `setLanguageConfiguration` registrations.
  ///
  /// Defaults to the standalone-global [defaultLanguageConfigurations], the
  /// same registry `MonacoEditorController` falls back to, so a controller
  /// created through `Monaco.createEditor` sees these configurations and
  /// their disposals through its `languageConfiguration` getter/listener.
  final LanguageConfigurationRegistry languageConfigurations;
  final List<MonacoLanguageMetadata> _dynamicContributions =
      <MonacoLanguageMetadata>[];
  final Map<String, _ResolvedLanguage> _languages =
      <String, _ResolvedLanguage>{};
  final List<_LanguageAssociation> _associations = <_LanguageAssociation>[];
  final Map<String, String> _mimeTypesMap = <String, String>{};
  final Map<String, String> _lowercaseNameMap = <String, String>{};

  /// Upstream `ILanguageService.languageIdCodec`
  /// (`languageService.ts:35-42` → `LanguagesRegistry.languageIdCodec`,
  /// `languagesRegistry.ts:74-86`): the numeric id table behind
  /// [getEncodedLanguageId]. It is seeded with `0` →
  /// [LanguageIdCodec.nullLanguageId] and `1` →
  /// [LanguageIdCodec.plaintextLanguageId]; each language id appearing in
  /// the contribution list is allocated the next number in registration
  /// order (built-ins first, then dynamic [register] calls). The table
  /// persists across registry rebuilds and disposals (upstream never
  /// unregisters), so numbers are stable and append-only.
  final LanguageIdCodec languageIdCodec = LanguageIdCodec();

  final Set<String> _requestedBasicLanguages = <String>{};
  final Set<String> _requestedRichLanguages = <String>{};
  final List<_OnLanguageRequestListener> _onLanguageListeners =
      <_OnLanguageRequestListener>[];
  final List<_OnLanguageRequestListener> _onLanguageEncounteredListeners =
      <_OnLanguageRequestListener>[];
  int _revision = 0;

  /// Upstream `LanguagesRegistry.onDidChange` (`Event<void>`,
  /// `languagesRegistry.ts:70-71,151`), exposed as a disposable
  /// [MonacoEvent]. The payload is the incrementing registry revision (Dart
  /// has no payload-less `Event<void>`).
  ///
  /// Fires after every successful [register] and after a registration is
  /// disposed, once the registry has been re-resolved from its contribution
  /// list. Disposal firing is a port extension: upstream's `ModesRegistry`
  /// disposable removes the definition without notifying its listeners.
  final MonacoEvent<int> onDidChange = MonacoEvent<int>();

  void _rebuildFromContributions() {
    _languages.clear();
    _associations.clear();
    _mimeTypesMap.clear();
    _lowercaseNameMap.clear();
    for (final MonacoLanguageMetadata definition in <MonacoLanguageMetadata>[
      ..._builtinContributions,
      ..._dynamicContributions,
    ]) {
      _merge(definition);
    }
    _rebuildFastPathMaps();
  }

  void _publishDidChange() {
    _revision += 1;
    onDidChange.emit(_revision);
  }

  /// Upstream `monaco.languages.register(language)`
  /// (`standaloneLanguages.ts:34-38` → `ModesRegistry.registerLanguage`).
  ///
  /// Appends [language] to the contribution list and re-resolves the registry
  /// from the full list, exactly like `LanguagesRegistry` rebuilding from
  /// `ModesRegistry.getLanguages()`. Registering an existing id (including a
  /// built-in such as `json` or `plaintext`) does not reject: the
  /// contribution is merged with the earlier ones (see the class docs).
  ///
  /// Upstream `monaco.languages.register` returns `void`; the port returns a
  /// [MonacoSubscription] so a dynamic language can be removed again.
  /// Disposing removes exactly this contribution (by identity; registering
  /// the same metadata object twice yields two independent registrations) and
  /// immediately re-resolves the registry, firing [onDidChange]. Disposing
  /// twice is harmless.
  ///
  /// Port deviation: upstream's `ModesRegistry` disposable removes the
  /// definition from its array but does not fire `onDidChangeLanguages`
  /// (`modesRegistry.ts:40-45`), leaving the language service stale until a
  /// later registration rebuilds it; the port always rebuilds so disposal is
  /// immediately observable.
  MonacoSubscription register(MonacoLanguageMetadata language) {
    if (language.id.isEmpty) {
      throw ArgumentError.value(
        language.id,
        'language.id',
        'must not be empty',
      );
    }
    _dynamicContributions.add(language);
    _rebuildFromContributions();
    _publishDidChange();
    return MonacoSubscription(() {
      if (_dynamicContributions.remove(language)) {
        _rebuildFromContributions();
        _publishDidChange();
      }
    });
  }

  /// Upstream `monaco.languages.getLanguages()`
  /// (`standaloneLanguages.ts:43-46` → `ModesRegistry.getLanguages()`): the
  /// raw `ILanguageExtensionPoint` contributions in registration order, not
  /// the merged per-id view. Built-in contributions come first (in
  /// [builtinLanguageMetadata] order), followed by dynamic registrations in
  /// the order they were registered.
  ///
  /// A language contributed more than once therefore appears more than once
  /// (for example the built-in `jsonc` / `json` TS-package extras), just like
  /// upstream's array of contributions. Use [getRegisteredLanguageIds] for
  /// the merged id list. The returned list is unmodifiable.
  List<MonacoLanguageMetadata> getLanguages() =>
      List<MonacoLanguageMetadata>.unmodifiable(<MonacoLanguageMetadata>[
        ..._builtinContributions,
        ..._dynamicContributions,
      ]);

  /// Upstream `monaco.languages.onLanguage(languageId, callback)`
  /// (`standaloneLanguages.ts:65-76`): invokes [callback] once, the first time
  /// [languageId] is requested for rich language features — in the port, when
  /// a model is created with that language ([Monaco.createModel] /
  /// [MonacoModelService.createModel]) or [Monaco.setModelLanguage] selects
  /// it (upstream `textModel.ts:406,2101` →
  /// `ILanguageService.requestRichLanguageFeatures`,
  /// `languageService.ts:140-150`).
  ///
  /// Like upstream, the subscription disposes itself before invoking
  /// [callback], and subscribing after [languageId] was already requested
  /// never fires. Registering or disposing a language does not fire this
  /// event (`onLanguage` is about model association, not registration); see
  /// [onDidChange] for registration changes. The callback runs at most once
  /// per subscription.
  MonacoSubscription onLanguage(String languageId, void Function() callback) {
    final _OnLanguageRequestListener listener = _OnLanguageRequestListener(
      languageId,
      callback,
    );
    _onLanguageListeners.add(listener);
    return MonacoSubscription(() => _onLanguageListeners.remove(listener));
  }

  /// Upstream `monaco.languages.onLanguageEncountered(languageId, callback)`
  /// (`standaloneLanguages.ts:85-96`, `monaco.d.ts:6683`): invokes [callback]
  /// once, the first time [languageId] is *encountered*, i.e. the first time
  /// basic language features are requested for it
  /// ([requestBasicLanguageFeatures]).
  ///
  /// A language associated with a text model is encountered first: upstream
  /// `ILanguageService.requestRichLanguageFeatures` calls
  /// `requestBasicLanguageFeatures` before firing the rich event
  /// (`languageService.ts:140-150`), so model creation / [setModelLanguage] /
  /// [createEditor] fire every matching [onLanguageEncountered] listener
  /// *before* any matching [onLanguage] listener. Upstream also requests
  /// basic features when tokenization meets an embedded language
  /// (`monarchLexer.ts:878-887`); the port's tokenizers do not call the
  /// language registry yet, so only the model-association path is wired and
  /// `requestBasicLanguageFeatures` is public for tokenizer integrations to
  /// report embedded encounters.
  ///
  /// Like [onLanguage], the subscription disposes itself before invoking
  /// [callback], subscribing after [languageId] was already encountered never
  /// fires, registering or disposing a language does not fire it, and all
  /// listeners for the id fire once in registration order. The callback runs
  /// at most once per subscription.
  MonacoSubscription onLanguageEncountered(
    String languageId,
    void Function() callback,
  ) {
    final _OnLanguageRequestListener listener = _OnLanguageRequestListener(
      languageId,
      callback,
    );
    _onLanguageEncounteredListeners.add(listener);
    return MonacoSubscription(
      () => _onLanguageEncounteredListeners.remove(listener),
    );
  }

  /// Upstream `ILanguageService.requestBasicLanguageFeatures`
  /// (`languageService.ts:133-138`): records the first request for
  /// [languageId] and fires every matching [onLanguageEncountered] listener
  /// once, in registration order. Repeated requests for the same id are
  /// no-ops. The method accepts any id without a registration check,
  /// matching upstream.
  ///
  /// Upstream's basic features are the language-configuration related
  /// features (the workbench's `languageConfigurationExtensionPoint` listens
  /// to this event, `:109`); the port's controllers read configurations from
  /// the shared registry directly, so the observable effect of the request
  /// here is the event. [requestRichLanguageFeatures] calls this first,
  /// exactly like upstream (`languageService.ts:145`); the method is public
  /// so a tokenizer that encounters an embedded language during tokenization
  /// can report it the way `monarchLexer.ts:883` does.
  void requestBasicLanguageFeatures(String languageId) {
    if (!_requestedBasicLanguages.add(languageId)) return;
    for (final _OnLanguageRequestListener listener
        in List<_OnLanguageRequestListener>.of(
          _onLanguageEncounteredListeners,
        )) {
      if (listener.languageId != languageId) continue;
      // Upstream removes the listener before invoking the callback
      // (`standaloneLanguages.ts:90-93`), so a self-dispose or an exception
      // cannot leave it subscribed. A listener disposed earlier in this pass
      // is skipped.
      if (!_onLanguageEncounteredListeners.remove(listener)) continue;
      listener.callback();
    }
  }

  /// Upstream `monaco.languages.getEncodedLanguageId(languageId)`
  /// (`standaloneLanguages.ts:49-52`, `monaco.d.ts:6665`):
  /// `languageService.languageIdCodec.encodeLanguageId(languageId)` — the
  /// number allocated in [languageIdCodec] for [languageId], or `0` for an
  /// unregistered id (upstream `LanguageId.Null`). The codec never falls
  /// back to plaintext; use [languageIdCodec].decodeLanguageId to map a
  /// number back.
  int getEncodedLanguageId(String languageId) =>
      languageIdCodec.encodeLanguageId(languageId);

  /// Upstream `ILanguageService.requestRichLanguageFeatures`
  /// (`languageService.ts:140-150`): records the first request for
  /// [languageId] and fires every matching [onLanguage] listener once, in
  /// registration order. Repeated requests for the same id are no-ops.
  ///
  /// The port calls this for the model's actual language id from model
  /// creation and language changes; it accepts any id (including an explicit
  /// unregistered id kept verbatim, e.g. `dart`), matching upstream's
  /// unvalidated service method.
  ///
  /// Like upstream, the first request asks for basic features first
  /// (`languageService.ts:145` → [requestBasicLanguageFeatures], firing
  /// [onLanguageEncountered]) and then ensures tokenizers are created:
  /// `languageService.ts:148` calls `TokenizationRegistry.getOrCreate(
  /// languageId)` before firing `_onDidRequestRichLanguageFeatures`. The port
  /// does the same through the attached tokenization registry
  /// (`requestFactoryResolution`): a pending lazy factory registered with
  /// [registerTokensProviderFactory] is started (not awaited — the callback
  /// runs immediately, as upstream's fire-and-forget call does), and its
  /// resolution registers the support and fires a change event that
  /// re-tokenizes bound models. When no factory is pending this is a no-op.
  void requestRichLanguageFeatures(String languageId) {
    if (!_requestedRichLanguages.add(languageId)) return;
    // `languageService.ts:145`: `this.requestBasicLanguageFeatures(languageId);`
    requestBasicLanguageFeatures(languageId);
    // `languageService.ts:148`: `TokenizationRegistry.getOrCreate(languageId);`
    _tokenizers.requestFactoryResolution(languageId);
    for (final _OnLanguageRequestListener listener
        in List<_OnLanguageRequestListener>.of(_onLanguageListeners)) {
      if (listener.languageId != languageId) continue;
      // Upstream removes the listener before invoking the callback
      // (`standaloneLanguages.ts:70-73`), so a self-dispose or an exception
      // cannot leave it subscribed. A listener disposed earlier in this pass
      // is skipped.
      if (!_onLanguageListeners.remove(listener)) continue;
      listener.callback();
    }
  }

  void _merge(MonacoLanguageMetadata definition) {
    final String id = definition.id;
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'definition.id', 'must not be empty');
    }
    final bool isNewLanguage = !_languages.containsKey(id);
    final _ResolvedLanguage language = _languages.putIfAbsent(
      id,
      () => _ResolvedLanguage(id),
    );
    if (isNewLanguage) {
      // `languagesRegistry.ts:154-163`: the codec allocates a number the
      // first time a language id appears while building the resolved
      // languages. The codec itself persists across rebuilds, so ids seen in
      // an earlier rebuild keep their number (`register` is a no-op for
      // them) and a disposed dynamic id is not renumbered or recycled.
      languageIdCodec.register(id);
    }

    // `languagesRegistry.ts:181-204`: a contribution without mime types gets
    // the synthetic primary mime `text/x-<id>`; a later contribution without
    // mime types adds that synthetic mime again (harmless for the map).
    final List<String> mimeTypes = definition.mimetypes;
    final String primaryMime = mimeTypes.isNotEmpty
        ? mimeTypes.first
        : 'text/x-$id';
    language.mimetypes.addAll(
      mimeTypes.isNotEmpty ? mimeTypes : <String>[primaryMime],
    );

    for (final String extension in definition.extensions) {
      language.extensions.add(extension);
      _associations.add(_LanguageAssociation(id: id, extension: extension));
    }
    for (final String filename in definition.filenames) {
      language.filenames.add(filename);
      _associations.add(_LanguageAssociation(id: id, filename: filename));
    }
    for (final String pattern in definition.filenamePatterns) {
      language.filenamePatterns.add(pattern);
      _associations.add(_LanguageAssociation(id: id, filenamePattern: pattern));
    }

    // `languagesRegistry.ts:218-232`: anchor with `^` when missing, compile,
    // and skip an invalid regex (upstream warns; the port silently skips).
    final String? firstLine = definition.firstLine;
    if (firstLine != null && firstLine.isNotEmpty) {
      final String anchored = firstLine.startsWith('^')
          ? firstLine
          : '^$firstLine';
      try {
        final RegExp regex = RegExp(anchored);
        _associations.add(_LanguageAssociation(id: id, firstLine: regex));
      } on FormatException {
        // Invalid firstLine contribution: skipped, as upstream does.
      }
    }

    // `languagesRegistry.ts:234-261`: the id is always an alias; a
    // contribution's first alias names the language. Upstream distinguishes
    // `aliases: undefined` (no name change unless the language has none yet,
    // then the id is the fallback) from `aliases: []` (a `[null]` sentinel:
    // the language gets no name and an existing name is left alone). A later
    // non-empty alias list with the same id overwrites the name
    // (`languagesRegistry.test.ts` "issue #5278").
    final List<String>? aliases = definition.aliases;
    language.aliases.add(id);
    if (aliases != null) {
      for (final String alias in aliases) {
        if (alias.isNotEmpty) language.aliases.add(alias);
      }
    }
    if (aliases != null && aliases.isEmpty) {
      // `aliases: []` -> `langAliases = [null]`: no name is assigned.
    } else {
      final bool hasAliases = aliases != null && aliases.isNotEmpty;
      final String bestName = hasAliases
          ? (aliases.first.isEmpty ? id : aliases.first)
          : id;
      if (hasAliases || language.name == null) {
        language.name = bestName;
      }
    }
  }

  void _rebuildFastPathMaps() {
    _mimeTypesMap.clear();
    _lowercaseNameMap.clear();
    for (final _ResolvedLanguage language in _languages.values) {
      for (final String alias in language.aliases) {
        _lowercaseNameMap[alias.toLowerCase()] = language.id;
      }
      for (final String mimeType in language.mimetypes) {
        _mimeTypesMap[mimeType] = language.id;
      }
    }
  }

  /// Upstream `LanguagesRegistry.getRegisteredLanguageIds`.
  List<String> getRegisteredLanguageIds() =>
      List<String>.unmodifiable(_languages.keys);

  /// Upstream `ILanguageService.isRegisteredLanguageId`.
  bool isRegisteredLanguageId(String? languageId) =>
      languageId != null && _languages.containsKey(languageId);

  /// Upstream `ILanguageService.getMimeType`: the first mime type of the
  /// language (its contributed primary mime, or the synthetic
  /// `text/x-<id>`), or `null` for an unknown id.
  String? getMimeType(String languageId) {
    final _ResolvedLanguage? language = _languages[languageId];
    if (language == null || language.mimetypes.isEmpty) return null;
    return language.mimetypes.first;
  }

  /// Upstream `ILanguageService.getExtensions`; empty for an unknown id.
  List<String> getExtensions(String languageId) => List<String>.unmodifiable(
    _languages[languageId]?.extensions ?? const <String>[],
  );

  /// Upstream `ILanguageService.getFilenames`; empty for an unknown id.
  List<String> getFilenames(String languageId) => List<String>.unmodifiable(
    _languages[languageId]?.filenames ?? const <String>[],
  );

  /// The filename patterns contributed for [languageId] (a port getter; the
  /// upstream `ILanguageService` has no public pattern getter).
  List<String> getFilenamePatterns(String languageId) =>
      List<String>.unmodifiable(
        _languages[languageId]?.filenamePatterns ?? const <String>[],
      );

  /// Upstream `LanguagesRegistry.getLanguageIdByMimeType`: exact,
  /// case-sensitive lookup (`languagesRegistry.ts:351-360`).
  String? getLanguageIdByMimeType(String? mimeType) {
    if (mimeType == null || mimeType.isEmpty) return null;
    return _mimeTypesMap[mimeType];
  }

  /// Upstream `LanguagesRegistry.getLanguageIdByLanguageName`: the input is
  /// lowercased and matched against aliases (`languagesRegistry.ts:343-349`).
  String? getLanguageIdByLanguageName(String languageName) =>
      _lowercaseNameMap[languageName.toLowerCase()];

  /// Upstream `LanguagesRegistry.getLanguageName`: the contribution's first
  /// alias, or the language id when no alias was contributed; `null` for an
  /// unknown id.
  String? getLanguageName(String languageId) => _languages[languageId]?.name;

  /// Upstream `ILanguageService.guessLanguageIdByFilepathOrFirstLine` /
  /// `LanguagesRegistry.guessLanguageIdByFilepathOrFirstLine`
  /// (`languageService.ts:99-102`, `languagesRegistry.ts:361-366`).
  ///
  /// [uri] is the port's string model URI ([MonacoModel.id]); [firstLine] is
  /// the first line of the model value (upstream splits at the first `\n`).
  ///
  /// Returns the matched built-in language id, or `null` when nothing
  /// matches. Upstream's registry method returns the pseudo id `'unknown'` in
  /// that case (`languagesAssociations.ts:188`); the port returns `null`
  /// and [resolveCreateModelLanguageId] applies the plaintext fallback.
  ///
  /// Upstream associates by path first: exact filename, then filename
  /// pattern, then longest extension, scanning associations from last
  /// registered to first; the first line is only consulted when the URI has
  /// a non-empty path and no path association matched. A leading U+FEFF on
  /// the first line is stripped before matching
  /// (`languagesAssociations.ts:245-268`).
  String? guessLanguageIdByFilepathOrFirstLine(String? uri, String? firstLine) {
    final String? path = _languageDetectionPath(uri);
    if (path == null || path.isEmpty) return null;
    final String lowerPath = path.toLowerCase();
    final String filename = _basename(lowerPath);
    final _LanguageAssociation? byPath = _associationByPath(
      lowerPath,
      filename,
    );
    if (byPath != null) return byPath.id;
    if (firstLine != null && firstLine.isNotEmpty) {
      return _associationByFirstLine(firstLine);
    }
    return null;
  }

  /// Resolves an explicit language argument that may be a contributed mime
  /// type or a language id, the way the standalone entry points do:
  /// `getLanguageIdByMimeType(language) || language`
  /// (`standaloneEditor.ts:227,242`, `standaloneCodeEditor.ts:475`).
  ///
  /// Returns `null` when [language] is `null` or empty so callers can apply
  /// their own default: `setModelLanguage` uses `PLAINTEXT_LANGUAGE_ID`
  /// (`standaloneEditor.ts:242`), `createEditor` does the same when it has no
  /// model to attach (`standaloneCodeEditor.ts:475`).
  ///
  /// Port deviation (shared by [resolveCreateModelLanguageId]): a non-empty
  /// value that is neither a contributed mime type nor a registered language
  /// id is returned verbatim (e.g. `dart`). Upstream `createById` would
  /// resolve it to `plaintext` (`languageService.ts:124-131`); keeping it
  /// lets custom tokenizer languages keep working across the standalone
  /// facade's entry points.
  String? resolveLanguageIdOrMimeType(String? language) {
    // standaloneEditor.ts:227: `getLanguageIdByMimeType(language) || language`.
    final String? byMimeType = getLanguageIdByMimeType(language);
    if (byMimeType != null) return byMimeType;
    if (language == null || language.isEmpty) return null;
    return language;
  }

  /// Selects the language id for a standalone model, mirroring upstream
  /// `createModel` + `createTextModel` (`standaloneEditor.ts:224-235`,
  /// `standaloneCodeEditor.ts:600-616`), including
  /// `getLanguageIdByMimeType(language) || language`.
  ///
  /// [language] is the explicit language id or mime type (the port's
  /// `languageId` argument); `null` or empty means "infer". [firstLine] is
  /// the model's first line. The result is never empty: no explicit
  /// language and no match selects `plaintext`, matching upstream
  /// `createById`'s fallback for an unknown inference.
  ///
  /// A mime type is mapped to its language id even when another language
  /// also matches the URI/first line (explicit language wins). Port
  /// deviation: an explicit non-empty language string that is neither a
  /// registered mime type nor a registered language id is returned verbatim.
  /// Upstream `createById` would resolve it to `plaintext`
  /// (`languageService.ts:119-130`); keeping it lets custom languages (e.g.
  /// `dart`) use the port's tokenizer registry as before.
  String resolveCreateModelLanguageId({
    String? language,
    String? uri,
    String? firstLine,
  }) {
    // standaloneEditor.ts:227: `getLanguageIdByMimeType(language) || language`.
    final String? explicit = resolveLanguageIdOrMimeType(language);
    if (explicit != null) return explicit;
    // standaloneCodeEditor.ts:600-609: no language id -> first line +
    // `createByFilepathOrFirstLine`; its unknown fallback is plaintext.
    return guessLanguageIdByFilepathOrFirstLine(uri, firstLine) ?? 'plaintext';
  }

  /// Upstream `monaco.languages.setColorMap(colorMap: string[] | null)`
  /// (`standaloneLanguages.ts:370-386`, `monaco.d.ts:6788` — the `languages`
  /// namespace, not `editor`): changes the colour table used for token
  /// colours.
  ///
  /// Supported hex formats are `#RGB`, `#RGBA`, `#RRGGBB` and `#RRGGBBAA`.
  /// Index 0 of the input is ignored; entries from index 1 are converted
  /// with `Color.fromHex` semantics and installed as the standalone-global
  /// override (`Color.fromHex` falls back to `Color.red` for any other
  /// shape). Passing `null` clears the override so the current theme's table
  /// is used again; an empty list is not a clear — upstream builds `[null]`
  /// for it. See [MonacoThemeService.setColorMap] for the exact rules.
  ///
  /// Like the theme itself ([Monaco.setTheme] → `MonacoThemes.setTheme`),
  /// this is standalone-global state: every live [Monaco] facade's tokenizer
  /// registry is updated and announces `changedColorMap: true` with every
  /// registered language, which makes bound model token stores drop their
  /// caches and re-tokenize. [Monaco.setColorMap] and
  /// [MonacoEditorAPI.setColorMap] are aliases for this method.
  void setColorMap(List<String?>? colorMap) =>
      MonacoThemeService.setColorMap(colorMap);

  /// Upstream `monaco.languages.setLanguageConfiguration(languageId,
  /// configuration)` (`standaloneLanguages.ts:103-113`, `monaco.d.ts:6688`):
  /// registers an editing configuration for a registered language and returns
  /// the disposable that removes exactly that registration.
  ///
  /// * Unknown ids throw a `StateError` with upstream's `Cannot set
  ///   configuration for unknown language` message plus the id, mirroring
  ///   upstream after
  ///   `languageService.isRegisteredLanguageId(languageId)`
  ///   (`standaloneLanguages.ts:104-107`). "Registered" means built-in
  ///   metadata or a live [register] contribution.
  /// * The registration goes through [languageConfigurations] with upstream's
  ///   fixed priority `100` (`languageConfigurationService.register(...,
  ///   100)`, `:111-112`): higher than default-priority (`0`) registrations.
  ///   Duplicate `setLanguageConfiguration` calls for one language compose
  ///   like [LanguageConfigurationRegistry.register] — higher priority wins
  ///   per field, equal priorities let the later registration win, undeclared
  ///   fields fall back to lower entries — and disposing the subscription
  ///   removes only its entry, reverting to the previous composition.
  /// * [configuration] is a [MonacoLanguageConfiguration] or a JSON-like map
  ///   decoded from a `language-configuration.json`; see
  ///   [MonacoLanguageConfiguration.fromJson]. Malformed maps throw
  ///   [FormatException] before the registry is touched. The port-internal
  ///   [LanguageConfiguration] is also accepted as-is for port callers (it is
  ///   already in the registry's shape, including the reversed on-enter
  ///   pattern names). Any other value throws [ArgumentError].
  /// * [languageConfigurations] defaults to the standalone-global
  ///   [defaultLanguageConfigurations], the registry controllers use when no
  ///   registry is passed explicitly. A live controller subscribed to that
  ///   registry is notified via its language-configuration change listener
  ///   and re-resolves `languageConfiguration` on registration and disposal.
  ///   A controller constructed with an unrelated explicit registry cannot
  ///   observe registrations made here (port extension point).
  ///
  /// Upstream's `ILanguageConfigurationService` is a process-global
  /// singleton; the port keeps that effective global default while accepting
  /// an explicit registry through the constructor for isolated tests/hosts.
  ///
  /// Field coverage: `colorizedBracketPairs` and the deprecated
  /// `__electricCharacterSupport` are parsed and registered like the typed
  /// configuration upstream registers here
  /// (`standaloneLanguages.ts:103-110`); `__electricCharacterSupport.
  /// docComment` becomes the legacy doc-comment auto-closing pair
  /// (`characterPair.ts:27-31`). Note that upstream's JSON *file* handler
  /// drops the key (`languageConfigurationExtensionPoint.ts:445`) — only
  /// this typed-registration path carries it. The `comments.lineComment`
  /// object form `{comment, noIndent}` is parsed and `noIndent` is carried as
  /// [CommentRule.lineCommentNoIndent] (`languageConfiguration.ts:14-40`);
  /// the line comment command (`lineCommentCommand.ts:119-151`) places the
  /// token in the first column when it is true.
  /// Regex `{pattern, flags}` objects are preserved for `wordPattern`,
  /// `indentationRules`, `onEnterRules`, `folding.markers` and
  /// `autoClosingPairs[].beforeText`, and the editing consumers compile them
  /// with those flags (`i`/`m`/`s`/`u`/`v`; sticky `y` where a single test is
  /// used; `g`/`d` have no per-call effect). `autoCloseBefore`,
  /// `autoClosingPairs[].notIn` and `beforeText` are consumed by the
  /// auto-closing helpers. The registration goes through the registry directly
  /// (upstream calls `ILanguageConfigurationService.register`, which delegates
  /// to the same registry); controllers still subscribe to the registry rather
  /// than the wave125 service layer.
  MonacoSubscription setLanguageConfiguration(
    String languageId,
    Object configuration,
  ) {
    if (!isRegisteredLanguageId(languageId)) {
      throw StateError(
        'Cannot set configuration for unknown language $languageId',
      );
    }
    final MonacoLanguageConfiguration typed;
    if (configuration is MonacoLanguageConfiguration) {
      typed = configuration;
    } else if (configuration is Map) {
      typed = MonacoLanguageConfiguration.fromJson(configuration);
    } else if (configuration is LanguageConfiguration) {
      final void Function() registration = languageConfigurations.register(
        languageId,
        configuration,
        100,
      );
      return MonacoSubscription(registration);
    } else {
      throw ArgumentError.value(
        configuration,
        'configuration',
        'expected a MonacoLanguageConfiguration, a LanguageConfiguration or '
            'a JSON-like Map',
      );
    }
    final void Function() registration = languageConfigurations.register(
      languageId,
      typed.toLanguageConfiguration(),
      100,
    );
    return MonacoSubscription(registration);
  }

  /// Upstream `monaco.languages.setTokensProvider` (`standaloneLanguages.ts:
  /// 429-438`, `monaco.d.ts:6698-6702`): sets the tokens provider for
  /// [languageId], replacing any previous tokenizer for that language (builtin
  /// or user-registered), and returns the disposable that removes it again.
  ///
  /// * Unknown language: throws a [StateError] with upstream's message
  ///   `Cannot set tokens provider for unknown language <id>`, after
  ///   `languageService.isRegisteredLanguageId(languageId)`
  ///   (`standaloneLanguages.ts:431-433`). "Registered" means builtin metadata
  ///   or a live [register] contribution — the same check as
  ///   [setLanguageConfiguration]. An empty id is not registered and throws
  ///   the same error.
  /// * A `Future` (upstream "thenable") is routed to
  ///   [registerTokensProviderFactory] with `{ create: () => provider }`
  ///   (`standaloneLanguages.ts:434-436`), so the provider is resolved
  ///   lazily/memoized just like a factory and a future resolving to null
  ///   leaves the language on the null-tokenization fallback.
  /// * A direct manual provider is adapted and registered synchronously via
  ///   `TokenizationRegistry.register(languageId, adapter)`
  ///   (`standaloneLanguages.ts:437`), which fires the registry change event
  ///   and makes bound models re-tokenize. A [MonacoTokensProvider] uses
  ///   [TokensProviderTokenizationSupport]; a [MonacoEncodedTokensProvider]
  ///   uses [EncodedTokensProviderTokenizationSupport] (the port of
  ///   `EncodedTokenizationSupportAdapter`, `standaloneLanguages.ts:115-139`),
  ///   selected exactly like upstream's `isEncodedTokensProvider`
  ///   (`'tokenizeEncoded' in provider`). A direct `null` is rejected with
  ///   [ArgumentError] (upstream would fail in its adapter).
  /// * Disposal mirrors upstream `TokenizationRegistry.register`'s disposable:
  ///   the support is removed only if it is still the current one, then the
  ///   change event fires. There is no provider stack, so disposing a
  ///   provider that replaced a builtin does not restore the builtin; the
  ///   language falls back to null tokenization. Disposing a superseded
  ///   registration is a no-op. (A pending factory registered separately for
  ///   the same language is not touched by `register`/its disposal, exactly
  ///   like upstream.)
  /// * Upstream accepts a manual `TokensProvider` or an
  ///   `EncodedTokensProvider` (and a thenable of either); both are accepted
  ///   here as [MonacoTokensProvider] / [MonacoEncodedTokensProvider]
  ///   ([MonacoTokenizationProvider] is their shared supertype).
  /// * An encoded provider's `tokenizeEncoded` result is exposed through the
  ///   registered [EncodedTokensProviderTokenizationSupport] (reachable via
  ///   `monaco.tokenizers.encodedSupportFor(languageId)`,
  ///   `monaco.tokenizers.tokenizeEncodedLine` and
  ///   `safeTokenizeEncodedLine`). `Monaco.colorize` /
  ///   `Monaco.colorizeModelLine` consume that encoded stream for encoded
  ///   supports exactly where upstream `Colorizer` calls `tokenizeEncoded`,
  ///   even when the provider also overrides the optional classic `tokenize`.
  ///   The classic path (`Monaco.tokenize`, `tokenizeResult`, the typed model
  ///   stream) uses the provider's optional classic `tokenize` when it
  ///   overrides it; an encoded-only provider makes that path throw
  ///   `UnsupportedError('Not supported!')` — the port of upstream's
  ///   `EncodedTokenizationSupportAdapter.tokenize` error — and the `safe*`
  ///   classic paths fall back to null tokenization. An encoded provider's
  ///   model lines live in the model's encoded token store
  ///   (`TextModelTokenization`: `ModelLineEncodedTokens`, filled through
  ///   `safeTokenizeEncodedLine`; `MonacoModel.tokenization` owns one and
  ///   `Monaco.colorizeModelLine` consumes it), while the typed
  ///   `getLineTokens` stream and editor rendering still read the classic
  ///   `ModelLineTokens` store (null-tokenization fallback for encoded-only
  ///   providers) — that residual is recorded in the audit.
  /// * Wave140: a classic manual provider (like every typed builtin) also has
  ///   an encoded stream. `monaco.tokenizers.encodedSupportFor(languageId)`
  ///   returns a cached [ClassicEncodedTokenizationSupport] wrapper around the
  ///   registered support when the registry has a token theme (`Monaco`
  ///   installs the current standalone theme's `TokenTheme`); its
  ///   `tokenizeEncoded` is upstream
  ///   `TokenizationSupportAdapter.tokenizeEncoded` / `_toBinaryTokens`:
  ///   theme scope match -> foreground/background/font-style ids, standard
  ///   token type bits, the encoded language id and the balanced-brackets
  ///   bit, start-offset pairs with equal adjacent metadata collapsed.
  ///   `supportFor` still returns the classic adapter used by the typed
  ///   `Monaco.tokenize` path, while wave141 makes `Monaco.colorize` /
  ///   `colorizeModelLine` and the classic model encoded store use the
  ///   wrapper too (upstream `Colorizer._actualColorize` calls
  ///   `tokenizeEncoded` for every support).
  ///
  /// `monaco.languages` IS this [MonacoLanguageRegistry], so this method is
  /// the `Monaco.languages.setTokensProvider` entry point; [Monaco] also
  /// documents it as its token-provider API.
  MonacoSubscription setTokensProvider(
    String languageId,
    FutureOr<MonacoTokenizationProvider?> providerOrFuture,
  ) {
    if (!isRegisteredLanguageId(languageId)) {
      throw StateError(
        'Cannot set tokens provider for unknown language $languageId',
      );
    }
    if (providerOrFuture is Future) {
      final Future<MonacoTokenizationProvider?> future =
          providerOrFuture as Future<MonacoTokenizationProvider?>;
      return registerTokensProviderFactory(languageId, () => future);
    }
    final MonacoTokenizationProvider? provider = providerOrFuture;
    if (provider == null) {
      throw ArgumentError.value(
        providerOrFuture,
        'providerOrFuture',
        'expected a MonacoTokensProvider, a MonacoEncodedTokensProvider or '
        'a Future resolving to one',
      );
    }
    final TokenizationSupport support = _createTokenizationSupportAdapter(
      languageId,
      provider,
      _tokensProviderPostfix(languageId),
    );
    final TokenizationRegistration registration = _tokenizers.register(
      languageId,
      support,
    );
    return MonacoSubscription(registration.dispose);
  }

  /// Upstream `monaco.languages.registerTokensProviderFactory`
  /// (`standaloneLanguages.ts:403-421`, `monaco.d.ts:6740-6744`): registers a
  /// lazy [MonacoTokensProviderFactory] for [languageId] and returns the
  /// disposable that removes it.
  ///
  /// * No language-registration check: upstream does not consult
  ///   `ILanguageService` here, so any id is accepted (the registry rejects an
  ///   empty id with [ArgumentError]).
  /// * The factory is wrapped in `LazyTokenizationSupport`
  ///   (`standaloneLanguages.ts:409-419`): `factory()` is not called at
  ///   registration time. It is called once, the first time the language's
  ///   tokenization support is requested and none is registered yet: by
  ///   `Monaco.tokenize`/`tokenizeResult` (which mirror `monaco.editor.tokenize`'s
  ///   un-awaited `TokenizationRegistry.getOrCreate(languageId)` at
  ///   `standaloneEditor.ts:388`), by the first rich-language request for the
  ///   language ([requestRichLanguageFeatures] → `languageService.ts:148`),
  ///   or by an explicit `await monaco.tokenizers.getOrCreate(languageId)`.
  ///   The first synchronous `tokenize` while the factory is pending still
  ///   uses the null-tokenization fallback (upstream does not await either);
  ///   once it resolves the support is registered and later calls use it.
  /// * `factory()` may be synchronous or return a `Future` (upstream
  ///   `ProviderResult`). Returning `null` resolves the factory without
  ///   registering anything: [LanguageTokenizationRegistry.isResolved] becomes
  ///   true and the language stays on the null-tokenization fallback; the
  ///   factory is not retried (`TokenizationSupportFactoryData._create` sets
  ///   `_isResolved = true` before checking the value).
  /// * Registering a factory for a language that already has one disposes the
  ///   old factory data first (a resolved old support is unregistered if still
  ///   current, and a change event fires), then stores the new one
  ///   (`tokenizationRegistry.ts:44-57`). An already registered support is
  ///   not replaced by a factory at resolution time: `getOrCreate` returns
  ///   the support first.
  /// * Disposal removes the factory; a resolved support it registered is
  ///   removed only if still current, and a still-pending factory resolving
  ///   later does not register its support (`TokenizationSupportFactoryData
  ///   ._isDisposed`). Disposing twice is harmless.
  /// * The factory's resolved provider is wrapped in
  ///   [TokensProviderTokenizationSupport] (classic) or
  ///   [EncodedTokensProviderTokenizationSupport] (encoded) with the
  ///   language's token postfix (see [setTokensProvider] and
  ///   `createTokenizationSupportAdapter`, `standaloneLanguages.ts:390-406`),
  ///   picked from the resolved provider type. The upstream branch where the
  ///   factory resolves to a Monarch language definition (`MonarchTokenizer`,
  ///   `standaloneLanguages.ts:417-419`) is not ported; the factory may
  ///   resolve to a [MonacoTokensProvider] or a
  ///   [MonacoEncodedTokensProvider].
  MonacoSubscription registerTokensProviderFactory(
    String languageId,
    MonacoTokensProviderFactory factory,
  ) {
    // Chosen at registration time so replacing a builtin keeps its postfix
    // (e.g. `typescript` -> `ts`, `json` -> `json`).
    final String tokenPostfix = _tokensProviderPostfix(languageId);
    final LazyTokenizationSupport lazyFactory = LazyTokenizationSupport(
      () async {
        // `const result = await Promise.resolve(factory.create()); if (!result)
        // return null;` (`standaloneLanguages.ts:410-412`).
        final MonacoTokenizationProvider? provider = await factory();
        if (provider == null) return null;
        // `return createTokenizationSupportAdapter(languageId, result);`
        return _createTokenizationSupportAdapter(
          languageId,
          provider,
          tokenPostfix,
        );
      },
    );
    final TokenizationRegistration registration = _tokenizers.registerFactory(
      languageId,
      lazyFactory,
    );
    return MonacoSubscription(registration.dispose);
  }

  /// `createTokenizationSupportAdapter` (`standaloneLanguages.ts:390-406`):
  /// picks the encoded adapter for a [MonacoEncodedTokensProvider] and the
  /// classic adapter otherwise.
  TokenizationSupport _createTokenizationSupportAdapter(
    String languageId,
    MonacoTokenizationProvider provider,
    String tokenPostfix,
  ) {
    if (provider is MonacoEncodedTokensProvider) {
      return EncodedTokensProviderTokenizationSupport(
        languageId: languageId,
        provider: provider,
        tokenPostfix: tokenPostfix,
      );
    }
    return TokensProviderTokenizationSupport(
      languageId: languageId,
      provider: provider as MonacoTokensProvider,
      tokenPostfix: tokenPostfix,
    );
  }

  /// Upstream `monaco.languages.setMonarchTokensProvider`
  /// (`standaloneLanguages.ts:446-456`, `monaco.d.ts:6720-6724`) is NOT
  /// available: the port has no Monarch compiler (`monarchCompile.ts`) or
  /// `MonarchTokenizer` (`monarchLexer.ts`); its builtin languages use
  /// hand-written tokenizers instead. The upstream signature is kept so
  /// callers get a clear [UnsupportedError] rather than a missing method, and
  /// the gap is recorded in the porting audit (`MON-CORE-01`).
  ///
  /// [languageDef] is typed `Object` because the port has no
  /// `IMonarchLanguage` value type. A thenable/definition is never inspected
  /// or registered. Use [setTokensProvider] or
  /// [registerTokensProviderFactory] with a [MonacoTokensProvider] or a
  /// [MonacoEncodedTokensProvider] instead.
  MonacoSubscription setMonarchTokensProvider(
    String languageId,
    Object languageDef,
  ) {
    throw UnsupportedError(
      'monaco.languages.setMonarchTokensProvider is not available in the '
      'Flutter port: the Monarch compiler/lexer is not ported. Use '
      'Monaco.languages.setTokensProvider or '
      'Monaco.languages.registerTokensProviderFactory with a '
      'MonacoTokensProvider or MonacoEncodedTokensProvider for '
      '"$languageId".',
    );
  }

  /// The postfix the manual-provider adapter records on its tokens: the
  /// existing support's [TokenizationSupport.tokenPostfix] for [languageId]
  /// when there is one (so a provider replacing the builtin TypeScript
  /// tokenizer keeps `ts` scopes, JSON keeps `json`), otherwise the language
  /// id itself; the empty postfix of the builtin `plaintext` tokenizer is
  /// replaced by the language id so a manual plaintext provider still has a
  /// usable postfix.
  String _tokensProviderPostfix(String languageId) {
    final TokenizationSupport? existing = _tokenizers.supportFor(languageId);
    final String postfix = existing?.tokenPostfix ?? languageId;
    return postfix.isEmpty ? languageId : postfix;
  }

  _LanguageAssociation? _associationByPath(String path, String filename) {
    _LanguageAssociation? filenameMatch;
    _LanguageAssociation? patternMatch;
    _LanguageAssociation? extensionMatch;
    // `languagesAssociations.ts:198-202`: scan from the last registered
    // association backwards so later registrations win ties.
    for (int i = _associations.length - 1; i >= 0; i--) {
      final _LanguageAssociation association = _associations[i];

      // First: exact name match (case-insensitive, the filename is lowercased).
      final String? exactName = association.filename;
      if (exactName != null && filename == exactName.toLowerCase()) {
        filenameMatch = association;
        break;
      }

      // Second: longest filename pattern match.
      final String? pattern = association.filenamePattern;
      if (pattern != null &&
          (patternMatch == null ||
              pattern.length > patternMatch.filenamePattern!.length)) {
        final String target = association.patternOnPath ? path : filename;
        if (association.patternRegExp!.hasMatch(target)) {
          patternMatch = association;
        }
      }

      // Third: longest extension match.
      final String? extension = association.extension;
      if (extension != null &&
          (extensionMatch == null ||
              extension.length > extensionMatch.extension!.length)) {
        if (filename.endsWith(extension.toLowerCase())) {
          extensionMatch = association;
        }
      }
    }
    return filenameMatch ?? patternMatch ?? extensionMatch;
  }

  String? _associationByFirstLine(String firstLine) {
    String line = firstLine;
    if (startsWithUTF8BOM(line)) line = line.substring(1);
    if (line.isEmpty) return null;
    // `languagesAssociations.ts:246-264`: last registered firstLine wins.
    for (int i = _associations.length - 1; i >= 0; i--) {
      final RegExp? firstLineMatch = _associations[i].firstLine;
      if (firstLineMatch == null) continue;
      if (firstLineMatch.hasMatch(line)) return _associations[i].id;
    }
    return null;
  }
}

class _ResolvedLanguage {
  _ResolvedLanguage(this.id);

  final String id;
  String? name;
  final List<String> aliases = <String>[];
  final List<String> extensions = <String>[];
  final List<String> filenames = <String>[];
  final List<String> filenamePatterns = <String>[];
  final List<String> mimetypes = <String>[];
}

/// One `onLanguage(languageId, callback)` subscription; identity is the
/// subscription, so the same callback may be subscribed twice independently.
class _OnLanguageRequestListener {
  _OnLanguageRequestListener(this.languageId, this.callback);

  final String languageId;
  final void Function() callback;
}

class _LanguageAssociation {
  _LanguageAssociation({
    required this.id,
    this.extension,
    this.filename,
    String? filenamePattern,
    this.firstLine,
  }) : filenamePattern = filenamePattern,
       patternOnPath = filenamePattern != null && filenamePattern.contains('/'),
       patternRegExp = filenamePattern == null
           ? null
           : _globToRegExp(filenamePattern);

  final String id;
  final String? extension;
  final String? filename;
  final String? filenamePattern;
  final RegExp? firstLine;
  final bool patternOnPath;
  final RegExp? patternRegExp;
}

/// Translate the glob subset used by built-in `filenamePatterns` into a
/// case-insensitive regexp.
///
/// Supported (upstream `glob.ts` semantics): `*` matches any run of
/// non-`/` characters, `**` matches any run including `/`, `**/` matches zero
/// or more leading path segments, and `?` matches one non-`/` character.
/// Everything else is literal. `{a,b}` alternation and `[...]` character
/// classes are documented as unsupported (no built-in pattern uses them).
RegExp _globToRegExp(String pattern) {
  final StringBuffer regex = StringBuffer('^');
  int i = 0;
  while (i < pattern.length) {
    final String char = pattern[i];
    if (char == '*') {
      if (i + 1 < pattern.length && pattern[i + 1] == '*') {
        i += 2;
        if (i < pattern.length && pattern[i] == '/') {
          regex.write(r'(?:.*/)?');
          i++;
        } else {
          regex.write('.*');
        }
      } else {
        regex.write(r'[^/]*');
        i++;
      }
    } else if (char == '?') {
      regex.write(r'[^/]');
      i++;
    } else {
      regex.write(_escapeRegExpChar(char));
      i++;
    }
  }
  regex.write(r'$');
  return RegExp(regex.toString(), caseSensitive: false);
}

String _escapeRegExpChar(String char) {
  const String special = r'\.^$+()[]{}|';
  return special.contains(char) ? '\\$char' : char;
}

/// Upstream `languagesAssociations.ts:139-162`: derive the path used for
/// language detection from the model URI.
///
/// The port's model identity is a string; Dart's [Uri] supplies the scheme and
/// decoded path. `file:` uses its decoded path (upstream `fsPath`), every other
/// scheme its `path`, `data:` its `label:` metadata, and
/// `vscode-notebook-cell:` no path at all. Returns `null` when the URI has no
/// usable path (upstream then resolves to `unknown`, without first-line
/// matching).
String? _languageDetectionPath(String? uri) {
  if (uri == null || uri.isEmpty) return null;
  if (uri.length > 5 && uri.substring(0, 5).toLowerCase() == 'data:') {
    return _dataUriLabel(uri);
  }
  final Uri? parsed = Uri.tryParse(uri);
  if (parsed == null) return null;
  if (parsed.scheme.toLowerCase() == 'vscode-notebook-cell') return null;
  final String rawPath = parsed.path;
  try {
    return Uri.decodeComponent(rawPath);
  } on ArgumentError {
    return rawPath;
  }
}

/// Upstream `DataUri.parseMetaData(resource).get('label')`
/// (`src/vs/base/common/resources.ts:423-444`) on the raw `data:` string: the
/// metadata lives between the first and last `;` as `key:value` properties.
String? _dataUriLabel(String uri) {
  final int schemeEnd = uri.indexOf(':');
  if (schemeEnd < 0) return null;
  final String rest = uri.substring(schemeEnd + 1);
  final int firstSemicolon = rest.indexOf(';');
  final int lastSemicolon = rest.lastIndexOf(';');
  if (firstSemicolon < 0 || lastSemicolon <= firstSemicolon) return null;
  final String meta = rest.substring(firstSemicolon + 1, lastSemicolon);
  for (final String property in meta.split(';')) {
    final List<String> parts = property.split(':');
    if (parts.length < 2) continue;
    final String key = parts[0];
    final String value = parts[1];
    if (key != 'label' || value.isEmpty) continue;
    try {
      return Uri.decodeComponent(value);
    } on ArgumentError {
      return value;
    }
  }
  return null;
}

/// Basename of a lowercased path (`src/vs/base/common/path.ts` `basename`,
/// posix flavour): trailing slashes are ignored.
String _basename(String path) {
  int end = path.length;
  while (end > 1 && path[end - 1] == '/') {
    end--;
  }
  final String trimmed = path.substring(0, end);
  final int slash = trimmed.lastIndexOf('/');
  final int backslash = trimmed.lastIndexOf(r'\');
  final int index = slash > backslash ? slash : backslash;
  return index < 0 ? trimmed : trimmed.substring(index + 1);
}

/// One model owned by [MonacoModelService].
///
/// Mirrors the lifecycle of an upstream `ITextModel`:
///   * [id] is the model URI and identity (`getModel(id)`);
///   * [languageId] behaves like `ITextModel.setLanguage`: writing the same id
///     is a no-op, a change notifies the owning service and therefore
///     `Monaco.onDidChangeModelLanguage`;
///   * [tokenization] is the model-level tokenization part
///     (`ITextModel.tokenization`): it holds the classic and encoded token
///     stores, is reset by content edits and language switches, and is bound
///     to the facade's tokenization registry on first encoded use (see
///     [Monaco.colorizeModelLine]);
///   * [dispose] removes the model from its service, fires
///     `onWillDisposeModel` once and releases an owned [Document]. This works
///     even when the model was not destroyed through the service, like
///     upstream `model.dispose()`.
class MonacoModel implements DiffTextModel {
  MonacoModel({
    required this.id,
    required this.document,
    required String languageId,
    bool ownsDocument = false,
    this.encodedLanguageIdEncoder,
    void Function(MonacoModel model)? onDispose,
    void Function(
      MonacoModel model,
      String oldLanguageId,
      String newLanguageId,
    )?
    onLanguageChanged,
  }) : _ownsDocument = ownsDocument,
       _onDispose = onDispose,
       _onLanguageChanged = onLanguageChanged,
       _languageId = languageId {
    // Upstream `TextModel._onDidChangeContent` -> `_invalidateLineTokens`.
    document.addContentListener(_handleDocumentContentChanged);
  }

  @override
  final String id;

  @override
  final Document document;
  final bool _ownsDocument;

  /// Upstream `ILanguageService.languageIdCodec.encodeLanguageId`: the 8-bit
  /// language slot the encoded store's null-tokenization fallback uses.
  /// [Monaco.createModel] passes the facade's codec; a model built directly
  /// through [MonacoModelService] has none and encodes to
  /// `LanguageId.nullId` (`0`).
  final int Function(String languageId)? encodedLanguageIdEncoder;
  final void Function(MonacoModel model)? _onDispose;
  final void Function(
    MonacoModel model,
    String oldLanguageId,
    String newLanguageId,
  )?
  _onLanguageChanged;
  String _languageId;
  bool _disposed = false;

  TextModelTokenization? _tokenization;
  TextModel? _tokenizationModel;

  /// 1:1: `ITextModel.tokenization` — the model-level tokenization part
  /// (`common/model/tokens/tokenizationTextModelPart.ts`).
  ///
  /// Created lazily on first use over a `TextModel.wrap(document)` view (the
  /// standalone model predates this part; the view is not attached/disposed so
  /// the document stays owned by [MonacoModel]). It owns the classic
  /// `ModelLineTokens` store and the encoded [ModelLineEncodedTokens] store;
  /// [Monaco.colorizeModelLine] reads it for encoded languages, and content
  /// edits, language switches and registry changes invalidate it. The encoded
  /// store's `nullTokenizeEncoded` fallback gets the facade's language codec
  /// through [encodedLanguageIdEncoder].
  TextModelTokenization get tokenization {
    TextModelTokenization? tokenization = _tokenization;
    if (tokenization == null) {
      // Preserve the document's auto-whitespace flag: `TextModel.wrap`
      // assigns its option back onto the shared document.
      final TextModel view = TextModel.wrap(
        document,
        languageId: _languageId,
        trimAutoWhitespace: document.trimAutoWhitespace,
      );
      _tokenizationModel = view;
      tokenization =
          TextModelTokenization(view)
            ..encodedLanguageIdEncoder = encodedLanguageIdEncoder;
      _tokenization = tokenization;
    }
    return tokenization;
  }

  @override
  bool get isDisposed => _disposed;

  /// User-facing URI; Monaco uses the model URI as its identity.
  String get uri => id;

  /// Upstream `ITextModel.getLanguageId` / `setLanguage`.
  String get languageId => _languageId;

  set languageId(String value) {
    if (_languageId == value) return;
    final String oldLanguageId = _languageId;
    _languageId = value;
    // `TextModel.setLanguage`: reset the token store before notifying, so the
    // bound tokenization part drops both cached prefixes and then adopts the
    // new language's support.
    _tokenization?.resetTokenization();
    final TextModel? view = _tokenizationModel;
    if (view != null && view.languageId != value) view.setLanguage(value);
    _onLanguageChanged?.call(this, oldLanguageId, value);
  }

  void _handleDocumentContentChanged(DocumentContentChangedEvent event) {
    _tokenization?.handleContentChanged(event);
  }

  void dispose() {
    if (_disposed) return;
    final void Function(MonacoModel model)? onDispose = _onDispose;
    if (onDispose != null) {
      // Route through the owning service so the model is removed from the
      // service and `onWillDisposeModel` fires exactly once.
      onDispose(this);
      return;
    }
    _markDisposed();
    _disposeOwnedDocument();
  }

  void _markDisposed() {
    if (_disposed) return;
    _disposed = true;
    document.removeContentListener(_handleDocumentContentChanged);
    // Keep the part reachable (like `TextModel.dispose` keeps its
    // `tokenization`), but release its support, caches and registry binding.
    _tokenization?.dispose();
  }

  void _disposeOwnedDocument() {
    if (_ownsDocument) document.dispose();
  }
}

class MonacoModelService {
  final Map<String, MonacoModel> _models = <String, MonacoModel>{};
  final List<void Function(MonacoModel)> _onCreate =
      <void Function(MonacoModel)>[];
  final List<void Function(MonacoModel)> _onWillDispose =
      <void Function(MonacoModel)>[];
  final List<void Function(MonacoModel, String)> _onLanguage =
      <void Function(MonacoModel, String)>[];

  void addCreateListener(void Function(MonacoModel) listener) =>
      _onCreate.add(listener);
  void addWillDisposeListener(void Function(MonacoModel) listener) =>
      _onWillDispose.add(listener);
  void addLanguageListener(void Function(MonacoModel, String) listener) =>
      _onLanguage.add(listener);

  /// Creates a model and registers it under [id] (the model URI).
  ///
  /// Upstream `ModelService.createModel` throws when a model with the same URI
  /// already exists (`ModelService: Cannot add model because it already
  /// exists!`); [StateError] is the Dart equivalent.
  ///
  /// Upstream `ModelService.createModel` receives an already-selected
  /// language; standalone `createModel` (the [Monaco.createModel] /
  /// [MonacoEditorAPI.createModel] facade) performs the mime-type/URI/first-
  /// line language inference before delegating here. Calling this service
  /// method directly therefore keeps the explicit default `'plaintext'` and
  /// does not infer a language.
  ///
  /// [encodedLanguageIdEncoder] is the upstream
  /// `ILanguageService.languageIdCodec.encodeLanguageId` hook the model's
  /// [MonacoModel.tokenization] encoded store uses for `nullTokenizeEncoded`
  /// fallback metadata; [Monaco.createModel] passes
  /// `Monaco.languages.getEncodedLanguageId`. Without it the model has no
  /// codec and encodes to `LanguageId.nullId` (`0`).
  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
    int Function(String languageId)? encodedLanguageIdEncoder,
  }) {
    if (_models.containsKey(id)) {
      throw StateError(
        'ModelService: Cannot add model because it already exists! ($id)',
      );
    }
    final MonacoModel model = MonacoModel(
      id: id,
      document: document ?? Document.create(text),
      languageId: languageId,
      ownsDocument: document == null,
      encodedLanguageIdEncoder: encodedLanguageIdEncoder,
      onDispose: _handleModelDisposed,
      onLanguageChanged: _handleLanguageChanged,
    );
    _models[id] = model;
    for (final void Function(MonacoModel) listener
        in List<void Function(MonacoModel)>.of(_onCreate)) {
      listener(model);
    }
    return model;
  }

  MonacoModel? getModel(String id) => _models[id];
  Iterable<MonacoModel> get models => _models.values;

  /// Upstream `ITextModel.setLanguage`: a same-language write is a no-op and
  /// does not fire a language-change event.
  ///
  /// This service method receives an already-selected language id (upstream
  /// `model.setLanguage(languageService.createById(...))`); the standalone
  /// [Monaco.setModelLanguage] facade performs the mime-type mapping and the
  /// `plaintext` default before delegating here.
  void setModelLanguage(MonacoModel model, String languageId) {
    model.languageId = languageId;
  }

  /// Destroys the model registered under [id] (upstream `destroyModel`):
  /// removes it, disposes it and fires `onWillDisposeModel` once.
  void removeModel(String id) {
    final MonacoModel? model = _models[id];
    if (model == null) return;
    model.dispose();
  }

  void _handleModelDisposed(MonacoModel model) {
    final bool registered = identical(_models[model.id], model);
    if (registered) _models.remove(model.id);
    model._markDisposed();
    try {
      if (registered) {
        for (final void Function(MonacoModel) listener
            in List<void Function(MonacoModel)>.of(_onWillDispose)) {
          listener(model);
        }
      }
    } finally {
      model._disposeOwnedDocument();
    }
  }

  void _handleLanguageChanged(
    MonacoModel model,
    String oldLanguageId,
    String newLanguageId,
  ) {
    // A model that was already removed/disposed keeps its own language value
    // but no longer emits service-level events (upstream removes the model's
    // listeners when it is disposed).
    if (!identical(_models[model.id], model)) return;
    for (final void Function(MonacoModel, String) listener
        in List<void Function(MonacoModel, String)>.of(_onLanguage)) {
      listener(model, newLanguageId);
    }
  }

  void dispose() {
    for (final String id in List<String>.of(_models.keys)) {
      removeModel(id);
    }
    _models.clear();
    _onCreate.clear();
    _onWillDispose.clear();
    _onLanguage.clear();
  }
}

/// A created diff editor pair, mirroring upstream `IDiffEditor`.
///
/// In this Flutter port the widget side is `SemiDiffEditor`; the facade owns
/// the two controllers/models, the diff-editor options and the width-based
/// layout state. The options it applies to the inner controllers follow
/// upstream `DiffEditorEditors`:
///
///   * original `readOnly = !originalEditable`; modified `readOnly` follows
///     the editor options (`diffEditor.originalEditable`, `editor.readOnly`);
///   * `diffWordWrap` overrides `wordWrap` on both editors (`off` / `on`);
///     `inherit` keeps the editor's `wordWrap`;
///   * `folding` is disabled, `minimap` is disabled, `codeLens` follows
///     `diffCodeLens` and `stickyScroll` is disabled while
///     `hideUnchangedRegions.enabled` is on (`_adjustOptionsForSubEditor`);
///   * `accessibilityVerbose` appends the navigation tip to the aria labels.
///
/// `getOriginalEditor` / `getModifiedEditor` return the controllers;
/// `renderSideBySide`, `renderSideBySideInAutomaticMode`,
/// `temporaryInlineMode` and `resetWidthBasedLayout` read/control the
/// [layoutController] (pass `diff.layoutController` to `SemiDiffEditor` to
/// share the state with the widget). `goToDiff` and the accessible diff viewer
/// methods execute the upstream command ids on the modified controller, which
/// a hosting widget registers while mounted.

/// 1:1 with upstream `IDiffEditorViewState` (`editorCommon.ts`): each inner
/// editor's serializable view state plus the diff model's serialized state.
///
/// `MonacoEditorViewState` is the port's `ICodeEditorViewState` (selections,
/// scroll offsets, collapsed folds). The port has no separate
/// `contributionsState`.
class DiffEditorViewState {
  const DiffEditorViewState({
    required this.original,
    required this.modified,
    this.modelState,
  });

  final MonacoEditorViewState? original;
  final MonacoEditorViewState? modified;

  /// The serialized unchanged-region state (`DiffEditorViewModel.serializeState`).
  ///
  /// 1:1: `diffEditorWidget.ts` `saveViewState()` stores
  /// `this._diffModel.get()?.serializeState()` here and `restoreViewState()`
  /// passes it to `restoreSerializedState`. The port's collapse/reveal state
  /// lives in the `SemiDiffEditor` widget, which publishes it through
  /// [MonacoDiffEditor.modelStateHandle]; while no widget is attached this
  /// stays `null`, like upstream without a diff model.
  final DiffEditorModelState? modelState;

  @override
  String toString() =>
      'DiffEditorViewState(original: $original, modified: $modified, '
      'modelState: $modelState)';
}

class MonacoDiffEditor extends ChangeNotifier {
  MonacoDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    required this.originalController,
    required this.modifiedController,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
    DiffEditorLayoutController? layoutController,
    EditorScrollState? scrollState,
    IDocumentDiffProvider? diffProvider,
    this.diffDebounce = Duration.zero,
  }) : _original = original,
       _modified = modified,
       _editorOptions = options ?? MonacoEditorOptions.defaults,
       _diffOptions = diffOptions ?? DiffEditorOptions(),
       _ownsScrollState = scrollState == null,
       _ownsDiffProvider = diffProvider == null,
       _diffProvider =
           diffProvider ??
           DocumentDiffProvider(
             diffAlgorithm: (diffOptions ?? DiffEditorOptions()).diffAlgorithm,
           ) {
    // Both panes are row-aligned and share one scroll model (upstream's
    // synchronized scrolling); a host can pass its own state so the widget and
    // the API observe the same offsets (`saveViewState` / `restoreViewState`).
    this.scrollState = scrollState ?? EditorScrollState();
    final DiffEditorLayoutController layout =
        layoutController ?? DiffEditorLayoutController();
    _ownsLayout = layoutController == null;
    this.layoutController = layout;
    layout.updateOptions(_diffOptions, notify: false);
    _syncSimpleDiff();
    layout.addListener(_onLayoutChanged);
    _applyControllerOptions();
    // Upstream `DiffEditorWidget` owns one `DiffEditorViewModel` per model pair:
    // `_diffModelSrc = disposableObservableValue<RefCounted<DiffEditorViewModel>>`
    // created from `createViewModel(model)`. The port's facade creates the view
    // model here and replaces it on `setModel` / `setDiffModel`.
    _diffViewModel = _createDiffViewModel(_original, _modified);
    _ownsDiffModel = true;
    _diffModelListener = _handleDiffModelUpdated;
    _diffViewModel!.onDidUpdateDiff.addListener(_diffModelListener!);
    diffOptionsHandle.update(_diffOptions, notify: false);
  }

  /// Upstream `IDiffEditor.getModel()?.original`: the original model.
  ///
  /// Upstream's model pair lives on the `DiffEditorViewModel`
  /// (`_diffModel.get()?.model`) and is replaced through `setModel` /
  /// `setDiffModel`, which also re-points both inner editors' models. The port
  /// keeps the pair in mutable fields and mirrors that swap onto the fixed
  /// controllers (`MonacoEditorController.setModel`), so a hosting
  /// `SemiDiffEditor` rebuilds through its `MonacoEditorChange.model`
  /// notification.
  MonacoModel get original => _original;

  /// Upstream `IDiffEditor.getModel()?.modified`: the modified model.
  MonacoModel get modified => _modified;

  MonacoModel _original;
  MonacoModel _modified;

  /// The async diff provider owned by this facade's default view model
  /// (`WorkerBasedDocumentDiffProvider` upstream, resolved through
  /// `IDiffProviderFactoryService`).
  final IDocumentDiffProvider _diffProvider;
  final bool _ownsDiffProvider;

  /// The debounce of `DiffEditorViewModel`'s content-change recompute
  /// (`diffEditorViewModel.ts`: `new RunOnceScheduler(..., 200)`).
  ///
  /// Upstream hard-codes 200 ms there because each computation is a worker
  /// round trip. The port's provider computes synchronously and coalesces
  /// consecutive schedules into one microtask, so `Duration.zero` (the default)
  /// recomputes on the next microtask and needs no timer — a documented
  /// deviation from the upstream 200 ms. Set a nonzero duration for exact
  /// scheduler parity, or in tests that assert the debounce.
  final Duration diffDebounce;

  /// `_diffModelSrc` / `_diffModel` (`DiffEditorWidget`): the current view
  /// model, replaced by [setModel] / [setDiffModel].
  DiffEditorViewModel? _diffViewModel;

  /// Whether the current view model is owned by this facade (created by
  /// [createViewModel]/[setModel]) rather than adopted caller-owned
  /// ([setDiffModel]).
  bool _ownsDiffModel = false;

  /// The `onDidUpdateDiff` subscription on [_diffViewModel].
  void Function()? _diffModelListener;

  final _VoidNotifier _onDidChangeModelNotifier = _VoidNotifier();
  final _VoidNotifier _onDidUpdateDiffNotifier = _VoidNotifier();
  final MonacoEditorController originalController;
  final MonacoEditorController modifiedController;

  /// Diff-specific options (`IDiffEditorOptions`).
  DiffEditorOptions get diffOptions => _diffOptions;
  DiffEditorOptions _diffOptions;

  /// Upstream `DiffEditorWidget._options`: the shared observable diff options.
  ///
  /// Pass it to the hosting `SemiDiffEditor` (`diffOptionsHandle:
  /// diff.diffOptionsHandle`) so [updateOptions]'s `diffOptions` reach the
  /// mounted widget in place (`DiffEditorOptionsHandle`) — the widget recomputes
  /// its diff model and re-renders without the host rebuilding it, exactly like
  /// upstream forwarding to `this._options.updateOptions(changedOptions)`.
  ///
  /// The handle always carries the facade's current [diffOptions]; only the
  /// widget-side options are consumed in place: computation-class options
  /// (`ignoreTrimWhitespace`, `maxComputationTime`, `diffAlgorithm`,
  /// `experimental.showMoves` and `hideUnchangedRegions.contextLineCount` /
  /// `minimumLineCount`) recompute the diff, render-class options
  /// (`hideUnchangedRegions.enabled` / `revealLineCount`,
  /// `experimental.showEmptyDecorations`, `renderIndicators`,
  /// `renderMarginRevertIcon`, `renderGutterMenu`, `accessibilityVerbose`,
  /// `onlyShowAccessibleDiffViewer`, `diffWordWrap`, `enableSplitViewResizing`,
  /// `splitViewDefaultRatio`) only re-render, and layout-class options stay on
  /// [layoutController] (updated next to this handle by [updateOptions]).
  final DiffEditorOptionsHandle diffOptionsHandle = DiffEditorOptionsHandle();

  /// Editor options the inner controllers are built from (`IEditorOptions`).
  MonacoEditorOptions get editorOptions => _editorOptions;
  MonacoEditorOptions _editorOptions;

  /// Width-based layout state, shareable with `SemiDiffEditor`.
  late final DiffEditorLayoutController layoutController;
  late final bool _ownsLayout;

  /// Shared vertical/horizontal scroll state of both panes.
  ///
  /// Pass it to the hosting `SemiDiffEditor`
  /// (`scrollState:`), otherwise the widget owns a private one and
  /// [saveViewState] can only report selection state.
  late final EditorScrollState scrollState;
  late final bool _ownsScrollState;

  /// View-level handle for the original pane.
  ///
  /// Pass `handle: diff.originalHandle` to the hosting `SemiCodeEditor` so
  /// [saveViewState] / [restoreViewState] capture the real scroll offset and
  /// collapsed folds; while unattached the API falls back to the controller's
  /// selections and the shared [scrollState].
  final SemiCodeEditorHandle originalHandle = SemiCodeEditorHandle();

  /// View-level handle for the modified pane (see [originalHandle]).
  final SemiCodeEditorHandle modifiedHandle = SemiCodeEditorHandle();

  /// The unchanged-region state handle, shared with a hosting
  /// `SemiDiffEditor` (`modelStateHandle: diff.modelStateHandle`).
  ///
  /// 1:1 with `IDiffEditor.saveViewState()`'s `modelState` slot
  /// (`diffEditorWidget.ts`, `diffEditorViewModel.ts` `serializeState` /
  /// `restoreSerializedState`). While no widget is attached the handle has no
  /// state, and `saveViewState` reports `modelState: null` like upstream does
  /// without a diff model.
  final DiffEditorModelStateHandle modelStateHandle =
      DiffEditorModelStateHandle();

  /// The content-size handle shared with a hosting `SemiDiffEditor`.
  ///
  /// 1:1 with upstream `DiffEditorWidget.onDidContentSizeChange`
  /// (`diffEditorEditors.ts:128-137` fires `{contentWidth, contentHeight,
  /// contentWidthChanged, contentHeightChanged}` with
  /// `contentWidth = original.getContentWidth() + modified.getContentWidth() +
  /// ENTIRE_DIFF_OVERVIEW_WIDTH(30)`). Pass `diff.contentSizeHandle` to the
  /// hosting `SemiDiffEditor` (`contentSizeHandle: diff.contentSizeHandle`) so
  /// [onDidContentSizeChange] / [getContentWidth] observe the mounted view's
  /// sizes.
  final DiffContentSizeHandle contentSizeHandle = DiffContentSizeHandle();

  /// The compare-selection handle (`DiffEditorViewModel.movedTextToCompare`),
  /// shared with a hosting `SemiDiffEditor`
  /// (`movedBlockCompareHandle: diff.movedBlockCompareHandle`).
  ///
  /// 1:1 with `DiffEditorViewModel.movedTextToCompare` + `DiffEditorWidget
  /// .exitCompareMove()`. While no widget is attached the handle stores the
  /// selection itself, so [movedTextToCompare] / [exitCompareMove] /
  /// [contextKeyValues]' `comparingMovedCode` still behave like upstream's view
  /// model (which exists without a mounted DOM widget too).
  final DiffMovedBlockCompareHandle movedBlockCompareHandle =
      DiffMovedBlockCompareHandle();

  bool _disposed = false;

  // Cache for the compact-mode simple-diff check.
  String? _cachedSimpleOriginal;
  String? _cachedSimpleModified;
  bool _cachedSimpleDiff = false;

  /// `IDiffEditor.ignoreTrimWhitespace`.
  bool get ignoreTrimWhitespace => _diffOptions.ignoreTrimWhitespace;

  /// `IDiffEditor.maxComputationTime`.
  int get maxComputationTime => _diffOptions.maxComputationTime;

  /// `IDiffEditor.renderSideBySide`: the effective layout (width fallback,
  /// compact mode and `temporaryInlineMode` included).
  bool get renderSideBySide {
    _syncSimpleDiff();
    return layoutController.renderSideBySide;
  }

  /// `IDiffEditor.renderSideBySideInAutomaticMode`: what automatic width-based
  /// layout would choose for the current width / compact mode.
  bool get renderSideBySideInAutomaticMode {
    _syncSimpleDiff();
    return layoutController.renderSideBySideInAutomaticMode;
  }

  /// `IDiffEditor.temporaryInlineMode`: `true` while a smooth resize pins the
  /// inline layout above the breakpoint.
  bool get temporaryInlineMode => layoutController.temporaryInlineMode;

  /// Upstream `IDiffEditor.getOriginalEditor()`.
  MonacoEditorController getOriginalEditor() => originalController;

  /// Upstream `IDiffEditor.getModifiedEditor()`.
  MonacoEditorController getModifiedEditor() => modifiedController;

  /// Upstream `IDiffEditor.getModel()` (`IDiffEditorModel`).
  ({MonacoModel original, MonacoModel modified}) getModel() =>
      (original: original, modified: modified);

  /// `DiffEditorWidget.onDidChangeModel`: fired when [setModel] /
  /// [setDiffModel] replace the diff model.
  ///
  /// Upstream derives it from the `_diffModel` observable
  /// (`Event.fromObservableLight(this._diffModel)`), which changes only when the
  /// view model object changes, i.e. on `setModel` / `setDiffModel` — editing a
  /// model's content does not fire it.
  Listenable get onDidChangeModel => _onDidChangeModelNotifier;

  /// `IDiffEditor.onDidUpdateDiff` (`diffEditorWidget.ts`):
  /// `Event.fromObservableLight(this._diffValue)`.
  ///
  /// Fired when the view model commits a new diff state: the initial
  /// computation, a content edit (debounced by [diffDebounce]), an option change
  /// the computation depends on ([updateOptions]) or an
  /// `IDocumentDiffProvider.onDidChange`.
  Listenable get onDidUpdateDiff => _onDidUpdateDiffNotifier;

  /// Upstream `DiffEditorWidget.createViewModel(model)`.
  ///
  /// Creates the async view model for [original] / [modified] (defaulting to
  /// the current models) on the facade's [IDocumentDiffProvider] and
  /// [DiffEditorOptions]. The returned view model is caller-owned; pass it back
  /// to [setDiffModel] to keep one computation shared across diff widgets.
  DiffEditorViewModel createViewModel({
    MonacoModel? original,
    MonacoModel? modified,
  }) => _createDiffViewModel(original ?? _original, modified ?? _modified);

  /// Upstream `DiffEditorWidget.setModel(model: IDiffEditorModel)`.
  ///
  /// 1:1 flow: `_editors.original.setModel(vm.model.original)`,
  /// `_editors.modified.setModel(vm.model.modified)` and
  /// `_diffModelSrc.set(RefCounted.create(this.createViewModel(model)))`. The
  /// port swaps the models, re-points both inner controllers
  /// (`MonacoEditorController.setModel`, which also fires
  /// `MonacoEditorChange.model` for a hosting `SemiDiffEditor`) and replaces the
  /// view model, so the diff is recomputed asynchronously.
  ///
  /// Switching to the same model pair is a no-op, like upstream's
  /// `if (this._diffModel.get() !== viewModel?.object)` guard.
  void setModel(MonacoModel original, MonacoModel modified) {
    if (_disposed) return;
    if (identical(original, _original) && identical(modified, _modified)) {
      return;
    }
    _replaceDiffModel(
      _createDiffViewModel(original, modified),
      owned: true,
      notifyModelChanged: true,
    );
  }

  /// Upstream `DiffEditorWidget.setDiffModel(viewModel)`.
  ///
  /// Adopts an external [DiffEditorViewModel] (created with [createViewModel]).
  /// The adopted model stays caller-owned — the facade does not dispose it.
  ///
  /// Deviation: upstream accepts `RefCounted<IDiffEditorViewModel> | null`
  /// (`setDiffModel(null)` clears both inner editors' models); the port's two
  /// inner controllers are bound for the facade's lifetime and [original] /
  /// [modified] are non-nullable, so the no-model state is not representable.
  /// Use [setModel] to change the diffed documents.
  void setDiffModel(DiffEditorViewModel viewModel) {
    if (_disposed) return;
    _replaceDiffModel(viewModel, owned: false, notifyModelChanged: true);
  }

  /// Reports a measured width.
  ///
  /// [smoothResizeStartWidth] mirrors upstream: the width at which the ongoing
  /// smooth resize began. Pass `null` for a one-shot layout change.
  void setWidth(double width, {double? smoothResizeStartWidth}) {
    if (_disposed) return;
    _syncSimpleDiff();
    layoutController.setWidth(
      width,
      smoothResizeStartWidth: smoothResizeStartWidth,
    );
  }

  /// Upstream `IDiffEditor.resetWidthBasedLayout()`: leaves a temporary inline
  /// layout and returns to automatic width-based rendering.
  void resetWidthBasedLayout() {
    if (_disposed) return;
    layoutController.resetWidthBasedLayout();
  }

  /// Upstream `IDiffEditor.goToDiff('next' | 'previous')`.
  ///
  /// Dispatches `workbench.action.compareEditor.nextChange` /
  /// `previousChange` on the modified controller (registered by the hosting
  /// widget). Returns whether a handler ran.
  bool goToDiff({required bool next}) => modifiedController.executeCommand(
    next
        ? 'workbench.action.compareEditor.nextChange'
        : 'workbench.action.compareEditor.previousChange',
  );

  /// Upstream `IDiffEditor.accessibleDiffViewerNext`.
  bool accessibleDiffViewerNext() => modifiedController.executeCommand(
    'editor.action.accessibleDiffViewer.next',
  );

  /// Upstream `IDiffEditor.accessibleDiffViewerPrev`.
  bool accessibleDiffViewerPrev() => modifiedController.executeCommand(
    'editor.action.accessibleDiffViewer.prev',
  );

  /// Upstream `IDiffEditor.getLineChanges()` (`diffEditorWidget.ts`).
  ///
  /// Deprecated upstream in favour of `getDiffComputationResult().changes2`;
  /// returns the legacy `ILineChange` list (insertions/deletions use the
  /// zero-line convention, see `toLineChanges`). Upstream returns `null`
  /// while no diff model is available; the port always has a model, so it
  /// returns `null` only after [dispose].
  ///
  /// Deviation: upstream reads the *committed* view-model state
  /// (`this._diffModel.get()?.diff.get()`), which can lag an edit until the
  /// worker round trip finishes; the port's computers are synchronous, so the
  /// result is computed from the inner editors' current documents and is
  /// always up to date.
  List<ILineChange>? getLineChanges() {
    if (_disposed) return null;
    return toLineChanges(_computeLinesDiff().changes);
  }

  /// Upstream `IDiffEditor.getDiffComputationResult()` (`diffEditorWidget.ts`).
  ///
  /// The legacy and modern change lists, byte-wise `identical` and the
  /// `quitEarly` timeout flag. See [DiffComputationResult] for the `moves`
  /// field, which upstream exposes on the internal diff state only.
  ///
  /// Deviation (see [getLineChanges]): computed synchronously from the current
  /// documents instead of returning the last committed
  /// `DiffEditorViewModel.diff` state.
  DiffComputationResult? getDiffComputationResult() {
    if (_disposed) return null;
    final List<String> originalLines = _currentOriginalLines();
    final List<String> modifiedLines = _currentModifiedLines();
    final LinesDiff diff = _computeLinesDiff(
      originalLines: originalLines,
      modifiedLines: modifiedLines,
    );
    return DiffComputationResult.fromLinesDiff(
      diff,
      identical: _linesIdentical(originalLines, modifiedLines),
    );
  }

  // ---------------------------------------------------------------------------
  // Editability (`diffEditor.originalEditable` + the inner editors' `readOnly`)
  // ---------------------------------------------------------------------------

  /// `diffEditorOriginalWritable`: the original pane is writable iff
  /// `diffEditor.originalEditable` is on.
  ///
  /// 1:1: `components/diffEditorEditors.ts` `_adjustOptionsForLeftHandSide`:
  /// `result.readOnly = !this._options.originalEditable.get()` — the editor
  /// `readOnly` option does *not* affect the original pane.
  bool get originalWritable => _diffOptions.originalEditable;

  /// `diffEditorModifiedWritable`: the modified pane is writable iff the inner
  /// editors' `readOnly` is off.
  ///
  /// 1:1: `_adjustOptionsForRightHandSide` keeps the editor options' `readOnly`
  /// (no override), and `diffEditorWidget.ts` binds
  /// `diffEditorModifiedWritable` to `!readOnly`.
  bool get modifiedWritable => !_editorOptions.readOnly;

  /// The diff editor's context-key values (`MonacoDiffEditor.applyContextKeys`).
  ///
  /// `isInDiffEditor` defaults to `true` (the diff editor's scoped context key
  /// service upstream always has it set); the pane-focus and viewer keys are
  /// supplied by the caller because they describe the hosting widget, not the
  /// headless facade.
  DiffEditorContextKeyValues contextKeyValues({
    bool isInDiffEditor = true,
    bool isInDiffLeftEditor = false,
    bool isInDiffRightEditor = false,
    bool accessibleDiffViewerVisible = false,
  }) {
    _syncSimpleDiff();
    final List<String> originalLines = _currentOriginalLines();
    final List<String> modifiedLines = _currentModifiedLines();
    final LinesDiff diff = _computeLinesDiff(
      originalLines: originalLines,
      modifiedLines: modifiedLines,
    );
    return DiffEditorContextKeyValues(
      renderSideBySide: layoutController.renderSideBySide,
      renderSideBySideInAutomaticMode:
          layoutController.renderSideBySideInAutomaticMode,
      temporaryInlineMode: layoutController.temporaryInlineMode,
      couldShowInlineViewBecauseOfSize:
          layoutController.couldShowInlineViewBecauseOfSize,
      originalEditable: _diffOptions.originalEditable,
      readOnly: _editorOptions.readOnly,
      hasChanges: diff.changes.isNotEmpty,
      isInEmbeddedEditor: _diffOptions.isInEmbeddedEditor,
      isInDiffEditor: isInDiffEditor,
      isInDiffLeftEditor: isInDiffLeftEditor,
      isInDiffRightEditor: isInDiffRightEditor,
      // `diffEditorWidget.ts`: `bindContextKey(EditorContextKeys.comparingMovedCode,
      // ..., reader => !!this._diffModel.read(reader)?.movedTextToCompare.read(reader))`.
      comparingMovedCode: comparingMovedCode,
      accessibleDiffViewerVisible: accessibleDiffViewerVisible,
      originalUri: original.id,
      modifiedUri: modified.id,
    );
  }

  /// Applies the inner editors' own context keys (`MonacoEditorController.
  /// applyContextKeys`) and then the diff editor's overlay
  /// (`applyDiffEditorContextKeys`), which is what the upstream
  /// `DiffEditorWidget` does for its two inner editors.
  void applyContextKeys(
    ContextKeyService context, {
    bool isInDiffEditor = true,
    bool isInDiffLeftEditor = false,
    bool isInDiffRightEditor = false,
    bool accessibleDiffViewerVisible = false,
  }) {
    if (_disposed) return;
    originalController.applyContextKeys(context);
    modifiedController.applyContextKeys(context);
    applyDiffEditorContextKeys(
      context,
      contextKeyValues(
        isInDiffEditor: isInDiffEditor,
        isInDiffLeftEditor: isInDiffLeftEditor,
        isInDiffRightEditor: isInDiffRightEditor,
        accessibleDiffViewerVisible: accessibleDiffViewerVisible,
      ),
    );
  }

  /// Upstream `IDiffEditor.saveViewState()` (`diffEditorWidget.ts`).
  ///
  /// Captures both inner editors' view states (cursor state, scroll offsets and
  /// collapsed folds) through [originalHandle] / [modifiedHandle] when a widget
  /// attached them; unattached panes fall back to the controller selections
  /// plus the shared [scrollState]. `modelState` (the collapsed unchanged
  /// regions) is not published by the widget yet and stays `null`.
  DiffEditorViewState saveViewState() {
    if (_disposed) {
      return const DiffEditorViewState(original: null, modified: null);
    }
    return DiffEditorViewState(
      original: _savePaneViewState(originalHandle, originalController),
      modified: _savePaneViewState(modifiedHandle, modifiedController),
      modelState: modelStateHandle.saveModelState(),
    );
  }

  /// Upstream `IDiffEditor.restoreViewState(state)`.
  ///
  /// Requires both pane states (upstream guards on `s.original && s.modified`);
  /// attached panes restore through their handles (cursor state first, scroll
  /// after the next frame, as the port's editor does), unattached panes restore
  /// the controller selections and the shared [scrollState] directly.
  void restoreViewState(DiffEditorViewState state) {
    if (_disposed) return;
    final MonacoEditorViewState? originalState = state.original;
    final MonacoEditorViewState? modifiedState = state.modified;
    if (originalState == null || modifiedState == null) return;
    _restorePaneViewState(originalHandle, originalController, originalState);
    _restorePaneViewState(modifiedHandle, modifiedController, modifiedState);
    // 1:1: `diffEditorWidget.ts` restores the untouched-region state *after* the
    // two inner editors, and only when the saved state carried one.
    if (state.modelState != null) {
      modelStateHandle.restoreModelState(state.modelState);
    }
  }

  /// `diffEditor.collapseAllUnchangedRegions`
  /// (`DiffEditorWidget.collapseAllUnchangedRegions()`).
  ///
  /// Returns whether a mounted `SemiDiffEditor` consumed the command (through
  /// [modelStateHandle]); without one there is no unchanged-region view state to
  /// change.
  bool collapseAllUnchangedRegions() =>
      modelStateHandle.collapseAllUnchangedRegions();

  /// `diffEditor.showAllUnchangedRegions`
  /// (`DiffEditorWidget.showAllUnchangedRegions()`).
  bool showAllUnchangedRegions() => modelStateHandle.showAllUnchangedRegions();

  /// `DiffEditorViewModel.movedTextToCompare`: the moved block currently
  /// selected for comparison (the moved-block `Compare` action's state), or
  /// `null`.
  ///
  /// 1:1: `movedBlocksLinesFeature.ts` `actionCompare` sets
  /// `model.movedTextToCompare` to the clicked move and back to `undefined` on a
  /// second click; `diffEditorWidget.ts` binds the `comparingMovedCode` context
  /// key to `!!movedTextToCompare` and `exitCompareMove()` clears it.
  MovedText? get movedTextToCompare =>
      movedBlockCompareHandle.movedTextToCompare;

  /// `EditorContextKeys.comparingMovedCode`
  /// (`!!this._diffModel.read(reader)?.movedTextToCompare.read(reader)`).
  bool get comparingMovedCode => movedBlockCompareHandle.comparingMovedCode;

  /// Upstream `DiffEditorWidget.exitCompareMove()`
  /// (`model.movedTextToCompare.set(undefined, undefined)`), i.e. the
  /// `diffEditor.exitCompareMove` command / Escape keybinding.
  ///
  /// Returns whether a compare selection was active (upstream's command has the
  /// `comparingMovedCode` precondition, so it is a no-op otherwise).
  bool exitCompareMove() => movedBlockCompareHandle.exitCompareMove();

  /// `diffEditor.toggleCollapseUnchangedRegions`
  /// (`ToggleCollapseUnchangedRegions` in `commands.ts`).
  ///
  /// Upstream flips the `diffEditor.hideUnchangedRegions.enabled` *configuration
  /// value*; the port's matching `DiffEditorOptions` field is flipped and the
  /// unchanged-region view state is collapsed/expanded accordingly (the feature
  /// collapses regions once enabled, `hideUnchangedRegionsFeature.ts`).
  void toggleCollapseUnchangedRegions() {
    if (_disposed) return;
    final bool enabled = _diffOptions.hideUnchangedRegions.enabled;
    updateOptions(
      diffOptions: _diffOptions.copyWith(
        hideUnchangedRegions: _diffOptions.hideUnchangedRegions.copyWith(
          enabled: !enabled,
        ),
      ),
    );
    if (enabled) {
      modelStateHandle.showAllUnchangedRegions();
    } else {
      modelStateHandle.collapseAllUnchangedRegions();
    }
  }

  /// Upstream `IDiffEditor.waitForDiff()` (`diffEditorWidget.ts`).
  ///
  /// 1:1: `const diffModel = this._diffModel.get(); if (!diffModel) return;
  /// await diffModel.waitForDiff();` — waits for the view model's in-flight
  /// computation (`isDiffUpToDate`). The provider backend is synchronous
  /// (no web worker), so the future normally completes within a microtask, but
  /// it does await a pending debounce/option/provider recompute.
  Future<void> waitForDiff() async {
    if (_disposed) return;
    await _diffViewModel?.waitForDiff();
  }

  /// Upstream `IDiffEditor.getContentHeight()` (`diffEditorWidget.ts:495-497`
  /// -> `DiffEditorEditors.getContentHeight()`, `diffEditorEditors.ts:44-46`):
  /// `Math.max(modified.getContentHeight(), original.getContentHeight())`.
  ///
  /// The port reads the per-pane `SemiCodeEditorHandle`s (`contentHeight`,
  /// reported by the inner `MonacoEditorView`s) and takes their maximum.
  double getContentHeight() => diffContentHeight(
    originalContentHeight: originalHandle.contentHeight,
    modifiedContentHeight: modifiedHandle.contentHeight,
  );

  /// Upstream `IDiffEditor.getContentWidth()` — the diff editor's content
  /// width is the two inner editors' content widths plus the overview rulers
  /// (`diffEditorEditors.ts:129`): `original.getContentWidth() +
  /// modified.getContentWidth() + ENTIRE_DIFF_OVERVIEW_WIDTH(30)`.
  ///
  /// When a `SemiDiffEditor` with [contentSizeHandle] is mounted the widget's
  /// reported value is used (exact per-pane measured widths); otherwise the
  /// pane handles' `contentWidth` are summed (the mounted `SemiCodeEditor`
  /// handles the host passed to both panes).
  double getContentWidth() {
    if (_disposed) return 0;
    final DiffContentSizeChangedEvent? current = contentSizeHandle.current;
    if (current != null) return current.contentWidth;
    return diffContentWidth(
      originalContentWidth: originalHandle.contentWidth,
      modifiedContentWidth: modifiedHandle.contentWidth,
    );
  }

  /// Upstream `IDiffEditor.onDidContentSizeChange`
  /// (`diffEditorWidget.ts:71` -> `diffEditorEditors.ts:128-137`), an event
  /// whose payload is `IContentSizeChangedEvent {contentWidth, contentHeight,
  /// contentWidthChanged, contentHeightChanged}`.
  ///
  /// The port exposes the [contentSizeHandle] itself (a `ChangeNotifier`), so
  /// listeners use `addListener` and read the payload from
  /// `contentSizeHandle.current` (a [DiffContentSizeChangedEvent]). The event
  /// fires only when the diff content size actually changed.
  Listenable get onDidContentSizeChange => contentSizeHandle;

  /// Upstream `IDiffEditor.mapToOtherSide()` (`diffEditorWidget.ts`).
  ///
  /// The source is the focused inner editor; the destination selection is the
  /// source selection translated through the diff mappings (`translatePosition`,
  /// `utils.ts`). Mapping flips when the source is the modified side.
  ({MonacoEditorController destination, Range? destinationSelection})
  mapToOtherSide() {
    final bool isModifiedFocus = modifiedHandle.hasFocus;
    final MonacoEditorController source = isModifiedFocus
        ? modifiedController
        : originalController;
    final MonacoEditorController destination = isModifiedFocus
        ? originalController
        : modifiedController;
    Range? destinationSelection;
    final Selection sourceSelection = source.primarySelection;
    final List<DetailedLineRangeMapping> mappings = _computeLinesDiff().changes;
    final List<DetailedLineRangeMapping> translated = isModifiedFocus
        ? <DetailedLineRangeMapping>[
            for (final DetailedLineRangeMapping m in mappings) m.flip(),
          ]
        : mappings;
    final Range start = translatePosition(
      sourceSelection.getStartPosition(),
      translated,
    );
    final Range end = translatePosition(
      sourceSelection.getEndPosition(),
      translated,
    );
    destinationSelection = Range(
      start.startLineNumber,
      start.startColumn,
      end.startLineNumber,
      end.startColumn,
    );
    return (
      destination: destination,
      destinationSelection: destinationSelection,
    );
  }

  /// Upstream `DiffEditorWidget.switchSide()`: moves focus and the translated
  /// selection to the other inner editor.
  void switchSide() {
    if (_disposed) return;
    final ({MonacoEditorController destination, Range? destinationSelection})
    mapped = mapToOtherSide();
    if (mapped.destination == modifiedController) {
      modifiedHandle.focus();
    } else {
      originalHandle.focus();
    }
    final Range? selection = mapped.destinationSelection;
    if (selection != null) {
      mapped.destination.setSelections(<Selection>[
        Selection(
          selection.startLineNumber,
          selection.startColumn,
          selection.endLineNumber,
          selection.endColumn,
        ),
      ]);
    }
  }

  /// Upstream `IDiffEditor.revealFirstDiff()` (`diffEditorWidget.ts`).
  ///
  /// Upstream waits for the diff, then `_goTo(diffs[0])`: it moves the modified
  /// editor's cursor to the first change's start and reveals the change
  /// centered (`revealRangeInCenter`). The port computes the diff
  /// synchronously, sets the modified cursor the same way, then:
  ///   * with [modifiedHandle] attached, reveals the change range centered
  ///     through the handle (which owns the shared scroll offset);
  ///   * otherwise dispatches the port-internal [revealFirstDiffCommandId]
  ///     command, which a mounted widget can handle.
  void revealFirstDiff() {
    if (_disposed) return;
    final LinesDiff diff = _computeLinesDiff();
    if (diff.changes.isEmpty) return;
    final LineRange modified = diff.changes.first.modified;
    modifiedController.setSelections(<Selection>[
      Selection.collapsed(Position(modified.startLineNumber, 1)),
    ]);
    if (modifiedHandle.isAttached) {
      modifiedHandle.revealRange(
        Range(modified.startLineNumber, 1, modified.endLineNumberExclusive, 1),
        revealType: MonacoRevealType.center,
      );
      return;
    }
    modifiedController.executeCommand(revealFirstDiffCommandId);
  }

  // ---------------------------------------------------------------------------
  // Revert chain (`IDiffEditor.revert` / `revertRangeMappings` /
  // `revertFocusedRangeMappings`, `diffEditorWidget.ts`)
  // ---------------------------------------------------------------------------

  /// Upstream `IDiffEditor.revert(diff: LineRangeMapping)`
  /// (`diffEditorWidget.ts`): replaces the mapping's `modified` line range with
  /// `original.getValueInRange(diff.original.toExclusiveRange())` on the
  /// modified editor, wrapped in the editor's undo stops.
  ///
  /// Upstream guards on `model.isDiffUpToDate`; the port computes the diff
  /// synchronously, so the guard is always satisfied. Returns whether the
  /// document changed (a read-only modified editor rejects the edit, like
  /// upstream's `executeEdits`).
  bool revert(DetailedLineRangeMapping diff) {
    if (_disposed) return false;
    return applyDiffRevertEdits(modifiedController, <DiffRevertEdit>[
      revertEditForMapping(diff, _currentOriginalLines()),
    ]);
  }

  /// Upstream `IDiffEditor.revertRangeMappings(diffs: RangeMapping[])`
  /// (`diffEditorWidget.ts`): one edit per inner range mapping, used by the
  /// selection revert of the glyph-margin button and the `diffEditor.revert`
  /// toolbar context.
  bool revertRangeMappings(List<RangeMapping> diffs) {
    if (_disposed) return false;
    return applyDiffRevertEdits(
      modifiedController,
      revertEditsForRangeMappings(diffs, _currentOriginalLines()),
    );
  }

  /// Upstream `IDiffEditor.revertFocusedRangeMappings()`
  /// (`diffEditorWidget.ts`): reverts every mapping whose modified line range
  /// intersects the modified editor's selection (or the collapsed cursor).
  ///
  /// Upstream additionally requires `modifiedEditor.hasTextFocus()`. The
  /// headless facade cannot observe pane focus, so the caller states it with
  /// [hasTextFocus]; a hosting `SemiDiffEditor` applies the same precondition
  /// when it handles the `diffEditor.revert` command.
  bool revertFocusedRangeMappings({bool hasTextFocus = true}) {
    if (_disposed || !hasTextFocus) return false;
    final Selection primary = modifiedController.primarySelection;
    return applyDiffRevertEdits(
      modifiedController,
      revertEditsForFocusedRangeMappings(
        mappings: _computeLinesDiff().changes,
        originalLines: _currentOriginalLines(),
        selectionRange: primary.getRange(),
      ),
    );
  }

  /// `diffEditor.toggleUseInlineViewWhenSpaceIsLimited`
  /// (`ToggleUseInlineViewWhenSpaceIsLimited` in `commands.ts`).
  ///
  /// Upstream's action flips the `diffEditor.useInlineViewWhenSpaceIsLimited`
  /// *configuration value*; the port's equivalent is the matching
  /// `DiffEditorOptions` field, so this method flips it and re-applies the
  /// layout state — `DiffEditorOptions.updateOptions` resets a temporary inline
  /// layout when that option changes, exactly as upstream does.
  void toggleUseInlineViewWhenSpaceIsLimited() {
    if (_disposed) return;
    updateOptions(
      diffOptions: _diffOptions.copyWith(
        useInlineViewWhenSpaceIsLimited:
            !_diffOptions.useInlineViewWhenSpaceIsLimited,
      ),
    );
  }

  /// `diffEditor.toggleShowMovedCodeBlocks` (`ToggleShowMovedCodeBlocks`).
  ///
  /// Flips `diffEditor.experimental.showMoves`. Moves are only requested when
  /// the effective layout is side by side (`diffEditorOptions.ts` `showMoves` =
  /// `experimental.showMoves && renderSideBySide`), which
  /// `getDiffComputationResult().moves` reflects.
  void toggleShowMovedCodeBlocks() {
    if (_disposed) return;
    updateOptions(
      diffOptions: _diffOptions.copyWith(
        experimental: _diffOptions.experimental.copyWith(
          showMoves: !_diffOptions.experimental.showMoves,
        ),
      ),
    );
  }

  /// Replaces the editor / diff options and re-applies them to the inner
  /// controllers and the layout state.
  ///
  /// Unlike upstream's partial `updateOptions`, a provided [diffOptions]
  /// replaces the previous diff options as a whole; use
  /// `diff.diffOptions.copyWith(...)` to change individual fields. Passing
  /// `null` keeps that group unchanged.
  void updateOptions({
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
  }) {
    if (_disposed) return;
    final DiffEditorOptions previousDiffOptions = _diffOptions;
    if (options != null) _editorOptions = options;
    if (diffOptions != null) {
      _diffOptions = diffOptions;
      // The simple-diff result depends on ignoreTrimWhitespace /
      // maxComputationTime as well as the text; drop the cache.
      _cachedSimpleOriginal = null;
      _cachedSimpleModified = null;
    }
    _applyControllerOptions();
    layoutController.updateOptions(_diffOptions);
    _syncSimpleDiff(notify: true);
    if (diffOptions != null) {
      // `diffEditorViewModel.ts` reads the diff provider from
      // `IDiffProviderFactoryService.createDiffProvider({diffAlgorithm})`, so
      // an algorithm change creates a new provider and recomputes the diff.
      // The port's provider keeps the algorithm as a mutable option
      // (`WorkerBasedDocumentDiffProvider.setOptions`) and fires
      // `onDidChange`, which makes the view model recompute.
      _syncDiffProviderAlgorithm(previousDiffOptions);
      _updateDiffModelOptions();
      // `diffEditorWidget.ts` `updateOptions` forwards the changed options to
      // the shared options object (`this._options.updateOptions(changedOptions)`);
      // a mounted `SemiDiffEditor` reads it through [diffOptionsHandle] and
      // re-applies the computation-class options in place.
      diffOptionsHandle.update(_diffOptions);
    }
    notifyListeners();
  }

  /// Pushes a `diffEditor.diffAlgorithm` change into the provider (upstream
  /// rebuilds the provider from the factory service instead).
  ///
  /// Only the port's own `DocumentDiffProvider` exposes the algorithm as an
  /// option (`setOptions`); for a caller-injected provider the algorithm is
  /// the caller's responsibility (upstream's factory creates one provider per
  /// algorithm too).
  void _syncDiffProviderAlgorithm(DiffEditorOptions previous) {
    if (previous.diffAlgorithm == _diffOptions.diffAlgorithm) return;
    final IDocumentDiffProvider provider = _diffProvider;
    if (provider is DocumentDiffProvider) {
      provider.setOptions(diffAlgorithm: _diffOptions.diffAlgorithm);
    }
  }

  /// Re-reads the computation options in the view model
  /// (`diffEditorViewModel.ts`: `ignoreTrimWhitespace`, `maxComputationTimeMs`,
  /// `showMoves`). Layout-only options only re-render.
  void _updateDiffModelOptions() {
    _diffViewModel?.updateOptions(
      options: _diffOptions,
      computeMoves:
          _diffOptions.experimental.showMoves && _diffOptions.renderSideBySide,
    );
  }

  void _onLayoutChanged() {
    if (!_disposed) notifyListeners();
  }

  /// `DiffEditorWidget.createViewModel(model)` result for a model pair.
  ///
  /// `computeMoves` is `diffEditorOptions.ts`'s `showMoves`
  /// (`experimental.showMoves && renderSideBySide`), the flag
  /// `diffEditorViewModel.ts` forwards to the provider.
  DiffEditorViewModel _createDiffViewModel(
    MonacoModel original,
    MonacoModel modified,
  ) => DiffEditorViewModel(
    model: DiffEditorModel(original: original, modified: modified),
    diffProvider: _diffProvider,
    options: _diffOptions,
    computeMoves:
        _diffOptions.experimental.showMoves && _diffOptions.renderSideBySide,
    debounce: diffDebounce,
  );

  /// `_diffModelSrc.set(...)`: swaps the view model, re-points both inner
  /// controllers at the new model pair and fires [onDidChangeModel].
  void _replaceDiffModel(
    DiffEditorViewModel? next, {
    required bool owned,
    required bool notifyModelChanged,
  }) {
    if (identical(_diffViewModel, next)) return;
    // `setDiffModel` accepts a typed view model; the port additionally has to
    // recover the `MonacoModel` handles (for `getModel()` and the controllers),
    // so validate before disposing the previous view model.
    final DiffEditorModel? nextModel = next?.model;
    final MonacoModel? nextOriginal = nextModel == null
        ? null
        : _requireMonacoModel(nextModel.original, 'original');
    final MonacoModel? nextModified = nextModel == null
        ? null
        : _requireMonacoModel(nextModel.modified, 'modified');

    final DiffEditorViewModel? previous = _diffViewModel;
    final void Function()? listener = _diffModelListener;
    if (previous != null && listener != null) {
      previous.onDidUpdateDiff.removeListener(listener);
    }
    if (previous != null && _ownsDiffModel) previous.dispose();
    _diffViewModel = next;
    _ownsDiffModel = owned;
    _diffModelListener = null;

    if (next != null) {
      _original = nextOriginal!;
      _modified = nextModified!;
      // `DiffEditorWidget.setDiffModel`: `if (currentModel?.model.original !==
      // vm?.model.original || currentModel?.model.modified !==
      // vm?.model.modified) this._options.resetWidthBasedLayout(tx);` — a new
      // model pair leaves a smooth-resize temporary inline layout.
      final bool documentsChanged =
          previous != null &&
          (!identical(
                previous.model.original.document,
                nextOriginal.document,
              ) ||
              !identical(
                previous.model.modified.document,
                nextModified.document,
              ));
      if (documentsChanged) layoutController.resetWidthBasedLayout();
      if (!identical(originalController.model, nextOriginal.document)) {
        originalController.setModel(
          nextOriginal.document,
          languageId: nextOriginal.languageId,
        );
      }
      if (!identical(modifiedController.model, nextModified.document)) {
        modifiedController.setModel(
          nextModified.document,
          languageId: nextModified.languageId,
        );
      }
      _cachedSimpleOriginal = null;
      _cachedSimpleModified = null;
      _diffModelListener = _handleDiffModelUpdated;
      next.onDidUpdateDiff.addListener(_diffModelListener!);
    }
    if (notifyModelChanged) {
      _onDidChangeModelNotifier.emit();
      notifyListeners();
    }
  }

  void _handleDiffModelUpdated() {
    if (!_disposed) _onDidUpdateDiffNotifier.emit();
  }

  /// Recovers the `MonacoModel` behind a view model's `DiffTextModel`.
  ///
  /// The view model's `model` is typed with the diff layer's `DiffTextModel`;
  /// `MonacoModel implements DiffTextModel`, so a model built through
  /// [createViewModel] always satisfies this. A view model built by a host over
  /// some other `DiffTextModel` cannot back the facade's `getModel()` /
  /// controllers, so it is rejected with a clear error.
  MonacoModel _requireMonacoModel(DiffTextModel model, String side) {
    if (model is MonacoModel) return model;
    throw ArgumentError.value(
      model,
      side,
      'MonacoDiffEditor.setDiffModel requires a view model over MonacoModel '
      'instances (create one with MonacoDiffEditor.createViewModel())',
    );
  }

  /// Applies the upstream `DiffEditorEditors` option mapping to both
  /// controllers.
  void _applyControllerOptions() {
    originalController.options = _diffControllerOptions(
      _editorOptions,
      _diffOptions,
      originalSide: true,
    );
    modifiedController.options = _diffControllerOptions(
      _editorOptions,
      _diffOptions,
      originalSide: false,
    );
  }

  /// 1:1: `isSimpleDiff` from `diffEditorOptions.ts` over the controllers'
  /// current text; only computed while `compactMode` is on.
  bool _syncSimpleDiff({bool notify = false}) {
    final bool simple = _diffOptions.compactMode ? _computeSimpleDiff() : false;
    layoutController.setSimpleDiff(simple, notify: notify);
    return simple;
  }

  bool _computeSimpleDiff() {
    final String originalValue = originalController.value;
    final String modifiedValue = modifiedController.value;
    if (_cachedSimpleOriginal == originalValue &&
        _cachedSimpleModified == modifiedValue) {
      return _cachedSimpleDiff;
    }
    _cachedSimpleOriginal = originalValue;
    _cachedSimpleModified = modifiedValue;
    final LinesDiff diff =
        LinesDiffComputers.resolve(_diffOptions.diffAlgorithm).computeDiff(
          _splitDiffLines(originalValue),
          _splitDiffLines(modifiedValue),
          ILinesDiffComputerOptions(
            ignoreTrimWhitespace: _diffOptions.ignoreTrimWhitespace,
            maxComputationTimeMs: _diffOptions.maxComputationTime,
            computeMoves: false,
            extendToSubwords: false,
          ),
        );
    _cachedSimpleDiff = isSimpleLineDiff(diff.changes);
    return _cachedSimpleDiff;
  }

  List<String> _currentOriginalLines() =>
      _splitDiffLines(originalController.value);

  List<String> _currentModifiedLines() =>
      _splitDiffLines(modifiedController.value);

  /// Computes the current diff with the effective `IDiffEditorOptions`
  /// (`ignoreTrimWhitespace`, `maxComputationTime`) like
  /// `DiffEditorViewModel` does.
  ///
  /// Moves are requested only when `experimental.showMoves` is on **and** the
  /// effective layout is side by side (`diffEditorOptions.ts` `showMoves`),
  /// which is also the flag fed to `computeMoves`.
  LinesDiff _computeLinesDiff({
    List<String>? originalLines,
    List<String>? modifiedLines,
  }) {
    final bool showMoves =
        _diffOptions.experimental.showMoves && renderSideBySide;
    return LinesDiffComputers.resolve(_diffOptions.diffAlgorithm).computeDiff(
      originalLines ?? _currentOriginalLines(),
      modifiedLines ?? _currentModifiedLines(),
      ILinesDiffComputerOptions(
        ignoreTrimWhitespace: _diffOptions.ignoreTrimWhitespace,
        maxComputationTimeMs: _diffOptions.maxComputationTime,
        computeMoves: showMoves,
        extendToSubwords: false,
      ),
    );
  }

  /// Byte-wise identity of the two documents, matching upstream's
  /// `_modelsAreIdentical` used for `IDiffComputationResult.identical`
  /// (`editorWebWorker.ts`): the computed diff alone is not enough because
  /// `ignoreTrimWhitespace` can hide whitespace-only differences.
  bool _linesIdentical(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// View state of one pane: the attached editor's full state when available
  /// (`SemiCodeEditorHandle.saveViewState`: selections, scroll, collapsed
  /// folds), else a headless fallback from the controller's selections plus the
  /// shared [scrollState].
  MonacoEditorViewState _savePaneViewState(
    SemiCodeEditorHandle handle,
    MonacoEditorController controller,
  ) {
    final MonacoEditorViewState? attached = handle.saveViewState();
    if (attached != null) return attached;
    return MonacoEditorViewState(
      selections: List<Selection>.unmodifiable(controller.selections),
      scrollTop: scrollState.scrollTop,
      scrollLeft: scrollState.scrollLeft,
    );
  }

  void _restorePaneViewState(
    SemiCodeEditorHandle handle,
    MonacoEditorController controller,
    MonacoEditorViewState state,
  ) {
    if (handle.isAttached) {
      handle.restoreViewState(state);
      return;
    }
    if (state.selections.isNotEmpty) {
      controller.setSelections(state.selections);
    }
    scrollState.setScrollPosition(top: state.scrollTop, left: state.scrollLeft);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    // `DiffEditorWidget` disposes the `_diffModelSrc` ref (which owns the
    // `DiffEditorViewModel` it created). A caller-owned model adopted through
    // [setDiffModel] is left to its owner.
    final DiffEditorViewModel? viewModel = _diffViewModel;
    final void Function()? modelListener = _diffModelListener;
    if (viewModel != null && modelListener != null) {
      viewModel.onDidUpdateDiff.removeListener(modelListener);
    }
    if (viewModel != null && _ownsDiffModel) viewModel.dispose();
    _diffViewModel = null;
    _diffModelListener = null;
    if (_ownsDiffProvider && _diffProvider is DocumentDiffProvider) {
      _diffProvider.dispose();
    }
    _onDidChangeModelNotifier.dispose();
    _onDidUpdateDiffNotifier.dispose();
    contentSizeHandle.dispose();
    layoutController.removeListener(_onLayoutChanged);
    if (_ownsLayout) layoutController.dispose();
    originalHandle.dispose();
    modifiedHandle.dispose();
    if (_ownsScrollState) scrollState.dispose();
    originalController.dispose();
    modifiedController.dispose();
    super.dispose();
  }
}

/// 1:1: upstream `DiffEditorEditors._updateAriaLabel`.
String _diffAriaLabel(String ariaLabel, bool verbose) {
  if (verbose) return '$ariaLabel$diffAccessibilityNavigationTip';
  return ariaLabel.replaceAll(diffAccessibilityNavigationTip, '');
}

/// Inner-editor options for a diff pane, mirroring upstream
/// `DiffEditorEditors._adjustOptionsForLeftHandSide` /
/// `_adjustOptionsForRightHandSide` / `_adjustOptionsForSubEditor`.
MonacoEditorOptions _diffControllerOptions(
  MonacoEditorOptions base,
  DiffEditorOptions diff, {
  required bool originalSide,
}) {
  final MonacoWordWrap? wrap = switch (diff.diffWordWrap) {
    DiffWordWrap.off => MonacoWordWrap.off,
    DiffWordWrap.on => MonacoWordWrap.on,
    DiffWordWrap.inherit => null,
  };
  final String aria = _diffAriaLabel(
    originalSide
        ? (diff.originalAriaLabel ?? base.ariaLabel)
        : (diff.modifiedAriaLabel ?? base.ariaLabel),
    diff.accessibilityVerbose,
  );
  return base.copyWith(
    // Original: `!originalEditable`; modified: the editor options' readOnly.
    readOnly: originalSide ? !diff.originalEditable : base.readOnly,
    // `wordWrapOverride1 = diffWordWrap`; `inherit` keeps the editor value.
    wordWrap: wrap ?? base.wordWrap,
    // `_adjustOptionsForSubEditor`: folding disabled, minimap disabled,
    // `codeLens = diffCodeLens`, sticky scroll disabled while unchanged
    // regions are hidden.
    folding: false,
    minimap: false,
    codeLens: diff.diffCodeLens,
    stickyScroll: diff.hideUnchangedRegions.enabled ? false : base.stickyScroll,
    ariaLabel: aria,
  );
}

List<String> _splitDiffLines(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

class MonacoMultiFileDiffEditor {
  MonacoMultiFileDiffEditor(this.editors);

  final List<MonacoDiffEditor> editors;

  void dispose() {
    for (final MonacoDiffEditor editor in editors) {
      editor.dispose();
    }
  }
}

/// One token from [Monaco.tokenize].
///
/// For tokens produced by a registered language tokenizer (the real path):
/// * [type] is the canonical token class with the language postfix stripped
///   (`keyword`, `delimiter.parenthesis`, `string.key`, ...), or `text` for
///   unscoped text;
/// * [scope] is the upstream scoped token type including the postfix
///   (`keyword.ts`, `delimiter.parenthesis.ts`, `tag.css`, ...), or null for
///   unscoped text;
/// * [language] is the token's language postfix (`ts`, `css`, ...), or null
///   for unscoped text. Embedded-language tokens (CSS inside HTML `<style>`)
///   keep their own postfix, which also appears in [type] (`tag.css`);
/// * [isFallback] is false.
///
/// For a language without a registered tokenizer, tokens come from upstream's
/// null tokenization (`nullTokenize` through `getSafeTokenizationSupport` in
/// `standalone/browser/standaloneEditor.ts`): exactly one token per line,
/// [type] is `text` (upstream's empty token type, StandardTokenType.Other),
/// [scope] and [language] are null, and [isFallback] is **true**. The token
/// covers the whole line (`[0, lineLength)`, like
/// `LineTokens.convertToEndOffset`), and an empty line yields one zero-length
/// token (upstream never returns an empty token list).
class MonacoToken {
  const MonacoToken({
    required this.text,
    required this.startIndex,
    required this.endIndex,
    required this.type,
    this.scope,
    this.language,
    this.isFallback = false,
  });

  final String text;
  final int startIndex;
  final int endIndex;
  final String type;

  /// Upstream scoped token type (`keyword.ts`, `string.key.json`, ...), or
  /// null for unscoped text and for fallback tokens.
  final String? scope;

  /// Language postfix of the token (`ts`, `js`, `css`, `json`, `html`), or null
  /// for unscoped text and for fallback tokens.
  final String? language;

  /// True when this token came from upstream's null-tokenization fallback
  /// (`nullTokenize`) instead of a registered language tokenizer, i.e. the
  /// requested language has no registered tokenizer.
  final bool isFallback;

  @override
  String toString() =>
      '$startIndex-$endIndex:$type${scope == null ? '' : '[$scope]'}'
      '${isFallback ? '(fallback)' : ''}';
}

/// Where [Monaco.tokenizeResult]'s tokens came from.
enum MonacoTokenizationSource {
  /// A real language tokenizer registered in [Monaco.tokenizers] produced the
  /// tokens. This includes `plaintext`, whose real tokenizer emits no scopes
  /// (one `text` token per non-empty line), matching upstream `nullTokenize`.
  languageTokenizer,

  /// No tokenizer is registered for the language, so upstream's null
  /// tokenization ran (`nullTokenize`, fed to `monaco.editor.tokenize` by
  /// `getSafeTokenizationSupport` in
  /// `standalone/browser/standaloneEditor.ts`): one `text`/`Other` token per
  /// line covering the whole line. Every token has
  /// [MonacoToken.isFallback] set to true. (`null` is a Dart literal, hence the
  /// port name `nullTokenization`.)
  nullTokenization,
}

/// Source-aware result of [Monaco.tokenizeResult].
class MonacoTokenizationResult {
  const MonacoTokenizationResult({
    required this.languageId,
    required this.source,
    required this.tokens,
  });

  final String languageId;
  final MonacoTokenizationSource source;
  final List<MonacoToken> tokens;

  /// Whether the null-tokenization fallback was used (no registered
  /// tokenizer).
  bool get usedFallback => source != MonacoTokenizationSource.languageTokenizer;
}

/// Upstream `createMonacoEditorAPI()` result shape: a thin namespace over
/// [Monaco] with the editor namespace's most used entry points.
class MonacoEditorAPI {
  MonacoEditorAPI(this._monaco);

  final Monaco _monaco;

  /// Creates a model; see [Monaco.createModel] for the full language
  /// selection rules. [languageId] accepts a language id or a mime type
  /// (`getLanguageIdByMimeType(language) || language`); when omitted or
  /// empty, the language is inferred from [id]'s path and the first line of
  /// the value, falling back to `plaintext`.
  MonacoModel createModel({
    required String id,
    String text = '',
    String? languageId,
    Document? document,
  }) => _monaco.createModel(
    id: id,
    text: text,
    languageId: languageId,
    document: document,
  );

  MonacoModel? getModel(String id) => _monaco.getModel(id);
  Iterable<MonacoModel> getModels() => _monaco.getModels();
  void setModelLanguage(MonacoModel model, String languageId) =>
      _monaco.setModelLanguage(model, languageId);

  void setModelMarkers(
    MonacoModel model,
    String owner,
    List<MarkerData> markers,
  ) => _monaco.setModelMarkers(model, owner, markers);

  void removeAllMarkers({MonacoModel? model, String? owner}) =>
      _monaco.removeAllMarkers(model: model, owner: owner);

  List<MarkerData> getModelMarkers(
    MonacoModel model, {
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) => _monaco.getModelMarkers(
    model,
    owner: owner,
    severity: severity,
    severities: severities,
    take: take,
  );

  /// Model/marker events, matching the upstream `monaco.editor` namespace.
  MonacoEvent<MonacoModel> get onDidCreateModel => _monaco.onDidCreateModel;
  MonacoEvent<MonacoModel> get onWillDisposeModel => _monaco.onWillDisposeModel;
  MonacoEvent<(MonacoModel, String)> get onDidChangeModelLanguage =>
      _monaco.onDidChangeModelLanguage;
  MonacoEvent<MonacoModel?> get onDidChangeMarkers =>
      _monaco.onDidChangeMarkers;

  /// Creates an editor; see [Monaco.createEditor] for language selection
  /// ([languageId] accepts a language id or a mime type).
  MonacoEditorController create({
    String? text,
    String? languageId,
    MonacoEditorOptions? options,
    Document? model,
  }) => _monaco.createEditor(
    text: text,
    languageId: languageId,
    options: options,
    model: model,
  );

  MonacoDiffEditor createDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
    DiffEditorLayoutController? layoutController,
    Duration diffDebounce = Duration.zero,
  }) => _monaco.createDiffEditor(
    original: original,
    modified: modified,
    options: options,
    diffOptions: diffOptions,
    layoutController: layoutController,
    diffDebounce: diffDebounce,
  );

  MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) => _monaco.defineTheme(
    id: id,
    base: base,
    colors: colors,
    semanticTokenColors: semanticTokenColors,
    tokenTheme: tokenTheme,
  );

  void setTheme(String id) => _monaco.setTheme(id);

  /// Alias for `monaco.languages.setColorMap(colorMap)` on the port's
  /// `MonacoEditorAPI` convenience facade.
  ///
  /// Upstream exposes this function on the `languages` namespace
  /// (`standaloneLanguages.ts:370-386`, `monaco.d.ts:6788`), not on
  /// `monaco.editor`; the port's upstream-faithful entry point is
  /// `Monaco.languages.setColorMap` ([MonacoLanguageRegistry.setColorMap]).
  /// This `editor`-namespace alias exists because `MonacoEditorAPI` is the
  /// port's `createMonacoEditorAPI()` namespace object; it has the same
  /// standalone-global override semantics and is implemented by
  /// [Monaco.setColorMap].
  void setColorMap(List<String?>? colorMap) => _monaco.setColorMap(colorMap);

  /// Upstream `monaco.editor.registerLinkOpener`
  /// (`standaloneEditor.ts:444-454,567`): same registration lifecycle and
  /// order as [Monaco.registerLinkOpener] (last registered runs first;
  /// dispose the returned subscription to unregister).
  MonacoSubscription registerLinkOpener(MonacoLinkOpener opener) =>
      _monaco.registerLinkOpener(opener);

  /// Upstream `monaco.editor.registerEditorOpener`
  /// (`standaloneEditor.ts:479-497,569`): same registration lifecycle and
  /// order as [Monaco.registerEditorOpener] (last registered runs first;
  /// dispose the returned subscription to unregister).
  MonacoSubscription registerEditorOpener(MonacoCodeEditorOpener opener) =>
      _monaco.registerEditorOpener(opener);

  MonacoSubscription addCommand(MonacoCommandDescriptor descriptor) =>
      _monaco.addCommand(descriptor);

  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) => _monaco.registerCommand(id, handler, allowReadOnly: allowReadOnly);
}

class Monaco {
  /// Convenience global instance; callers may also construct their own.
  static final Monaco instance = Monaco();

  final MonacoModelService models = MonacoModelService();
  final MarkerService markers = MarkerService();

  /// Document-wide semantic-token service (`SemanticTokensService`) owned by
  /// this facade — the standalone counterpart of the global
  /// `ILanguageFeaturesService.documentSemanticTokensProvider` registry plus
  /// its driver state.
  ///
  /// Providers are registered on [SemanticTokensService.registry]; the
  /// per-model resultId handshake lives in the service. A host hands it to a
  /// widget with `SemiCodeEditor(semanticTokensService: monaco.semanticTokens)`.
  ///
  /// Remaining host wiring: `SemiCodeEditor` still reads only its own
  /// `semanticTokensService` field, so it must fall back to
  /// `_monaco.semanticTokens` when that field is null (not done here because
  /// `semi_code_editor.dart` is owned by another task in this wave).
  final SemanticTokensService semanticTokens;

  /// Document-range semantic-token service
  /// (`DocumentRangeSemanticTokensService`) owned by this facade — the
  /// standalone counterpart of
  /// `ILanguageFeaturesService.documentRangeSemanticTokensProvider`.
  ///
  /// Providers are registered on [DocumentRangeSemanticTokensService.registry];
  /// `legendForRange` / `provideResultForModel` implement the upstream
  /// per-provider legend and result contract. A host hands it to a widget with
  /// `SemiCodeEditor(rangeSemanticTokensService: monaco.rangeSemanticTokens)`.
  ///
  /// Remaining host wiring: `SemiCodeEditor` still reads only its own
  /// `rangeSemanticTokensService` field, so it must fall back to
  /// `_monaco.rangeSemanticTokens` when that field is null (not done here
  /// because `semi_code_editor.dart` is owned by another task in this wave).
  final DocumentRangeSemanticTokensService rangeSemanticTokens;

  /// Registry of real language tokenizers (`languageId -> support`).
  ///
  /// Built-ins (JSON/JSONC, plaintext, TypeScript, JavaScript, CSS, HTML) are
  /// registered by the constructor. Register a custom language with
  /// [registerTokenizer] (or `tokenizers.register(...)`); a language without
  /// a registered tokenizer uses upstream's null tokenization, which
  /// [tokenizeResult] reports as
  /// [MonacoTokenizationSource.nullTokenization] and whose single-per-line
  /// `text` tokens carry `isFallback: true`.
  ///
  /// This registry is also the backing store of the upstream
  /// `monaco.languages` token-provider APIs exposed on [languages]:
  /// [MonacoLanguageRegistry.setTokensProvider] and
  /// [MonacoLanguageRegistry.registerTokensProviderFactory] register their
  /// adapted manual tokenizer here (replacing a builtin for that language when
  /// applicable), and [MonacoLanguageRegistry.requestRichLanguageFeatures]
  /// asks this registry to resolve a pending lazy factory. The theme's token
  /// colour table ([setColorMap] on the facade, [LanguageTokenizationRegistry
  /// .setColorMap] / [getColorMap] here) stays owned by this registry.
  final LanguageTokenizationRegistry tokenizers =
      LanguageTokenizationRegistry();

  /// Language metadata registry (mime types, extensions, filenames, filename
  /// patterns, first-line regexes, aliases) used by [createModel] to infer a
  /// language (`standaloneEditor.ts:224-235`,
  /// `standaloneCodeEditor.ts:600-616`, `languagesRegistry.ts`,
  /// `languagesAssociations.ts`).
  ///
  /// Starts with [builtinLanguageMetadata] and extends it with
  /// [MonacoLanguageRegistry.register] (`monaco.languages.register`),
  /// [MonacoLanguageRegistry.getLanguages], [MonacoLanguageRegistry.onLanguage],
  /// [MonacoLanguageRegistry.onLanguageEncountered], the encoded language ids
  /// ([MonacoLanguageRegistry.getEncodedLanguageId] /
  /// [MonacoLanguageRegistry.languageIdCodec]),
  /// [MonacoLanguageRegistry.onDidChange] and
  /// [MonacoLanguageRegistry.setLanguageConfiguration]
  /// (`monaco.languages.setLanguageConfiguration`, backed by
  /// [defaultLanguageConfigurations] so editors created through
  /// [createEditor] observe the registration). See [MonacoLanguageRegistry]
  /// for the upstream semantics and documented port deviations.
  ///
  /// `monaco.languages` is this registry object itself: in addition to the
  /// metadata APIs ([MonacoLanguageRegistry.register], [onLanguage],
  /// [onLanguageEncountered], [getEncodedLanguageId],
  /// [setLanguageConfiguration], [setColorMap]) it carries the token-provider
  /// APIs `setTokensProvider`, `registerTokensProviderFactory` and the
  /// explicit `setMonarchTokensProvider` UnsupportedError stub. Those write
  /// through the facade's [tokenizers] registry (attached below), so a
  /// provider registered via `Monaco.languages` is observed by
  /// [tokenizeResult]/[tokenize]/[colorize], by the standalone editor's model
  /// tokenization, and by registry change listeners.
  late final MonacoLanguageRegistry languages = MonacoLanguageRegistry.builtin(
    tokenizers: tokenizers,
  );
  final Map<String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>
  _commands =
      <String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>{};
  final List<KeybindingRule> _keybindingRules = <KeybindingRule>[];
  final ValueNotifier<int> _keybindingRevision = ValueNotifier<int>(0);
  final List<MonacoEditorController> _editors = <MonacoEditorController>[];
  final Set<MonacoEditorController> _attachedEditors =
      <MonacoEditorController>{};

  /// Commands this facade registered on each attached controller through
  /// [attachEditor]; [detachEditor] removes exactly those so a widget that
  /// detaches does not leave global commands behind on a host-owned controller.
  final Map<MonacoEditorController, Set<String>> _attachedCommandIds =
      <MonacoEditorController, Set<String>>{};

  /// Option-change listeners that mirror
  /// `MonacoEditorOptions.maxTokenizationLineLength` of controllers created or
  /// attached by this facade into [tokenizers]. See
  /// [_observeMaxTokenizationLineLength].
  final Map<MonacoEditorController, MonacoEditorListener>
      _tokenLimitOptionListeners =
      <MonacoEditorController, MonacoEditorListener>{};
  final List<MonacoDiffEditor> _diffEditors = <MonacoDiffEditor>[];

  /// Registered link openers, most recently registered first. Upstream
  /// `registerLinkOpener` -> `OpenerService.registerOpener` unshifts into
  /// `_openers` (`standaloneEditor.ts:444-454`, `openerService.ts:167-170`),
  /// so "the handler that was registered last will be called first".
  final List<_OpenerRegistration<MonacoLinkOpener>> _linkOpeners =
      <_OpenerRegistration<MonacoLinkOpener>>[];

  /// Registered code-editor openers, most recently registered first. Upstream
  /// `registerEditorOpener` -> `CodeEditorService.registerCodeEditorOpenHandler`
  /// unshifts into `_codeEditorOpenHandlers`
  /// (`standaloneEditor.ts:479-497`, `abstractCodeEditorService.ts:282-295`).
  final List<_OpenerRegistration<MonacoCodeEditorOpener>> _editorOpeners =
      <_OpenerRegistration<MonacoCodeEditorOpener>>[];
  MonacoModel? _disposingModel;

  final MonacoEvent<MonacoEditorController> onDidCreateEditor =
      MonacoEvent<MonacoEditorController>();
  final MonacoEvent<MonacoDiffEditor> onDidCreateDiffEditor =
      MonacoEvent<MonacoDiffEditor>();
  final MonacoEvent<MonacoModel> onDidCreateModel = MonacoEvent<MonacoModel>();
  final MonacoEvent<MonacoModel> onWillDisposeModel =
      MonacoEvent<MonacoModel>();
  final MonacoEvent<(MonacoModel, String)> onDidChangeModelLanguage =
      MonacoEvent<(MonacoModel, String)>();
  final MonacoEvent<MonacoModel?> onDidChangeMarkers =
      MonacoEvent<MonacoModel?>();

  Monaco({
    SemanticTokensService? semanticTokens,
    DocumentRangeSemanticTokensService? rangeSemanticTokens,
  }) : semanticTokens = semanticTokens ?? SemanticTokensService(),
       rangeSemanticTokens =
           rangeSemanticTokens ?? DocumentRangeSemanticTokensService() {
    registerBuiltinTokenizers(tokenizers);
    // Upstream's theme service installs the active theme's token colour table
    // on the tokenization registry as soon as the standalone environment is
    // configured (`standaloneThemeService.ts:404,415`; the workbench TextMate
    // feature does the same in `_updateTheme`, `textMateTokenizationFeatureImpl.ts:342-357`)
    // and again on every theme change (`_updateThemeOrColorMap`). Each
    // `Monaco` facade owns its own [tokenizers] registry, so this is the
    // counterpart of that theme-service wiring: install the current theme's
    // table now and follow `MonacoThemes.current` for later switches.
    //
    // `_updateThemeOrColorMap` (`standaloneThemeService.ts:404`) uses
    // `_colorMapOverride || _theme.tokenTheme.getColorMap()` and runs both on
    // a theme switch and on `setColorMapOverride`; the facade therefore also
    // follows [MonacoThemeService]'s override state.
    _applyThemeTokenColorMap();
    MonacoThemes.current.addListener(_onThemeChanged);
    MonacoThemeService.addListener(_onThemeChanged);
    // Upstream `TextModel` requests rich language features on construction
    // (`textModel.ts:406`), before the model-created event reaches listeners.
    // Register the language request first so `onLanguageEncountered` /
    // `onLanguage` callbacks observe the model language before
    // `onDidCreateModel` subscribers run.
    models.addCreateListener((MonacoModel model) {
      languages.requestRichLanguageFeatures(model.languageId);
    });
    models.addCreateListener(onDidCreateModel.emit);
    models.addWillDisposeListener(onWillDisposeModel.emit);
    models.addLanguageListener((MonacoModel model, String language) {
      // Upstream `TextModel._setLanguage` requests rich features for the new
      // language (`textModel.ts:2101`).
      languages.requestRichLanguageFeatures(language);
      for (final MonacoEditorController controller in <MonacoEditorController>{
        ..._editors,
        ..._attachedEditors,
      }) {
        if (identical(controller.model, model.document)) {
          controller.languageId = language;
        }
      }
      onDidChangeModelLanguage.emit((model, language));
    });
    markers.addChangeListener(_handleMarkerChange);
  }

  /// Maps a marker resource key back to its model. Markers published through
  /// this facade are keyed by [MonacoModel.document] (the accepted
  /// `Document`-key shape), so resources are matched by document identity.
  /// Other keys (a bare URI string, a `Uri`, or a non-model `Document`) are
  /// still valid resources, but their change events report null.
  MonacoModel? _modelForResource(Object resource) {
    if (_disposingModel != null &&
        identical(_disposingModel!.document, resource)) {
      return _disposingModel;
    }
    for (final MonacoModel model in models.models) {
      if (identical(model.document, resource)) return model;
    }
    return null;
  }

  /// Forwards marker changes to [onDidChangeMarkers], one event per affected
  /// resource. The payload is the owning [MonacoModel], or null when the
  /// resource is not one of this facade's models. Unlike upstream's
  /// `readonly URI[]` payload (an accepted API-shape difference), the event
  /// still fires only for actual changes and never twice for one operation.
  void _handleMarkerChange(MarkerChange change) {
    for (final Object resource in change.resources) {
      onDidChangeMarkers.emit(_modelForResource(resource));
    }
  }

  MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) => MonacoThemes.defineTheme(
    id: id,
    base: base,
    colors: colors,
    semanticTokenColors: semanticTokenColors,
    tokenTheme: tokenTheme,
  );

  void setTheme(String id) => MonacoThemes.setTheme(id);

  /// `monaco.languages.setColorMap(colorMap: string[] | null)`
  /// (`standaloneLanguages.ts:370-386`, `monaco.d.ts:6788`) through the
  /// facade root; same standalone-global override semantics as
  /// [MonacoLanguageRegistry.setColorMap] (see [MonacoThemeService.setColorMap]
  /// for the hex conversion, invalid-input fallback and clear rules).
  void setColorMap(List<String?>? colorMap) =>
      MonacoThemeService.setColorMap(colorMap);

  /// `_updateThemeOrColorMap` (`standaloneThemeService.ts:382-416`) after a
  /// theme change or a colour-map override change: computes
  /// `colorMap = _colorMapOverride || _theme.tokenTheme.getColorMap()`
  /// (`:404`) and calls `TokenizationRegistry.setColorMap(colorMap)` (`:415`).
  /// The registry stores the new table and fires one colour-map change for
  /// every registered language, which makes bound model token stores drop
  /// their caches and re-tokenize from line 1
  /// (`tokenizerSyntaxTokenBackend.ts:51-57`; the port's counterpart is
  /// `TextModelTokenization._handleRegistryChanged`).
  ///
  /// The theme table comes from [MonacoThemeService.themeColorMapFor], which
  /// compiles [MonacoTheme.tokenTheme] with `Theme.createFromRawTheme` so the
  /// registry's table and the highlighter's table agree for built-in themes.
  /// While an override is active (`MonacoThemeService.colorMapFor`) every
  /// theme switch keeps pushing the override table, exactly like upstream.
  void _applyThemeTokenColorMap() {
    final MonacoTheme theme = MonacoThemes.currentTheme;
    // The classic -> encoded adapter (`_toBinaryTokens`) matches classic
    // scopes against the standalone theme's editor `TokenTheme`
    // (`standaloneLanguages.ts:211-212` reads
    // `standaloneThemeService.getColorTheme().tokenTheme`). Install it, and
    // the facade's language-id codec (`languageIdCodec.encodeLanguageId`),
    // BEFORE the colour-map update: `setColorMap` synchronously fires the
    // `changedColorMap` event whose listeners may re-tokenize, and they must
    // already see the new theme. The theme's colour ids are seeded from the
    // same TextMate colour table `MonacoThemeService.themeColorMapFor`
    // produces, so metadata ids and the registry's colour table agree.
    tokenizers.setTokenTheme(TokenTheme.fromRawTheme(theme.tokenTheme));
    tokenizers.setEncodedLanguageIdEncoder(
      (String languageId) => languages.getEncodedLanguageId(languageId),
    );
    tokenizers.setColorMap(
      MonacoThemeService.colorMapFor(theme),
    );
  }

  /// Re-applies the effective colour table on a global theme switch or
  /// override change; both `MonacoThemes.current` and
  /// `MonacoThemeService`'s override notifier use this listener.
  void _onThemeChanged() => _applyThemeTokenColorMap();

  /// Toggles between the current theme and its high-contrast counterpart;
  /// subsequent calls restore the previously active theme. Dart equivalent of
  /// the upstream `editor.action.toggleHighContrast` action.
  void toggleHighContrast() => MonacoThemes.toggleHighContrast();

  /// Enables/disables automatic high-contrast theme switching from a
  /// platform/host high-contrast signal.
  void setAutoDetectHighContrast(bool autoDetect) =>
      MonacoThemes.setAutoDetectHighContrast(autoDetect);

  /// Reports a host/platform high-contrast state; while auto-detection is
  /// enabled this switches the active theme to its high-contrast counterpart
  /// (or back) while preserving the dark/light base.
  void setHighContrastActive(bool active) =>
      MonacoThemes.setHighContrastActive(active);

  bool get isHighContrastActive => MonacoThemes.highContrastActive;

  bool get autoDetectHighContrast => MonacoThemes.autoDetectHighContrast;

  /// Font metrics are re-measured by the widgets on rebuild; the facade hook is
  /// kept for API parity and does not need to invalidate a global cache.
  void remeasureFonts() {}

  List<KeybindingRule> get keybindingRules =>
      List<KeybindingRule>.unmodifiable(_keybindingRules);

  /// Changes whenever a global keybinding is added or removed.
  ValueListenable<int> get keybindingRevision => _keybindingRevision;

  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) {
    _commands[id] = (handler: handler, allowReadOnly: allowReadOnly);
    for (final MonacoEditorController controller in <MonacoEditorController>{
      ..._editors,
      ..._attachedEditors,
    }) {
      controller.registerCommand(id, handler, allowReadOnly: allowReadOnly);
    }
    // Attached widgets own their controller's command set; remember which ids
    // the facade pushed so detaching can take them back out.
    for (final MonacoEditorController controller in _attachedEditors) {
      (_attachedCommandIds[controller] ??= <String>{}).add(id);
    }
  }

  /// Removes a facade command from the registry and from every live controller.
  ///
  /// Mirrors disposing the registration returned by upstream `addCommand`:
  /// after this call no editor can run [id] through the facade registration.
  void _unregisterCommand(String id) {
    _commands.remove(id);
    for (final MonacoEditorController controller in <MonacoEditorController>{
      ..._editors,
      ..._attachedEditors,
    }) {
      controller.unregisterCommand(id);
    }
    for (final Set<String> ids in _attachedCommandIds.values) {
      ids.remove(id);
    }
  }

  /// Registers a command and optionally its keybindings in one call.
  MonacoSubscription addEditorAction({
    required String id,
    required MonacoEditorCommandHandler handler,
    bool allowReadOnly = false,
    Iterable<KeybindingRule>? keybindings,
  }) {
    registerCommand(id, handler, allowReadOnly: allowReadOnly);
    final MonacoSubscription? keybindingSubscription = keybindings == null
        ? null
        : addKeybindingRules(keybindings);
    return MonacoSubscription(() {
      _unregisterCommand(id);
      keybindingSubscription?.dispose();
    });
  }

  /// Upstream `addCommand` shape.
  MonacoSubscription addCommand(MonacoCommandDescriptor descriptor) {
    registerCommand(
      descriptor.id,
      descriptor.handler,
      allowReadOnly: descriptor.allowReadOnly,
    );
    return MonacoSubscription(() {
      _unregisterCommand(descriptor.id);
    });
  }

  MonacoSubscription addKeybindingRule(KeybindingRule rule) {
    final KeybindingRule effective = _withGlobalWeight(rule);
    _keybindingRules.add(effective);
    _keybindingRevision.value++;
    return MonacoSubscription(() {
      if (_keybindingRules.remove(effective)) _keybindingRevision.value++;
    });
  }

  MonacoSubscription addKeybindingRules(Iterable<KeybindingRule> rules) {
    final List<KeybindingRule> added = <KeybindingRule>[
      for (final KeybindingRule rule in rules) _withGlobalWeight(rule),
    ];
    _keybindingRules.addAll(added);
    if (added.isNotEmpty) _keybindingRevision.value++;
    return MonacoSubscription(() {
      bool changed = false;
      for (final KeybindingRule rule in added) {
        changed = _keybindingRules.remove(rule) || changed;
      }
      if (changed) _keybindingRevision.value++;
    });
  }

  KeybindingRule _withGlobalWeight(KeybindingRule rule) => KeybindingRule(
    rule.chord,
    rule.commandId,
    when: rule.when,
    weight: rule.weight < 1000 ? 1000 : rule.weight,
    nextChord: rule.nextChord,
  );

  /// Port of standalone `updateConfigurationService(configurationService,
  /// options, false)` for `editor.maxTokenizationLineLength`
  /// (`standaloneCodeEditor.ts:457/495`, `standaloneServices.ts:801-820`):
  /// creating or updating an editor updates the standalone-global
  /// configuration value the tokenizers read (`monarchLexer.ts:430-437`,
  /// `textMateTokenizationFeatureImpl.ts:305-331`). The port keeps one value
  /// per [tokenizers] registry, so the most recent created/attached editor or
  /// option update wins, like the shared `StandaloneConfigurationService`.
  void _syncMaxTokenizationLineLength(MonacoEditorOptions options) {
    tokenizers.maxTokenizationLineLength = options.maxTokenizationLineLength;
  }

  /// Mirrors [controller]'s `maxTokenizationLineLength` option into
  /// [tokenizers] now and on later option changes. Registers the listener at
  /// most once per controller.
  void _observeMaxTokenizationLineLength(MonacoEditorController controller) {
    _syncMaxTokenizationLineLength(controller.options);
    if (_tokenLimitOptionListeners.containsKey(controller)) return;
    void listener(MonacoEditorChange change) {
      if (change.options) {
        _syncMaxTokenizationLineLength(controller.options);
      }
    }

    _tokenLimitOptionListeners[controller] = listener;
    controller.addListener(listener);
  }

  /// Stops mirroring [controller]'s option changes (detach / dispose). The
  /// registry keeps the last value, as upstream's configuration service does.
  void _stopObservingMaxTokenizationLineLength(
    MonacoEditorController controller,
  ) {
    final MonacoEditorListener? listener =
        _tokenLimitOptionListeners.remove(controller);
    if (listener != null) controller.removeListener(listener);
  }

  /// Connect a widget-owned or host-owned controller to this facade's globals.
  void attachEditor(MonacoEditorController controller) {
    _observeMaxTokenizationLineLength(controller);
    _attachedEditors.add(controller);
    final Set<String> attachedIds = _attachedCommandIds[controller] ??=
        <String>{};
    for (final MapEntry<
          String,
          ({MonacoEditorCommandHandler handler, bool allowReadOnly})
        >
        entry
        in _commands.entries) {
      controller.registerCommand(
        entry.key,
        entry.value.handler,
        allowReadOnly: entry.value.allowReadOnly,
      );
      attachedIds.add(entry.key);
    }
    MonacoModel? model;
    for (final MonacoModel candidate in models.models) {
      if (identical(candidate.document, controller.model)) {
        model = candidate;
        break;
      }
    }
    if (model != null) controller.languageId = model.languageId;
  }

  void detachEditor(MonacoEditorController controller) {
    _stopObservingMaxTokenizationLineLength(controller);
    _attachedEditors.remove(controller);
    final Set<String>? attachedIds = _attachedCommandIds.remove(controller);
    if (attachedIds != null) {
      for (final String id in attachedIds) {
        controller.unregisterCommand(id);
      }
    }
  }

  /// Creates a model registered under [id] (its URI).
  ///
  /// Mirrors upstream standalone `createModel(value, language?, uri?)`
  /// (`standaloneEditor.ts:224-235`) + `createTextModel`
  /// (`standaloneCodeEditor.ts:600-616`):
  ///   * [languageId] is the explicit language id **or mime type**
  ///     (`getLanguageIdByMimeType(language) || language`), e.g. `'text/css'`
  ///     selects `'css'`. An explicit language always wins over URI/first-line
  ///     inference. As a documented port deviation, an explicit id that is
  ///     not a built-in (e.g. `'dart'`) is kept verbatim and not turned into
  ///     `plaintext`, so custom tokenizer languages keep working.
  ///   * When [languageId] is omitted or empty, the language is inferred from
  ///     [id]'s path (exact filename, then filename pattern, then longest
  ///     extension, case-insensitively) and — only when the URI has a path but
  ///     no path association matched — from the value's first line (e.g.
  ///     `#!/usr/bin/env node` → `'javascript'`, stripping a leading U+FEFF).
  ///     No match selects `'plaintext'`.
  ///   * The value is [document]'s current content when [document] is given,
  ///     otherwise [text]; the first line ends at the first `\n`.
  ///
  /// The metadata comes from [Monaco.languages] (the built-ins plus any
  /// dynamic [MonacoLanguageRegistry.register] contributions); see
  /// [MonacoLanguageRegistry] for the covered metadata and the upstream
  /// sources. For example a registered custom language with `.mylang` or
  /// `text/x-mylang` resolves through the same path as a built-in.
  MonacoModel createModel({
    required String id,
    String text = '',
    String? languageId,
    Document? document,
  }) {
    final String value = document == null ? text : document.getValue();
    final int firstLF = value.indexOf('\n');
    final String firstLine = firstLF == -1
        ? value
        : value.substring(0, firstLF);
    final String resolvedLanguageId = languages.resolveCreateModelLanguageId(
      language: languageId,
      uri: id,
      firstLine: firstLine,
    );
    return models.createModel(
      id: id,
      text: text,
      languageId: resolvedLanguageId,
      document: document,
      encodedLanguageIdEncoder: languages.getEncodedLanguageId,
    );
  }

  MonacoModel? getModel(String id) => models.getModel(id);
  Iterable<MonacoModel> getModels() => models.models;

  /// Changes [model]'s language, mirroring upstream standalone
  /// `setModelLanguage(model, mimeTypeOrLanguageId)`
  /// (`standaloneEditor.ts:240-244`):
  /// `getLanguageIdByMimeType(mimeTypeOrLanguageId) || mimeTypeOrLanguageId || PLAINTEXT_LANGUAGE_ID`,
  /// then `model.setLanguage(languageService.createById(languageId))`.
  ///
  /// A mime type is therefore mapped to its language id first (e.g.
  /// `'application/json'` selects `'json'`), an empty argument selects
  /// `'plaintext'`, and a write that resolves to the model's current language
  /// is a no-op that fires no [onDidChangeModelLanguage] event.
  ///
  /// Port deviation (same as [createModel]): a non-empty explicit value that
  /// is neither a contributed mime type nor a registered language id (e.g.
  /// `'dart'`) is kept verbatim instead of upstream `createById`'s plaintext
  /// fallback, so custom tokenizer languages keep working.
  void setModelLanguage(MonacoModel model, String languageId) {
    models.setModelLanguage(
      model,
      languages.resolveLanguageIdOrMimeType(languageId) ?? 'plaintext',
    );
  }

  void setModelMarkers(
    MonacoModel model,
    String owner,
    List<MarkerData> markers,
  ) {
    this.markers.setMarkers(model.document, owner, markers);
  }

  /// Upstream `removeAllMarkers(owner)` clears that owner across every
  /// resource. With a [model] it only clears that model (all owners unless
  /// [owner] is given); with neither it clears every marker. No event fires
  /// when nothing changed.
  void removeAllMarkers({MonacoModel? model, String? owner}) {
    if (model != null) {
      markers.removeAll(model.document, owner: owner);
    } else if (owner != null) {
      markers.removeOwner(owner);
    } else {
      markers.clear();
    }
  }

  /// Upstream `getModelMarkers(filter)`: markers for [model], optionally
  /// filtered by [owner], a single [severity], a set of [severities] or a
  /// [take] limit.
  List<MarkerData> getModelMarkers(
    MonacoModel model, {
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) => markers.markersFor(
    model.document,
    owner: owner,
    severity: severity,
    severities: severities,
    take: take,
  );

  /// Upstream `destroyModel(uri)` + standalone cleanup: disposes the model
  /// (firing `onWillDisposeModel` once, after it left the service) and clears
  /// its markers. The marker change event still identifies the disposed model
  /// while the cleanup runs.
  void disposeModel(MonacoModel model) {
    if (identical(models.getModel(model.id), model)) {
      models.removeModel(model.id);
    } else if (!model.isDisposed) {
      // A stale or foreign model: never destroy a different model that
      // happens to own the same URI now.
      model.dispose();
    }
    final MonacoModel? previous = _disposingModel;
    _disposingModel = model;
    try {
      markers.removeAll(model.document);
    } finally {
      _disposingModel = previous;
    }
    if (!model.isDisposed) model.dispose();
  }

  /// Creates an editor and, when no [model] is attached, its initial model.
  ///
  /// Mirrors standalone `createEditor` selecting the language for the model
  /// it owns (`standaloneCodeEditor.ts:473-481`):
  /// `getLanguageIdByMimeType(options.language) || options.language || PLAINTEXT_LANGUAGE_ID`.
  /// [languageId] therefore accepts a language id or a mime type (e.g.
  /// `'application/json'` selects `'json'`); an omitted or empty [languageId]
  /// with no [model] selects `'plaintext'`.
  ///
  /// Attaching an existing [model] keeps that model's language
  /// (`standaloneCodeEditor.ts:478-481`). In this port a plain [Document]
  /// carries no language, so without an explicit [languageId] the language of
  /// the facade model that owns [model] (when there is one) is used, keeping
  /// the existing Dart contract; an explicit [languageId] still wins.
  ///
  /// Port deviation (same as [createModel]): a non-empty explicit value that
  /// is neither a contributed mime type nor a registered language id (e.g.
  /// `'dart'`) is kept verbatim instead of upstream `createById`'s plaintext
  /// fallback, so custom tokenizer languages keep working.
  MonacoEditorController createEditor({
    String? text,
    String? languageId,
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
  }) {
    // standaloneCodeEditor.ts:475:
    // `getLanguageIdByMimeType(options.language) || options.language || PLAINTEXT_LANGUAGE_ID`.
    final String? attachedModelLanguageId = model == null
        ? null
        : _modelForResource(model)?.languageId;
    final String resolvedLanguageId = languageId != null
        ? (languages.resolveLanguageIdOrMimeType(languageId) ?? 'plaintext')
        : (attachedModelLanguageId ?? 'plaintext');
    // Upstream `createEditor` without a model calls `createTextModel`
    // (`standaloneCodeEditor.ts:473-476`), whose `TextModel` constructor
    // requests rich language features (`textModel.ts:406`). The port creates
    // the controller directly, so request the same event here; the dedupe in
    // [MonacoLanguageRegistry.requestRichLanguageFeatures] makes this a no-op
    // when the language was already requested by a created model.
    languages.requestRichLanguageFeatures(resolvedLanguageId);
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      languageId: resolvedLanguageId,
      options: options ?? MonacoEditorOptions.defaults,
      model: model,
      clipboard: clipboard,
      languageConfigurations: languageConfigurations,
      formattingService: formattingService,
      rangeFormattingService: rangeFormattingService,
    );
    _observeMaxTokenizationLineLength(controller);
    for (final MapEntry<
          String,
          ({MonacoEditorCommandHandler handler, bool allowReadOnly})
        >
        entry
        in _commands.entries) {
      controller.registerCommand(
        entry.key,
        entry.value.handler,
        allowReadOnly: entry.value.allowReadOnly,
      );
    }
    _editors.add(controller);
    onDidCreateEditor.emit(controller);
    return controller;
  }

  List<MonacoEditorController> getEditors() =>
      List<MonacoEditorController>.unmodifiable(_editors);

  void disposeEditor(MonacoEditorController controller) {
    _stopObservingMaxTokenizationLineLength(controller);
    _editors.remove(controller);
    controller.dispose();
  }

  MonacoDiffEditor createDiffEditor({
    required MonacoModel original,
    required MonacoModel modified,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
    DiffEditorLayoutController? layoutController,
    EditorScrollState? scrollState,
    Duration diffDebounce = Duration.zero,
  }) {
    final MonacoEditorOptions editorOptions =
        options ?? MonacoEditorOptions.defaults;
    final DiffEditorOptions diff = diffOptions ?? DiffEditorOptions();
    final MonacoEditorController originalController = createEditor(
      model: original.document,
      languageId: original.languageId,
      options: _diffControllerOptions(editorOptions, diff, originalSide: true),
    );
    final MonacoEditorController modifiedController = createEditor(
      model: modified.document,
      languageId: modified.languageId,
      options: _diffControllerOptions(editorOptions, diff, originalSide: false),
    );
    final MonacoDiffEditor editor = MonacoDiffEditor(
      original: original,
      modified: modified,
      originalController: originalController,
      modifiedController: modifiedController,
      options: editorOptions,
      diffOptions: diff,
      layoutController: layoutController,
      scrollState: scrollState,
      diffDebounce: diffDebounce,
    );
    _diffEditors.add(editor);
    onDidCreateDiffEditor.emit(editor);
    return editor;
  }

  List<MonacoDiffEditor> getDiffEditors() =>
      List<MonacoDiffEditor>.unmodifiable(_diffEditors);

  MonacoMultiFileDiffEditor createMultiFileDiffEditor({
    required List<MonacoModel> originalModels,
    required List<MonacoModel> modifiedModels,
    MonacoEditorOptions? options,
    DiffEditorOptions? diffOptions,
  }) {
    final int count = originalModels.length < modifiedModels.length
        ? originalModels.length
        : modifiedModels.length;
    return MonacoMultiFileDiffEditor(<MonacoDiffEditor>[
      for (int i = 0; i < count; i++)
        createDiffEditor(
          original: originalModels[i],
          modified: modifiedModels[i],
          options: options,
          diffOptions: diffOptions,
        ),
    ]);
  }

  /// DOM-specific in upstream; Flutter has no DOM worker implementation.
  Never createWebWorker() => throw UnsupportedError(
    'createWebWorker is not supported by the Flutter editor port; '
    'use a Dart isolate or a custom language service.',
  );

  /// DOM-specific in upstream; unavailable without a browser DOM.
  Never colorizeElement() => throw UnsupportedError(
    'colorizeElement needs a browser DOM element; use tokenize/colorize '
    'strings in Flutter.',
  );

  /// Escaped HTML view of a line/string, useful for non-widget hosts.
  ///
  /// Every registered support is rendered through upstream's encoded colorizer
  /// path (see [_colorizeEncoded]): `tokenizeEncoded` ->
  /// `LineTokens.convertToEndOffset` -> metadata class names
  /// (`mtk<foreground>` plus `mtki`/`mtkb`/`mtku`/`mtks`), matching
  /// `Colorizer._actualColorize` (`colorizer.ts:182-222`) and
  /// `TokenMetadata.getClassNameFromMetadata` (`encodedTokenAttributes.ts:
  /// 125-144`). This covers encoded providers, classic built-in tokenizers and
  /// classic manual providers alike: `encodedSupportFor` wraps a classic
  /// support in `ClassicEncodedTokenizationSupport` (`_toBinaryTokens` with the
  /// theme's `TokenTheme`) whenever the facade theme is installed, like
  /// upstream's `TokenizationSupportAdapter` implementing both `tokenize` and
  /// `tokenizeEncoded`. A hybrid provider's encoded stream takes precedence
  /// over its optional classic `tokenize`.
  ///
  /// An unregistered language takes upstream `_fakeColorize`
  /// (`colorizer.ts:111-167`): every non-empty line is one token with the
  /// default metadata (`FontStyle.None`, `ColorId.DefaultForeground` 1,
  /// `ColorId.DefaultBackground` 2) and renders as
  /// `<span class="mtk1">...</span>`; an empty line emits no span. The
  /// `monaco-editor` 0.57 Node oracle confirms `mtk1` for an unknown language;
  /// there is no port `mtk-fallback` marker. The port-only
  /// `allowFallback: false` strict guard still throws a `StateError` for an
  /// unregistered language before rendering.
  ///
  /// The HTML stays the port's simplified shape (spans + escaped gaps + `\n`
  /// between lines; upstream wraps lines in nested spans and `<br/>`).
  ///
  /// A classic support in a bare registry with no token theme installed has no
  /// encoded wrapper; the colorizer then keeps the typed `mtk-<type>` fallback
  /// (the standalone theme service always installs a theme, so `Monaco`
  /// normally never takes this path).
  ///
  /// Tabs are expanded to spaces at [tabSize] column tab stops before the
  /// spans are emitted, the way upstream `Colorizer.colorize` renders through
  /// `renderViewLine` (`viewLineRenderer.ts` `_renderLine`): a tab at visible
  /// column `c` produces `tabSize - (c % tabSize)` spaces, the visible column
  /// advances by the produced width (full-width characters advance it by two,
  /// `strings.isFullWidthCharacter`), and it restarts at every line break.
  /// [tabSize] defaults to 4, which is what upstream `Colorizer.colorize` uses
  /// when `IColorizerOptions.tabSize` is absent or not a number
  /// (`standalone/browser/colorizer.ts:54-57`). A numeric value is used
  /// literally (upstream checks `typeof options.tabSize === 'number'`, not
  /// `|| 4`), so a non-positive [tabSize] makes tabs expand to zero spaces,
  /// matching the upstream renderer whose `for (... <= producedCharacters)`
  /// loop emits nothing for a non-positive width.
  ///
  /// A leading UTF-8 BOM (`U+FEFF`) is stripped before tokenizing and
  /// rendering, like upstream `Colorizer.colorize`
  /// (`standalone/browser/colorizer.ts:59-61`
  /// `if (strings.startsWithUTF8BOM(text)) text = text.substr(1);`): the BOM
  /// is absent from the returned HTML, and a tab directly after it starts at
  /// visible column 0. Only one leading BOM is stripped; a BOM elsewhere in
  /// the text is tokenized and rendered like any other character. The
  /// [tokenizeResult]/[tokenize] path does not strip the BOM, matching
  /// upstream `monaco.editor.tokenize` (`standaloneEditor.ts:386-397`), which
  /// splits the text as given.
  ///
  /// [languageId] is a language id, not a mime type: upstream
  /// `monaco.editor.colorize` (`standaloneEditor.ts:353-357`) forwards its
  /// argument unchanged to `Colorizer.colorize`, which only checks
  /// `languageService.isRegisteredLanguageId(languageId)` and then asks the
  /// tokenization registry (`colorizer.ts:52-73`). The `getLanguageIdByMimeType`
  /// lookup exists only in `Colorizer.colorizeElement` (`colorizer.ts:39`), a
  /// DOM-only entry point that is UnsupportedError in the port. A mime type
  /// such as `application/json` is therefore unregistered here and takes
  /// upstream `_fakeColorize` (`mtk1` spans), matching upstream.
  String colorize(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
    int tabSize = 4,
  }) {
    final String source = startsWithUTF8BOM(text) ? text.substring(1) : text;
    // Upstream `Colorizer.colorize` (`colorizer.ts:52-73`): an unregistered
    // language (or a registered language with no tokenizer) takes
    // `_fakeColorize`; otherwise the colorizer calls `tokenizeEncoded` on the
    // support (`_actualColorize`) – for classic supports that is the
    // `ClassicEncodedTokenizationSupport` wrapper `encodedSupportFor` builds
    // from the registry's token theme (`TokenizationSupportAdapter` upstream
    // implements `tokenize` and `tokenizeEncoded`), rendering
    // `mtk<foreground>` + font style classes.
    final bool registered = tokenizers.isRegistered(languageId);
    final EncodedTokenizationSupport? encoded =
        tokenizers.encodedSupportFor(languageId);
    if (encoded == null && !registered) {
      // `_fakeColorize`: default metadata (`FontStyle.None`,
      // `ColorId.DefaultForeground` 1, `ColorId.DefaultBackground` 2) renders
      // as `mtk1`. `allowFallback: false` is the port-only strict guard: it
      // throws the same StateError as `tokenizeResult` before rendering.
      if (!allowFallback) {
        tokenizeResult(source, languageId: languageId, allowFallback: false);
      }
      return _colorizeFakeText(source, tabSize);
    }
    if (encoded != null) {
      return _colorizeEncoded(
        source,
        languageId: languageId,
        tabSize: tabSize,
      );
    }
    // A registered classic support in a bare registry with no token theme
    // installed has no encoded wrapper (`encodedSupportFor` is null; the
    // standalone theme service always has a theme, so this only happens when
    // a host clears the registry theme). Keep the typed fallback there.
    final List<MonacoToken> tokens = tokenizeResult(
      source,
      languageId: languageId,
      allowFallback: allowFallback,
    ).tokens;
    return _renderColorizedText(source, tokens, tabSize);
  }

  /// Upstream `_fakeColorize` (`standalone/browser/colorizer.ts:111-167`) for
  /// an unregistered language: every line is one token with the default
  /// metadata (`FontStyle.None`, `ColorId.DefaultForeground` 1,
  /// `ColorId.DefaultBackground` 2), so `TokenMetadata.getClassNameFromMetadata`
  /// yields `mtk1`. Verified against `monaco-editor` 0.57 Node oracle: an
  /// unknown language renders `mtk1` spans (no port-invented `mtk-fallback`
  /// marker), an empty line has no span, and tabs expand at [tabSize] stops.
  /// The port keeps its simplified HTML shape (`<span class="mtk1">` for
  /// non-empty lines, escaped gaps, plain `\n` between lines).
  String _colorizeFakeText(String text, int tabSize) {
    final List<String> lines = text.split('\n');
    final StringBuffer out = StringBuffer();
    final _TabExpandWriter writer = _TabExpandWriter(tabSize);
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      if (line.isNotEmpty) {
        out.write('<span class="mtk1">');
        writer.writeHtml(out, line, 0, line.length);
        out.write('</span>');
      }
      if (i != lines.length - 1) {
        writer.writeHtml(out, '\n', 0, 1);
      }
    }
    return out.toString();
  }

  /// Renders [tokens] (document-relative ranges over [text]) as escaped HTML
  /// with tabs expanded at [tabSize] column tab stops.
  ///
  /// Used only by [colorize]'s typed fallback for a classic support in a bare
  /// registry with no token theme installed (`encodedSupportFor` is null).
  /// Normal `Monaco` instances always have a theme, so every registered
  /// support and the unregistered `_fakeColorize` path go through
  /// [_colorizeEncoded] / [_colorizeFakeText] instead.
  String _renderColorizedText(
    String text,
    List<MonacoToken> tokens,
    int tabSize,
  ) {
    final StringBuffer out = StringBuffer();
    final _TabExpandWriter writer = _TabExpandWriter(tabSize);
    int cursor = 0;
    for (final MonacoToken token in tokens) {
      if (token.startIndex > cursor) {
        writer.writeHtml(out, text, cursor, token.startIndex);
      }
      out.write('<span class="mtk-${token.type}">');
      writer.writeHtml(out, text, token.startIndex, token.endIndex);
      out.write('</span>');
      cursor = token.endIndex;
    }
    if (cursor < text.length) {
      writer.writeHtml(out, text, cursor, text.length);
    }
    return out.toString();
  }

  /// Encoded counterpart of the [colorize] loop: upstream
  /// `Colorizer._actualColorize` (`standalone/browser/colorizer.ts:182-222`).
  ///
  /// For every registered support this mirrors upstream even for hybrid
  /// providers that also implement the classic `tokenize`: an encoded
  /// [EncodedTokenizationSupport], or a classic support wrapped by the
  /// registry's [ClassicEncodedTokenizationSupport] (`encodedSupportFor`,
  /// upstream `TokenizationSupportAdapter.tokenizeEncoded`). The colorizer
  /// asks for `tokenizeEncoded`, runs `LineTokens.convertToEndOffset` on each
  /// line's pairs with `line.length`, and renders the encoded `LineTokens`
  /// (metadata class names `mtk<foreground>` + `mtki`/`mtkb`/`mtku`/`mtks`
  /// through `TokenMetadata.getClassNameFromMetadata`,
  /// `encodedTokenAttributes.ts:125-144`). State flows from line to line
  /// (`tokenizeEncoded`'s `endState`); a provider throw propagates like
  /// upstream `_actualColorize` (which has no try/catch around
  /// `tokenizeEncoded`).
  ///
  /// The port's HTML stays simplified: spans are separated by escaped plain
  /// gaps and a plain `\n` between lines (upstream emits nested spans and
  /// `&lt;br/&gt;`), tabs expand at [tabSize] column stops, and lines are split
  /// on `\n` only. The registry line limit
  /// (`editor.maxTokenizationLineLength`) applies through
  /// [tokenizers].tokenizeEncodedLine, whose over-long-line fallback is
  /// `nullTokenizeEncoded(encodedLanguageId, state)` -> one
  /// `[line.length, defaultMetadata]` token rendered as `mtk1`.
  String _colorizeEncoded(
    String source, {
    required String languageId,
    required int tabSize,
  }) {
    final List<String> lines = source.split('\n');
    final StringBuffer out = StringBuffer();
    final _TabExpandWriter writer = _TabExpandWriter(tabSize);
    final int encodedLanguageId = languages.getEncodedLanguageId(languageId);
    TokenizerState? state;
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      final EncodedTokenizationResult result = tokenizers
          .tokenizeEncodedLine(
            line,
            languageId: languageId,
            state: state,
            encodedLanguageId: encodedLanguageId,
          )!;
      final EncodedLineTokens lineTokens = EncodedLineTokens.fromStartOffsets(
        result.tokens,
        line,
        languages.languageIdCodec,
      );
      _writeEncodedLineHtml(out, writer, line, lineTokens);
      if (i != lines.length - 1) {
        // The separator holds no token; writing it through the tab writer
        // resets the visible column for the next line (`\n` is not escaped by
        // `HtmlEscape`).
        writer.writeHtml(out, '\n', 0, 1);
      }
      state = result.endState;
    }
    return out.toString();
  }

  /// Renders one line of encoded [tokens] as the port's simplified HTML:
  /// each token becomes `<span class="<getClassName>">`, uncovered text is
  /// escaped plain text, tabs expand at the writer's tab stops.
  ///
  /// The walk mirrors upstream `transformAndRemoveOverflowing`
  /// (`viewLineRenderer.ts:585-616`): tokens ending at or before the current
  /// offset are skipped (zero-length tokens produce no span), and a token
  /// ending at/after the line end is clamped to the line length and ends the
  /// walk. Malformed decreasing end offsets are skipped instead of rendering
  /// backwards (port robustness; `EncodedLineTokens.convertToEndOffset`
  /// itself stays upstream-faithful and does not normalize).
  void _writeEncodedLineHtml(
    StringBuffer out,
    _TabExpandWriter writer,
    String line,
    EncodedLineTokens tokens,
  ) {
    int cursor = 0;
    for (int i = 0; i < tokens.getCount(); i++) {
      final int end = tokens.getEndOffset(i);
      if (end <= cursor) continue;
      final int clampedEnd = end > line.length ? line.length : end;
      out.write('<span class="${tokens.getClassName(i)}">');
      writer.writeHtml(out, line, cursor, clampedEnd);
      out.write('</span>');
      cursor = clampedEnd;
      if (end >= line.length) break;
    }
    if (cursor < line.length) {
      writer.writeHtml(out, line, cursor, line.length);
    }
  }

  /// Colorizes line [lineNumber] (1-based; clamped to the model's line count)
  /// of [model] with [model]'s language tokenizer.
  ///
  /// The line is tokenized from line 1 through [lineNumber], carrying the
  /// tokenizer state between lines like upstream `Colorizer.colorizeModelLine`
  /// (`standalone/browser/colorizer.ts:104-109`), which calls
  /// `model.tokenization.forceTokenization(lineNumber)` and then renders
  /// `model.tokenization.getLineTokens(lineNumber)` inflated. Upstream
  /// `forceTokenization` tokenizes every invalid line from the first one up to
  /// the requested line (`tokenizerSyntaxTokenBackend.ts:258-262`,
  /// `textModelTokens.ts:59-75`), so a block comment or template literal
  /// opened on an earlier line keeps its token class on this line. Each line
  /// goes through the registry's safe tokenizer (upstream `safeTokenize`,
  /// `textModelTokens.ts:426-443`: an unknown language, an over-long line or
  /// a throwing tokenizer falls back to null tokenization and keeps the
  /// incoming state).
  ///
  /// [tabSize] is forwarded to the renderer so tabs expand at the requested
  /// tab stops (the classic path forwards it to [colorize]; the encoded path
  /// uses the same `_TabExpandWriter`) (upstream `Colorizer.colorizeModelLine`
  /// passes its `tabSize` argument, default 4, to `colorizeLine`;
  /// `standalone/browser/colorizer.ts:101-108`, `standaloneEditor.ts:363-366`).
  /// Unlike [colorize], the line is not BOM-stripped: upstream
  /// `colorizeModelLine` renders `model.getLineContent(lineNumber)` directly,
  /// and model content excludes the BOM (the piece tree captures it separately
  /// at creation), so a BOM never shifts tab columns in a model line.
  ///
  /// Every registered support — encoded providers and classic supports wrapped
  /// by the registry's `ClassicEncodedTokenizationSupport` alike — renders
  /// from the model's encoded token store ([_colorizeEncodedModelLine]). The
  /// store is `model.tokenization` (upstream `ITextModel.tokenization`): on
  /// first use it is bound to [tokenizers], then `forceTokenization(lineNumber)`
  /// fills the invalid suffix through the requested line via the upstream
  /// `safeTokenize` seam (state carry, `editor.maxTokenizationLineLength`
  /// fallback, throwing tokenizer / `getInitialState` fallback) and
  /// `getLineEncodedTokens(line)` returns the cached end-offset pairs
  /// (`ModelLineEncodedTokens`); they are wrapped as `EncodedLineTokens`
  /// (`LineTokens`) and rendered with metadata class names
  /// (`mtk<foreground>` + font-style classes), matching upstream's model
  /// `Colorizer.colorizeModelLine` path. For a classic support the wrapper
  /// fills the encoded store and the typed store from the same classic
  /// `tokenizeLine` call, so the editor renderer's `getLineTokens` stream
  /// keeps working. Repeated calls reuse the cached prefix (only invalid lines
  /// are tokenized); edits, language switches,
  /// registry/provider/colour-map/line-limit changes and `resetTokenization`
  /// invalidate it. A model without a tokenizer renders upstream's default
  /// encoded metadata (`mtk1`, no fallback class); a classic support in a bare
  /// registry with no theme keeps the typed fallback.
  String colorizeModelLine(
    MonacoModel model,
    int lineNumber, {
    int tabSize = 4,
  }) {
    final int line = lineNumber.clamp(1, model.document.getLineCount());
    final String content = model.document.getLineContent(line);
    final String languageId = model.languageId;
    // Upstream `Colorizer.colorizeModelLine` (`colorizer.ts:104-109`) reads
    // the model's token store, which is encoded for every support
    // (`safeTokenize` -> `tokenizeEncoded`). Classic supports therefore use
    // the registry's `ClassicEncodedTokenizationSupport` wrapper too; a model
    // without a tokenizer renders the store's default/null encoded stream
    // (`mtk1`), not the typed fallback marker.
    final EncodedTokenizationSupport? encoded =
        tokenizers.encodedSupportFor(languageId);
    if (encoded != null) {
      return _colorizeEncodedModelLine(
        model,
        line,
        content,
        tabSize: tabSize,
      );
    }
    if (!tokenizers.isRegistered(languageId)) {
      // Upstream's model store for a language without a tokenizer yields the
      // null encoded token (`nullTokenizeEncoded`), rendered as `mtk1`.
      return _colorizeFakeText(content, tabSize);
    }
    // A registered classic support without a registry token theme keeps the
    // typed path (see [colorize]).
    // Rebuild the token state from line 1 up to the requested line, exactly
    // like `updateTokensUntilLine(builder, lineNumber)`: lines are tokenized
    // in order without their EOL and each line's end state feeds the next.
    final StringBuffer prefix = StringBuffer();
    for (int n = 1; n < line; n++) {
      prefix
        ..write(model.document.getLineContent(n))
        ..write('\n');
    }
    prefix.write(content);
    final TokenizedDocument document = tokenizers.safeTokenize(
      prefix.toString(),
      languageId: languageId,
    );
    final List<MonacoToken> tokens = <MonacoToken>[
      for (final TokenizedToken token in document.lines[line - 1].tokens)
        MonacoToken(
          text: content.substring(token.startIndex, token.endIndex),
          startIndex: token.startIndex,
          endIndex: token.endIndex,
          type: token.type,
          scope: token.scope.isEmpty ? null : token.scope,
          language: token.language.isEmpty ? null : token.language,
          isFallback: !tokenizers.isRegistered(languageId),
        ),
    ];
    return _renderColorizedText(content, tokens, tabSize);
  }

  /// Encoded counterpart of [colorizeModelLine], reading the model's encoded
  /// token store. Used for encoded providers and, since wave141, for classic
  /// supports through the registry's `ClassicEncodedTokenizationSupport`.
  ///
  /// Upstream `Colorizer.colorizeModelLine` (`colorizer.ts:104-109`) calls
  /// `model.tokenization.forceTokenization(lineNumber)` and then renders
  /// `model.tokenization.getLineTokens(lineNumber)` — the encoded
  /// `LineTokens` filled by `safeTokenize` (`textModelTokens.ts:426-443`).
  /// The port's counterpart is [MonacoModel.tokenization] (a
  /// [TextModelTokenization] over a `TextModel.wrap(document)` view):
  ///
  ///   * the part is bound to [tokenizers] on first use
  ///     (`bindTokenizationRegistry`), which subscribes to registry changes
  ///     (provider replaced/removed, colour-map/theme switch, line-limit
  ///     change) and adopts the model language's support;
  ///   * [TextModelTokenization.forceTokenization] fills the encoded store
  ///     (`ModelLineEncodedTokens`: end-offset pairs + end state) through
  ///     `safeTokenizeEncodedLine`: state is carried from line 1, an over-long
  ///     line or a throwing `tokenizeEncoded` stores the
  ///     `nullTokenizeEncoded(encodedLanguageId, state)` fallback keeping the
  ///     incoming state, and a throwing `getInitialState` makes the tokenizer
  ///     absent for the whole model (provider never called; every line is the
  ///     null encoded fallback);
  ///   * [TextModelTokenization.getLineEncodedTokens] returns the requested
  ///     line's cached pairs, wrapped as `EncodedLineTokens` with the facade's
  ///     `languages.languageIdCodec` (`ContiguousTokensStore.getTokens` ->
  ///     `new LineTokens(tokens, lineText, codec)`).
  ///
  /// The store's `nullTokenizeEncoded` fallback language slot uses this
  /// facade's codec (`languages.getEncodedLanguageId`), including for a model
  /// built through [MonacoModelService.createModel] without a codec.
  ///
  /// The rendering itself is [_writeEncodedLineHtml] (metadata class names,
  /// simplified HTML). A second call for the same or an earlier line does not
  /// call the tokenizer again; only lines beyond the cached prefix are
  /// tokenized. Unlike [colorize], a provider throw inside `tokenizeEncoded`
  /// is swallowed by the safe seam, matching upstream's model path.
  String _colorizeEncodedModelLine(
    MonacoModel model,
    int line,
    String content, {
    required int tabSize,
  }) {
    final TextModelTokenization tokenization = model.tokenization;
    if (!identical(tokenization.tokenizationRegistry, tokenizers)) {
      tokenization.bindTokenizationRegistry(tokenizers);
    }
    tokenization.encodedLanguageIdEncoder = languages.getEncodedLanguageId;
    tokenization.forceTokenization(line);
    final ModelLineEncodedTokens stored =
        tokenization.getLineEncodedTokens(line) ??
        const ModelLineEncodedTokens(tokens: <int>[], endState: null);
    final EncodedLineTokens lineTokens = stored.toLineTokens(
      content,
      languages.languageIdCodec,
    );
    final StringBuffer out = StringBuffer();
    final _TabExpandWriter writer = _TabExpandWriter(tabSize);
    _writeEncodedLineHtml(out, writer, content, lineTokens);
    return out.toString();
  }

  /// Registers a real language tokenizer for [languageId] (or replaces the
  /// existing one). Also available as `tokenizers.register(...)`.
  void registerTokenizer(String languageId, TokenizationSupport support) =>
      tokenizers.register(languageId, support);

  /// Unregisters the tokenizer for [languageId]; returns true when one was
  /// registered. After unregistering, [tokenize] for that language uses
  /// upstream's null tokenization (or throws with `allowFallback: false`).
  bool unregisterTokenizer(String languageId) =>
      tokenizers.unregister(languageId) != null;

  /// Whether a real language tokenizer is registered for [languageId].
  bool hasTokenizer(String languageId) => tokenizers.isRegistered(languageId);

  /// The standalone `editor.maxTokenizationLineLength` value used by
  /// [tokenizers] (default 20000, `editorConfigurationSchema.ts:94`).
  ///
  /// This is the port's equivalent of the standalone configuration value that
  /// `MonacoEditorOptions.maxTokenizationLineLength` updates on editor
  /// creation/update in upstream (`standaloneServices.ts:801-820`). It is
  /// mirrored automatically from editors created with [createEditor] or
  /// attached with [attachEditor]; set it directly for [tokenize]/[colorize]
  /// calls made without an editor. A line whose length is at or above the
  /// value is not tokenized: upstream `MonarchTokenizer`
  /// (`monarchLexer.ts:480/489`) and `TokenizationSupportWithLineLimit`
  /// (`tokenizationSupportWithLineLimit.ts:40`) return the null tokenization
  /// for it (one whole-line `Other` token, incoming state kept).
  int get maxTokenizationLineLength => tokenizers.maxTokenizationLineLength;
  set maxTokenizationLineLength(int value) =>
      tokenizers.maxTokenizationLineLength = value;

  /// Tokenizes [text] and reports which implementation produced the tokens.
  ///
  /// A registered tokenizer (see [tokenizers], [registerTokenizer]) is used
  /// for [languageId]; the result source is
  /// [MonacoTokenizationSource.languageTokenizer] and tokens are per-line
  /// (never spanning `\n`), carrying both the canonical `type` and the
  /// upstream `scope`/`language`.
  ///
  /// When no tokenizer is registered, upstream's null tokenization runs
  /// (`getSafeTokenizationSupport` -> `nullTokenize`): exactly one token per
  /// line (an empty line yields one zero-length token), typed `text`
  /// (upstream's empty token type, StandardTokenType.Other), covering
  /// `[0, lineLength)`. Those tokens are marked
  /// [MonacoToken.isFallback] == true and the result source is
  /// [MonacoTokenizationSource.nullTokenization]; they must not be mistaken for
  /// a language tokenizer. Pass `allowFallback: false` (a port-only guard —
  /// upstream always uses the safe support) to fail instead.
  ///
  /// [languageId] is a language id, not a mime type: upstream `tokenize`
  /// (`standaloneEditor.ts:386-390`) calls
  /// `TokenizationRegistry.getOrCreate(languageId)` and
  /// `getSafeTokenizationSupport(languageId)` (`standaloneEditor.ts:372-380`)
  /// without a `getLanguageIdByMimeType` lookup, so a mime type is unregistered
  /// and takes the null-tokenization fallback. Call
  /// [MonacoLanguageRegistry.getLanguageIdByMimeType] first to tokenize by mime
  /// type.
  ///
  /// Lazy tokenizers: the un-awaited `getOrCreate(languageId)` call starts a
  /// pending factory registered with
  /// [MonacoLanguageRegistry.registerTokensProviderFactory] (or a thenable
  /// passed to [MonacoLanguageRegistry.setTokensProvider]). The factory is
  /// asynchronous, so this synchronous call still returns the
  /// null-tokenization fallback on the first invocation while the factory is
  /// pending; after it resolves, the support is registered and the next
  /// `tokenizeResult` uses it (same timing as upstream `monaco.editor.tokenize`,
  /// which does not await `getOrCreate`). An already registered manual
  /// provider or builtin tokenizer is used immediately. `Monaco.colorize` and
  /// `Monaco.colorizeModelLine` go through this/tokenizers, so they follow the
  /// same rule (the port's colorize is synchronous; upstream
  /// `Colorizer.colorize` awaits `getOrCreate`).
  ///
  /// Encoded providers: `Monaco.tokenize` / `tokenizeResult` are the classic
  /// typed path, exactly like upstream `monaco.editor.tokenize`
  /// (`standaloneEditor.ts:386-390`, which calls
  /// `ITokenizationSupport.tokenize`, never `tokenizeEncoded`). A
  /// [MonacoEncodedTokensProvider] that also overrides the optional classic
  /// `tokenize` works here through
  /// [TokensProviderTokenizationSupport.adaptClassicLine]; an encoded-only
  /// provider throws [UnsupportedError] with message `Not supported!`
  /// (upstream's `EncodedTokenizationSupportAdapter.tokenize` error). The
  /// metadata stream is available through
  /// `tokenizers.encodedSupportFor(languageId)` /
  /// `tokenizers.tokenizeEncodedLine` / `safeTokenizeEncodedLine` and
  /// `EncodedLineTokens`; **colorize and the model token store behind
  /// colorizeModelLine are the paths that consume the encoded stream** for
  /// every registered support (upstream `Colorizer._actualColorize` calls
  /// `tokenizeEncoded`; `colorizeModelLine` reads the model's encoded store,
  /// which now covers classic supports through the registry wrapper too).
  /// `tokenizers.safeTokenize` and `safeTokenizeLine` fall back to
  /// `nullTokenize` when the classic path throws.
  ///
  /// `tokenizeResult` therefore has no encoded-provider branch: returning
  /// metadata tokens here would require a `MonacoToken` shape upstream does
  /// not have, and turning metadata back into scopes is impossible: the
  /// editor token theme now exists and wave140 ports `_toBinaryTokens`
  /// (scopes -> metadata), but there is no reverse metadata -> scopes mapping.
  /// Note that `encodedSupportFor` also returns an encoded wrapper for a
  /// classic support when the registry has a token theme; `tokenize` /
  /// `tokenizeResult` still deliberately use the classic `tokenizeLine` path
  /// (upstream `monaco.editor.tokenize` calls `ITokenizationSupport.tokenize`),
  /// while `colorize` / `colorizeModelLine` use the encoded wrapper for classic
  /// supports too (wave141).
  MonacoTokenizationResult tokenizeResult(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
  }) {
    // `standaloneEditor.ts:388`: `TokenizationRegistry.getOrCreate(languageId);`
    // fire-and-forget, before the synchronous support lookup below.
    tokenizers.requestFactoryResolution(languageId);
    final TokenizedDocument? document = tokenizers.tokenize(
      text,
      languageId: languageId,
    );
    if (document != null) {
      return _monacoTokenizationResult(
        text,
        document,
        languageId: languageId,
        source: MonacoTokenizationSource.languageTokenizer,
        isFallback: false,
      );
    }
    if (!allowFallback) {
      throw StateError(
        'No language tokenizer is registered for "$languageId"; '
        'register one with Monaco.registerTokenizer, '
        'Monaco.languages.setTokensProvider or '
        'Monaco.languages.registerTokensProviderFactory, or allow the '
        'fallback.',
      );
    }
    // Upstream `getSafeTokenizationSupport(languageId)` returns the safe
    // support whose `tokenize` is `nullTokenize`, and `tokenize(text)` loops
    // over `splitLines(text)` carrying `NullState`; every line, including an
    // empty one, gets exactly one token that
    // `LineTokens.convertToEndOffset` closes at the line end.
    return _monacoTokenizationResult(
      text,
      tokenizers.safeTokenize(text, languageId: languageId),
      languageId: languageId,
      source: MonacoTokenizationSource.nullTokenization,
      isFallback: true,
    );
  }

  /// Maps a [TokenizedDocument] onto document-relative [MonacoToken]s.
  ///
  /// [isFallback] marks tokens that did not come from a registered language
  /// tokenizer (the null-tokenization fallback).
  MonacoTokenizationResult _monacoTokenizationResult(
    String text,
    TokenizedDocument document, {
    required String languageId,
    required MonacoTokenizationSource source,
    required bool isFallback,
  }) {
    final List<MonacoToken> tokens = <MonacoToken>[];
    for (final TokenizedToken token in document.flatTokens) {
      tokens.add(
        MonacoToken(
          text: text.substring(token.startIndex, token.endIndex),
          startIndex: token.startIndex,
          endIndex: token.endIndex,
          type: token.type,
          scope: token.scope.isEmpty ? null : token.scope,
          language: token.language.isEmpty ? null : token.language,
          isFallback: isFallback,
        ),
      );
    }
    return MonacoTokenizationResult(
      languageId: languageId,
      source: source,
      tokens: tokens,
    );
  }

  /// Tokenizes [text] with the real language tokenizer registered for
  /// [languageId].
  ///
  /// Tokens are document-relative and per-line (they never span `\n`).
  /// Plaintext is a registered real tokenizer (one `text` token per non-empty
  /// line), so it is never reported as fallback.
  ///
  /// When no tokenizer is registered, [allowFallback] (default true) selects
  /// upstream's null tokenization: one `text`/`Other` token per line covering
  /// the whole line, each marked [MonacoToken.isFallback] == true. Use
  /// [tokenizeResult] to inspect [MonacoTokenizationSource], or pass
  /// `allowFallback: false` to throw a [StateError] instead of using the null
  /// fallback. Full TextMate tokenization for widget hosts remains available
  /// through [SyntaxHighlighter].
  ///
  /// Like upstream `tokenize` (`standaloneEditor.ts:386-390`), [languageId] is
  /// used as a language id and is not mime-mapped: a mime type such as
  /// `'application/json'` is unregistered and takes the fallback (or throws
  /// with `allowFallback: false`). See [tokenizeResult].
  List<MonacoToken> tokenize(
    String text, {
    String languageId = 'plaintext',
    bool allowFallback = true,
  }) => tokenizeResult(
    text,
    languageId: languageId,
    allowFallback: allowFallback,
  ).tokens;

  /// Registers a link handler and returns a disposable that unregisters it
  /// again.
  ///
  /// Upstream `registerLinkOpener` (`standaloneEditor.ts:444-454`) forwards
  /// the opener to `IOpenerService.registerOpener`, which unshifts it: the
  /// most recently registered opener is asked first, and an opener returning
  /// `false` falls through to the next older one
  /// (`openerService.ts:167-170,215-223`). Disposing the returned
  /// [MonacoSubscription] removes exactly this registration.
  MonacoSubscription registerLinkOpener(MonacoLinkOpener opener) {
    final _OpenerRegistration<MonacoLinkOpener> registration =
        _OpenerRegistration<MonacoLinkOpener>(opener);
    _linkOpeners.insert(0, registration);
    return MonacoSubscription(() {
      _linkOpeners.remove(registration);
    });
  }

  /// Registers a code-editor opener and returns a disposable that unregisters
  /// it again.
  ///
  /// Upstream `registerEditorOpener` (`standaloneEditor.ts:479-497`) forwards
  /// to `CodeEditorService.registerCodeEditorOpenHandler`, which unshifts the
  /// handler: the most recently registered handler is tried first and a
  /// handler returning `false`/"not handled" falls through to older ones
  /// (`abstractCodeEditorService.ts:282-295`). Disposing the returned
  /// [MonacoSubscription] removes exactly this registration.
  MonacoSubscription registerEditorOpener(MonacoCodeEditorOpener opener) {
    final _OpenerRegistration<MonacoCodeEditorOpener> registration =
        _OpenerRegistration<MonacoCodeEditorOpener>(opener);
    _editorOpeners.insert(0, registration);
    return MonacoSubscription(() {
      _editorOpeners.remove(registration);
    });
  }

  /// Tries registered link openers, most recently registered first, until one
  /// returns `true` (upstream `OpenerService.open`,
  /// `openerService.ts:215-223`).
  bool openLink(String link) {
    for (final _OpenerRegistration<MonacoLinkOpener> registration
        in List<_OpenerRegistration<MonacoLinkOpener>>.of(_linkOpeners)) {
      if (registration.opener(link)) return true;
    }
    return false;
  }

  /// Tries registered code-editor openers, most recently registered first,
  /// until one returns `true`; returns `false` when none handles the request
  /// (upstream `CodeEditorService.openCodeEditor`,
  /// `abstractCodeEditorService.ts:282-295`).
  bool openEditor(MonacoModel source, MonacoModel target, {Range? selection}) {
    for (final _OpenerRegistration<MonacoCodeEditorOpener> registration
        in List<_OpenerRegistration<MonacoCodeEditorOpener>>.of(
          _editorOpeners,
        )) {
      if (registration.opener(source, target, selection)) return true;
    }
    return false;
  }

  MonacoEditorAPI createMonacoEditorAPI() => MonacoEditorAPI(this);

  void dispose() {
    // Upstream `StandaloneThemeService.dispose` drops its theme-change
    // subscription; a disposed facade must no longer push colour maps into
    // its [tokenizers] registry — neither on a `MonacoThemes` switch nor on a
    // `setColorMapOverride` / `monaco.languages.setColorMap` change.
    MonacoThemes.current.removeListener(_onThemeChanged);
    MonacoThemeService.removeListener(_onThemeChanged);
    for (final MonacoEditorController controller
        in _tokenLimitOptionListeners.keys.toList()) {
      _stopObservingMaxTokenizationLineLength(controller);
    }
    for (final MonacoEditorController controller
        in List<MonacoEditorController>.of(_editors)) {
      controller.dispose();
    }
    _editors.clear();
    _attachedEditors.clear();
    _attachedCommandIds.clear();
    for (final MonacoDiffEditor editor in List<MonacoDiffEditor>.of(
      _diffEditors,
    )) {
      editor.dispose();
    }
    _diffEditors.clear();
    models.dispose();
    markers.dispose();
    semanticTokens.releaseAllResults();
    _commands.clear();
    _keybindingRules.clear();
    _linkOpeners.clear();
    _editorOpeners.clear();
  }
}

/// Writes [text] substrings as escaped HTML with tabs expanded at [tabSize]
/// column tab stops, carrying the visible column across calls.
///
/// Mirrors the tab handling of upstream `renderViewLine`
/// (`viewLineRenderer.ts` `_renderLine`): a tab at visible column `c` produces
/// `tabSize - (c % tabSize)` spaces when that width is positive (a
/// non-positive [tabSize] makes upstream emit no spaces for a tab, so none are
/// emitted here either), and each line break restarts the column. Full-width
/// characters advance the column by two
/// (`strings.isFullWidthCharacter`); every other code unit advances it by one,
/// exactly like the upstream renderer's per-code-unit loop.
class _TabExpandWriter {
  _TabExpandWriter(this.tabSize);

  /// Tab stop width, used literally like upstream's resolved `tabSize`.
  final int tabSize;

  int _visibleColumn = 0;

  void writeHtml(StringBuffer out, String text, int start, int end) {
    final HtmlEscape escape = const HtmlEscape();
    int chunkStart = start;
    for (int i = start; i < end; i++) {
      final int codeUnit = text.codeUnitAt(i);
      if (codeUnit == 0x09) {
        if (i > chunkStart) {
          out.write(escape.convert(text.substring(chunkStart, i)));
        }
        if (tabSize > 0) {
          final int width = tabSize - (_visibleColumn % tabSize);
          out.write(' ' * width);
          _visibleColumn += width;
        }
        chunkStart = i + 1;
      } else if (codeUnit == 0x0A || codeUnit == 0x0D) {
        // `strings.splitLines` splits on `\r\n`, `\r`, `\n`; each break starts
        // a new line whose first visible column is 0.
        out.write(escape.convert(text.substring(chunkStart, i + 1)));
        chunkStart = i + 1;
        _visibleColumn = 0;
      } else {
        _visibleColumn += _isFullWidthCharacter(codeUnit) ? 2 : 1;
      }
    }
    if (end > chunkStart) {
      out.write(escape.convert(text.substring(chunkStart, end)));
    }
  }
}

/// Unit-for-unit port of `strings.isFullWidthCharacter`
/// (VS Code `src/vs/base/common/strings.ts:717-767`): these code units count as
/// two visible columns, so a tab after one lands on the right tab stop.
bool _isFullWidthCharacter(int codeUnit) =>
    (codeUnit >= 0x2E80 && codeUnit <= 0xD7AF) ||
    (codeUnit >= 0xF900 && codeUnit <= 0xFAFF) ||
    (codeUnit >= 0xFF01 && codeUnit <= 0xFF5E) ||
    (codeUnit >= 0xFFE0 && codeUnit <= 0xFFE6);
