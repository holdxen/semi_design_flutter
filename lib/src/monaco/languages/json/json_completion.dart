// JSON / JSONC completion.
//
// Port of `vscode-json-languageservice`'s JSON completion
// (`services/jsonCompletion.js`) for the JSON/JSONC core. The upstream worker
// (`jsonWorker.ts` `doComplete`) delegates to the same implementation; this
// port keeps the observable behavior (labels, snippet insert text, replacement
// ranges, filterText/documentation, `isIncomplete`, `$schema` suggestions and
// schema-less similar-object/similar-value fallbacks) while exposing plain Dart
// value objects that the provider bindings adapt to the package's existing
// `CompletionItem` type.
//
// Upstream modes covered:
//   * key completion with a resolved schema: `properties` (description,
//     default/enum/const/examples-driven value snippets, `suggestSortText`,
//     `deprecationMessage`/`doNotSuggest` filtering), `propertyNames`
//     enum/const, already-present keys filtered, `$schema`-root and
//     `fileMatch` schema association;
//   * key completion without a schema: `$schema` at the root, keys copied from
//     similar objects (same key under another property or other array items),
//     and the current unquoted word (`isIncomplete: true`);
//   * value completion with a schema: `enum`/`const` (+ descriptions),
//     `default`/`examples` (+ "Default value" label details), `allOf`/`anyOf`/
//     `oneOf` matching, object `items` / array-form `items` (+ `uniqueItems`),
//     `properties`/`patternProperties`/`additionalProperties` lookup, boolean
//     and null types, object/array filler suggestions, `$schema` suggestion
//     values;
//   * value completion without a schema: similar values for the same property
//     key / array items, boolean complement, `Empty object`/`Empty array`;
//   * JSONC comments: completions are suppressed inside line/block comments.
//
// Documented extensions over upstream (all opt-out where practical):
//   * `isRequired` flags on schema property items derived from the matching
//     object schemas' `required` list (upstream does not distinguish required
//     properties; the provider binding uses this for sort priority);
//   * schema-less JSON literal value templates (`true`, `false`, `null`,
//     `""`, `0`, plus `{}`/`[]` inside object/array value positions) controlled
//     by [JsonCompletionComputer.complete]'s `includeValueTemplates`;
//   * color hex templates (`"#RRGGBB"`, `"#RRGGBBAA"`) for schema `format:
//     color`/`color-hex` values and for schema-less keys that look like color
//     properties (`color`, `background`, `tint`, ...), controlled by
//     `includeColorHexTemplates`.
//   * schema matching follows upstream `JSONDocument.getMatchingSchemas`
//     through the shared validation traversal (`json_schema.dart` /
//     `json_schema_validation.dart`): `not` inversion, `if`/`then`/`else`,
//     `dependentSchemas`, `anyOf`/`oneOf` best-branch selection and
//     draft-dependent array items. Upstream hands completion ONE resolved
//     schema: several `fileMatch` associations become the synthetic
//     `{allOf: [...]}` root (`createCombinedSchema`), whose missing `$schema`
//     selects the 2020-12 default draft. Completion calls
//     `matchingSchemasForAll` once over that combined root for property and
//     value completion (and `addSchemaValueCompletions` on it for the
//     schema-root case), like upstream's single `getMatchingSchemas` call.
//
// `defaultSnippets` (object/array/scalar `body` and `bodyText`), completion
// resolve (`doResolve`), and the upstream commit-character definitions are
// ported in this file as well:
//   * `defaultSnippets` bodies become snippet items whose insert text comes
//     from upstream `stringifyObject` (`^`-prefixed string values are emitted
//     verbatim as snippet text); `bodyText` is indented per `arrayDepth`;
//     labels fall back to the snippet value JSON and `filterText` strips
//     `$n`/`${n:...}` placeholders. The single-`body` shortcut used when a
//     property key is inserted (`getInsertTextForProperty`) is ported too.
//   * completion contributions: [JsonCompletionContribution] mirrors upstream
//     `JSONWorkerContribution` (`jsonContributions.d.ts`): the object/value/
//     default collection hooks receive the same `uri`, `location` (AST path),
//     `currentWord`, `addValue`, `isLast` (`separatorAfter === ''`) and
//     `propertyKey` arguments plus a [JsonCompletionCollector] with upstream
//     `add`/`error`/`setAsIncomplete`/`getNumberOfProposals`; returned futures
//     are awaited by `completeAsync` before the filler step, and hooks run
//     after the built-in property/value proposals in registration order
//     (`jsonCompletion.js:158-177,189-191,192-203,485-512`). `doResolve`
//     walks resolve contributions last-registered first (the synchronous
//     [JsonCompletionResolveContribution] callbacks or the contribution's
//     `resolveCompletion` hook, which may return a future; `jsonCompletion.js:
//     33-44`); Monaco's JSON worker registers none, so the default is the
//     identity function, which is what upstream does in this configuration.
//   * upstream defines `propertyCommitCharacters` (`[':']`) and
//     `valueCommitCharacters` (`[',', '}', ']']`) but 5.3.11 hardcodes
//     `supportsCommitCharacters = false` at the collector call site, so no
//     upstream item carries them. The port mirrors that by default
//     (`commitCharacters` empty); passing `supportsCommitCharacters: true`
//     reproduces the upstream definitions for clients that want them.
//
// `preselect`, `tags` (`deprecated`), `insertRange`, `additionalTextEdits`,
// `command`, `data` and `insertTextMode` are part of the item shape so
// contributions can carry full LSP-shaped completion data (`JSONCompletionItem
// = CompletionItem & {insertText}`); upstream's own JSON completion never sets
// most of them (reference captures prove `preselect: false` and no tags/edits
// for every built-in item); `sortText` comes only from schema `suggestSortText`
// (`properties` and `propertyNames`) and `filterText` from
// `filterTextForValue`/`filterTextForSnippetValue` as elsewhere. Every item the
// JSON completion computer emits itself carries `insertTextFormat: snippet`
// (upstream always sends `InsertTextFormat.Snippet`); contribution items keep
// the format they pass (unset means plain text, upstream's LSP default). The
// provider binding maps snippet to
// `CompletionItemInsertTextRule.insertAsSnippet` and keeps the raw snippet
// template instead of pre-expanding it; it forwards tags, edits, preselect,
// commitCharacters, filterText, sortText and documentation (the LSP
// `MarkupContent.value`, see below), plus `command`
// (id/title/arguments as a `MonacoCommand`), `data` and `insertTextMode` to
// the typed `CompletionItem` fields (`triggerSuggest` remains the convenience
// flag for the upstream `editor.action.triggerSuggest` command).
//
// Kinds and documentation (upstream LSP shapes, `vscode-languageserver-types`
// `CompletionItemKind` 1..25 / `CompletionItem.documentation?: string |
// MarkupContent`):
//   * [JsonCompletionItemKind] carries all 25 LSP `CompletionItemKind` values
//     with their numeric `lspValue` (`Text = 1` .. `TypeParameter = 25`);
//     upstream JSON completion itself only emits `Module (9)`, `Property (10)`
//     and `Value (12)` (`getSuggestionKind` / `getPropertyCompletions` /
//     `addDollarSchemaCompletions` in `jsonCompletion.js`; the JSON schema
//     has no `kind` keyword and schema `default`/`examples`/`enum`/`const`
//     items all go through `getSuggestionKind`). The remaining values exist
//     because the JSON service's collector accepts a full `CompletionItem`
//     (`jsonContributions.d.ts`: `add(suggestion: JSONCompletionItem)`), so
//     contributions can emit any LSP `CompletionItemKind`. The provider
//     binding maps every value to the package `CompletionItemKind`
//     (`jsonCompletionItemKindToMonaco`).
//   * [JsonCompletionItem.documentation] is an LSP `MarkupContent`-shaped
//     [JsonMarkupContent] (`kind` `plaintext`/`markdown`, `value`), never a
//     bare string: upstream schema `description`/`enumDescriptions` strings
//     are plain text, `markdownDescription`/`markdownEnumDescriptions` become
//     `{kind: 'markdown', value}` via `fromMarkup`
//     (`jsonCompletion.js:941-955`) when the client supports markdown.
//     Monaco's JSON worker passes `ClientCapabilities.LATEST`
//     (`monaco-editor/src/languages/features/json/jsonWorker.ts:38`), whose
//     `documentationFormat` includes `markdown` and `labelDetailsSupport` is
//     true; therefore `supportsMarkdown` defaults to `true` here and
//     `supportsMarkdown: false` reproduces a client whose
//     `completionItem.documentationFormat` omits markdown (`fromMarkup`
//     returns `undefined`, so the schema's plain `description` /
//     `enumDescriptions` is used instead).
//   * The package's `CompletionItem.documentation` is still `String?` and the
//     suggest pane renders it as markdown either way
//     (`parseMonacoMarkdown`); the provider binding therefore flattens
//     `documentation.value` like the CSS/HTML bindings do, while the JSON
//     item keeps the markup kind for LSP-faithful consumers and tests.
//   * [JsonCompletionCollector.add] accepts a [JsonMarkupContent]; the
//     duplicate-label merge follows upstream's falsy check
//     (`if (!existing.documentation) existing.documentation =
//     suggestion.documentation`, `jsonCompletion.js:98-104`): each of
//     documentation/detail/labelDetails is assigned from the duplicate
//     whenever the existing value is falsy, even if the incoming value is
//     missing (so an existing `''` doc/detail can be cleared by a later
//     duplicate that omits it, exactly as verified against 5.3.11). A bare
//     string is truthy only when non-empty (`JsonMarkupContent.isStringForm`),
//     while a `MarkupContent` object is always truthy, even with an empty
//     value.
//
// Schema `$ref`s inside the matched schemas are dereferenced by the resolver
// (`json_schema_refs.dart`) before completion runs. `completeAsync` /
// `JsonCompletionComputer.complete(resolution:)` use the schema resolution from
// `JsonSchemaResolver.resolveAsync`, which loads relative/remote `$schema`
// values, external `fileMatch` schemas and transitive remote `$ref` targets
// through the host request callback (see `json_schema_request.dart` and
// `json_schema_refs.dart`); the synchronous `complete` path resolves locally
// only. Schema matching includes `unevaluatedProperties` /
// `unevaluatedItems` matches for unprocessed values and `contains` items with
// upstream's no-op collector (no item matches); see
// `json_schema_validation.dart`. Still not supported in this slice:
// worker/UI transport of the commands, transitive remote `$ref` loading on the
// synchronous entry points (external `$ref`s there only resolve to a locally
// registered schema), and awaiting
// contribution futures on the synchronous entry points (`complete` throws a
// [StateError] for a future; use `completeAsync`, which the executor/mode/
// provider path already uses).
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'dart:async';

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_formatter.dart' show JsonTextEdit;
import 'json_parser.dart';
import 'json_schema.dart';
import 'json_scanner.dart';
import 'json_text_document.dart';
import 'json_utils.dart';

/// Trigger characters registered by Monaco's JSON mode
/// (`registerCompletionItemProvider(languageId, ..., [' ', ':', '"'])`).
const Set<String> jsonCompletionTriggerCharacters = <String>{' ', ':', '"'};

/// LSP `CompletionItemKind` (`vscode-languageserver-types` 1..25).
///
/// The JSON completion computer itself only emits `module`, `property` and
/// `value` (`jsonCompletion.js` `getSuggestionKind`, property proposals and
/// `addDollarSchemaCompletions`); the full range is modelled because
/// upstream's completion collector accepts any LSP-shaped `CompletionItem`
/// (`jsonContributions.d.ts`: `JSONCompletionItem = CompletionItem &
/// {insertText}`), so a contribution can supply any kind.
enum JsonCompletionItemKind {
  text(1),
  method(2),
  function(3),
  constructor(4),
  field(5),
  variable(6),
  class_(7),
  interface(8),
  module(9),
  property(10),
  unit(11),
  value(12),
  enum_(13),
  keyword(14),
  snippet(15),
  color(16),
  file(17),
  reference(18),
  folder(19),
  enumMember(20),
  constant(21),
  struct(22),
  event(23),
  operator(24),
  typeParameter(25);

  const JsonCompletionItemKind(this.lspValue);

  /// LSP numeric kind (`CompletionItem.kind`).
  final int lspValue;

  /// Parses an LSP numeric kind (1..25); anything else is unknown (`null`).
  /// Useful when adapting an LSP-shaped contribution that carries a raw
  /// numeric `kind` rather than the enum.
  static JsonCompletionItemKind? fromLspValue(Object? value) {
    if (value is! int) return null;
    for (final JsonCompletionItemKind kind in values) {
      if (kind.lspValue == value) return kind;
    }
    return null;
  }
}

/// LSP `MarkupKind` (`'plaintext' | 'markdown'`).
enum JsonMarkupKind {
  plaintext('plaintext'),
  markdown('markdown');

  const JsonMarkupKind(this.lspValue);

  final String lspValue;
}

/// LSP `MarkupContent` (`CompletionItem.documentation` object form):
/// `{kind: 'plaintext' | 'markdown', value}`.
///
/// Upstream JSON completion emits `{kind: 'markdown', value}` for schema
/// `markdownDescription` / `markdownEnumDescriptions` when the client
/// advertises markdown support (`JSONCompletion.fromMarkup`,
/// `jsonCompletion.js:941-946`); every other documentation is a plain LSP
/// string (`description`, `enumDescriptions`, `defaultSnippets.description`
/// or the `''` placeholders), which this port normalises to
/// [JsonMarkupKind.plaintext].
class JsonMarkupContent {
  /// Explicit LSP `MarkupContent` object (`{kind, value}`); an object is
  /// truthy for upstream's duplicate merge even when [value] is empty.
  const JsonMarkupContent({required this.kind, required this.value})
    : isStringForm = false;

  /// A plain LSP documentation string (upstream `description`,
  /// `enumDescriptions`, `''`); only a non-empty string is truthy.
  const JsonMarkupContent.plainText(this.value)
    : kind = JsonMarkupKind.plaintext,
      isStringForm = true;

  /// `fromMarkup`'s object `{kind: 'markdown', value}`; always truthy.
  const JsonMarkupContent.markdown(this.value)
    : kind = JsonMarkupKind.markdown,
      isStringForm = false;

  final JsonMarkupKind kind;
  final String value;

  /// Whether this content represents upstream's bare-string form (as opposed
  /// to a `MarkupContent` object). Only affects the duplicate-documentation
  /// merge truthiness (empty plain strings are falsy upstream).
  final bool isStringForm;

  bool get isMarkdown => kind == JsonMarkupKind.markdown;

  @override
  String toString() =>
      'JsonMarkupContent(${kind.lspValue}, ${value.length} chars)';
}

/// Placeholder documentation upstream attaches as the plain string `''`.
const JsonMarkupContent jsonEmptyDocumentation = JsonMarkupContent.plainText(
  '',
);

/// LSP `InsertTextFormat` (`CompletionItem.insertTextFormat`): upstream JSON
/// completion sets `Snippet` on every item it emits.
enum JsonInsertTextFormat {
  plainText(1),
  snippet(2);

  const JsonInsertTextFormat(this.lspValue);

  final int lspValue;
}

/// LSP `CompletionItemTag` emitted on completion items (`tags`).
enum JsonCompletionItemTag {
  deprecated(1);

  const JsonCompletionItemTag(this.lspValue);

  final int lspValue;
}

/// LSP `InsertTextMode` (`CompletionItem.insertTextMode`);
/// `asIs = 1`, `adjustIndentation = 2`.
enum JsonInsertTextMode {
  asIs(1),
  adjustIndentation(2);

  const JsonInsertTextMode(this.lspValue);

  final int lspValue;
}

/// LSP `Command` carried by `CompletionItem.command` (upstream JSON completion
/// sets `{title: 'Suggest', command: 'editor.action.triggerSuggest'}` on a
/// property whose insert text ends with `$1` + the separator; contributions
/// may set any command).
class JsonCompletionCommand {
  const JsonCompletionCommand({
    required this.title,
    required this.command,
    this.arguments,
  });

  final String title;
  final String command;
  final List<Object?>? arguments;

  @override
  String toString() => 'JsonCompletionCommand($title, $command)';
}

/// Upstream retrigger command
/// (`{title: 'Suggest', command: 'editor.action.triggerSuggest'}`).
const JsonCompletionCommand jsonTriggerSuggestCommand = JsonCompletionCommand(
  title: 'Suggest',
  command: 'editor.action.triggerSuggest',
);

/// Upstream commit characters (`jsonCompletion.js`), applied only when the
/// client asks for them: 5.3.11 defines both sets but hardcodes
/// `supportsCommitCharacters = false`, so reference captures never see them.
const List<String> jsonPropertyCommitCharacters = <String>[':'];
const List<String> jsonValueCommitCharacters = <String>[',', '}', ']'];

/// Label details (upstream `labelDetails`), used for default-value proposals.
class JsonCompletionLabelDetails {
  const JsonCompletionLabelDetails({this.description, this.detail});

  final String? description;
  final String? detail;

  @override
  String toString() =>
      'JsonCompletionLabelDetails($description${detail == null ? '' : ', $detail'})';
}

/// One completion suggestion, upstream-shaped.
class JsonCompletionItem {
  const JsonCompletionItem({
    required this.label,
    required this.kind,
    required this.textEdit,
    required this.insertText,
    this.filterText,
    this.sortText,
    this.documentation,
    this.detail,
    this.labelDetails,
    this.insertTextFormat,
    this.tags,
    this.insertRange,
    this.additionalTextEdits = const <JsonTextEdit>[],
    this.commitCharacters = const <String>[],
    this.preselect = false,
    this.command,
    this.data,
    this.insertTextMode,
    this.triggerSuggest = false,
    this.isRequired = false,
  });

  /// Label shown in the suggest widget (unquoted for property names, JSON
  /// stringified for values, `"..."` for enum/default literals).
  final String label;

  final JsonCompletionItemKind kind;

  /// Replacement range + snippet text (upstream attaches `textEdit` to every
  /// item in the collector).
  final JsonTextEdit textEdit;

  /// Insert text template. Items the JSON completion computer emits itself
  /// always send `InsertTextFormat.Snippet`; contribution-added items keep the
  /// format they pass (unset = LSP plain text).
  final String insertText;

  final String? filterText;
  final String? sortText;

  /// LSP `CompletionItem.documentation` normalised to a
  /// [JsonMarkupContent]: `kind` is [JsonMarkupKind.markdown] for schema
  /// `markdownDescription`/`markdownEnumDescriptions` when the client
  /// supports markdown, and [JsonMarkupKind.plaintext] for every plain
  /// upstream string (`description`, `enumDescriptions`, `''` placeholders).
  /// `null` when upstream omitted documentation (e.g. a schema `enum` item
  /// with no description, or items without a description).
  final JsonMarkupContent? documentation;

  final String? detail;
  final JsonCompletionLabelDetails? labelDetails;

  /// LSP `CompletionItem.insertTextFormat`. Downstream of the upstream JSON
  /// completion every item carries [JsonInsertTextFormat.snippet] (upstream
  /// always sends `InsertTextFormat.Snippet`, including for plain-looking
  /// property/value texts); `null` means an LSP-shaped item omitted it, which
  /// is treated as plain text. The provider binding maps `snippet` to
  /// `CompletionItemInsertTextRule.insertAsSnippet` and keeps [insertText] /
  /// [textEdit] raw so the accept path expands the template.
  final JsonInsertTextFormat? insertTextFormat;

  /// LSP `CompletionItem.tags`; `null` means the item had no tags. The provider
  /// binding maps a `deprecated` tag to `CompletionItem.deprecated`.
  final List<JsonCompletionItemTag>? tags;

  /// LSP `CompletionItem.textEdit` as `InsertReplaceEdit`
  /// (`{insert, replace, newText}`): [textEdit] then carries the *replace*
  /// range and this is the *insert* range. `null` for the plain
  /// `{range, newText}` `TextEdit` shape (insert and replace coincide), which
  /// is what upstream JSON completion emits today.
  final Range? insertRange;

  /// LSP `CompletionItem.additionalTextEdits` in document coordinates; the
  /// provider binding converts them to `MonacoTextEdit` so the suggest accept
  /// path applies them in the same undo element as the main insert. Upstream
  /// JSON completion does not emit any today.
  final List<JsonTextEdit> additionalTextEdits;

  /// Whether [tags] contains LSP `CompletionItemTag.Deprecated`.
  bool get deprecated =>
      tags?.contains(JsonCompletionItemTag.deprecated) ?? false;

  /// Upstream `CompletionItem.commitCharacters`. Empty unless the caller
  /// enables `supportsCommitCharacters` (upstream 5.3.11 hardcodes the flag
  /// off, so reference items never carry them).
  final List<String> commitCharacters;

  /// Upstream `CompletionItem.preselect`. The JSON completion implementation
  /// never sets it; kept so provider bindings can forward the field.
  final bool preselect;

  /// Upstream `CompletionItem.command`, e.g.
  /// [jsonTriggerSuggestCommand] on schema properties whose insert text ends
  /// with `$1` + separator, or any command a contribution attaches. Since
  /// wave125 the provider binding forwards this as `CompletionItem.command`
  /// (id/title/arguments) alongside `data`/`insertTextMode`; [triggerSuggest]
  /// remains as the derived convenience flag.
  final JsonCompletionCommand? command;

  /// Upstream `CompletionItem.data`: arbitrary contribution payload carried
  /// through to `resolveCompletion` (LSP resolve round-trip).
  final Object? data;

  /// Upstream `CompletionItem.insertTextMode`.
  final JsonInsertTextMode? insertTextMode;

  /// Upstream sets a `triggerSuggest` command when the inserted property ends
  /// with `$1` + the separator; the provider binding maps the full command
  /// since wave125 and this flag remains as a convenience projection.
  final bool triggerSuggest;

  /// Extension: whether the property key is listed in a matching schema's
  /// `required` array. Upstream does not mark required properties.
  final bool isRequired;

  JsonCompletionItem copyWith({
    JsonMarkupContent? documentation,
    String? detail,
    JsonCompletionLabelDetails? labelDetails,
    JsonCompletionCommand? command,
    Object? data,
    JsonInsertTextMode? insertTextMode,
  }) {
    return JsonCompletionItem(
      label: label,
      kind: kind,
      textEdit: textEdit,
      insertText: insertText,
      filterText: filterText,
      sortText: sortText,
      documentation: documentation ?? this.documentation,
      detail: detail ?? this.detail,
      labelDetails: labelDetails ?? this.labelDetails,
      insertTextFormat: insertTextFormat,
      tags: tags,
      insertRange: insertRange,
      additionalTextEdits: additionalTextEdits,
      commitCharacters: commitCharacters,
      preselect: preselect,
      command: command ?? this.command,
      data: data ?? this.data,
      insertTextMode: insertTextMode ?? this.insertTextMode,
      triggerSuggest: triggerSuggest,
      isRequired: isRequired,
    );
  }

  /// Collector duplicate merge helper: assigns documentation/detail/
  /// labelDetails explicitly (including `null`), mirroring upstream's
  /// `existing.documentation = suggestion.documentation` etc. when the
  /// existing value is falsy.
  JsonCompletionItem _copyWithMerge({
    required JsonMarkupContent? documentation,
    required String? detail,
    required JsonCompletionLabelDetails? labelDetails,
  }) {
    return JsonCompletionItem(
      label: label,
      kind: kind,
      textEdit: textEdit,
      insertText: insertText,
      filterText: filterText,
      sortText: sortText,
      documentation: documentation,
      detail: detail,
      labelDetails: labelDetails,
      insertTextFormat: insertTextFormat,
      tags: tags,
      insertRange: insertRange,
      additionalTextEdits: additionalTextEdits,
      commitCharacters: commitCharacters,
      preselect: preselect,
      command: command,
      data: data,
      insertTextMode: insertTextMode,
      triggerSuggest: triggerSuggest,
      isRequired: isRequired,
    );
  }

  @override
  String toString() => 'JsonCompletionItem($label, ${kind.name})';
}

/// A registered completion resolve contribution (upstream
/// `JSONCompletionContribution.resolveCompletion`).
///
/// Returning a non-null item short-circuits upstream `doResolve`; returning
/// `null` defers to earlier contributions.
typedef JsonCompletionResolveContribution = JsonCompletionItem? Function(
  JsonCompletionItem item,
);

/// A completion participant mirroring upstream `JSONWorkerContribution`
/// (`jsonContributions.d.ts:3-10`, invoked from `jsonCompletion.js`).
///
/// Extend this class and override only the hooks you need: the collection
/// hooks are no-op defaults and [resolveCompletion] defers (`null`). Monaco's
/// JSON worker registers no contributions, so an empty contribution list (the
/// default everywhere) reproduces upstream's default completion behavior.
///
/// Collection hooks may finish synchronously (return nothing) or
/// asynchronously (return a `Future`). [JsonCompletionComputer.completeAsync]
/// / [JsonLanguageService.completeAsync] await every returned future before
/// the filler step, exactly like upstream's `Promise.all(collectionPromises)`
/// (`jsonCompletion.js:192-203`); the synchronous entry points throw a
/// [StateError] when a hook returns a pending future (a synchronous Dart
/// method cannot await it).
abstract class JsonCompletionContribution {
  const JsonCompletionContribution();

  /// Collects property proposals for the object at [location] (upstream
  /// `collectPropertyCompletions(uri, location, currentWord, addValue, isLast,
  /// result)`; `jsonCompletion.js:162-167`).
  ///
  /// [location] is the AST path of the object node (`getNodePath`),
  /// [currentWord] is the unquoted word at the cursor, [addValue] is whether
  /// the property insertion also includes a value, and [isLast] is upstream's
  /// `separatorAfter === ''` (the cursor is followed by a comma, a closing
  /// token or EOF). Proposals are added through [collector] after the
  /// schema/schema-less property proposals and before the schema-less
  /// `currentWord` fallback item.
  FutureOr<void> collectPropertyCompletions(
    String uri,
    List<Object?> location,
    String currentWord,
    bool addValue,
    bool isLast,
    JsonCompletionCollector collector,
  ) {}

  /// Collects value proposals for property [propertyKey] in the object or
  /// array at [location] (upstream `collectValueCompletions(uri, location,
  /// propertyKey, result)`; `jsonCompletion.js:502-507`).
  FutureOr<void> collectValueCompletions(
    String uri,
    List<Object?> location,
    String propertyKey,
    JsonCompletionCollector collector,
  ) {}

  /// Collects proposals when the cursor is not inside any AST node (upstream
  /// `collectDefaultCompletions(uri, result)`; `jsonCompletion.js:487-491`).
  FutureOr<void> collectDefaultCompletions(
    String uri,
    JsonCompletionCollector collector,
  ) {}

  /// Resolves one completion item (upstream `resolveCompletion(item)` in
  /// `JSONCompletion.doResolve`, `jsonCompletion.js:33-44`). Returning `null`
  /// defers to the next (earlier-registered) contribution; a non-null item
  /// (returned or resolved from a future) short-circuits. The default defers.
  FutureOr<JsonCompletionItem?> resolveCompletion(JsonCompletionItem item) =>
      null;
}

/// Result of a completion request (upstream `CompletionList`).
class JsonCompletionList {
  const JsonCompletionList({required this.items, this.isIncomplete = false});

  final List<JsonCompletionItem> items;
  final bool isIncomplete;

  int get length => items.length;
  bool get isEmpty => items.isEmpty;
}

/// Computes JSON/JSONC completions for plain text + 1-based position.
class JsonCompletionComputer {
  const JsonCompletionComputer._();

  /// Computes completions at [position] in [text].
  ///
  /// [uri] is used for `fileMatch` schema resolution; a document `$schema`
  /// property works without it. [schemas] are the registered associations (the
  /// language service passes its configured list).
  ///
  /// [resolution] is an already-resolved schema set (from
  /// `JsonSchemaResolver.resolveAsync`, used by
  /// `JsonLanguageService.completeAsync` for remote/relative `$schema`
  /// loading). `null` resolves locally from [text], [uri] and [schemas].
  ///
  /// [supportsCommitCharacters] enables the upstream `commitCharacters`
  /// definitions (property items get `[':']`, value items `[',', '}', ']']`).
  /// Upstream 5.3.11 hardcodes the corresponding client-capability flag off,
  /// so the default (`false`) matches the captured upstream results where no
  /// item carries commit characters.
  ///
  /// [supportsMarkdown] mirrors the JSON client capability
  /// `textDocument.completion.completionItem.documentationFormat` containing
  /// `'markdown'` (upstream `JSONCompletion.doesSupportMarkdown`,
  /// `jsonCompletion.js:952-955`). The default `true` matches Monaco's JSON
  /// worker, which constructs the language service with
  /// `ClientCapabilities.LATEST` (`jsonWorker.ts:38`; `documentationFormat`
  /// `['markdown', 'plaintext']`), so `markdownDescription` /
  /// `markdownEnumDescriptions` become [JsonMarkupKind.markdown] content.
  /// Passing `false` emulates a client without markdown: `fromMarkup`
  /// returns `undefined` and plain `description` / `enumDescriptions` are
  /// used where upstream falls back to them.
  ///
  /// [contributions] are upstream `JSONWorkerContribution` participants (see
  /// [JsonCompletionContribution]). They are invoked only when the list is
  /// non-empty, in registration order, after the built-in property/value
  /// proposals and before the schema-less `currentWord` fallback / fillers,
  /// matching `jsonCompletion.js:158-167,189-191,485-518`. A contribution
  /// may add synchronous proposals here; contributions returning a `Future`
  /// are awaited by [completeAsync] and rejected by this synchronous entry
  /// point with a [StateError].
  static JsonCompletionList complete({
    required String text,
    required Position position,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
    bool supportsMarkdown = true,
    JsonSchemaResolution? resolution,
    List<JsonCompletionContribution> contributions =
        const <JsonCompletionContribution>[],
  }) {
    final _PendingCompletion pending = _collect(
      text: text,
      position: position,
      uri: uri,
      schemas: schemas,
      includeValueTemplates: includeValueTemplates,
      includeColorHexTemplates: includeColorHexTemplates,
      supportsCommitCharacters: supportsCommitCharacters,
      supportsMarkdown: supportsMarkdown,
      resolution: resolution,
      contributions: contributions,
    );
    if (pending.promises.isNotEmpty) {
      throw StateError(
        'A completion contribution returned a Future; await it with '
        'JsonCompletionComputer.completeAsync (or '
        'JsonLanguageService.completeAsync) instead of the synchronous '
        'complete path.',
      );
    }
    return pending.finalize();
  }

  /// Asynchronous [complete] that awaits contribution collection futures,
  /// mirroring upstream `JSONCompletion.doComplete`
  /// (`jsonCompletion.js:192-203`).
  ///
  /// Every non-null future returned by
  /// [JsonCompletionContribution.collectPropertyCompletions] /
  /// [JsonCompletionContribution.collectValueCompletions] /
  /// [JsonCompletionContribution.collectDefaultCompletions] is awaited
  /// before the filler step runs, so asynchronous participants can add (or
  /// duplicate) proposals and mark the result incomplete exactly like
  /// upstream's `Promise.all(collectionPromises)`. Synchronous contributions
  /// behave identically to [complete].
  static Future<JsonCompletionList> completeAsync({
    required String text,
    required Position position,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
    bool supportsMarkdown = true,
    JsonSchemaResolution? resolution,
    List<JsonCompletionContribution> contributions =
        const <JsonCompletionContribution>[],
  }) async {
    final _PendingCompletion pending = _collect(
      text: text,
      position: position,
      uri: uri,
      schemas: schemas,
      includeValueTemplates: includeValueTemplates,
      includeColorHexTemplates: includeColorHexTemplates,
      supportsCommitCharacters: supportsCommitCharacters,
      supportsMarkdown: supportsMarkdown,
      resolution: resolution,
      contributions: contributions,
    );
    if (pending.promises.isNotEmpty) {
      await Future.wait(pending.promises);
    }
    return pending.finalize();
  }

  /// Shared synchronous collection step for [complete] / [completeAsync].
  ///
  /// This mirrors `JSONCompletion.doComplete` up to (but excluding) the
  /// `Promise.all(collectionPromises).then(...)` filler block: contribution
  /// futures are collected in [pending.promises] and awaited by the caller.
  static _PendingCompletion _collect({
    required String text,
    required Position position,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
    bool supportsMarkdown = true,
    JsonSchemaResolution? resolution,
    List<JsonCompletionContribution> contributions =
        const <JsonCompletionContribution>[],
  }) {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument doc = JsonParser.parse(document, languageId: 'json');
    final int offset = document.offsetAt(position);

    final JsonNode? initialNode = doc.getNodeFromOffset(
      offset,
      includeRightBound: true,
    );
    if (_isInComment(text, initialNode?.offset ?? 0, offset)) {
      return _PendingCompletion.early();
    }

    JsonNode? node = initialNode;
    if (node != null && offset == node.offset + node.length && offset > 0) {
      final String ch = text[offset - 1];
      if ((node.type == JsonNodeType.object && ch == '}') ||
          (node.type == JsonNodeType.array && ch == ']')) {
        node = node.parent;
      }
    }

    final String currentWord = _getCurrentWord(text, offset);
    final Range overwriteRange;
    if (node != null && _isScalar(node.type)) {
      final Position start = document.positionAt(node.offset);
      final Position end = document.positionAt(node.offset + node.length);
      overwriteRange = Range(
        start.lineNumber,
        start.column,
        end.lineNumber,
        end.column,
      );
    } else {
      int overwriteStart = offset - currentWord.length;
      if (overwriteStart > 0 && text[overwriteStart - 1] == '"') {
        overwriteStart--;
      }
      final Position start = document.positionAt(overwriteStart);
      overwriteRange = Range(
        start.lineNumber,
        start.column,
        position.lineNumber,
        position.column,
      );
    }

    final JsonSchemaResolution resolved =
        resolution ??
        JsonSchemaResolver.resolve(document: doc, uri: uri, schemas: schemas);
    final JsonCompletionCollector collector = JsonCompletionCollector(
      overwriteRange,
      supportsCommitCharacters: supportsCommitCharacters,
    );

    bool addValue = true;
    JsonNode? currentProperty;
    if (node != null && node.type == JsonNodeType.string) {
      final JsonNode? parent = node.parent;
      if (parent != null &&
          parent.type == JsonNodeType.property &&
          parent.keyNode == node) {
        addValue = parent.valueNode == null;
        currentProperty = parent;
        node = parent.parent;
      }
    }

    final Map<String, bool> types = <String, bool>{};
    final _PendingCompletion pending = _PendingCompletion(
      collector: collector,
      types: types,
      text: text,
      offset: offset,
      node: node,
    );

    // ---- property proposals ------------------------------------------------
    if (node != null && node.type == JsonNodeType.object) {
      // Don't suggest keys when the cursor is just before the opening brace.
      if (node.offset == offset) {
        return _PendingCompletion.early();
      }
      for (final JsonNode property in node.properties) {
        if (currentProperty == null || currentProperty != property) {
          final Object? key = property.keyNode?.value;
          if (key is String) collector.reserve(key);
        }
      }
      String separatorAfter = '';
      if (addValue) {
        separatorAfter = _evaluateSeparatorAfter(
          text,
          document.offsetAt(
            Position(overwriteRange.endLineNumber, overwriteRange.endColumn),
          ),
        );
      }
      if (resolved.isPresent) {
        final Set<String> required = requiredPropertiesForObject(
          doc,
          resolved.schemas,
          node,
        );
        _getPropertyCompletions(
          resolved.schemas,
          doc,
          node,
          addValue,
          separatorAfter,
          collector,
          required,
          supportsMarkdown,
        );
      } else {
        _getSchemaLessPropertyCompletions(doc, node, collector);
      }
      // Upstream `jsonCompletion.js:158-167`: contributions run after the
      // schema/schema-less property proposals and before the schema-less
      // `currentWord` fallback item. `isLast` is `separatorAfter === ''`.
      if (contributions.isNotEmpty) {
        final List<Object?> location = jsonNodePath(node);
        for (final JsonCompletionContribution contribution in contributions) {
          final Object? result = contribution.collectPropertyCompletions(
            uri ?? '',
            location,
            currentWord,
            addValue,
            separatorAfter.isEmpty,
            collector,
          );
          _trackCollectionFuture(result, pending.promises);
        }
      }
      if (!resolved.isPresent &&
          currentWord.isNotEmpty &&
          text[offset - currentWord.length - 1] != '"') {
        collector.addSnippet(
          label: _labelForValue(currentWord),
          kind: JsonCompletionItemKind.property,
          insertText: _getInsertTextForProperty(
            currentWord,
            null,
            false,
            separatorAfter,
          ),
          documentation: jsonEmptyDocumentation,
        );
        collector.isIncomplete = true;
      }
    }

    // ---- value proposals ---------------------------------------------------
    if (resolved.isPresent) {
      // Upstream `getValueCompletions(schema, ...)` runs once against the
      // single resolved schema: `createCombinedSchema` wraps several matched
      // schemas in `{allOf: [...]}`. A `$schema` that cannot be loaded is a
      // truthy schema with no content (`resolved.schemas` empty), so the
      // schema-less fallback is skipped while `$schema` value suggestions and
      // fillers still work.
      _getValueCompletions(
        doc,
        resolved.schemas,
        node,
        offset,
        document,
        collector,
        types,
        schemas,
        includeColorHexTemplates,
        supportsMarkdown,
      );
    } else {
      _getSchemaLessValueCompletions(
        doc,
        node,
        offset,
        document,
        collector,
        JsonSchemaResolver.registeredSchemaIds(schemas),
      );
    }

    // ---- extensions: schema-less literal templates / color hex -------------
    if (!resolved.isPresent) {
      final _ValueContext context = _valueContext(doc, document, offset);
      if (context.active) {
        final String separatorAfter = _evaluateSeparatorAfter(
          text,
          context.offsetForSeparator,
        );
        if (includeValueTemplates) {
          _addSchemaLessValueTemplates(
            includeObjects: context.hasNode,
            separatorAfter: separatorAfter,
            collector: collector,
          );
        }
        if (includeColorHexTemplates &&
            _looksLikeColorKey(context.propertyKey)) {
          _addColorHexValueCompletions(separatorAfter, collector);
        }
      }
    }

    // ---- contributions: value / default proposals -------------------------
    // Upstream `getContributedValueCompletions` is called unconditionally
    // when at least one contribution is registered (`jsonCompletion.js:189-191`).
    if (contributions.isNotEmpty) {
      _getContributedValueCompletions(
        uri ?? '',
        node,
        offset,
        collector,
        pending.promises,
        contributions,
      );
    }

    return pending;
  }

  /// Applies registered resolve contributions to [item], mirroring upstream
  /// `JSONCompletion.doResolve`: contributions are consulted last-registered
  /// first and the first non-null result wins; otherwise [item] is returned
  /// unchanged.
  ///
  /// Monaco's JSON worker builds `vscode-json-languageservice` without any
  /// `contributions` (`jsonWorker.ts`), so in the upstream configuration this
  /// is the identity function: schema documentation is already attached while
  /// completions are computed (external and transitive remote `$ref` schemas
  /// are resolved by `JsonSchemaResolver.resolveAsync` before completion when
  /// the async path is used; the synchronous path resolves only locally), so
  /// there is nothing left to resolve asynchronously. The captured reference
  /// stores pre/post items for every resolve fixture and they are always
  /// identical.
  static JsonCompletionItem resolve(
    JsonCompletionItem item, {
    List<JsonCompletionResolveContribution> contributions =
        const <JsonCompletionResolveContribution>[],
  }) {
    for (int i = contributions.length - 1; i >= 0; i--) {
      final JsonCompletionItem? resolved = contributions[i](item);
      if (resolved != null) return resolved;
    }
    return item;
  }

  /// Async resolve for upstream-shaped [JsonCompletionContribution]
  /// participants, whose [JsonCompletionContribution.resolveCompletion] hook
  /// may return a `Future` (upstream `Thenable<CompletionItem>`).
  ///
  /// Mirrors `JSONCompletion.doResolve` (`jsonCompletion.js:33-44`):
  /// contributions are consulted last-registered first and the first non-null
  /// result (synchronous or awaited) wins; otherwise [item] is returned
  /// unchanged. A future that resolves to `null` defers to the next
  /// contribution, matching the `null`-defers contract of the synchronous
  /// [JsonCompletionResolveContribution] list.
  static Future<JsonCompletionItem> resolveAsync(
    JsonCompletionItem item, {
    List<JsonCompletionContribution> contributions =
        const <JsonCompletionContribution>[],
  }) async {
    for (int i = contributions.length - 1; i >= 0; i--) {
      final Object? resolver = contributions[i].resolveCompletion(item);
      JsonCompletionItem? resolved;
      if (resolver is Future) {
        final Object? value = await resolver;
        if (value is JsonCompletionItem) {
          resolved = value;
        }
      } else if (resolver is JsonCompletionItem) {
        resolved = resolver;
      }
      if (resolved != null) return resolved;
    }
    return item;
  }

  // -------------------------------------------------------------------------
  // Schema property completions.
  // -------------------------------------------------------------------------

  static void _getPropertyCompletions(
    List<Map<String, Object?>> schemaMaps,
    JsonDocument doc,
    JsonNode node,
    bool addValue,
    String separatorAfter,
    JsonCompletionCollector collector,
    Set<String> required,
    bool supportsMarkdown,
  ) {
    // Upstream `getPropertyCompletions`: ONE
    // `doc.getMatchingSchemas(schema.schema, node.offset)` call over the
    // resolved root (the synthetic allOf wrapper for several fileMatch
    // schemas, `createCombinedSchema`).
    for (final JsonSchemaMatch match in JsonSchemaMatcher.matchingSchemasForAll(
      doc.root!,
      schemaMaps,
      focusOffset: node.offset,
    )) {
      if (match.node != node || match.inverted) continue;
      final Map<String, Object?>? schemaProperties = mapOfJsonSchema(
        match.schema['properties'],
      );
      if (schemaProperties != null) {
        for (final MapEntry<String, Object?> entry
            in schemaProperties.entries) {
          final String key = entry.key;
          final Map<String, Object?>? propertySchema = mapOfJsonSchema(
            entry.value,
          );
          if (propertySchema == null) continue;
          if (isJsonSchemaTruthy(propertySchema['deprecationMessage']) ||
              isJsonSchemaTruthy(propertySchema['doNotSuggest'])) {
            continue;
          }
          final String insertText = _getInsertTextForProperty(
            key,
            propertySchema,
            addValue,
            separatorAfter,
          );
          final Object? suggestSortText = propertySchema['suggestSortText'];
          collector.addSnippet(
            label: key,
            kind: JsonCompletionItemKind.property,
            insertText: insertText,
            filterText: _getFilterTextForValue(key),
            documentation: _plainDocumentation(
              propertySchema,
              supportsMarkdown: supportsMarkdown,
            ),
            sortText: suggestSortText is String ? suggestSortText : null,
            triggerSuggest:
                addValue && insertText.endsWith('\$1$separatorAfter'),
            isRequired: required.contains(key),
          );
        }
      }

      final Map<String, Object?>? propertyNames = mapOfJsonSchema(
        match.schema['propertyNames'],
      );
      if (propertyNames != null &&
          !isJsonSchemaTruthy(propertyNames['deprecationMessage']) &&
          !isJsonSchemaTruthy(propertyNames['doNotSuggest'])) {
        void addPropertyName(
          String name, [
          JsonMarkupContent? enumDescription,
        ]) {
          final String insertText = _getInsertTextForProperty(
            name,
            null,
            addValue,
            separatorAfter,
          );
          // Upstream `enumDescription || fromMarkup(markdownDescription) ||
          // description || ''` (`jsonCompletion.js:244`).
          final JsonMarkupContent documentation =
              (enumDescription != null &&
                  _isTruthyDocumentation(enumDescription))
              ? enumDescription
              : _plainDocumentation(
                  propertyNames,
                  supportsMarkdown: supportsMarkdown,
                );
          final Object? suggestSortText = propertyNames['suggestSortText'];
          collector.addSnippet(
            label: name,
            kind: JsonCompletionItemKind.property,
            insertText: insertText,
            filterText: _getFilterTextForValue(name),
            documentation: documentation,
            sortText: suggestSortText is String ? suggestSortText : null,
            triggerSuggest:
                addValue && insertText.endsWith('\$1$separatorAfter'),
            isRequired: required.contains(name),
          );
        }

        final Object? enumValues = propertyNames['enum'];
        if (enumValues is List) {
          final Object? markdownDescriptions =
              propertyNames['markdownEnumDescriptions'];
          final Object? descriptions = propertyNames['enumDescriptions'];
          for (int i = 0; i < enumValues.length; i++) {
            // Upstream `jsonCompletion.js:259-264`: a present
            // `markdownEnumDescriptions` list takes the branch even when
            // markdown is unsupported (fromMarkup then returns undefined, so
            // enumDescriptions is NOT consulted and the item falls back to
            // the propertyNames description).
            JsonMarkupContent? enumDescription;
            if (markdownDescriptions is List &&
                i < markdownDescriptions.length) {
              enumDescription = _fromMarkup(
                markdownDescriptions[i],
                supportsMarkdown: supportsMarkdown,
              );
            } else if (descriptions is List &&
                i < descriptions.length &&
                descriptions[i] is String) {
              enumDescription = JsonMarkupContent.plainText(
                descriptions[i] as String,
              );
            }
            final Object? value = enumValues[i];
            addPropertyName(
              value is String ? value : jsonStringify(value),
              enumDescription,
            );
          }
        }
        if (propertyNames.containsKey('const')) {
          final Object? value = propertyNames['const'];
          addPropertyName(value is String ? value : jsonStringify(value));
        }
      }
    }
  }

  static void _getSchemaLessPropertyCompletions(
    JsonDocument doc,
    JsonNode node,
    JsonCompletionCollector collector,
  ) {
    void collectCompletionsForSimilarObject(JsonNode object) {
      for (final JsonNode property in object.properties) {
        final Object? key = property.keyNode?.value;
        if (key is! String) continue;
        collector.addSnippet(
          label: key,
          kind: JsonCompletionItemKind.property,
          insertText: _getInsertTextForValue(key, ''),
          filterText: _getFilterTextForValue(key),
          documentation: jsonEmptyDocumentation,
        );
      }
    }

    final JsonNode? parent = node.parent;
    if (parent != null) {
      if (parent.type == JsonNodeType.property) {
        final Object? parentKey = parent.keyNode?.value;
        visitJsonNodes(doc.root, (JsonNode n) {
          if (n.type == JsonNodeType.property &&
              n != parent &&
              n.keyNode?.value == parentKey &&
              n.valueNode?.type == JsonNodeType.object) {
            collectCompletionsForSimilarObject(n.valueNode!);
          }
          return true;
        });
      } else if (parent.type == JsonNodeType.array) {
        for (final JsonNode item in parent.items) {
          if (item.type == JsonNodeType.object && item != node) {
            collectCompletionsForSimilarObject(item);
          }
        }
      }
    } else if (node.type == JsonNodeType.object) {
      collector.addSnippet(
        label: r'$schema',
        kind: JsonCompletionItemKind.property,
        insertText: _getInsertTextForProperty(r'$schema', null, true, ''),
        filterText: _getFilterTextForValue(r'$schema'),
        documentation: jsonEmptyDocumentation,
      );
    }
  }

  // -------------------------------------------------------------------------
  // Schema-less value completions (upstream behavior).
  // -------------------------------------------------------------------------

  static void _getSchemaLessValueCompletions(
    JsonDocument doc,
    JsonNode? node,
    int offset,
    JsonTextDocument document,
    JsonCompletionCollector collector,
    List<String> registeredSchemaIds,
  ) {
    int offsetForSeparator = offset;
    if (node != null && _isScalar(node.type)) {
      offsetForSeparator = node.offset + node.length;
      node = node.parent;
    }
    if (node == null) {
      collector.addSnippet(
        label: 'Empty object',
        kind: JsonCompletionItemKind.module,
        insertText: _getInsertTextForValue(<String, Object?>{}, ''),
        documentation: jsonEmptyDocumentation,
      );
      collector.addSnippet(
        label: 'Empty array',
        kind: JsonCompletionItemKind.value,
        insertText: _getInsertTextForValue(<Object?>[], ''),
        documentation: jsonEmptyDocumentation,
      );
      return;
    }

    final String separatorAfter = _evaluateSeparatorAfter(
      document.text,
      offsetForSeparator,
    );

    void collectSuggestionsForValues(JsonNode value) {
      final JsonNode? parent = value.parent;
      if (parent != null &&
          !jsonNodeContains(parent, offset, includeRightBound: true)) {
        collector.addSnippet(
          label: _getLabelTextForMatchingNode(value, document.text),
          kind: _suggestionKindForNodeType(value.type),
          insertText: _getInsertTextForMatchingNode(
            value,
            document.text,
            separatorAfter,
          ),
          documentation: jsonEmptyDocumentation,
        );
      }
      if (value.type == JsonNodeType.boolean) {
        _addBooleanValueCompletion(
          value.value != true,
          separatorAfter,
          collector,
        );
      }
    }

    if (node.type == JsonNodeType.property) {
      final int colonOffset = node.colonOffset > 0 ? node.colonOffset : 0;
      if (offset > colonOffset) {
        final JsonNode? valueNode = node.valueNode;
        if (valueNode != null &&
            (offset > valueNode.offset + valueNode.length ||
                valueNode.type == JsonNodeType.object ||
                valueNode.type == JsonNodeType.array)) {
          return;
        }
        final Object? parentKey = node.keyNode?.value;
        if (parentKey is String) {
          visitJsonNodes(doc.root, (JsonNode n) {
            if (n.type == JsonNodeType.property &&
                n.keyNode?.value == parentKey &&
                n.valueNode != null) {
              collectSuggestionsForValues(n.valueNode!);
            }
            return true;
          });
        }
        if (parentKey == r'$schema' &&
            node.parent != null &&
            node.parent!.parent == null) {
          _addDollarSchemaCompletions(
            separatorAfter,
            collector,
            registeredSchemaIds,
          );
        }
      }
    }

    if (node.type == JsonNodeType.array) {
      final JsonNode? parent = node.parent;
      if (parent != null && parent.type == JsonNodeType.property) {
        final Object? parentKey = parent.keyNode?.value;
        if (parentKey is String) {
          visitJsonNodes(doc.root, (JsonNode n) {
            if (n.type == JsonNodeType.property &&
                n.keyNode?.value == parentKey &&
                n.valueNode?.type == JsonNodeType.array) {
              for (final JsonNode item in n.valueNode!.items) {
                collectSuggestionsForValues(item);
              }
            }
            return true;
          });
        }
      } else {
        for (final JsonNode item in node.items) {
          collectSuggestionsForValues(item);
        }
      }
    }
  }

  // -------------------------------------------------------------------------
  // Contributed value completions.
  // -------------------------------------------------------------------------

  /// Registers [result] on [promises] when a contribution hook returned a
  /// future (upstream `if (collectPromise) collectionPromises.push(...)`).
  static void _trackCollectionFuture(
    Object? result,
    List<Future<void>> promises,
  ) {
    if (result is Future) {
      promises.add(result.then<void>((_) {}));
    }
  }

  /// Upstream `getContributedValueCompletions`
  /// (`jsonCompletion.js:485-512`): default proposals when there is no node,
  /// value proposals when the cursor is in a property value position.
  static void _getContributedValueCompletions(
    String uri,
    JsonNode? node,
    int offset,
    JsonCompletionCollector collector,
    List<Future<void>> collectionPromises,
    List<JsonCompletionContribution> contributions,
  ) {
    if (node == null) {
      for (final JsonCompletionContribution contribution in contributions) {
        final Object? result = contribution.collectDefaultCompletions(
          uri,
          collector,
        );
        _trackCollectionFuture(result, collectionPromises);
      }
      return;
    }
    if (_isScalar(node.type)) {
      node = node.parent;
    }
    if (node != null && node.type == JsonNodeType.property) {
      final int colonOffset = node.colonOffset > 0 ? node.colonOffset : 0;
      if (offset > colonOffset) {
        final Object? key = node.keyNode?.value;
        final JsonNode? valueNode = node.valueNode;
        final JsonNode? parent = node.parent;
        if ((valueNode == null ||
                offset <= valueNode.offset + valueNode.length) &&
            parent != null &&
            key is String) {
          final List<Object?> location = jsonNodePath(parent);
          for (final JsonCompletionContribution contribution in contributions) {
            final Object? result = contribution.collectValueCompletions(
              uri,
              location,
              key,
              collector,
            );
            _trackCollectionFuture(result, collectionPromises);
          }
        }
      }
    }
  }

  // -------------------------------------------------------------------------
  // Schema value completions.
  // -------------------------------------------------------------------------

  static void _getValueCompletions(
    JsonDocument doc,
    List<Map<String, Object?>> schemaMaps,
    JsonNode? node,
    int offset,
    JsonTextDocument document,
    JsonCompletionCollector collector,
    Map<String, bool> types,
    List<JsonSchemaAssociation> schemas,
    bool includeColorHexTemplates,
    bool supportsMarkdown,
  ) {
    int offsetForSeparator = offset;
    String? parentKey;
    JsonNode? valueNode;

    if (node != null && _isScalar(node.type)) {
      offsetForSeparator = node.offset + node.length;
      valueNode = node;
      node = node.parent;
    }
    if (node == null) {
      // Upstream `getValueCompletions` calls
      // `addSchemaValueCompletions(schema.schema, '', ...)` on the single
      // resolved root, i.e. the synthetic allOf wrapper for several schemas.
      final Map<String, Object?>? combined = JsonSchemaMatcher.combinedSchema(
        schemaMaps,
      );
      if (combined != null) {
        _addSchemaValueCompletions(
          combined,
          '',
          collector,
          types,
          includeColorHexTemplates: includeColorHexTemplates,
          supportsMarkdown: supportsMarkdown,
        );
      }
      return;
    }
    if (node.type == JsonNodeType.property) {
      final int colonOffset = node.colonOffset > 0 ? node.colonOffset : 0;
      if (offset > colonOffset) {
        final JsonNode? propertyValue = node.valueNode;
        if (propertyValue != null &&
            offset > propertyValue.offset + propertyValue.length) {
          return; // we are past the value node
        }
        final Object? key = node.keyNode?.value;
        if (key is String) parentKey = key;
        node = node.parent;
      }
    }

    if (node != null &&
        (parentKey != null || node.type == JsonNodeType.array)) {
      final String separatorAfter = _evaluateSeparatorAfter(
        document.text,
        offsetForSeparator,
      );
      final List<JsonSchemaMatch> matching = <JsonSchemaMatch>[];
      // Upstream `getValueCompletions`: ONE
      // `doc.getMatchingSchemas(schema.schema, node.offset, valueNode)` call
      // over the resolved root (the allOf wrapper for several fileMatch
      // schemas).
      for (final JsonSchemaMatch match
          in JsonSchemaMatcher.matchingSchemasForAll(
            doc.root!,
            schemaMaps,
            focusOffset: node.offset,
            exclude: valueNode,
          )) {
        if (match.node == node && !match.inverted) matching.add(match);
      }

      for (final JsonSchemaMatch match in matching) {
        final Map<String, Object?> schema = match.schema;

        if (node.type == JsonNodeType.array && schema['items'] != null) {
          Set<String>? existingValues;
          if (isJsonSchemaTruthy(schema['uniqueItems'])) {
            existingValues = <String>{};
            for (final JsonNode child in node.items) {
              if (child.type != JsonNodeType.array &&
                  child.type != JsonNodeType.object) {
                existingValues.add(_labelForValue(child.getNodeValue()));
              }
            }
          }
          final bool Function(String)? previousFilter = collector.labelFilter;
          if (existingValues != null) {
            collector.labelFilter = (String label) =>
                !existingValues!.contains(label);
          }
          try {
            final Object? items = schema['items'];
            if (items is List) {
              final int index = _findItemAtOffset(node, document, offset);
              if (index < items.length) {
                _addSchemaValueCompletions(
                  items[index],
                  separatorAfter,
                  collector,
                  types,
                  includeColorHexTemplates: includeColorHexTemplates,
                  supportsMarkdown: supportsMarkdown,
                );
              }
            } else {
              _addSchemaValueCompletions(
                items,
                separatorAfter,
                collector,
                types,
                includeColorHexTemplates: includeColorHexTemplates,
                supportsMarkdown: supportsMarkdown,
              );
            }
          } finally {
            collector.labelFilter = previousFilter;
          }
        }

        if (parentKey != null) {
          bool propertyMatched = false;
          final Map<String, Object?>? properties = mapOfJsonSchema(
            schema['properties'],
          );
          final Object? propertySchema = properties?[parentKey];
          if (propertySchema != null) {
            propertyMatched = true;
            _addSchemaValueCompletions(
              propertySchema,
              separatorAfter,
              collector,
              types,
              includeColorHexTemplates: includeColorHexTemplates,
              supportsMarkdown: supportsMarkdown,
            );
          }
          if (!propertyMatched) {
            final Map<String, Object?>? patternProperties = mapOfJsonSchema(
              schema['patternProperties'],
            );
            if (patternProperties != null) {
              for (final MapEntry<String, Object?> entry
                  in patternProperties.entries) {
                final RegExp? regex = tryJsonSchemaRegex(entry.key);
                if (regex != null && regex.hasMatch(parentKey)) {
                  propertyMatched = true;
                  _addSchemaValueCompletions(
                    entry.value,
                    separatorAfter,
                    collector,
                    types,
                    includeColorHexTemplates: includeColorHexTemplates,
                    supportsMarkdown: supportsMarkdown,
                  );
                }
              }
            }
          }
          if (!propertyMatched) {
            final Object? additionalProperties = schema['additionalProperties'];
            if (isJsonSchemaTruthy(additionalProperties)) {
              _addSchemaValueCompletions(
                additionalProperties,
                separatorAfter,
                collector,
                types,
                includeColorHexTemplates: includeColorHexTemplates,
                supportsMarkdown: supportsMarkdown,
              );
            }
          }
        }
      }

      if (parentKey == r'$schema' && node.parent == null) {
        _addDollarSchemaCompletions(
          separatorAfter,
          collector,
          JsonSchemaResolver.registeredSchemaIds(schemas),
        );
      }
      if (types['boolean'] == true) {
        _addBooleanValueCompletion(true, separatorAfter, collector);
        _addBooleanValueCompletion(false, separatorAfter, collector);
      }
      if (types['null'] == true) {
        _addNullValueCompletion(separatorAfter, collector);
      }
    }
  }

  static void _addSchemaValueCompletions(
    Object? schemaRef,
    String separatorAfter,
    JsonCompletionCollector collector,
    Map<String, bool> types, {
    required bool includeColorHexTemplates,
    required bool supportsMarkdown,
  }) {
    final Map<String, Object?>? schema = mapOfJsonSchema(schemaRef);
    if (schema == null) return;
    _addEnumValueCompletions(
      schema,
      separatorAfter,
      collector,
      supportsMarkdown: supportsMarkdown,
    );
    _addDefaultValueCompletions(
      schema,
      separatorAfter,
      collector,
      supportsMarkdown: supportsMarkdown,
    );
    _collectTypes(schema, types);
    for (final String keyword in const <String>['allOf', 'anyOf', 'oneOf']) {
      final Object? alternatives = schema[keyword];
      if (alternatives is List) {
        for (final Object? alternative in alternatives) {
          _addSchemaValueCompletions(
            alternative,
            separatorAfter,
            collector,
            types,
            includeColorHexTemplates: includeColorHexTemplates,
            supportsMarkdown: supportsMarkdown,
          );
        }
      }
    }
    if (includeColorHexTemplates && _isColorFormat(schema)) {
      _addColorHexValueCompletions(separatorAfter, collector);
    }
  }

  static void _addEnumValueCompletions(
    Map<String, Object?> schema,
    String separatorAfter,
    JsonCompletionCollector collector, {
    required bool supportsMarkdown,
  }) {
    final Object? schemaType = schema['type'];
    // Upstream `addEnumValueCompletions` (`jsonCompletion.js:600-648`):
    // `documentation: fromMarkup(schema.markdownDescription) ||
    // schema.description`.
    final JsonMarkupContent? documentation = _optionalDocumentation(
      schema,
      supportsMarkdown: supportsMarkdown,
    );
    if (schema.containsKey('const')) {
      final Object? value = schema['const'];
      collector.addSnippet(
        label: _labelForValue(value),
        kind: _suggestionKindForSchemaType(schemaType),
        insertText: _getInsertTextForValue(value, separatorAfter),
        documentation: documentation,
      );
    }
    final Object? enumValues = schema['enum'];
    if (enumValues is List) {
      final Object? markdownDescriptions = schema['markdownEnumDescriptions'];
      final Object? descriptions = schema['enumDescriptions'];
      for (int i = 0; i < enumValues.length; i++) {
        JsonMarkupContent? itemDocumentation = documentation;
        if (markdownDescriptions is List &&
            i < markdownDescriptions.length &&
            supportsMarkdown) {
          // When the client supports markdown and the list covers this
          // entry, upstream assigns `fromMarkup(markdownEnumDescriptions[i])`
          // even if that yields undefined (empty entry); enumDescriptions is
          // NOT consulted in that branch.
          itemDocumentation = _fromMarkup(
            markdownDescriptions[i],
            supportsMarkdown: supportsMarkdown,
          );
        } else if (descriptions is List &&
            i < descriptions.length &&
            descriptions[i] is String) {
          itemDocumentation = JsonMarkupContent.plainText(
            descriptions[i] as String,
          );
        }
        final Object? value = enumValues[i];
        collector.addSnippet(
          label: _labelForValue(value),
          kind: _suggestionKindForSchemaType(schemaType),
          insertText: _getInsertTextForValue(value, separatorAfter),
          documentation: itemDocumentation,
        );
      }
    }
  }

  static void _addDefaultValueCompletions(
    Map<String, Object?> schema,
    String separatorAfter,
    JsonCompletionCollector collector, {
    int arrayDepth = 0,
    required bool supportsMarkdown,
  }) {
    bool hasProposals = false;
    Object? wrap(Object? value) {
      Object? wrapped = value;
      for (int i = 0; i < arrayDepth; i++) {
        wrapped = <Object?>[wrapped];
      }
      return wrapped;
    }

    JsonCompletionItemKind kindFor() => arrayDepth > 0
        ? JsonCompletionItemKind.value
        : _suggestionKindForSchemaType(schema['type']);

    if (schema.containsKey('default')) {
      final Object? value = wrap(schema['default']);
      collector.addSnippet(
        label: _labelForValue(value),
        kind: kindFor(),
        insertText: _getInsertTextForValue(value, separatorAfter),
        labelDetails: const JsonCompletionLabelDetails(
          description: 'Default value',
        ),
      );
      hasProposals = true;
    }
    final Object? examples = schema['examples'];
    if (examples is List) {
      for (final Object? example in examples) {
        final Object? value = wrap(example);
        collector.addSnippet(
          label: _labelForValue(value),
          kind: kindFor(),
          insertText: _getInsertTextForValue(value, separatorAfter),
        );
        hasProposals = true;
      }
    }
    final Object? defaultSnippets = schema['defaultSnippets'];
    if (defaultSnippets is List) {
      for (final Object? entry in defaultSnippets) {
        final Map<String, Object?>? snippet = mapOfJsonSchema(entry);
        if (snippet == null) continue;
        Object? type = schema['type'];
        Object? value = snippet['body'];
        String? label = snippet['label'] is String
            ? snippet['label'] as String
            : null;
        String? insertText;
        String? filterText;
        if (snippet.containsKey('body')) {
          // Upstream shadows `type` inside this branch (`let type =
          // schema.type`) and the `arrayDepth` loop only mutates that shadow,
          // so the item kind still comes from the schema type (a snippet body
          // wrapped for an array item stays `module` for object schemas).
          for (int i = 0; i < arrayDepth; i++) {
            value = <Object?>[value];
          }
          insertText = _getInsertTextForSnippetValue(value, separatorAfter);
          filterText = _getFilterTextForSnippetValue(value);
          label ??= _getLabelForSnippetValue(value);
        } else {
          final Object? bodyText = snippet['bodyText'];
          if (bodyText is! String) continue;
          String prefix = '';
          String suffix = '';
          String indent = '';
          for (int i = 0; i < arrayDepth; i++) {
            prefix = '$prefix$indent[\n';
            suffix = '$suffix\n$indent]';
            indent += '\t';
            type = 'array';
          }
          insertText =
              '$prefix$indent${bodyText.split('\n').join('\n$indent')}'
              '$suffix$separatorAfter';
          label ??= insertText;
          filterText = insertText.replaceAll('\n', '');
        }
        collector.addSnippet(
          label: label,
          kind: _suggestionKindForSchemaType(type),
          insertText: insertText,
          filterText: filterText,
          documentation: _snippetDocumentation(
            snippet,
            supportsMarkdown: supportsMarkdown,
          ),
        );
        hasProposals = true;
      }
    }
    final Object? items = schema['items'];
    if (!hasProposals && items is Map && arrayDepth < 5) {
      final Map<String, Object?>? itemSchema = mapOfJsonSchema(items);
      if (itemSchema != null) {
        _addDefaultValueCompletions(
          itemSchema,
          separatorAfter,
          collector,
          arrayDepth: arrayDepth + 1,
          supportsMarkdown: supportsMarkdown,
        );
      }
    }
  }

  static void _collectTypes(
    Map<String, Object?> schema,
    Map<String, bool> types,
  ) {
    if (schema['enum'] is List || schema.containsKey('const')) return;
    final Object? type = schema['type'];
    if (type is List) {
      for (final Object? entry in type) {
        if (entry is String) types[entry] = true;
      }
    } else if (type is String) {
      types[type] = true;
    }
  }

  static void _addFillerValueCompletions(
    Map<String, bool> types,
    String separatorAfter,
    JsonCompletionCollector collector,
  ) {
    if (types['object'] == true) {
      collector.addSnippet(
        label: '{}',
        kind: JsonCompletionItemKind.module,
        insertText: _getInsertTextForGuessedValue(
          <String, Object?>{},
          separatorAfter,
        ),
        detail: 'New object',
        documentation: jsonEmptyDocumentation,
      );
    }
    if (types['array'] == true) {
      collector.addSnippet(
        label: '[]',
        kind: JsonCompletionItemKind.value,
        insertText: _getInsertTextForGuessedValue(<Object?>[], separatorAfter),
        detail: 'New array',
        documentation: jsonEmptyDocumentation,
      );
    }
  }

  static void _addBooleanValueCompletion(
    bool value,
    String separatorAfter,
    JsonCompletionCollector collector,
  ) {
    collector.addSnippet(
      label: value ? 'true' : 'false',
      kind: JsonCompletionItemKind.value,
      insertText: _getInsertTextForValue(value, separatorAfter),
      documentation: jsonEmptyDocumentation,
    );
  }

  static void _addNullValueCompletion(
    String separatorAfter,
    JsonCompletionCollector collector,
  ) {
    collector.addSnippet(
      label: 'null',
      kind: JsonCompletionItemKind.value,
      insertText: 'null$separatorAfter',
      documentation: jsonEmptyDocumentation,
    );
  }

  static void _addDollarSchemaCompletions(
    String separatorAfter,
    JsonCompletionCollector collector,
    List<String> registeredSchemaIds,
  ) {
    for (final String schemaId in registeredSchemaIds) {
      String value = schemaId;
      if (value.startsWith('http://json-schema.org/draft-')) {
        value = '$value#';
      }
      collector.addSnippet(
        label: _labelForValue(value),
        kind: JsonCompletionItemKind.module,
        insertText: _getInsertTextForValue(value, separatorAfter),
        filterText: _getFilterTextForValue(value),
        documentation: jsonEmptyDocumentation,
      );
    }
  }

  // -------------------------------------------------------------------------
  // Extensions: schema-less value templates and color hex templates.
  // -------------------------------------------------------------------------

  static void _addSchemaLessValueTemplates({
    required bool includeObjects,
    required String separatorAfter,
    required JsonCompletionCollector collector,
  }) {
    collector.addSnippet(
      label: 'true',
      kind: JsonCompletionItemKind.value,
      insertText: _getInsertTextForValue(true, separatorAfter),
      documentation: jsonEmptyDocumentation,
    );
    collector.addSnippet(
      label: 'false',
      kind: JsonCompletionItemKind.value,
      insertText: _getInsertTextForValue(false, separatorAfter),
      documentation: jsonEmptyDocumentation,
    );
    collector.addSnippet(
      label: 'null',
      kind: JsonCompletionItemKind.value,
      insertText: 'null$separatorAfter',
      documentation: jsonEmptyDocumentation,
    );
    collector.addSnippet(
      label: '""',
      kind: JsonCompletionItemKind.value,
      insertText: '"${r'$'}{1:}"$separatorAfter',
      documentation: jsonEmptyDocumentation,
    );
    collector.addSnippet(
      label: '0',
      kind: JsonCompletionItemKind.value,
      insertText: '${r'$'}{1:0}$separatorAfter',
      documentation: jsonEmptyDocumentation,
    );
    if (includeObjects) {
      collector.addSnippet(
        label: '{}',
        kind: JsonCompletionItemKind.module,
        insertText: '{\$1}$separatorAfter',
        documentation: jsonEmptyDocumentation,
      );
      collector.addSnippet(
        label: '[]',
        kind: JsonCompletionItemKind.value,
        insertText: '[\$1]$separatorAfter',
        documentation: jsonEmptyDocumentation,
      );
    }
  }

  static void _addColorHexValueCompletions(
    String separatorAfter,
    JsonCompletionCollector collector,
  ) {
    for (final String hex in const <String>['#RRGGBB', '#RRGGBBAA']) {
      collector.addSnippet(
        label: _labelForValue(hex),
        kind: JsonCompletionItemKind.value,
        insertText: '"#${r'$'}{1:${hex.substring(1)}}"$separatorAfter',
        filterText: _getFilterTextForValue(hex),
        documentation: const JsonMarkupContent.plainText('Hex color'),
      );
    }
  }

  static bool _isColorFormat(Map<String, Object?> schema) {
    final Object? format = schema['format'];
    return format == 'color' || format == 'color-hex';
  }

  static final RegExp _colorKeyPattern = RegExp(
    r'^(?:bg|.*(?:colou?r|background|foreground|tint|fill|stroke|border))$',
    caseSensitive: false,
  );

  static bool _looksLikeColorKey(String? key) =>
      key != null && _colorKeyPattern.hasMatch(key);

  /// Classifies the cursor position for schema-less value templates/color hex.
  static _ValueContext _valueContext(
    JsonDocument doc,
    JsonTextDocument document,
    int offset,
  ) {
    JsonNode? node = doc.getNodeFromOffset(offset, includeRightBound: true);
    if (node != null && offset == node.offset + node.length && offset > 0) {
      final String ch = document.text[offset - 1];
      if ((node.type == JsonNodeType.object && ch == '}') ||
          (node.type == JsonNodeType.array && ch == ']')) {
        node = node.parent;
      }
    }
    if (node == null) {
      return _ValueContext(
        active: true,
        offsetForSeparator: offset,
        hasNode: false,
      );
    }
    switch (node.type) {
      case JsonNodeType.property:
        final int colonOffset = node.colonOffset > 0 ? node.colonOffset : 0;
        if (offset <= colonOffset) {
          return const _ValueContext.inactive();
        }
        final JsonNode? valueNode = node.valueNode;
        final Object? key = node.keyNode?.value;
        if (valueNode == null) {
          return _ValueContext(
            active: true,
            offsetForSeparator: offset,
            propertyKey: key is String ? key : null,
            hasNode: true,
          );
        }
        if (valueNode.type == JsonNodeType.object ||
            valueNode.type == JsonNodeType.array) {
          return const _ValueContext.inactive();
        }
        return _ValueContext(
          active: true,
          offsetForSeparator: valueNode.offset + valueNode.length,
          propertyKey: key is String ? key : null,
          hasNode: true,
        );
      case JsonNodeType.array:
        final JsonNode? parent = node.parent;
        Object? key;
        if (parent != null &&
            parent.type == JsonNodeType.property &&
            parent.valueNode == node) {
          key = parent.keyNode?.value;
        }
        return _ValueContext(
          active: true,
          offsetForSeparator: offset,
          propertyKey: key is String ? key : null,
          hasNode: true,
        );
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        final JsonNode? parent = node.parent;
        final int end = node.offset + node.length;
        if (parent == null) {
          return _ValueContext(
            active: true,
            offsetForSeparator: end,
            hasNode: true,
          );
        }
        if (parent.type == JsonNodeType.property) {
          final int colonOffset = parent.colonOffset > 0
              ? parent.colonOffset
              : 0;
          if (parent.valueNode == node && offset > colonOffset) {
            final Object? key = parent.keyNode?.value;
            return _ValueContext(
              active: true,
              offsetForSeparator: end,
              propertyKey: key is String ? key : null,
              hasNode: true,
            );
          }
          return const _ValueContext.inactive();
        }
        if (parent.type == JsonNodeType.array) {
          return _ValueContext(
            active: true,
            offsetForSeparator: end,
            hasNode: true,
          );
        }
        return const _ValueContext.inactive();
      case JsonNodeType.object:
        return const _ValueContext.inactive();
    }
  }

  // -------------------------------------------------------------------------
  // Snippet / text helpers (upstream jsonCompletion.js).
  // -------------------------------------------------------------------------

  static String _labelForValue(Object? value) => jsonStringify(value);
  static String _getFilterTextForValue(Object? value) => jsonStringify(value);

  /// Upstream snippet-placeholder regex
  /// (`/\$\{\d+:([^}]+)\}|\$\d+/g`).
  static final RegExp _snippetPlaceholderPattern = RegExp(
    r'\$\{\d+:([^}]+)\}|\$\d+',
  );

  /// Upstream `getFilterTextForSnippetValue`: compact JSON with `$n` and
  /// `${n:default}` snippet placeholders stripped (`$1` disappears, the
  /// placeholder default is kept).
  static String _getFilterTextForSnippetValue(Object? value) =>
      jsonStringify(value).replaceAllMapped(
        _snippetPlaceholderPattern,
        (Match match) => match.group(1) ?? '',
      );

  /// Upstream `getLabelForSnippetValue`: compact JSON with snippet
  /// placeholders stripped.
  static String _getLabelForSnippetValue(Object? value) => jsonStringify(value)
      .replaceAllMapped(
        _snippetPlaceholderPattern,
        (Match match) => match.group(1) ?? '',
      );

  /// Upstream `getInsertTextForSnippetValue`: `stringifyObject` (string values
  /// beginning with `^` become verbatim snippet text) plus the separator.
  static String _getInsertTextForSnippetValue(
    Object? value,
    String separatorAfter,
  ) => '${jsonStringifySnippetValue(value)}$separatorAfter';

  /// Upstream `fromMarkup(s.markdownDescription) || s.description` for a
  /// `defaultSnippets` entry. A plain `description` (including the empty
  /// string upstream sends as `''`) becomes [JsonMarkupKind.plaintext]; a
  /// `markdownDescription` becomes [JsonMarkupKind.markdown] only when the
  /// client supports markdown.
  static JsonMarkupContent? _snippetDocumentation(
    Map<String, Object?> snippet, {
    required bool supportsMarkdown,
  }) {
    final JsonMarkupContent? markup = _fromMarkup(
      snippet['markdownDescription'],
      supportsMarkdown: supportsMarkdown,
    );
    if (markup != null) return markup;
    final Object? description = snippet['description'];
    return description is String
        ? JsonMarkupContent.plainText(description)
        : null;
  }

  static String _getInsertTextForPlainText(String text) {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final String ch = text[i];
      if (ch == r'\' || ch == r'$' || ch == '}') {
        buffer.write(r'\');
      }
      buffer.write(ch);
    }
    return buffer.toString();
  }

  static String _getInsertTextForValue(Object? value, String separatorAfter) {
    final String text = jsonPrettyStringify(value);
    if (text == '{}') {
      return '{\$1}$separatorAfter';
    }
    if (text == '[]') {
      return '[\$1]$separatorAfter';
    }
    return _getInsertTextForPlainText('$text$separatorAfter');
  }

  static String _getInsertTextForGuessedValue(
    Object? value,
    String separatorAfter,
  ) {
    if (value == null) {
      return '${r'$'}{1:null}$separatorAfter';
    }
    if (value is Map || value is List) {
      return _getInsertTextForValue(value, separatorAfter);
    }
    if (value is String) {
      final String quoted = jsonStringify(value);
      final String stripped = quoted.substring(1, quoted.length - 1);
      return '"${r'$'}{1:${_getInsertTextForPlainText(stripped)}}"$separatorAfter';
    }
    if (value is num || value is bool) {
      return '${r'$'}{1:${jsonStringify(value)}}$separatorAfter';
    }
    return _getInsertTextForValue(value, separatorAfter);
  }

  static String _getInsertTextForProperty(
    String key,
    Map<String, Object?>? propertySchema,
    bool addValue,
    String separatorAfter,
  ) {
    final String propertyText = _getInsertTextForValue(key, '');
    if (!addValue) return propertyText;
    final String resultText = '$propertyText: ';
    String? value;
    int nValueProposals = 0;
    if (propertySchema != null) {
      final Object? defaultSnippets = propertySchema['defaultSnippets'];
      if (defaultSnippets is List) {
        if (defaultSnippets.length == 1) {
          final Map<String, Object?>? snippet = mapOfJsonSchema(
            defaultSnippets[0],
          );
          if (snippet != null && snippet.containsKey('body')) {
            value = _getInsertTextForSnippetValue(snippet['body'], '');
          }
        }
        nValueProposals += defaultSnippets.length;
      }
      final Object? enumValues = propertySchema['enum'];
      if (enumValues is List) {
        if (enumValues.length == 1) {
          value = _getInsertTextForGuessedValue(enumValues[0], '');
        }
        nValueProposals += enumValues.length;
      }
      if (propertySchema.containsKey('const')) {
        value ??= _getInsertTextForGuessedValue(propertySchema['const'], '');
        nValueProposals++;
      }
      if (propertySchema.containsKey('default')) {
        value ??= _getInsertTextForGuessedValue(propertySchema['default'], '');
        nValueProposals++;
      }
      final Object? examples = propertySchema['examples'];
      if (examples is List && examples.isNotEmpty) {
        value ??= _getInsertTextForGuessedValue(examples[0], '');
        nValueProposals += examples.length;
      }
      if (nValueProposals == 0) {
        Object? type = propertySchema['type'];
        if (type is List) {
          type = type.isNotEmpty ? type[0] : null;
        }
        if (type == null) {
          if (propertySchema['properties'] != null) {
            type = 'object';
          } else if (propertySchema['items'] != null) {
            type = 'array';
          }
        }
        switch (type) {
          case 'boolean':
            value = '\$1';
          case 'string':
            value = '"\$1"';
          case 'object':
            value = '{\$1}';
          case 'array':
            value = '[\$1]';
          case 'number':
          case 'integer':
            value = '${r'$'}{1:0}';
          case 'null':
            value = '${r'$'}{1:null}';
          default:
            return propertyText;
        }
      }
    }
    if (value == null || value.isEmpty || nValueProposals > 1) {
      value = '\$1';
    }
    return '$resultText$value$separatorAfter';
  }

  static String _getLabelTextForMatchingNode(JsonNode node, String text) {
    switch (node.type) {
      case JsonNodeType.array:
        return '[]';
      case JsonNodeType.object:
        return '{}';
      case JsonNodeType.property:
        return text.substring(node.offset, node.offset + node.length);
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        return text.substring(node.offset, node.offset + node.length);
    }
  }

  static String _getInsertTextForMatchingNode(
    JsonNode node,
    String text,
    String separatorAfter,
  ) {
    switch (node.type) {
      case JsonNodeType.array:
        return _getInsertTextForValue(<Object?>[], separatorAfter);
      case JsonNodeType.object:
        return _getInsertTextForValue(<String, Object?>{}, separatorAfter);
      case JsonNodeType.property:
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        final String content =
            text.substring(node.offset, node.offset + node.length) +
            separatorAfter;
        return _getInsertTextForPlainText(content);
    }
  }

  /// Upstream `fromMarkup(markdownDescription) || description`
  /// (`jsonCompletion.js:605,624,630`): markdown only when the client
  /// supports it, otherwise the plain `description` (an empty string stays
  /// plaintext `''`, while an absent description yields `null`).
  static JsonMarkupContent? _optionalDocumentation(
    Map<String, Object?> schema, {
    required bool supportsMarkdown,
  }) {
    final JsonMarkupContent? markup = _fromMarkup(
      schema['markdownDescription'],
      supportsMarkdown: supportsMarkdown,
    );
    if (markup != null) return markup;
    final Object? description = schema['description'];
    return description is String
        ? JsonMarkupContent.plainText(description)
        : null;
  }

  /// Upstream `fromMarkup(markdownDescription) || description || ''` used by
  /// schema property and `propertyNames` completions
  /// (`jsonCompletion.js:220,244`): the fallback is plaintext `''`.
  static JsonMarkupContent _plainDocumentation(
    Map<String, Object?> schema, {
    required bool supportsMarkdown,
  }) =>
      _optionalDocumentation(schema, supportsMarkdown: supportsMarkdown) ??
      jsonEmptyDocumentation;

  /// Upstream `JSONCompletion.fromMarkup` (`jsonCompletion.js:941-946`):
  /// `{kind: 'markdown', value}` only for a non-empty string when the client
  /// supports markdown (`doesSupportMarkdown`, `jsonCompletion.js:947-955`);
  /// otherwise `undefined` (`null` here) so callers take their fallback.
  static JsonMarkupContent? _fromMarkup(
    Object? markup, {
    required bool supportsMarkdown,
  }) {
    if (supportsMarkdown && markup is String && markup.isNotEmpty) {
      return JsonMarkupContent.markdown(markup);
    }
    return null;
  }

  /// Upstream truthiness of `documentation` (`string | MarkupContent`): a
  /// missing value or an empty plain string is falsy; every non-empty plain
  /// string and every `MarkupContent` object (even with an empty value) is
  /// truthy.
  static bool _isTruthyDocumentation(JsonMarkupContent? documentation) =>
      documentation != null &&
      (!documentation.isStringForm || documentation.value.isNotEmpty);

  static JsonCompletionItemKind _suggestionKindForSchemaType(Object? type) {
    Object? effective = type;
    if (effective is List) {
      effective = effective.isNotEmpty ? effective[0] : null;
    }
    if (effective == 'object') return JsonCompletionItemKind.module;
    if (effective == 'property') return JsonCompletionItemKind.property;
    return JsonCompletionItemKind.value;
  }

  static JsonCompletionItemKind _suggestionKindForNodeType(JsonNodeType type) {
    switch (type) {
      case JsonNodeType.object:
        return JsonCompletionItemKind.module;
      case JsonNodeType.property:
        return JsonCompletionItemKind.property;
      case JsonNodeType.array:
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        return JsonCompletionItemKind.value;
    }
  }

  static bool _isScalar(JsonNodeType type) {
    switch (type) {
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        return true;
      case JsonNodeType.object:
      case JsonNodeType.array:
      case JsonNodeType.property:
        return false;
    }
  }

  // -------------------------------------------------------------------------
  // Scanner helpers (ported verbatim from jsonCompletion.js).
  // -------------------------------------------------------------------------

  static String _getCurrentWord(String text, int offset) {
    int i = offset - 1;
    while (i >= 0 && !' \t\n\r\v":{[,]}'.contains(text[i])) {
      i--;
    }
    return text.substring(i + 1, offset);
  }

  static String _evaluateSeparatorAfter(String text, int offset) {
    final JsonScanner scanner = JsonScanner(text, ignoreTrivia: true);
    scanner.setPosition(offset);
    final JsonSyntaxKind token = scanner.scan();
    switch (token) {
      case JsonSyntaxKind.commaToken:
      case JsonSyntaxKind.closeBraceToken:
      case JsonSyntaxKind.closeBracketToken:
      case JsonSyntaxKind.eof:
        return '';
      default:
        return ',';
    }
  }

  static int _findItemAtOffset(
    JsonNode node,
    JsonTextDocument document,
    int offset,
  ) {
    final JsonScanner scanner = JsonScanner(document.text, ignoreTrivia: true);
    final List<JsonNode> children = node.items;
    for (int i = children.length - 1; i >= 0; i--) {
      final JsonNode child = children[i];
      if (offset > child.offset + child.length) {
        scanner.setPosition(child.offset + child.length);
        final JsonSyntaxKind token = scanner.scan();
        if (token == JsonSyntaxKind.commaToken &&
            offset >= scanner.tokenOffset + scanner.tokenLength) {
          return i + 1;
        }
        return i;
      } else if (offset >= child.offset) {
        return i;
      }
    }
    return 0;
  }

  static bool _isInComment(String text, int start, int offset) {
    final JsonScanner scanner = JsonScanner(text, ignoreTrivia: false);
    scanner.setPosition(start);
    JsonSyntaxKind token = scanner.scan();
    while (token != JsonSyntaxKind.eof &&
        scanner.tokenOffset + scanner.tokenLength < offset) {
      token = scanner.scan();
    }
    return (token == JsonSyntaxKind.lineCommentTrivia ||
            token == JsonSyntaxKind.blockCommentTrivia) &&
        scanner.tokenOffset <= offset;
  }
}

/// Cursor classification for the schema-less value template extension.
class _ValueContext {
  const _ValueContext({
    required this.active,
    required this.offsetForSeparator,
    this.propertyKey,
    this.hasNode = true,
  });

  const _ValueContext.inactive()
    : active = false,
      offsetForSeparator = 0,
      propertyKey = null,
      hasNode = false;

  final bool active;
  final int offsetForSeparator;
  final String? propertyKey;
  final bool hasNode;
}

/// Collector passed to completion contributions, mirroring upstream
/// `CompletionsCollector` (`jsonContributions.d.ts:15-21`; built in
/// `jsonCompletion.js:77-115`).
///
/// [add] applies upstream's collector rules to contribution-provided items:
/// it replaces `textEdit` with `replace(overwriteRange, insertText)`, maps
/// newlines to `↵`, shortens labels longer than 60 characters (unless the
/// shortened form is already proposed), assigns commit characters when
/// [supportsCommitCharacters] is enabled, deduplicates by label, and merges
/// missing `documentation` / `detail` / `labelDetails` into an existing item.
/// Documentation is a [JsonMarkupContent] (upstream accepts a string or a
/// `MarkupContent` object); following upstream's `if (!existing.documentation)`
/// check (`jsonCompletion.js:98-100`), a missing or empty-value documentation
/// is overwritten by a later duplicate (even when the duplicate omits it),
/// while the first intact documentation, detail and labelDetails win. Bare
/// strings are truthy only when non-empty (`plaintext ''` is falsy);
/// `MarkupContent` objects are always truthy.
/// `insertTextFormat` is left unset unless the contribution supplies it
/// (upstream's LSP default is plain text); the JSON computer's own proposals
/// use [addSnippet] and therefore carry `Snippet`.
class JsonCompletionCollector {
  JsonCompletionCollector(
    this.overwriteRange, {
    this.supportsCommitCharacters = false,
    this.onError,
  });

  final Range overwriteRange;

  /// Items accumulated so far, in add order (upstream `likely` result list).
  final List<JsonCompletionItem> items = <JsonCompletionItem>[];
  final Map<String, JsonCompletionItem?> _proposed =
      <String, JsonCompletionItem?>{};

  /// Upstream `CompletionList.isIncomplete`; set through [setAsIncomplete].
  bool isIncomplete = false;

  /// Whether added items carry upstream's commit-character definitions.
  /// Upstream 5.3.11 hardcodes this off at the collector call site.
  final bool supportsCommitCharacters;

  /// When set, labels rejected by this filter are dropped (upstream's
  /// `uniqueItems` collector wrapper).
  bool Function(String label)? labelFilter;

  /// Optional sink for [error] (upstream logs `console.error(message)`).
  final void Function(String message)? onError;

  int get count => items.length;

  /// Marks the whole result incomplete (upstream `collector.setAsIncomplete`).
  void setAsIncomplete() {
    isIncomplete = true;
  }

  /// Reports a contribution error (upstream `collector.error(message)`,
  /// which calls `console.error`; this port forwards to [onError]).
  void error(String message) {
    onError?.call(message);
  }

  /// Number of proposals collected so far (upstream
  /// `collector.getNumberOfProposals`).
  int getNumberOfProposals() => items.length;

  /// Marks [label] as already present without adding an item (upstream
  /// pre-populates existing object keys so they are not suggested again).
  void reserve(String label) {
    _proposed.putIfAbsent(label, () => null);
  }

  /// [add] with upstream's built-in `InsertTextFormat.Snippet`; used by the
  /// JSON completion computer's own proposals (which always set Snippet).
  void addSnippet({
    required String label,
    required JsonCompletionItemKind kind,
    required String insertText,
    String? filterText,
    String? sortText,
    JsonMarkupContent? documentation,
    String? detail,
    JsonCompletionLabelDetails? labelDetails,
    List<JsonCompletionItemTag>? tags,
    Range? insertRange,
    List<JsonTextEdit> additionalTextEdits = const <JsonTextEdit>[],
    List<String>? commitCharacters,
    bool preselect = false,
    JsonCompletionCommand? command,
    Object? data,
    JsonInsertTextMode? insertTextMode,
    bool triggerSuggest = false,
    bool isRequired = false,
  }) {
    add(
      label: label,
      kind: kind,
      insertText: insertText,
      filterText: filterText,
      sortText: sortText,
      documentation: documentation,
      detail: detail,
      labelDetails: labelDetails,
      insertTextFormat: JsonInsertTextFormat.snippet,
      tags: tags,
      insertRange: insertRange,
      additionalTextEdits: additionalTextEdits,
      commitCharacters: commitCharacters,
      preselect: preselect,
      command: command,
      data: data,
      insertTextMode: insertTextMode,
      triggerSuggest: triggerSuggest,
      isRequired: isRequired,
    );
  }

  /// Adds one completion proposal (upstream `collector.addSnippet(suggestion)`).
  /// See [JsonCompletionCollector] for the applied rules.
  void add({
    required String label,
    required JsonCompletionItemKind kind,
    required String insertText,
    String? filterText,
    String? sortText,
    JsonMarkupContent? documentation,
    String? detail,
    JsonCompletionLabelDetails? labelDetails,
    JsonInsertTextFormat? insertTextFormat,
    List<JsonCompletionItemTag>? tags,
    Range? insertRange,
    List<JsonTextEdit> additionalTextEdits = const <JsonTextEdit>[],
    List<String>? commitCharacters,
    bool preselect = false,
    JsonCompletionCommand? command,
    Object? data,
    JsonInsertTextMode? insertTextMode,
    bool triggerSuggest = false,
    bool isRequired = false,
  }) {
    final bool Function(String)? filter = labelFilter;
    if (filter != null && !filter(label)) return;

    final JsonCompletionCommand? effectiveCommand =
        command ?? (triggerSuggest ? jsonTriggerSuggestCommand : null);
    final bool effectiveTriggerSuggest =
        triggerSuggest ||
        effectiveCommand?.command == jsonTriggerSuggestCommand.command;

    if (!_proposed.containsKey(label)) {
      String finalLabel = label.replaceAll('\n', '↵');
      if (finalLabel.length > 60) {
        final String shortened = '${finalLabel.substring(0, 57).trim()}...';
        if (!_proposed.containsKey(shortened)) {
          finalLabel = shortened;
        }
      }
      final JsonCompletionItem item = JsonCompletionItem(
        label: finalLabel,
        kind: kind,
        textEdit: JsonTextEdit(range: overwriteRange, newText: insertText),
        insertText: insertText,
        filterText: filterText,
        sortText: sortText,
        documentation: documentation,
        detail: detail,
        labelDetails: labelDetails,
        insertTextFormat: insertTextFormat,
        tags: tags,
        insertRange: insertRange,
        additionalTextEdits: additionalTextEdits,
        commitCharacters: supportsCommitCharacters
            ? (kind == JsonCompletionItemKind.property
                  ? jsonPropertyCommitCharacters
                  : jsonValueCommitCharacters)
            : commitCharacters ?? const <String>[],
        preselect: preselect,
        command: effectiveCommand,
        data: data,
        insertTextMode: insertTextMode,
        triggerSuggest: effectiveTriggerSuggest,
        isRequired: isRequired,
      );
      _proposed[finalLabel] = item;
      items.add(item);
      return;
    }

    final JsonCompletionItem? existing = _proposed[label];
    if (existing == null) return;
    // Upstream `jsonCompletion.js:98-104`:
    //   if (!existing.documentation) existing.documentation = suggestion.documentation;
    //   if (!existing.detail) existing.detail = suggestion.detail;
    //   if (!existing.labelDetails) existing.labelDetails = suggestion.labelDetails;
    // The assignment happens even when the incoming value is missing, so an
    // existing empty-string doc/detail can be cleared by a later duplicate
    // that omits it (verified against 5.3.11). A MarkupContent object is
    // truthy even with an empty value; a bare string is truthy only when
    // non-empty.
    final bool replaceDocumentation =
        !JsonCompletionComputer._isTruthyDocumentation(existing.documentation);
    final bool replaceDetail =
        existing.detail == null || existing.detail!.isEmpty;
    final bool replaceLabelDetails = existing.labelDetails == null;
    if (!replaceDocumentation && !replaceDetail && !replaceLabelDetails) {
      return;
    }
    final JsonCompletionItem updated = existing._copyWithMerge(
      documentation: replaceDocumentation
          ? documentation
          : existing.documentation,
      detail: replaceDetail ? detail : existing.detail,
      labelDetails: replaceLabelDetails ? labelDetails : existing.labelDetails,
    );
    final int index = items.indexOf(existing);
    if (index >= 0) items[index] = updated;
    _proposed[existing.label] = updated;
  }
}

/// Collector state between the synchronous collection step ([_collect]) and
/// upstream's `Promise.all(collectionPromises).then(...)` continuation.
class _PendingCompletion {
  _PendingCompletion({
    required JsonCompletionCollector this.collector,
    required Map<String, bool> this.types,
    required this.text,
    required this.offset,
    required this.node,
  });

  _PendingCompletion.early()
    : collector = null,
      types = null,
      text = '',
      offset = 0,
      node = null;

  final JsonCompletionCollector? collector;
  final Map<String, bool>? types;
  final String text;
  final int offset;
  final JsonNode? node;

  /// Futures returned by contribution hooks; awaited by `completeAsync`
  /// before [finalize] (upstream `collectionPromises` / `Promise.all`).
  final List<Future<void>> promises = <Future<void>>[];

  /// Completes upstream's filler continuation: when no proposals were
  /// collected (including contribution proposals), add type-based filler
  /// value completions. Early returns (comment / cursor before `{`) skip the
  /// filler step like upstream.
  JsonCompletionList finalize() {
    final JsonCompletionCollector? collector = this.collector;
    if (collector == null) {
      return const JsonCompletionList(items: <JsonCompletionItem>[]);
    }
    if (collector.count == 0) {
      int offsetForSeparator = offset;
      final JsonNode? node = this.node;
      if (node != null && JsonCompletionComputer._isScalar(node.type)) {
        offsetForSeparator = node.offset + node.length;
      }
      final String separatorAfter =
          JsonCompletionComputer._evaluateSeparatorAfter(
            text,
            offsetForSeparator,
          );
      JsonCompletionComputer._addFillerValueCompletions(
        types!,
        separatorAfter,
        collector,
      );
    }
    return JsonCompletionList(
      items: List<JsonCompletionItem>.unmodifiable(collector.items),
      isIncomplete: collector.isIncomplete,
    );
  }
}
