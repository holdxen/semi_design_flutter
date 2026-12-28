// Drop / paste into the editor (first slice of `contrib/dropOrPasteInto`).
//
// Upstream references:
//   * `vs/editor/contrib/dropOrPasteInto/browser/defaultProviders.ts`
//     — the text / absolute path / relative path / HTML providers.
//   * `vs/editor/contrib/dropOrPasteInto/browser/edit.ts`
//     — `sortEditsByYieldTo` and `createCombinedWorkspaceEdit` (per-range
//       `insertAsSnippet: true` edits: plain string escaped + `$0`, or a
//       `{snippet}` template verbatim, then `additionalEdit.edits`).
//   * `vs/editor/contrib/dropOrPasteInto/browser/dropIntoEditorController.ts`
//     — provider ordering / MIME filtering, the yield-to sort, the preferred
//       kind configuration, and cancellation of a previous drop operation.
//   * `vs/editor/contrib/dropOrPasteInto/browser/pasteEditSession.ts`
//     — the paste edit session shape; edits are applied when the paste runs.
//
// The Flutter widget wiring lives in `monaco_editor_view.dart`: a `DragTarget`
// accepts a drag (a `String`, a `Uri`, a MIME map or an `EditorDataTransfer`),
// paints a drop-position indicator while the pointer is over the text, and
// hands the resolved edit to [DropIntoEditorController.dropAt].
//
// Hosts can also drive the same provider stack without a drag:
//
// ```dart
// final drop = DropIntoEditorController(workspaceRoot: Uri.parse('file:///work'));
// await drop.dropAt(
//   controller: controller,
//   position: const Position(1, 1),
//   dataTransfer: EditorDataTransfer.text('hello'),
// );
// await drop.pasteInto(
//   controller: controller,
//   dataTransfer: EditorDataTransfer.uriList(<String>['file:///work/a.dart']),
//   preference: const PastePreference.provider('text'),
// );
// ```
//
// Pass [DropIntoEditorController] to `MonacoEditorView.dropIntoEditor` to share
// that registry with the widget's built-in drag target; without it the view
// creates a default controller lazily.
//
// Scope of this slice (explicit gaps are listed in the hand-off report):
//   * Providers resolve asynchronously; a previous operation is cancelled when
//     a new one starts, on Escape, or when the document/selection changes
//     while the providers are still running.
//   * `insertText` is upstream's `string | { snippet: string }` union
//     (`languages.ts:1215`, `:2696`): a plain string is inserted literally
//     (`SnippetParser.escape(text) + '$0'`, `edit.ts:29`), a
//     [DocumentDropEditSnippet] is parsed as snippet syntax. Both become
//     `insertAsSnippet: true` workspace edits, so the editor-document group is
//     applied through a [SnippetSession] (`EditorEditTask.apply` ->
//     `SnippetController2.apply`; placeholders become tab stops and repeated
//     placeholder indices share one group across ranges). Snippet edits with
//     `keepWhitespace` / `insertAsSnippet` flags in `additionalEdit` follow
//     upstream `EditorEditTask` as well. `additionalEdit` (`WorkspaceEdit`) is
//     applied together with the per-range insert edits through
//     `WorkspaceEditApplier`, like upstream `createCombinedWorkspaceEdit`
//     (`edit.ts:17-34`): the per-range inserts come first, then
//     `additionalEdit.edits`; text edits for the editor's own document go
//     through the snippet session (when a snippet edit is present, upstream
//     `EditorEditTask`, else `editor.action.applyTextEdits`), text edits for
//     other resources through [DropIntoEditorController.modelForResource]
//     (upstream `ModelEditTask`, snippet templates expanded with
//     `SnippetParser.asInsertText`), and file edits through
//     [DropIntoEditorController.fileOperationHost] (upstream `BulkFileEdits`).
//     Upstream's `resolveDocumentDropEdit` is
//     declared on the provider interface but never invoked by
//     `dropIntoEditorController.ts` (which resolves with `async edit => edit`);
//     `resolveDocumentPasteEdit` lazy resolution is ported for the automatic
//     paste path only (`copyPasteController.ts:373-389`), where the resolved
//     `insertText` and `additionalEdit` replace the proposed ones
//     (`copyPasteController.ts:384-387`).
//   * `pasteAs` / `pasteInto(preference: …)` show upstream's inline
//     "No paste edits for '<kind>' found" message through
//     [MonacoMessageController] when an explicit paste-as preference matches
//     no edit (`copyPasteController.ts` `showPasteAsNoEditMessage`), and a new
//     paste closes any previous message (`handlePaste`).
//   * A drop or paste whose providers returned several edits opens the
//     upstream post-edit selector ("Drop as…" / "Paste as…"): the unique edit
//     applies directly, the chooser lists every edit (title / description /
//     insert preview), and picking another edit undoes the applied one and
//     re-applies the choice (`postEditWidget.ts` semantics). The explicit
//     `editor.action.pasteAs` action shows the picker *before* applying, like
//     upstream `showPasteAsPick`. The Flutter widget lives in
//     `post_edit_widget.dart`; `editor.changeDropType` / `editor.changePasteType`
//     reopen the chooser.

import 'dart:async';
import 'dart:collection';

import '../controller/clipboard.dart';
import '../controller/inline_progress.dart';
import '../controller/monaco_editor_controller.dart';
import '../language/formatting.dart' show MonacoTextEdit;
import '../language/language_features.dart'
    show
        CancellationToken,
        CancellationTokenSource,
        LanguageSelector,
        MonacoDisposable;
import '../language/snippet.dart' show SnippetParser, SnippetVariableResolver;
import '../language/snippet_session.dart';
import '../language/workspace_edit.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';

/// Upstream `Mimes` subset understood by the editor data transfer.
class EditorMimeTypes {
  EditorMimeTypes._();

  /// Upstream `Mimes.text`.
  static const String text = 'text/plain';

  /// Upstream `Mimes.uriList`.
  static const String uriList = 'text/uri-list';

  /// Upstream `Mimes.html` / `'text/html'` (paste-as HTML only).
  static const String html = 'text/html';
}

/// A hierarchical edit kind, 1:1 with upstream `HierarchicalKind`.
///
/// `text` contains `text.plain`, the empty kind contains everything, and
/// [none] matches nothing.
class HierarchicalKind {
  const HierarchicalKind(this.value);

  static const HierarchicalKind none = HierarchicalKind('@@none@@');
  static const HierarchicalKind empty = HierarchicalKind('');

  final String value;

  bool equals(HierarchicalKind other) => value == other.value;

  bool contains(HierarchicalKind other) =>
      equals(other) || value.isEmpty || other.value.startsWith('$value.');

  bool intersects(HierarchicalKind other) =>
      contains(other) || other.contains(this);

  HierarchicalKind append(List<String> parts) {
    final List<String> all = value.isEmpty ? parts : <String>[value, ...parts];
    return HierarchicalKind(all.join('.'));
  }

  @override
  bool operator ==(Object other) =>
      other is HierarchicalKind && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// An entry of [EditorDataTransfer].
///
/// Most entries are plain strings; an entry may also be a `Future<String>` or
/// a `FutureOr<String> Function()` for a lazily resolved payload (for example a
/// platform drag payload that is only read once a provider asks for it).
class EditorDataTransferEntry {
  const EditorDataTransferEntry(this.value);

  final Object value;

  bool get isAsync =>
      value is Future<String> || value is FutureOr<String> Function();

  String? get stringOrNull => value is String ? value as String : null;

  Future<String?> read() async {
    final Object raw = value;
    if (raw is String) return raw;
    if (raw is Future<String>) return raw;
    if (raw is FutureOr<String> Function()) return raw();
    if (raw is Future) return (await raw).toString();
    return raw.toString();
  }
}

/// A drag/paste payload keyed by MIME type, modelled on upstream
/// `IReadonlyVSDataTransfer`.
///
/// The transfer carries the clipboard/drag data that providers receive. Two
/// convenience factories bridge Flutter drag payloads:
///
///   * [EditorDataTransfer.tryFrom] accepts an [EditorDataTransfer], a `String`
///     (text/plain), a `Uri` or `Iterable<Uri>` (text/uri-list), or a
///     `Map<String, Object?>` whose keys are MIME types (plus the shorthands
///     `text`, `uri`, `uri-list`, `uriList`, `html`).
///   * [EditorDataTransfer.text] / [uriList] build the common cases directly.
class EditorDataTransfer {
  EditorDataTransfer([Map<String, Object?>? entries]) {
    if (entries != null) {
      for (final MapEntry<String, Object?> entry in entries.entries) {
        if (entry.value == null) continue;
        final String mime = _normalizeMime(entry.key);
        final Object value = _normalizeValue(mime, entry.value!);
        _entries[mime] = EditorDataTransferEntry(value);
      }
    }
  }

  factory EditorDataTransfer.text(String text) =>
      EditorDataTransfer(<String, Object?>{EditorMimeTypes.text: text});

  factory EditorDataTransfer.uriList(Iterable<String> uris) =>
      EditorDataTransfer(<String, Object?>{
        EditorMimeTypes.uriList: uris.join('\r\n'),
      });

  /// Converts a Flutter drag payload into a transfer, or returns null when the
  /// payload carries no data this editor understands.
  static EditorDataTransfer? tryFrom(Object? data) {
    if (data == null) return null;
    if (data is EditorDataTransfer) return data;
    if (data is String) return EditorDataTransfer.text(data);
    if (data is Uri) {
      return EditorDataTransfer(<String, Object?>{
        EditorMimeTypes.uriList: data.toString(),
      });
    }
    if (data is Iterable<Uri>) {
      return EditorDataTransfer(<String, Object?>{
        EditorMimeTypes.uriList: data
            .map((Uri uri) => uri.toString())
            .join('\r\n'),
      });
    }
    if (data is Map) {
      final Map<String, Object?> entries = <String, Object?>{};
      for (final MapEntry<Object?, Object?> raw in data.entries) {
        final Object? key = raw.key;
        final Object? value = raw.value;
        if (key is! String || value == null) continue;
        entries[_normalizeMime(key)] = value;
      }
      if (entries.isEmpty) return null;
      return EditorDataTransfer(entries);
    }
    return null;
  }

  final Map<String, EditorDataTransferEntry> _entries =
      <String, EditorDataTransferEntry>{};

  /// Number of distinct MIME types, like upstream `VSDataTransfer.size`.
  int get size => _entries.length;

  Iterable<String> get mimeTypes => _entries.keys;

  bool get isEmpty => _entries.isEmpty;

  bool get isNotEmpty => _entries.isNotEmpty;

  bool has(String mimeType) => _entries.containsKey(_normalizeMime(mimeType));

  /// Whether any entry matches [pattern]; supports `*/*`, `type/*` and exact
  /// MIME types (the subset of upstream `matchesMimeType` used by providers).
  bool matches(String pattern) {
    final String normalized = _normalizeMime(pattern);
    if (normalized == '*/*') return _entries.isNotEmpty;
    if (normalized.endsWith('/*')) {
      final String prefix = normalized.substring(0, normalized.length - 1);
      return _entries.keys.any((String mime) => mime.startsWith(prefix));
    }
    return _entries.containsKey(normalized);
  }

  /// The first entry for [mimeType], or null.
  EditorDataTransferEntry? entry(String mimeType) =>
      _entries[_normalizeMime(mimeType)];

  /// Synchronously reads a plain-string entry, or null.
  String? getString(String mimeType) => entry(mimeType)?.stringOrNull;

  /// Awaits and reads an entry, like upstream `IDataTransferItem.asString()`.
  Future<String?> readString(String mimeType) async => entry(mimeType)?.read();

  void set(String mimeType, Object value) {
    final String mime = _normalizeMime(mimeType);
    _entries[mime] = EditorDataTransferEntry(_normalizeValue(mime, value));
  }

  void delete(String mimeType) => _entries.remove(_normalizeMime(mimeType));

  EditorDataTransfer copy() {
    final EditorDataTransfer result = EditorDataTransfer();
    result._entries.addAll(_entries);
    return result;
  }

  static String _normalizeMime(String mimeType) {
    final String lower = mimeType.trim().toLowerCase();
    switch (lower) {
      case 'text':
        return EditorMimeTypes.text;
      case 'uri':
      case 'urilist':
      case 'uri-list':
      case 'text/uri-list':
        return EditorMimeTypes.uriList;
      case 'html':
        return EditorMimeTypes.html;
    }
    return lower;
  }

  static Object _normalizeValue(String mime, Object value) {
    if (value is String ||
        value is Future<String> ||
        value is FutureOr<String> Function()) {
      return value;
    }
    if (value is Uri) return value.toString();
    final Object? inner = _unwrapFutureValue(value);
    if (inner != null) return inner;
    if (value is Iterable) {
      final String sep = mime == EditorMimeTypes.uriList ? '\r\n' : '\n';
      return value.map((Object? item) => item.toString()).join(sep);
    }
    return value.toString();
  }

  static Object? _unwrapFutureValue(Object value) {
    if (value is Future<Uri>) {
      return value.then((Uri uri) => uri.toString());
    }
    return null;
  }

  @override
  String toString() => 'EditorDataTransfer(${_entries.keys.join(', ')})';
}

/// Upstream `DropYieldTo`: an edit yields to another edit by kind or MIME type.
class DropYieldTo {
  const DropYieldTo.mimeType(String this.mimeType) : kind = null;
  const DropYieldTo.kind(HierarchicalKind this.kind) : mimeType = null;

  final String? mimeType;
  final HierarchicalKind? kind;
}

/// An edit proposed for a drop, modelled on upstream `DocumentDropEdit`.
///
/// [insertText] is upstream's `string | { snippet: string }` union
/// (`vs/editor/common/languages.ts:2696`, `:1215` for paste): a plain string is
/// inserted literally; a [DocumentDropEditSnippet] is inserted as snippet
/// syntax through a snippet session (`edit.ts:17-34`).
class DocumentDropEdit {
  const DocumentDropEdit({
    required this.insertText,
    this.title = '',
    this.kind,
    this.handledMimeType,
    this.yieldTo = const <DropYieldTo>[],
    this.providerId,
    this.additionalEdit,
  });

  /// The text inserted at each target range: a plain [String] or a
  /// [DocumentDropEditSnippet] (`{ snippet: string }`).
  ///
  /// `createCombinedWorkspaceEdit` (`edit.ts:17-34`) escapes a plain string
  /// with `SnippetParser.escape(text) + '$0'` and passes a snippet template
  /// verbatim; both get `insertAsSnippet: true`. An empty value (`''` or
  /// `{snippet: ''}`) skips the per-range inserts entirely.
  final Object insertText;

  /// The label shown for the edit (upstream `title`), e.g. `Insert Plain Text`.
  final String title;

  /// Upstream `kind`, used by yield-to sorting and preferences.
  final HierarchicalKind? kind;

  /// The MIME type this edit was produced from.
  final String? handledMimeType;

  /// Other edits this edit should be sorted after.
  final List<DropYieldTo> yieldTo;

  /// The `id` of the provider that produced this edit, if any.
  final String? providerId;

  /// Upstream `additionalEdit?: WorkspaceEdit`
  /// (`vs/editor/common/languages.ts:2691-2700`): extra edits applied together
  /// with the per-range [insertText] insert as one combined workspace edit
  /// (`edit.ts:17-34`). When [insertText] is empty only these edits are
  /// applied. Text edits whose resource is `''` (or the controller's
  /// `editorResource`) target the editor's own document; other resources
  /// resolve through `DropIntoEditorController.modelForResource`, and file
  /// edits through `DropIntoEditorController.fileOperationHost` (see
  /// `WorkspaceEditApplier`).
  final WorkspaceEdit? additionalEdit;

  /// The snippet template when [insertText] is a [DocumentDropEditSnippet],
  /// else null (a plain string is literal text).
  String? get insertTextSnippet => switch (insertText) {
    DocumentDropEditSnippet(:final String snippet) => snippet,
    _ => null,
  };

  /// Whether [insertText] is empty for `createCombinedWorkspaceEdit`'s
  /// "skip applying at each range" check (`edit.ts:18-22`): the plain string
  /// is `''` or the snippet template is `''`.
  bool get insertTextIsEmpty => switch (insertText) {
    String text => text.isEmpty,
    DocumentDropEditSnippet(:final String snippet) => snippet.isEmpty,
    _ => true,
  };

  /// [insertText] as display text: a plain string verbatim, a snippet's
  /// insertable text (`SnippetParser.asInsertText`, without snippet syntax).
  /// Used for the chooser preview only; upstream does not render previews.
  String get insertTextPreview => switch (insertText) {
    String text => text,
    DocumentDropEditSnippet(:final String snippet) =>
      SnippetParser.asInsertText(snippet),
    _ => '',
  };

  DocumentDropEdit withProviderId(String? id) => DocumentDropEdit(
    insertText: insertText,
    title: title,
    kind: kind,
    handledMimeType: handledMimeType,
    yieldTo: yieldTo,
    providerId: providerId ?? id,
    additionalEdit: additionalEdit,
  );

  @override
  String toString() =>
      'DocumentDropEdit(title: $title, kind: ${kind?.value}, '
      'handledMimeType: $handledMimeType, providerId: $providerId)';
}

/// Upstream `{ readonly snippet: string }`: the snippet arm of
/// `DocumentDropEdit['insertText']` / `DocumentPasteEdit['insertText']`
/// (`vs/editor/common/languages.ts:2696`, `:1215`).
///
/// A `{snippet}` edit's template uses snippet syntax (`$1`, `${1:default}`,
/// `${1|a,b|}`, `$0`, variables, transforms) and is applied through the
/// snippet session; a plain [String] `insertText` is escaped and inserted
/// literally (`edit.ts:29`).
class DocumentDropEditSnippet {
  const DocumentDropEditSnippet(this.snippet);

  /// The snippet template (`{ snippet: string }`).
  final String snippet;

  @override
  String toString() => 'DocumentDropEditSnippet($snippet)';
}

/// An edit proposed for a paste, modelled on upstream `DocumentPasteEdit`.
///
/// Paste edits share the drop edit shape; the separate type keeps provider
/// signatures and tests readable.
class DocumentPasteEdit extends DocumentDropEdit {
  const DocumentPasteEdit({
    required super.insertText,
    super.title,
    super.kind,
    super.handledMimeType,
    super.yieldTo,
    super.providerId,
    super.additionalEdit,
    this.provider,
  });

  /// The provider that proposed this edit, when it came from a provider
  /// session.
  ///
  /// Upstream `getPasteEdits` attaches the provider to every edit it collects
  /// (`{ ...edit, provider }`, `copyPasteController.ts:607`); the automatic
  /// paste path needs it to call the provider's optional
  /// `resolveDocumentPasteEdit` hook (`copyPasteController.ts:373-389`).
  final DocumentPasteEditProvider? provider;

  /// Returns a copy with [provider] attached (upstream's `{ ...edit, provider }`).
  ///
  /// [providerId] is kept when the edit already carries one; otherwise it is
  /// filled from `provider.id`, mirroring [withProviderId].
  DocumentPasteEdit withProvider(DocumentPasteEditProvider provider) =>
      DocumentPasteEdit(
        insertText: insertText,
        title: title,
        kind: kind,
        handledMimeType: handledMimeType,
        yieldTo: yieldTo,
        providerId: providerId ?? provider.id,
        additionalEdit: additionalEdit,
        provider: provider,
      );

  @override
  DocumentPasteEdit withProviderId(String? id) => DocumentPasteEdit(
    insertText: insertText,
    title: title,
    kind: kind,
    handledMimeType: handledMimeType,
    yieldTo: yieldTo,
    providerId: providerId ?? id,
    additionalEdit: additionalEdit,
    provider: provider,
  );
}

/// Upstream `DocumentDropEditsSession`: the edits a provider returned plus a
/// dispose hook. The controller disposes the session once it has copied the
/// edits out.
class DocumentDropEditsSession {
  DocumentDropEditsSession(this.edits, {this.onDispose});

  final List<DocumentDropEdit> edits;
  void Function()? onDispose;

  void dispose() {
    final void Function()? callback = onDispose;
    onDispose = null;
    callback?.call();
  }
}

/// Upstream `DocumentPasteEditsSession`.
class DocumentPasteEditsSession {
  DocumentPasteEditsSession(this.edits, {this.onDispose});

  final List<DocumentPasteEdit> edits;
  void Function()? onDispose;

  void dispose() {
    final void Function()? callback = onDispose;
    onDispose = null;
    callback?.call();
  }
}

/// Upstream `DocumentPasteTriggerKind`.
enum DocumentPasteTriggerKind { automatic, pasteAs }

/// Upstream `DocumentPasteContext` passed to paste providers.
class DocumentPasteContext {
  const DocumentPasteContext({required this.triggerKind, this.only});

  final DocumentPasteTriggerKind triggerKind;

  /// When [triggerKind] is [DocumentPasteTriggerKind.pasteAs] with an explicit
  /// `only` kind, providers that only implement a specific kind can check it.
  final HierarchicalKind? only;
}

/// Upstream `PastePreference` union (`editor.action.pasteAs` argument):
/// `only` (a kind), `preferences` (ordered preferred kinds) or `providerId`.
class PastePreference {
  const PastePreference.only(String kind)
    : onlyKind = kind,
      preferredKinds = null,
      providerId = null;

  const PastePreference.preferences(List<String> kinds)
    : onlyKind = null,
      preferredKinds = kinds,
      providerId = null;

  const PastePreference.provider(String id)
    : onlyKind = null,
      preferredKinds = null,
      providerId = id;

  final String? onlyKind;
  final List<String>? preferredKinds;
  final String? providerId;
}

/// Upstream `showPasteAsNoEditMessage`'s `kindLabel`
/// (`contrib/dropOrPasteInto/browser/copyPasteController.ts:311-317`):
///
///   * `only` → the kind value;
///   * `preferences` → the comma-joined kind values, or `empty`
///     (`localize('noPreferences', "empty")`) when the list is empty;
///   * `providerId` → the id.
String pasteAsNoEditKindLabel(PastePreference preference) {
  final String? onlyKind = preference.onlyKind;
  if (onlyKind != null) return onlyKind;
  final List<String>? preferredKinds = preference.preferredKinds;
  if (preferredKinds != null) {
    return preferredKinds.isEmpty ? 'empty' : preferredKinds.join(', ');
  }
  return preference.providerId ?? '';
}

/// Upstream `localize('pasteAsError', "No paste edits for '{0}' found", kindLabel)`
/// shown inline by `CopyPasteController.showPasteAsNoEditMessage`
/// (`copyPasteController.ts:311-319`).
String pasteAsNoEditMessage(PastePreference preference) =>
    "No paste edits for '${pasteAsNoEditKindLabel(preference)}' found";

/// Upstream `DocumentDropEditProvider`.
abstract interface class DocumentDropEditProvider {
  /// Provider identifier; matched by [PastePreference.provider] and copied to
  /// `DocumentDropEdit.providerId`.
  String? get id;

  /// MIME types this provider handles. Null (the upstream "no filter" case)
  /// means the provider is called for every drop.
  List<String>? get dropMimeTypes;

  List<HierarchicalKind> get providedDropEditKinds;

  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  );
}

/// Upstream `DocumentPasteEditProvider` (without the copy hooks that this slice
/// does not implement yet).
///
/// The optional `resolveDocumentPasteEdit?` hook
/// (`vs/editor/common/languages.ts:1256`) cannot be an optional method on a
/// Dart interface, so providers opt into it by also implementing
/// [DocumentPasteEditResolver].
abstract interface class DocumentPasteEditProvider {
  String? get id;

  List<String> get copyMimeTypes;

  List<String> get pasteMimeTypes;

  List<HierarchicalKind> get providedPasteEditKinds;

  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  );
}

/// The optional lazy-resolution half of upstream `DocumentPasteEditProvider`:
///
/// ```ts
/// resolveDocumentPasteEdit?(edit: DocumentPasteEdit, token: CancellationToken): Promise<DocumentPasteEdit>;
/// ```
///
/// (`vs/editor/common/languages.ts:1256`). A provider implements this
/// companion interface in addition to [DocumentPasteEditProvider]; the
/// controller calls it only on the automatic paste path, after the edit was
/// chosen and before it is applied (upstream `doPasteInline` →
/// `PostEditWidgetManager.applyEditAndShowIfNeeded`'s resolve callback,
/// `copyPasteController.ts:373-389`). Explicit paste-as / picker paths never
/// call it.
abstract interface class DocumentPasteEditResolver {
  /// Resolves [edit] lazily. Only the returned edit's `insertText` replaces
  /// the proposed value; the proposed edit's title, kind, handled MIME type,
  /// yield-to list, provider id and provider are preserved (upstream mutates
  /// only `insertText` and `additionalEdit`, `copyPasteController.ts:384-387`).
  ///
  /// [token] is cancelled when the paste is cancelled or the editor state
  /// changes while the resolver is pending.
  Future<DocumentPasteEdit> resolveDocumentPasteEdit(
    DocumentPasteEdit edit,
    CancellationToken token,
  );
}

/// Shared implementation for the upstream `SimplePasteAndDropProvider` family:
/// one `getEdit` feeds both the drop and paste provider interfaces.
abstract class SimplePasteAndDropProvider
    implements DocumentDropEditProvider, DocumentPasteEditProvider {
  SimplePasteAndDropProvider(this.kind);

  final HierarchicalKind kind;

  @override
  String? get id => null;

  @override
  List<HierarchicalKind> get providedDropEditKinds => <HierarchicalKind>[kind];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => <HierarchicalKind>[kind];

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes;

  @override
  List<String>? get dropMimeTypes;

  /// Builds the edit, or null when the transfer has nothing this provider
  /// handles. Runs asynchronously because entries may be lazy futures.
  Future<DocumentDropEdit?> getEdit(
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  );

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    final DocumentDropEdit? edit = await getEdit(dataTransfer, token);
    if (edit == null) return null;
    return DocumentDropEditsSession(<DocumentDropEdit>[edit]);
  }

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async {
    final DocumentDropEdit? edit = await getEdit(dataTransfer, token);
    if (edit == null) return null;
    return DocumentPasteEditsSession(<DocumentPasteEdit>[
      DocumentPasteEdit(
        insertText: edit.insertText,
        title: edit.title,
        kind: edit.kind,
        handledMimeType: edit.handledMimeType,
        yieldTo: edit.yieldTo,
        providerId: edit.providerId,
        additionalEdit: edit.additionalEdit,
      ),
    ]);
  }
}

/// Upstream `DefaultTextPasteOrDropEditProvider`:
///
///   * insert a `text/plain` payload verbatim;
///   * suppress itself when the transfer also has a `text/uri-list` entry,
///     because the URI list usually duplicates that text and showing both
///     options is confusing.
class DefaultTextPasteOrDropEditProvider extends SimplePasteAndDropProvider {
  DefaultTextPasteOrDropEditProvider()
    : super(const HierarchicalKind('text.plain'));

  static const String providerId = 'text';

  @override
  String get id => providerId;

  @override
  List<String> get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  Future<DocumentDropEdit?> getEdit(
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    if (!dataTransfer.has(EditorMimeTypes.text)) return null;
    // Suppress if there is also a uriList entry (upstream behaviour).
    if (dataTransfer.has(EditorMimeTypes.uriList)) return null;
    final String? insertText = await dataTransfer.readString(
      EditorMimeTypes.text,
    );
    if (insertText == null || token.isCancelled) return null;
    return DocumentDropEdit(
      insertText: insertText,
      title: 'Insert Plain Text',
      kind: kind,
      handledMimeType: EditorMimeTypes.text,
    );
  }
}

/// Upstream `PathProvider` (absolute path): file URIs become filesystem paths,
/// other URIs keep their original text. Multiple entries are joined with a
/// space, like upstream `entries.map(...).join(' ')`.
class PathDropEditProvider extends SimplePasteAndDropProvider {
  PathDropEditProvider() : super(const HierarchicalKind('uri.path.absolute'));

  @override
  List<String> get dropMimeTypes => const <String>[EditorMimeTypes.uriList];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.uriList];

  @override
  Future<DocumentDropEdit?> getEdit(
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    final List<_UriListEntry> entries = await _extractUriList(dataTransfer);
    if (entries.isEmpty || token.isCancelled) return null;

    int uriCount = 0;
    final List<String> parts = <String>[];
    for (final _UriListEntry entry in entries) {
      if (entry.uri.scheme == 'file') {
        final String? fsPath = _fileSystemPath(entry.uri);
        if (fsPath != null) {
          parts.add(fsPath);
        } else {
          uriCount++;
          parts.add(entry.originalText);
        }
      } else {
        uriCount++;
        parts.add(entry.originalText);
      }
    }

    final String label;
    if (uriCount > 0) {
      // Dropping at least one generic URI (such as https) uses the most
      // generic label.
      label = entries.length > 1 ? 'Insert Uris' : 'Insert Uri';
    } else {
      label = entries.length > 1 ? 'Insert Paths' : 'Insert Path';
    }

    return DocumentDropEdit(
      insertText: parts.join(' '),
      title: label,
      kind: kind,
      handledMimeType: EditorMimeTypes.uriList,
    );
  }
}

/// Upstream `RelativePathProvider`: turns URIs under a workspace root into
/// root-relative paths. Upstream only produces edits when a workspace folder
/// contains the URI; this Dart slice takes an optional [workspaceRoot] and
/// produces nothing when it is omitted.
class RelativePathDropEditProvider extends SimplePasteAndDropProvider {
  RelativePathDropEditProvider({this.workspaceRoot})
    : super(const HierarchicalKind('uri.path.relative'));

  final Uri? workspaceRoot;

  @override
  List<String> get dropMimeTypes => const <String>[EditorMimeTypes.uriList];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.uriList];

  @override
  Future<DocumentDropEdit?> getEdit(
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    final Uri? root = workspaceRoot;
    if (root == null) return null;
    final List<_UriListEntry> entries = await _extractUriList(dataTransfer);
    if (entries.isEmpty || token.isCancelled) return null;

    final List<String> relativeUris = <String>[];
    for (final _UriListEntry entry in entries) {
      final String? relative = _relativePathUnderRoot(root, entry.uri);
      if (relative != null) relativeUris.add(relative);
    }
    if (relativeUris.isEmpty) return null;

    return DocumentDropEdit(
      insertText: relativeUris.join(' '),
      title: entries.length > 1
          ? 'Insert Relative Paths'
          : 'Insert Relative Path',
      kind: kind,
      handledMimeType: EditorMimeTypes.uriList,
    );
  }
}

/// Upstream `PasteHtmlProvider`: only participates in an explicit paste-as
/// (or a paste-as filtered to the `html` kind), and yields to the plain-text
/// edit so the text provider sorts first.
class PasteHtmlProvider implements DocumentPasteEditProvider {
  PasteHtmlProvider();

  static const HierarchicalKind htmlKind = HierarchicalKind('html');

  @override
  String? get id => null;

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.html];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => const <HierarchicalKind>[
    htmlKind,
  ];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async {
    if (context.triggerKind != DocumentPasteTriggerKind.pasteAs &&
        !(context.only?.contains(htmlKind) ?? false)) {
      return null;
    }
    final String? htmlText = await dataTransfer.readString(
      EditorMimeTypes.html,
    );
    if (htmlText == null || htmlText.isEmpty || token.isCancelled) return null;
    return DocumentPasteEditsSession(<DocumentPasteEdit>[
      DocumentPasteEdit(
        insertText: htmlText,
        yieldTo: const <DropYieldTo>[
          DropYieldTo.mimeType(EditorMimeTypes.text),
        ],
        title: 'Insert HTML',
        kind: htmlKind,
      ),
    ]);
  }
}

class _UriListEntry {
  const _UriListEntry({required this.uri, required this.originalText});

  final Uri uri;
  final String originalText;
}

/// Port of upstream `extractUriList` + `UriList.parse`:
/// split on CRLF, drop `#` comment lines, parse each remaining entry and keep
/// its original text for non-file URIs.
Future<List<_UriListEntry>> _extractUriList(
  EditorDataTransfer dataTransfer,
) async {
  if (!dataTransfer.has(EditorMimeTypes.uriList)) return <_UriListEntry>[];
  final String? strUriList = await dataTransfer.readString(
    EditorMimeTypes.uriList,
  );
  if (strUriList == null) return <_UriListEntry>[];
  final List<_UriListEntry> entries = <_UriListEntry>[];
  for (final String rawLine in strUriList.split('\r\n')) {
    if (rawLine.startsWith('#')) continue;
    if (rawLine.isEmpty) continue;
    try {
      entries.add(
        _UriListEntry(uri: Uri.parse(rawLine), originalText: rawLine),
      );
    } on FormatException {
      // Ignore malformed entries, like upstream's try/catch.
    }
  }
  return entries;
}

String? _fileSystemPath(Uri uri) {
  try {
    return uri.toFilePath();
  } catch (_) {
    return null;
  }
}

/// Returns [target]'s path relative to [root] when it is under [root].
///
/// Mirrors upstream `getWorkspaceFolder` + `relativePath(root.uri, uri)`:
/// only URIs inside the folder qualify, and a target equal to the root or
/// outside it produces no edit.
String? _relativePathUnderRoot(Uri root, Uri target) {
  if (root.scheme != target.scheme) return null;
  if (root.scheme == 'file') {
    final String? rootPath = _fileSystemPath(root);
    final String? targetPath = _fileSystemPath(target);
    if (rootPath == null || targetPath == null) return null;
    final List<String> rootSegments = rootPath
        .split(RegExp(r'[\\/]+'))
        .where((String part) => part.isNotEmpty)
        .toList();
    final List<String> targetSegments = targetPath
        .split(RegExp(r'[\\/]+'))
        .where((String part) => part.isNotEmpty)
        .toList();
    if (targetSegments.length <= rootSegments.length) return null;
    for (int i = 0; i < rootSegments.length; i++) {
      if (rootSegments[i] != targetSegments[i]) return null;
    }
    return targetSegments.sublist(rootSegments.length).join('/');
  }
  final List<String> rootSegments = root.pathSegments
      .where((String part) => part.isNotEmpty)
      .toList();
  final List<String> targetSegments = target.pathSegments
      .where((String part) => part.isNotEmpty)
      .toList();
  if (targetSegments.length <= rootSegments.length) return null;
  for (int i = 0; i < rootSegments.length; i++) {
    if (rootSegments[i] != targetSegments[i]) return null;
  }
  return targetSegments.sublist(rootSegments.length).join('/');
}

/// Port of upstream `sortEditsByYieldTo` (`edit.ts`).
///
/// Builds a "yields to" graph and topologically sorts it so an edit always
/// appears after every edit it yields to. Cycles are broken by leaving the
/// remaining nodes in their current order (upstream logs a warning; this port
/// is silent because it has no logger dependency).
List<T> sortEditsByYieldTo<T extends DocumentDropEdit>(List<T> edits) {
  bool yieldsTo(DropYieldTo yTo, T other) {
    if (yTo.mimeType != null) {
      return yTo.mimeType == other.handledMimeType;
    }
    return other.kind != null && (yTo.kind?.contains(other.kind!) ?? false);
  }

  final Map<T, List<T>> yieldsToMap = <T, List<T>>{};
  for (final T edit in edits) {
    for (final DropYieldTo yTo in edit.yieldTo) {
      for (final T other in edits) {
        if (identical(other, edit)) continue;
        if (yieldsTo(yTo, other)) {
          (yieldsToMap[edit] ??= <T>[]).add(other);
        }
      }
    }
  }

  if (yieldsToMap.isEmpty) return List<T>.of(edits);

  final Set<T> visited = HashSet<T>.identity();
  final List<T> tempStack = <T>[];

  List<T> visit(List<T> nodes) {
    if (nodes.isEmpty) return <T>[];
    final T node = nodes.first;
    if (tempStack.any((T other) => identical(other, node))) {
      // Cycle: keep the remaining nodes in their current order.
      return nodes;
    }
    if (visited.contains(node)) {
      return visit(nodes.sublist(1));
    }
    List<T> pre = <T>[];
    final List<T>? yTo = yieldsToMap[node];
    if (yTo != null) {
      tempStack.add(node);
      pre = visit(yTo);
      tempStack.removeLast();
    }
    visited.add(node);
    return <T>[...pre, node, ...visit(nodes.sublist(1))];
  }

  return visit(List<T>.of(edits));
}

/// One registration in a [DropEditProviderRegistry].
class DropEditProviderEntry<T> {
  const DropEditProviderEntry({
    required this.provider,
    required this.priority,
    required this.order,
    this.selector,
  });

  final T provider;
  final int priority;
  final int order;
  final LanguageSelector? selector;
}

/// A priority-ordered provider registry, modelled on upstream
/// `LanguageFeatureRegistry`: higher [priority] first; ties keep registration
/// order. A null selector matches every language (the default providers).
class DropEditProviderRegistry<T> {
  final List<DropEditProviderEntry<T>> _entries = <DropEditProviderEntry<T>>[];
  int _nextOrder = 0;

  MonacoDisposable register(
    T provider, {
    int priority = 0,
    LanguageSelector? selector,
  }) {
    final DropEditProviderEntry<T> entry = DropEditProviderEntry<T>(
      provider: provider,
      priority: priority,
      order: _nextOrder++,
      selector: selector,
    );
    _entries.add(entry);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _entries.remove(entry);
    };
  }

  /// Providers applicable to [languageId], highest priority first.
  List<T> orderedFor(String languageId) {
    final List<DropEditProviderEntry<T>> matched = <DropEditProviderEntry<T>>[
      for (final DropEditProviderEntry<T> entry in _entries)
        if (entry.selector == null || entry.selector!.matches(languageId))
          entry,
    ];
    matched.sort((DropEditProviderEntry<T> a, DropEditProviderEntry<T> b) {
      final int byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      return a.order.compareTo(b.order);
    });
    return <T>[
      for (final DropEditProviderEntry<T> entry in matched) entry.provider,
    ];
  }

  /// Matching entries (with their priority/selector) for diagnostics/tests.
  List<DropEditProviderEntry<T>> entriesFor(String languageId) {
    final List<DropEditProviderEntry<T>> matched = <DropEditProviderEntry<T>>[
      for (final DropEditProviderEntry<T> entry in _entries)
        if (entry.selector == null || entry.selector!.matches(languageId))
          entry,
    ];
    matched.sort((DropEditProviderEntry<T> a, DropEditProviderEntry<T> b) {
      final int byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      return a.order.compareTo(b.order);
    });
    return matched;
  }

  int get length => _entries.length;

  bool get isEmpty => _entries.isEmpty;

  void clear() => _entries.clear();
}

/// The result of resolving providers for a drop or paste: the sorted edits,
/// the index of the edit that would be applied by default, and any provider
/// errors (isolated so one failing provider never blocks the others).
class DropEditResolution<T extends DocumentDropEdit> {
  const DropEditResolution({
    required this.edits,
    required this.activeEditIndex,
    this.errors = const <Object>[],
    this.cancelled = false,
  });

  final List<T> edits;

  final int activeEditIndex;

  final List<Object> errors;

  final bool cancelled;

  bool get isEmpty => edits.isEmpty;

  T? get activeEdit {
    if (edits.isEmpty) return null;
    final int index = activeEditIndex >= 0 && activeEditIndex < edits.length
        ? activeEditIndex
        : 0;
    return edits[index];
  }
}

/// How [DropIntoEditorController.dropAt] chooses the ranges to edit.
enum DropTargetStrategy {
  /// Upstream drop point only: insert at the drop position, replacing nothing
  /// else (the drop collapses any current selection first).
  dropPoint,

  /// Always apply the edit at every current selection/cursor, regardless of
  /// where the pointer was released.
  selections,

  /// Default: if the drop position falls inside any current selection (a
  /// collapsed cursor counts as a zero-width selection), apply the edit at
  /// every current selection/cursor; otherwise insert at the drop position.
  ///
  /// This keeps upstream's "drop at a point" behaviour for an unselected
  /// editor while letting a drop replace a selection and honour multi-cursor
  /// selections/cursors the way paste does.
  dropPointOrSelections,
}

/// The outcome of a drop or paste operation.
class DropOrPasteEditResult {
  const DropOrPasteEditResult({
    required this.applied,
    this.cancelled = false,
    this.edit,
    this.edits = const <DocumentDropEdit>[],
    this.activeEditIndex = 0,
    this.ranges = const <Range>[],
    this.errors = const <Object>[],
    this.reason,
    this.selectorShown = false,
    this.snippetSession,
  });

  /// Whether the document changed.
  final bool applied;

  /// Whether the operation was cancelled (Escape, a newer operation, a
  /// document/selection change while resolving, or a stale document version).
  final bool cancelled;

  /// The edit that was applied (null when nothing was applied).
  final DocumentDropEdit? edit;

  /// All edits the providers proposed, in yield-to order.
  final List<DocumentDropEdit> edits;

  /// Index of [edit] in [edits].
  final int activeEditIndex;

  /// The target ranges the edit was resolved for.
  final List<Range> ranges;

  /// Provider errors collected during resolution.
  final List<Object> errors;

  /// Machine-readable reason when [applied] is false: `disabled`, `read-only`,
  /// `cancelled`, `stale`, `no-edit`, `empty-edit`, `invalid-edit-index`,
  /// `selector`, `resolve-error`, `not-applied` or `disposed`.
  final String? reason;

  /// Whether this operation opened the post-edit selector (see
  /// [DropIntoEditorController.selector]). Selecting an edit through the
  /// selector applies it later; the result of that apply is reported by
  /// [DropIntoEditorController.selectSelectorItem].
  final bool selectorShown;

  /// The snippet session started by the applied combined edit when the
  /// editor-document edits ran through the snippet controller path (at least
  /// one edit had `insertAsSnippet`: `createCombinedWorkspaceEdit` sets it for
  /// both plain and `{snippet}` insert texts, `edit.ts:29`), else null.
  ///
  /// Advance it with `next()` / `previous()` / `chooseOption()` (Tab /
  /// Shift+Tab / choice acceptance). A session whose snippet had no placeholder
  /// is returned already finished (`isActive == false`).
  ///
  /// Port note: upstream's `SnippetController2` is the editor's own snippet
  /// contributor, so its session is what Tab/Escape reach. In this port the
  /// drop/paste controller owns the session and the widget's Tab handler does
  /// not adopt it yet; hosts driving a drop/paste programmatically can use
  /// this field or [DropIntoEditorController.activeSnippetSession].
  final SnippetSession? snippetSession;

  @override
  String toString() =>
      'DropOrPasteEditResult(applied: $applied, cancelled: $cancelled, '
      'reason: $reason, edit: $edit, selectorShown: $selectorShown)';
}

/// Which upstream action owns the post-edit selector:
/// `dropIntoEditorController.ts` ("Drop as…") or `copyPasteController.ts`
/// ("Paste as…", `editor.action.pasteAs`'s pick).
enum DropPasteSelectorMode {
  drop,
  paste;

  /// The chooser heading.
  ///
  /// Upstream labels the explicit picker "Select Paste Action"
  /// (`pasteAsPickerPlaceholder`) and shows a bare `$(insert)` button for the
  /// post-edit widget; the port surfaces the same intent as the shorter
  /// "Drop as…"/"Paste as…" used by this slice's hand-off.
  String get title =>
      this == DropPasteSelectorMode.drop ? 'Drop as…' : 'Paste as…';
}

/// Upstream `editor.dropIntoEditor.showDropSelector` /
/// `editor.pasteAs.showPasteSelector`, reduced to their two documented values.
enum DropPasteSelectorTiming {
  /// `'never'`: apply the edit and never show the post-edit selector.
  never,

  /// `'afterDrop'` / `'afterPaste'`: show the post-edit selector once an edit
  /// applied, and only when the providers returned more than one edit (a
  /// single edit applies directly, as upstream's `allEdits.length > 1` check).
  afterApply,
}

/// One row of the post-edit selector.
///
/// Upstream's action list shows `edit.title` only (with a check icon on the
/// active row). The port adds the quick-pick `description` (`edit.kind`,
/// upstream `showPasteAsPick` uses `description: edit.kind?.value`) and a
/// first-line preview of `insertText`, which upstream never renders but which
/// is the only way a Flutter host can tell an "Insert HTML" edit from an
/// "Insert Plain Text" one without applying it.
class DropPasteSelectorItem {
  const DropPasteSelectorItem({
    required this.title,
    required this.preview,
    this.description,
  });

  /// Upstream `edit.title`, e.g. `Insert Plain Text`.
  final String title;

  /// Upstream `edit.kind?.value`, e.g. `text.plain`.
  final String? description;

  /// First line of the edit's `insertText`, truncated for display.
  final String preview;

  @override
  String toString() =>
      'DropPasteSelectorItem(title: $title, description: $description)';
}

/// The open selector, exposed by [DropIntoEditorController.selector].
class DropPasteSelectorRequest {
  const DropPasteSelectorRequest({
    required this.mode,
    required this.items,
    required this.activeEditIndex,
  });

  final DropPasteSelectorMode mode;

  final List<DropPasteSelectorItem> items;

  /// Index of the edit this selector considers active: the applied edit for a
  /// post-edit selector, the initial pick for `editor.action.pasteAs`.
  final int activeEditIndex;

  /// The panel heading ("Drop as…" / "Paste as…").
  String get title => mode.title;

  int get length => items.length;

  DropPasteSelectorItem? get activeItem =>
      activeEditIndex >= 0 && activeEditIndex < items.length
      ? items[activeEditIndex]
      : null;

  DropPasteSelectorRequest withActiveEditIndex(int index) =>
      DropPasteSelectorRequest(
        mode: mode,
        items: items,
        activeEditIndex: index,
      );

  @override
  String toString() =>
      'DropPasteSelectorRequest(mode: $mode, activeEditIndex: '
      '$activeEditIndex, items: ${items.length})';
}

/// The state kept behind the open selector so a later pick can undo / re-apply
/// the edit (upstream `PostEditWidgetManager.onDidSelectEdit` + the
/// `pasteAs` picker's "apply the picked edit" step).
class _SelectorSession {
  _SelectorSession({
    required this.mode,
    required this.controller,
    required this.ranges,
    required this.edits,
    required this.activeEditIndex,
    required this.documentVersion,
    required this.applied,
    this.resolveOnSelect = false,
  });

  final DropPasteSelectorMode mode;
  final MonacoEditorController controller;
  final List<Range> ranges;
  final List<DocumentDropEdit> edits;
  int activeEditIndex;
  int documentVersion;

  /// Whether one of [edits] is currently in the document. A post-edit
  /// selector always has the active edit applied; the `pasteAs` pre-apply
  /// picker does not until the user picks one.
  bool applied;

  /// Whether selecting an edit should lazily resolve it through its provider's
  /// `resolveDocumentPasteEdit` hook first. True only for the selector of the
  /// automatic paste path (`copyPasteController.ts:373-389`); the explicit
  /// `pasteAs` picker and drop selectors never resolve.
  final bool resolveOnSelect;
}

class _Operation {
  _Operation(this.id, this.tokenSource);

  final int id;
  final CancellationTokenSource tokenSource;
  final Completer<void> cancelSignal = Completer<void>();

  bool get isCancelled => tokenSource.isCancelled;

  void cancel() {
    tokenSource.cancel();
    if (!cancelSignal.isCompleted) cancelSignal.complete();
  }
}

/// Coordinates drop/paste edit providers, their resolution and applying the
/// chosen edit through the public [MonacoEditorController] API.
///
/// Registration is priority ordered:
///
/// ```dart
/// final drop = DropIntoEditorController(workspaceRoot: Uri.parse('file:///work'));
/// final dispose = drop.registerDropProvider(MyProvider(), priority: 10);
/// ```
///
/// Defaults (registered first, all priority 0, in upstream order):
/// [DefaultTextPasteOrDropEditProvider], [PathDropEditProvider],
/// [RelativePathDropEditProvider] (drop + paste), and [PasteHtmlProvider]
/// (paste only). Higher-priority custom providers sort before them; ties keep
/// registration order.
class DropIntoEditorController {
  DropIntoEditorController({
    bool includeDefaultProviders = true,
    Uri? workspaceRoot,
    this.preferredDropKinds = const <String>[],
    this.preferredPasteKinds = const <String>[],
    this.targetStrategy = DropTargetStrategy.dropPointOrSelections,
    this.showDropSelector = DropPasteSelectorTiming.afterApply,
    this.showPasteSelector = DropPasteSelectorTiming.afterApply,
    this.enabled = true,
    this.pasteProgressManager,
    this.editorResource = '',
    this.modelForResource,
    this.fileOperationHost,
    this.snippetVariableResolver,
  }) {
    if (includeDefaultProviders) {
      final DefaultTextPasteOrDropEditProvider textProvider =
          DefaultTextPasteOrDropEditProvider();
      final PathDropEditProvider pathProvider = PathDropEditProvider();
      final RelativePathDropEditProvider relativePathProvider =
          RelativePathDropEditProvider(workspaceRoot: workspaceRoot);
      _dropProviders.register(textProvider);
      _dropProviders.register(pathProvider);
      _dropProviders.register(relativePathProvider);
      _pasteProviders.register(textProvider);
      _pasteProviders.register(pathProvider);
      _pasteProviders.register(relativePathProvider);
      _pasteProviders.register(PasteHtmlProvider());
    }
  }

  /// Whether drop/paste edits are enabled. A disabled controller does no work
  /// and returns `reason: 'disabled'`.
  bool enabled;

  /// Upstream `editor.dropIntoEditor.preferences` / `editor.pasteAs.preferences`:
  /// ordered kind prefixes used to choose the initial active edit.
  List<String> preferredDropKinds;

  List<String> preferredPasteKinds;

  /// How [dropAt] picks target ranges; see [DropTargetStrategy].
  DropTargetStrategy targetStrategy;

  /// Upstream `editor.dropIntoEditor.showDropSelector` (`'never'` /
  /// `'afterDrop'`): whether a drop whose providers returned more than one
  /// edit opens the post-edit "Drop as…" selector.
  DropPasteSelectorTiming showDropSelector;

  /// Upstream `editor.pasteAs.showPasteSelector` (`'never'` /
  /// `'afterPaste'`): whether a paste whose providers returned more than one
  /// edit opens the post-paste "Paste as…" selector.
  DropPasteSelectorTiming showPasteSelector;

  /// Optional inline progress manager used while an edit of the automatic
  /// paste path is being lazily resolved.
  ///
  /// Upstream's `CopyPasteController` owns `_pasteProgressManager` and wraps
  /// `resolveDocumentPasteEdit` in
  /// `showWhile(..., "Resolving paste edit for '{0}'. Click to cancel", ..., 0)`
  /// (`copyPasteController.ts:378-382`). In this port the editor widget owns
  /// the manager; a host that renders progress passes the same manager here.
  /// When null, resolution still runs, just without a progress indicator. The
  /// controller does not dispose it.
  InlineProgressManager? pasteProgressManager;

  /// The resource string that identifies this controller's own document in the
  /// combined [WorkspaceEdit] built for an edit's `additionalEdit`, standing in
  /// for upstream `model.uri` (`edit.ts:17-34`,
  /// `copyPasteController.ts:511`). `Document` carries no URI in this port, so
  /// the default is the empty-string convention that [WorkspaceEditApplier]
  /// treats as "the editor's document"; a host whose `additionalEdit` text
  /// edits address the editor document by URI can set this to that URI.
  String editorResource;

  /// Resolves the document a text-edit resource targets (upstream
  /// `IModelService`; same hook as `RenameService.modelForResource` in
  /// `rename.dart`).
  ///
  /// Only needed when an edit's `additionalEdit` contains text edits for
  /// another document; the editor's own document is passed explicitly to
  /// [WorkspaceEditApplier.apply].
  Document? Function(String resource)? modelForResource;

  /// Host bridge performing the resource operations of an edit's
  /// `additionalEdit` (upstream workbench `IWorkingCopyFileService`; see
  /// [WorkspaceFileOperationHost]).
  ///
  /// Only needed when an edit's `additionalEdit` contains file edits.
  WorkspaceFileOperationHost? fileOperationHost;

  /// Optional host snippet-variable resolver consulted after the controller's
  /// built-in variables for the snippet edits of [dropAt] / [pasteInto]
  /// combined edits (the port of upstream `SnippetController2.apply`).
  /// Built-ins win; the host resolver fills variables the controller cannot
  /// derive (for example `CURRENT_TIMEZONE_NAME` without a host timezone, or
  /// `CLIPBOARD` when no clipboard text is readable). Mirrors the `resolver`
  /// argument of `MonacoEditorController.insertSnippet`.
  SnippetVariableResolver? snippetVariableResolver;

  final DropEditProviderRegistry<DocumentDropEditProvider> _dropProviders =
      DropEditProviderRegistry<DocumentDropEditProvider>();
  final DropEditProviderRegistry<DocumentPasteEditProvider> _pasteProviders =
      DropEditProviderRegistry<DocumentPasteEditProvider>();

  _Operation? _active;
  int _nextOperationId = 0;
  bool _disposed = false;

  DropPasteSelectorRequest? _selector;
  _SelectorSession? _selectorSession;
  _SelectorSession? _rememberedSelectorSession;
  final List<void Function()> _selectorListeners = <void Function()>[];
  SnippetSession? _snippetSession;
  /// Port of upstream `SnippetController2._modelVersionId`
  /// (`snippetController2.ts:72,154,236-240`) for the drop/paste session: the
  /// model's alternative version id when the session started, used to cancel
  /// on undo back to the "before" state. `-1` mirrors upstream's no-session
  /// sentinel.
  int _snippetModelVersionId = -1;
  final List<void Function()> _snippetSessionListeners =
      <void Function()>[];

  DropEditProviderRegistry<DocumentDropEditProvider> get dropProviders =>
      _dropProviders;

  DropEditProviderRegistry<DocumentPasteEditProvider> get pasteProviders =>
      _pasteProviders;

  /// The snippet session started by the last applied combined edit whose
  /// editor-document edits ran through the snippet controller path, else null.
  ///
  /// Upstream's `SnippetController2` is an editor contributor, so a drop/paste
  /// applied there starts the editor's snippet session and Tab/Shift+Tab walk
  /// it. In this port the drop/paste controller owns that session; a
  /// [SemiCodeEditor] mounted over this controller drives it with
  /// Tab/Shift+Tab/Escape through the session's [SnippetSession.modeState]
  /// (upstream `SnippetController2._updateState`,
  /// `snippetController2.ts:230-261`) and clears it when snippet mode ends.
  /// A headless host can still drive the session itself
  /// (`next()` / `previous()` / `chooseOption()` / `modeState`). See
  /// [DropOrPasteEditResult.snippetSession].
  SnippetSession? get activeSnippetSession => _snippetSession;

  /// Registers [listener] for active-snippet-session changes: a drop/paste
  /// combined snippet edit replaced or started the session (upstream
  /// `SnippetController2._doInsert` cancels the previous session, see
  /// `snippetController2.ts:148-160`). The widget uses this to drop its own
  /// snippet session when a drop/paste starts a new one.
  MonacoDisposable addSnippetSessionListener(void Function() listener) {
    _snippetSessionListeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _snippetSessionListeners.remove(listener);
    };
  }

  void _notifySnippetSessionListeners() {
    for (final void Function() listener
        in List<void Function()>.of(_snippetSessionListeners)) {
      listener();
    }
  }

  void _setSnippetSession(SnippetSession? session) {
    _snippetSession = session;
    if (session == null) _snippetModelVersionId = -1;
    _notifySnippetSessionListeners();
  }

  /// Cancels and disposes the snippet session started by the last drop/paste,
  /// like upstream `SnippetController2.cancel` (`snippetController2.ts:296-315`).
  /// Returns whether the session had been active. Called when a snippet
  /// insertion from the editor replaces the drop/paste session (upstream has a
  /// single snippet controller/session per editor).
  bool cancelActiveSnippetSession() {
    final SnippetSession? session = _snippetSession;
    if (session == null) return false;
    _setSnippetSession(null);
    _snippetModelVersionId = -1;
    final bool wasActive = session.isActive;
    session.dispose();
    return wasActive;
  }

  /// Port of upstream `SnippetController2._updateState` (`snippetController2.ts:230-261`)
  /// for the drop/paste session: called when the editor's selection or model
  /// changes. The session is cancelled when the model's alternative version id
  /// returns to the id recorded at insertion (`:236-240`, undo back to the
  /// "before" state), when the session has no placeholder (`:242-246`), or when
  /// the final tab-stop group is active / the selections left the placeholder
  /// groups (`:248-251`, after `pushStackElement()` `:249`).
  void handleControllerChange(
    MonacoEditorChange change,
    Document document,
  ) {
    final SnippetSession? session = _snippetSession;
    if (session == null) return;
    if (session.isSelectingPlaceholder) return;
    if (!change.model && !change.selection && !change.content) return;
    if (_snippetModelVersionId >= 0 &&
        _snippetModelVersionId == document.getAlternativeVersionId()) {
      cancelActiveSnippetSession();
      return;
    }
    if (!session.hasPlaceholder) {
      cancelActiveSnippetSession();
      return;
    }
    if (session.isAtLastPlaceholder ||
        !session.isSelectionWithinPlaceholders()) {
      document.pushStackElement();
      cancelActiveSnippetSession();
    }
  }

  /// Clears [activeSnippetSession] and disposes [session] when [session] is
  /// the session this controller currently owns (upstream
  /// `SnippetController2` disposes its session as soon as snippet mode ends,
  /// `snippetController2.ts:248-251,296-315`). Ignored when [session] is not
  /// the current one. Returns whether it was owned.
  bool releaseSnippetSession(SnippetSession session) {
    if (!identical(_snippetSession, session)) return false;
    _setSnippetSession(null);
    _snippetModelVersionId = -1;
    session.dispose();
    return true;
  }

  /// The open "Drop as…" / "Paste as…" selector, or null.
  DropPasteSelectorRequest? get selector => _selector;

  bool get hasSelector => _selector != null;

  DropPasteSelectorMode? get selectorMode => _selector?.mode;

  /// Registers [listener] for selector open / close / active-row changes.
  ///
  /// The widget layer listens to this to (re)build the chooser; headless tests
  /// can inspect [selector] without a widget.
  MonacoDisposable addSelectorListener(void Function() listener) {
    _selectorListeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _selectorListeners.remove(listener);
    };
  }

  void _notifySelectorListeners() {
    for (final void Function() listener in List<void Function()>.of(
      _selectorListeners,
    )) {
      listener();
    }
  }

  /// Registers a drop provider; higher [priority] is consulted first.
  MonacoDisposable registerDropProvider(
    DocumentDropEditProvider provider, {
    int priority = 0,
    LanguageSelector? selector,
  }) {
    return _dropProviders.register(
      provider,
      priority: priority,
      selector: selector,
    );
  }

  /// Registers a paste provider; higher [priority] is consulted first.
  MonacoDisposable registerPasteProvider(
    DocumentPasteEditProvider provider, {
    int priority = 0,
    LanguageSelector? selector,
  }) {
    return _pasteProviders.register(
      provider,
      priority: priority,
      selector: selector,
    );
  }

  /// Whether a drop/paste operation is currently resolving.
  bool get isBusy {
    final _Operation? op = _active;
    return op != null && !op.isCancelled;
  }

  /// Cancels the operation in flight, if any. Providers observing their
  /// [CancellationToken] stop; providers that ignore it have their result
  /// discarded when it arrives.
  void cancelPending() {
    final _Operation? op = _active;
    if (op == null) return;
    _active = null;
    op.cancel();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelPending();
    _snippetSession?.dispose();
    _setSnippetSession(null);
    _dismissSelector(remember: false, notify: false);
    _dropProviders.clear();
    _pasteProviders.clear();
    _selectorListeners.clear();
    _snippetSessionListeners.clear();
  }

  _Operation _beginOperation() {
    cancelPending();
    // A new drop/paste replaces the previous chooser; upstream disposes the
    // post-edit widget when the editor state changes.
    _dismissSelector();
    final _Operation op = _Operation(
      ++_nextOperationId,
      CancellationTokenSource(),
    );
    _active = op;
    return op;
  }

  void _finishOperation(_Operation op) {
    if (identical(_active, op)) _active = null;
  }

  /// Resolves the drop edits for [dataTransfer] at [position] without applying
  /// them. Useful for tests and for hosts that want to present their own
  /// chooser before calling [dropAt] with an explicit `editIndex`.
  ///
  /// Providers are filtered by [DocumentDropEditProvider.dropMimeTypes] using
  /// [EditorDataTransfer.matches], invoked concurrently, isolated from each
  /// other's errors, and sorted with [sortEditsByYieldTo]. The default active
  /// edit is chosen by [preferredKinds] (or [preferredDropKinds]); the first
  /// matching kind wins, otherwise the first edit.
  Future<DropEditResolution<DocumentDropEdit>> resolveDropEdits({
    required MonacoEditorController controller,
    required Position position,
    required EditorDataTransfer dataTransfer,
    CancellationToken? token,
    List<String>? preferredKinds,
  }) {
    if (_disposed) {
      return Future<DropEditResolution<DocumentDropEdit>>.value(
        const DropEditResolution<DocumentDropEdit>(
          edits: <DocumentDropEdit>[],
          activeEditIndex: 0,
          cancelled: true,
        ),
      );
    }
    final CancellationToken effectiveToken =
        token ?? CancellationTokenSource().token;
    return _resolveDropEdits(
      controller: controller,
      position: position,
      dataTransfer: dataTransfer,
      token: effectiveToken,
      cancelFuture: Completer<void>().future,
      preferredKinds: preferredKinds,
    );
  }

  Future<DropEditResolution<DocumentDropEdit>> _resolveDropEdits({
    required MonacoEditorController controller,
    required Position position,
    required EditorDataTransfer dataTransfer,
    required CancellationToken token,
    required Future<void> cancelFuture,
    List<String>? preferredKinds,
  }) async {
    final List<DocumentDropEditProvider> providers = _dropProviders
        .orderedFor(controller.languageId)
        .where((DocumentDropEditProvider provider) {
          final List<String>? mimes = provider.dropMimeTypes;
          // A provider without mime types is kept for every transfer.
          return mimes == null || mimes.any(dataTransfer.matches);
        })
        .toList();
    final List<Object> errors = <Object>[];
    final List<List<DocumentDropEdit>?> perProvider =
        await Future.wait<List<DocumentDropEdit>?>(
          providers.map(
            (DocumentDropEditProvider provider) => _collectDropEdits(
              provider,
              controller.model,
              position,
              dataTransfer,
              token,
              cancelFuture,
              errors,
            ),
          ),
        );
    if (token.isCancelled) {
      return DropEditResolution<DocumentDropEdit>(
        edits: const <DocumentDropEdit>[],
        activeEditIndex: 0,
        errors: errors,
        cancelled: true,
      );
    }
    final List<DocumentDropEdit> edits = <DocumentDropEdit>[
      for (final List<DocumentDropEdit>? list in perProvider) ...?list,
    ];
    final List<DocumentDropEdit> sorted = sortEditsByYieldTo(edits);
    return DropEditResolution<DocumentDropEdit>(
      edits: sorted,
      activeEditIndex: _initialActiveIndex(
        sorted,
        preferredKinds ?? preferredDropKinds,
      ),
      errors: errors,
    );
  }

  Future<List<DocumentDropEdit>?> _collectDropEdits(
    DocumentDropEditProvider provider,
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
    Future<void> cancelFuture,
    List<Object> errors,
  ) async {
    if (token.isCancelled) return null;
    DocumentDropEditsSession? session;
    try {
      session = await _raceCancellable<DocumentDropEditsSession?>(
        provider.provideDocumentDropEdits(model, position, dataTransfer, token),
        cancelFuture,
        onLateValue: (DocumentDropEditsSession? value) => value?.dispose(),
      );
    } catch (error) {
      // One failing provider must not stop the others (upstream isolates).
      errors.add(error);
      return null;
    }
    if (session == null) return null;
    try {
      if (token.isCancelled) return null;
      return <DocumentDropEdit>[
        for (final DocumentDropEdit edit in session.edits)
          edit.providerId == null ? edit.withProviderId(provider.id) : edit,
      ];
    } finally {
      session.dispose();
    }
  }

  /// Resolves paste edits for [dataTransfer] at [ranges] without applying
  /// them. The paste-flavoured counterpart of [resolveDropEdits].
  Future<DropEditResolution<DocumentPasteEdit>> resolvePasteEdits({
    required MonacoEditorController controller,
    required List<Range> ranges,
    required EditorDataTransfer dataTransfer,
    PastePreference? preference,
    DocumentPasteTriggerKind? triggerKind,
    CancellationToken? token,
    List<String>? preferredKinds,
  }) {
    if (_disposed) {
      return Future<DropEditResolution<DocumentPasteEdit>>.value(
        const DropEditResolution<DocumentPasteEdit>(
          edits: <DocumentPasteEdit>[],
          activeEditIndex: 0,
          cancelled: true,
        ),
      );
    }
    final CancellationToken effectiveToken =
        token ?? CancellationTokenSource().token;
    return _resolvePasteEdits(
      controller: controller,
      ranges: ranges,
      dataTransfer: dataTransfer,
      preference: preference,
      triggerKind: triggerKind,
      token: effectiveToken,
      cancelFuture: Completer<void>().future,
      preferredKinds: preferredKinds,
    );
  }

  Future<DropEditResolution<DocumentPasteEdit>> _resolvePasteEdits({
    required MonacoEditorController controller,
    required List<Range> ranges,
    required EditorDataTransfer dataTransfer,
    PastePreference? preference,
    DocumentPasteTriggerKind? triggerKind,
    required CancellationToken token,
    required Future<void> cancelFuture,
    List<String>? preferredKinds,
  }) async {
    final DocumentPasteTriggerKind effectiveTriggerKind =
        triggerKind ??
        (preference != null
            ? DocumentPasteTriggerKind.pasteAs
            : DocumentPasteTriggerKind.automatic);
    final DocumentPasteContext context = DocumentPasteContext(
      triggerKind: effectiveTriggerKind,
      only: preference?.onlyKind != null
          ? HierarchicalKind(preference!.onlyKind!)
          : null,
    );

    final List<DocumentPasteEditProvider> providers = _pasteProviders
        .orderedFor(controller.languageId)
        .where((DocumentPasteEditProvider provider) {
          if (!provider.pasteMimeTypes.any(dataTransfer.matches)) return false;
          if (preference != null &&
              !_providerMatchesPreference(provider, preference)) {
            return false;
          }
          return true;
        })
        .toList();
    final List<Object> errors = <Object>[];
    final List<List<DocumentPasteEdit>?> perProvider =
        await Future.wait<List<DocumentPasteEdit>?>(
          providers.map(
            (DocumentPasteEditProvider provider) => _collectPasteEdits(
              provider,
              controller.model,
              ranges,
              dataTransfer,
              context,
              token,
              cancelFuture,
              errors,
            ),
          ),
        );
    if (token.isCancelled) {
      return DropEditResolution<DocumentPasteEdit>(
        edits: const <DocumentPasteEdit>[],
        activeEditIndex: 0,
        errors: errors,
        cancelled: true,
      );
    }
    List<DocumentPasteEdit> edits = <DocumentPasteEdit>[
      for (final List<DocumentPasteEdit>? list in perProvider) ...?list,
    ];
    edits = sortEditsByYieldTo(edits);
    if (preference != null) {
      edits = edits
          .where(
            (DocumentPasteEdit edit) =>
                _editMatchesPreference(edit, preference),
          )
          .toList();
    }
    final int active = preference != null
        ? 0
        : _initialActiveIndex(edits, preferredKinds ?? preferredPasteKinds);
    return DropEditResolution<DocumentPasteEdit>(
      edits: edits,
      activeEditIndex: active,
      errors: errors,
    );
  }

  Future<List<DocumentPasteEdit>?> _collectPasteEdits(
    DocumentPasteEditProvider provider,
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
    Future<void> cancelFuture,
    List<Object> errors,
  ) async {
    if (token.isCancelled) return null;
    DocumentPasteEditsSession? session;
    try {
      session = await _raceCancellable<DocumentPasteEditsSession?>(
        provider.provideDocumentPasteEdits(
          model,
          ranges,
          dataTransfer,
          context,
          token,
        ),
        cancelFuture,
        onLateValue: (DocumentPasteEditsSession? value) => value?.dispose(),
      );
    } catch (error) {
      errors.add(error);
      return null;
    }
    if (session == null) return null;
    try {
      if (token.isCancelled) return null;
      return <DocumentPasteEdit>[
        for (final DocumentPasteEdit edit in session.edits)
          edit.provider == null ? edit.withProvider(provider) : edit,
      ];
    } finally {
      session.dispose();
    }
  }

  /// Applies the edit chosen by [resolveDropEdits] at [position].
  ///
  /// * [targetRanges] overrides the strategy-derived ranges; otherwise the
  ///   ranges come from [targetStrategy] and the controller's current
  ///   selections.
  /// * [editIndex] forces a specific resolved edit (for example from a host
  ///   chooser); otherwise the resolved active edit is used.
  /// * [preferredKinds] overrides [preferredDropKinds] for this call.
  ///
  /// Read-only editors, disabled controllers and missing data are rejected
  /// without touching the document. A drop moves the caret to [position]
  /// before providers resolve (upstream `editor.setPosition(position)`), so
  /// cancelling or finding no edit leaves the caret there; applying an edit
  /// puts the caret at the end of each inserted text.
  Future<DropOrPasteEditResult> dropAt({
    required MonacoEditorController controller,
    required Position position,
    required EditorDataTransfer dataTransfer,
    List<Range>? targetRanges,
    int? editIndex,
    List<String>? preferredKinds,
    bool? showSelector,
  }) async {
    if (_disposed) return _failure('disposed');
    if (!enabled) return _failure('disabled');
    if (controller.readOnly) return _failure('read-only');

    final _Operation op = _beginOperation();
    final Position caretPosition = _clampPosition(controller.model, position);
    final List<Range> ranges = targetRanges != null
        ? List<Range>.of(targetRanges)
        : _dropTargetRanges(controller, caretPosition);
    // Upstream setPosition(position) runs before the providers; capture the
    // ranges first so a selection being replaced is not lost when the caret
    // collapses.
    controller.setSelections(<Selection>[Selection.collapsed(caretPosition)]);

    return _runOperation(
      op: op,
      controller: controller,
      ranges: ranges,
      editIndex: editIndex,
      selectorMode: DropPasteSelectorMode.drop,
      showSelectorOption:
          showSelector ??
          (showDropSelector == DropPasteSelectorTiming.afterApply),
      resolve: (CancellationToken token) => _resolveDropEdits(
        controller: controller,
        position: caretPosition,
        dataTransfer: dataTransfer,
        token: token,
        cancelFuture: op.cancelSignal.future,
        preferredKinds: preferredKinds,
      ),
    );
  }

  /// Applies paste edits to [ranges] (default: every current selection).
  ///
  /// This is the programmatic paste-as entry point: callers read the clipboard
  /// (or build any [EditorDataTransfer]) and hand it here. [preference] mirrors
  /// `editor.action.pasteAs` (`only` a kind, preferred kinds, or a provider
  /// id); with no preference the default paste providers run in automatic
  /// mode. If no edit matches, the result has `applied: false` and callers can
  /// fall back to their normal paste path.
  ///
  /// When a [preference] is given and matches no edit, upstream
  /// `showPasteAsNoEditMessage` shows `No paste edits for '<kind>' found`
  /// inline in the editor (`controller.messageController`), anchored at the
  /// first target range's start; the automatic path (no preference) stays
  /// silent, exactly like upstream's `doPasteInline` fallback.
  ///
  /// On the automatic path (no [preference] and [triggerKind] not
  /// [DocumentPasteTriggerKind.pasteAs]) the chosen edit is lazily resolved
  /// through its provider's `resolveDocumentPasteEdit` hook before it is
  /// applied (upstream `copyPasteController.ts:373-389`). Explicit paste-as
  /// calls never invoke that hook.
  Future<DropOrPasteEditResult> pasteInto({
    required MonacoEditorController controller,
    required EditorDataTransfer dataTransfer,
    List<Range>? ranges,
    PastePreference? preference,
    DocumentPasteTriggerKind? triggerKind,
    int? editIndex,
    List<String>? preferredKinds,
    bool? showSelector,
  }) async {
    if (_disposed) return _failure('disposed');
    // Upstream `handlePaste`: `MessageController.get(this._editor)?.closeMessage()`
    // runs before the preference is evaluated, so a previous no-edit message
    // never survives a new paste.
    controller.messageController.closeMessage();
    if (!enabled) return _failure('disabled');
    if (controller.readOnly) return _failure('read-only');

    final _Operation op = _beginOperation();
    final List<Range> targetRanges = ranges != null
        ? List<Range>.of(ranges)
        : _selectionRanges(controller);
    final DocumentPasteTriggerKind effectiveTriggerKind =
        triggerKind ??
        (preference != null
            ? DocumentPasteTriggerKind.pasteAs
            : DocumentPasteTriggerKind.automatic);
    final bool automaticPaste =
        preference == null &&
        effectiveTriggerKind == DocumentPasteTriggerKind.automatic;
    return _runOperation(
      op: op,
      controller: controller,
      ranges: targetRanges,
      editIndex: editIndex,
      selectorMode: DropPasteSelectorMode.paste,
      pastePreference: preference,
      resolveAutomaticPasteEdit: automaticPaste,
      showSelectorOption:
          showSelector ??
          (showPasteSelector == DropPasteSelectorTiming.afterApply),
      resolve: (CancellationToken token) => _resolvePasteEdits(
        controller: controller,
        ranges: targetRanges,
        dataTransfer: dataTransfer,
        preference: preference,
        triggerKind: triggerKind,
        token: token,
        cancelFuture: op.cancelSignal.future,
        preferredKinds: preferredKinds,
      ),
    );
  }

  /// Upstream `editor.action.pasteAs` (`pasteAsCommand.ts` / `showPasteAsPick`):
  /// resolves the paste edits for [dataTransfer] and
  ///
  ///   * with a [preference] (`only` kind / preferred kinds / provider id),
  ///     applies the first matching edit directly (upstream
  ///     `pickedEdit = edits.at(0)`);
  ///   * without a preference, shows the "Paste as…" picker when more than one
  ///     edit resolved (nothing is applied until the user picks) and applies
  ///     the single edit directly otherwise.
  ///
  /// When no edit matches and a preference was given, upstream
  /// `showPasteAsNoEditMessage` shows `No paste edits for '<kind>' found`
  /// inline at the first selection's start position (`MessageController`),
  /// which this port does through `controller.messageController`; the result
  /// still carries `reason: 'no-edit'`. Without a preference an empty edit
  /// list is silent (upstream `showPasteAsPick` returns false).
  Future<DropOrPasteEditResult> pasteAs({
    required MonacoEditorController controller,
    required EditorDataTransfer dataTransfer,
    List<Range>? ranges,
    PastePreference? preference,
    int? editIndex,
  }) async {
    if (_disposed) return _failure('disposed');
    // Upstream `handlePaste`: closes the previous inline message before the
    // paste-as preference is evaluated.
    controller.messageController.closeMessage();
    if (!enabled) return _failure('disabled');
    if (controller.readOnly) return _failure('read-only');

    final _Operation op = _beginOperation();
    final List<Range> targetRanges = ranges != null
        ? List<Range>.of(ranges)
        : _selectionRanges(controller);
    final Document document = controller.model;
    final int version = document.getVersionId();
    void onControllerChanged(MonacoEditorChange change) {
      if (change.content || change.selection) op.cancel();
    }

    controller.addListener(onControllerChanged);
    try {
      final DropEditResolution<DocumentPasteEdit> resolution =
          await _resolvePasteEdits(
            controller: controller,
            ranges: targetRanges,
            dataTransfer: dataTransfer,
            preference: preference,
            triggerKind: DocumentPasteTriggerKind.pasteAs,
            token: op.tokenSource.token,
            cancelFuture: op.cancelSignal.future,
          );
      if (op.isCancelled || op.tokenSource.token.isCancelled) {
        return DropOrPasteEditResult(
          applied: false,
          cancelled: true,
          edits: resolution.edits,
          activeEditIndex: resolution.activeEditIndex,
          ranges: targetRanges,
          errors: resolution.errors,
          reason: 'cancelled',
        );
      }
      if (document.getVersionId() != version) {
        return DropOrPasteEditResult(
          applied: false,
          cancelled: true,
          edits: resolution.edits,
          activeEditIndex: resolution.activeEditIndex,
          ranges: targetRanges,
          errors: resolution.errors,
          reason: 'stale',
        );
      }
      final List<DocumentPasteEdit> edits = resolution.edits;
      if (edits.isEmpty) {
        // Upstream `showPasteAsPick`: `if (!edits.length) { if (preference) {
        // this.showPasteAsNoEditMessage(selections, preference); } return
        // false; }` (`copyPasteController.ts:463-468`).
        if (preference != null) {
          _showPasteAsNoEditMessage(controller, targetRanges, preference);
        }
        return DropOrPasteEditResult(
          applied: false,
          edits: edits,
          ranges: targetRanges,
          errors: resolution.errors,
          reason: 'no-edit',
        );
      }
      final int index = editIndex ?? resolution.activeEditIndex;
      if (index < 0 || index >= edits.length) {
        return DropOrPasteEditResult(
          applied: false,
          edits: edits,
          activeEditIndex: resolution.activeEditIndex,
          ranges: targetRanges,
          errors: resolution.errors,
          reason: 'invalid-edit-index',
        );
      }
      // The explicit pick (upstream `showPasteAsPick` without a preference)
      // lists the edits before anything is applied.
      if (preference == null && editIndex == null && edits.length > 1) {
        _openSelector(
          _SelectorSession(
            mode: DropPasteSelectorMode.paste,
            controller: controller,
            ranges: targetRanges,
            edits: List<DocumentDropEdit>.of(edits),
            activeEditIndex: index,
            documentVersion: version,
            applied: false,
          ),
        );
        return DropOrPasteEditResult(
          applied: false,
          edits: edits,
          activeEditIndex: index,
          ranges: targetRanges,
          errors: resolution.errors,
          reason: 'selector',
          selectorShown: true,
        );
      }
      controller.removeListener(onControllerChanged);
      final bool applied = await _applyEdit(
        controller,
        ranges: targetRanges,
        edit: edits[index],
      );
      return DropOrPasteEditResult(
        applied: applied,
        edit: applied ? edits[index] : null,
        edits: edits,
        activeEditIndex: index,
        ranges: targetRanges,
        errors: resolution.errors,
        reason: applied ? null : 'not-applied',
        snippetSession: _snippetSession,
      );
    } finally {
      controller.removeListener(onControllerChanged);
      _finishOperation(op);
    }
  }

  /// Upstream `CopyPasteController.changePasteType`
  /// (`editor.changePasteType`): reopens the "Paste as…" selector for the last
  /// paste operation. Returns false when no paste selector is available.
  ///
  /// Port adaptation: upstream `tryShowSelector` only works while the post-edit
  /// widget exists (Escape clears it). This port remembers the last selector so
  /// the command can reopen it (the hand-off asks for the chooser to be
  /// "recorded and triggered").
  bool changePasteType() => _reopenSelector(DropPasteSelectorMode.paste);

  /// Upstream `DropIntoEditorController.changeDropType`
  /// (`editor.changeDropType`).
  bool changeDropType() => _reopenSelector(DropPasteSelectorMode.drop);

  /// Upstream `clearWidgets` (`editor.hideDropWidget` / `editor.hidePasteWidget`
  /// and Escape): hides the selector, keeping the applied edit (for a drop) and
  /// applying nothing (for the pre-apply `pasteAs` picker).
  bool clearWidgets() => _dismissSelector();

  /// Applies the edit at [index] picked in the open selector.
  ///
  /// A post-edit selector (drop, or paste after applying) undoes the applied
  /// edit first and re-applies the choice, exactly like upstream
  /// `PostEditWidgetManager.onDidSelectEdit` (`model.undo()` then
  /// `applyEditAndShowIfNeeded`). The pre-apply `pasteAs` picker applies its
  /// first chosen edit and closes. Selecting the active row of a post-edit
  /// selector just closes the chooser (upstream's `i === activeEditIndex`
  /// early return).
  Future<bool> selectSelectorItem(int index) async {
    final _SelectorSession? session = _selectorSession;
    if (session == null || _selector == null || _disposed) return false;
    if (index < 0 || index >= session.edits.length) return false;
    DocumentDropEdit edit = session.edits[index];
    final Document document = session.controller.model;
    if (document.getVersionId() != session.documentVersion) {
      // The document moved on since the selector opened; applying the stored
      // ranges would corrupt the buffer.
      _dismissSelector();
      return false;
    }
    // Upstream's action list treats selecting the active row of a post-edit
    // widget as a no-op; the explicit paste-as picker applies its first pick
    // even when that row is already highlighted.
    if (session.applied && index == session.activeEditIndex) {
      _dismissSelector();
      return true;
    }
    if (session.controller.readOnly) {
      _dismissSelector();
      return false;
    }
    if (session.applied) {
      // Undo the applied edit, then apply the picked one (upstream
      // `onDidSelectEdit`). A failed undo aborts the switch. The snippet
      // session of the undone edit is dropped first so it does not track the
      // undo's content change.
      _snippetSession?.dispose();
      _setSnippetSession(null);
      final bool undone = session.controller.executeCommand('undo');
      if (!undone) {
        _dismissSelector();
        return false;
      }
      // The undo moved the document on; keep the session's version current for
      // the staleness check below and for a possible later pick.
      session
        ..applied = false
        ..documentVersion = document.getVersionId();
    }
    if (session.resolveOnSelect && edit is DocumentPasteEdit) {
      // Upstream passes the same resolve callback to the post-edit widget
      // manager (`copyPasteController.ts:373-389`), so re-picking another edit
      // from the "Paste as…" selector resolves that edit lazily as well.
      final _Operation op = _Operation(
        ++_nextOperationId,
        CancellationTokenSource(),
      );
      _active = op;
      void onChanged(MonacoEditorChange change) {
        if (change.content || change.selection) op.cancel();
      }

      final int version = document.getVersionId();
      session.controller.addListener(onChanged);
      try {
        final DocumentPasteEdit? resolved = await _resolvePasteEdit(
          edit,
          op,
          progressAnchor: session.ranges.isNotEmpty
              ? session.ranges.first.getEndPosition()
              : session.controller.primarySelection.getEndPosition(),
        );
        if (resolved == null ||
            op.isCancelled ||
            op.tokenSource.token.isCancelled) {
          if (identical(_selectorSession, session)) _dismissSelector();
          return false;
        }
        if (document.getVersionId() != version ||
            !identical(_selectorSession, session) ||
            _selector == null) {
          if (identical(_selectorSession, session)) _dismissSelector();
          return false;
        }
        edit = resolved;
        session.edits[index] = resolved;
      } catch (_) {
        if (op.isCancelled || op.tokenSource.token.isCancelled) {
          // Upstream `handleError` treats a cancellation error as a silent
          // abort (`isCancellationError(e)`), not a resolver failure.
          if (identical(_selectorSession, session)) _dismissSelector();
          return false;
        }
        // Upstream `PostEditWidgetManager.handleError`: a resolver error never
        // applies the edit; the widget stays available when the editor state
        // did not change (any previously applied edit was undone above).
        if (!identical(_selectorSession, session) || _selector == null) {
          return false;
        }
        if (document.getVersionId() != version) {
          _dismissSelector();
          return false;
        }
        session
          ..activeEditIndex = index
          ..applied = false
          ..documentVersion = document.getVersionId();
        _selector = _requestFor(session);
        _notifySelectorListeners();
        return false;
      } finally {
        session.controller.removeListener(onChanged);
        _finishOperation(op);
      }
    }
    final bool applied = await _applyEdit(
      session.controller,
      ranges: session.ranges,
      edit: edit,
    );
    if (!applied) {
      _dismissSelector();
      return false;
    }
    session
      ..activeEditIndex = index
      ..documentVersion = document.getVersionId()
      ..applied = true;
    if (session.mode == DropPasteSelectorMode.paste &&
        _selectorSession != null) {
      // The explicit paste-as picker applies and closes (upstream
      // `showPasteAsPick` has no post-edit widget); the remembered session
      // still lets `editor.changePasteType` reopen it.
      _dismissSelector();
    } else {
      _selector = _requestFor(session);
      _notifySelectorListeners();
    }
    return true;
  }

  /// Dismisses the open selector, remembering it for
  /// [changeDropType]/[changePasteType].
  bool _dismissSelector({bool remember = true, bool notify = true}) {
    if (_selector == null && _selectorSession == null) return false;
    final _SelectorSession? session = _selectorSession;
    if (remember && session != null) _rememberedSelectorSession = session;
    _selector = null;
    _selectorSession = null;
    if (notify) _notifySelectorListeners();
    return true;
  }

  bool _reopenSelector(DropPasteSelectorMode mode) {
    if (_disposed) return false;
    final _SelectorSession? session =
        _selectorSession ?? _rememberedSelectorSession;
    if (session == null || session.mode != mode) return false;
    if (_selector != null) return true;
    _selectorSession = session;
    _selector = _requestFor(session);
    _notifySelectorListeners();
    return true;
  }

  void _openSelector(_SelectorSession session) {
    _selectorSession = session;
    _selector = _requestFor(session);
    _notifySelectorListeners();
  }

  DropPasteSelectorRequest _requestFor(_SelectorSession session) =>
      DropPasteSelectorRequest(
        mode: session.mode,
        items: <DropPasteSelectorItem>[
          for (final DocumentDropEdit edit in session.edits)
            DropPasteSelectorItem(
              title: edit.title,
              description: edit.kind?.value,
              preview: _editPreview(edit),
            ),
        ],
        activeEditIndex: session.activeEditIndex,
      );

  /// First line of the edit's `insertText`, truncated for the chooser.
  ///
  /// Port extension: upstream renders no preview, but the chooser needs to
  /// distinguish e.g. "Insert HTML" from "Insert Plain Text" without applying.
  /// A `{snippet}` edit previews its insertable text
  /// (`SnippetParser.asInsertText`), not the raw template.
  static String _editPreview(DocumentDropEdit edit) {
    final String firstLine = edit.insertTextPreview
        .split(RegExp(r'\r\n|\r|\n'))
        .first
        .trimRight();
    const int maxLength = 80;
    if (firstLine.isEmpty) return '';
    if (firstLine.length <= maxLength) return firstLine;
    return '${firstLine.substring(0, maxLength - 1)}…';
  }

  Future<DropOrPasteEditResult> _runOperation({
    required _Operation op,
    required MonacoEditorController controller,
    required List<Range> ranges,
    required int? editIndex,
    required DropPasteSelectorMode selectorMode,
    required bool showSelectorOption,
    // Set for an explicit paste-as preference (`pasteAs` /
    // `pasteInto(preference: …)`): an empty edit list then shows upstream's
    // "No paste edits for '<kind>' found" inline message.
    PastePreference? pastePreference,
    // Automatic paste path only (`copyPasteController.ts:373-389`): resolve
    // the chosen edit through its provider's `resolveDocumentPasteEdit` hook
    // before applying it. Drop and explicit paste-as / picker paths never
    // resolve.
    bool resolveAutomaticPasteEdit = false,
    required Future<DropEditResolution<DocumentDropEdit>> Function(
      CancellationToken token,
    )
    resolve,
  }) async {
    final Document document = controller.model;
    final int version = document.getVersionId();
    void onControllerChanged(MonacoEditorChange change) {
      // 1:1-ish `EditorStateCancellationTokenSource`: content changes cancel
      // the pending operation. Selection changes too — a drop starts by
      // moving the caret (before this listener is attached), and a user who
      // moves the selection while a provider is resolving has taken over.
      if (change.content || change.selection) op.cancel();
    }

    controller.addListener(onControllerChanged);
    try {
      final DropEditResolution<DocumentDropEdit> resolution = await resolve(
        op.tokenSource.token,
      );
      final List<Object> errors = List<Object>.of(resolution.errors);
      if (op.isCancelled || op.tokenSource.token.isCancelled) {
        return DropOrPasteEditResult(
          applied: false,
          cancelled: true,
          edits: resolution.edits,
          activeEditIndex: resolution.activeEditIndex,
          ranges: ranges,
          errors: errors,
          reason: 'cancelled',
        );
      }
      // Safety net: if something changed the document without going through
      // an event we observed, applying stale ranges would corrupt the buffer.
      if (document.getVersionId() != version) {
        return DropOrPasteEditResult(
          applied: false,
          cancelled: true,
          edits: resolution.edits,
          activeEditIndex: resolution.activeEditIndex,
          ranges: ranges,
          errors: errors,
          reason: 'stale',
        );
      }
      final List<DocumentDropEdit> edits = resolution.edits;
      if (edits.isEmpty) {
        if (pastePreference != null) {
          _showPasteAsNoEditMessage(controller, ranges, pastePreference);
        }
        return DropOrPasteEditResult(
          applied: false,
          edits: edits,
          activeEditIndex: resolution.activeEditIndex,
          ranges: ranges,
          errors: errors,
          reason: 'no-edit',
        );
      }
      final int index = editIndex ?? resolution.activeEditIndex;
      if (index < 0 || index >= edits.length) {
        return DropOrPasteEditResult(
          applied: false,
          edits: edits,
          activeEditIndex: resolution.activeEditIndex,
          ranges: ranges,
          errors: errors,
          reason: 'invalid-edit-index',
        );
      }
      DocumentDropEdit edit = edits[index];
      if (resolveAutomaticPasteEdit && edit is DocumentPasteEdit) {
        try {
          final DocumentPasteEdit? resolved = await _resolvePasteEdit(
            edit,
            op,
            // Upstream anchors the progress widget at
            // `selections[0].getEndPosition()` (`copyPasteController.ts:380`).
            progressAnchor: ranges.first.getEndPosition(),
          );
          if (resolved == null ||
              op.isCancelled ||
              op.tokenSource.token.isCancelled) {
            return DropOrPasteEditResult(
              applied: false,
              cancelled: true,
              edits: edits,
              activeEditIndex: index,
              ranges: ranges,
              errors: errors,
              reason: 'cancelled',
            );
          }
          edit = resolved;
          // Upstream mutates the active edit in place; replacing the entry
          // keeps the result and the selector showing the resolved edit.
          edits[index] = resolved;
        } catch (error) {
          if (op.isCancelled || op.tokenSource.token.isCancelled) {
            // Upstream `handleError` treats a cancellation error as a silent
            // abort (`isCancellationError(e)`), not a resolver failure.
            return DropOrPasteEditResult(
              applied: false,
              cancelled: true,
              edits: edits,
              activeEditIndex: index,
              ranges: ranges,
              errors: errors,
              reason: 'cancelled',
            );
          }
          errors.add(error);
          // Upstream `PostEditWidgetManager.handleError`
          // (`postEditWidget.ts:204-212`): a resolver error never applies the
          // edit; when the selector may be shown, it opens so another edit can
          // be picked.
          if (showSelectorOption) {
            _openSelector(
              _SelectorSession(
                mode: selectorMode,
                controller: controller,
                ranges: List<Range>.of(ranges),
                edits: List<DocumentDropEdit>.of(edits),
                activeEditIndex: index,
                documentVersion: document.getVersionId(),
                applied: false,
                resolveOnSelect: true,
              ),
            );
          }
          return DropOrPasteEditResult(
            applied: false,
            edits: edits,
            activeEditIndex: index,
            ranges: ranges,
            errors: errors,
            reason: 'resolve-error',
            selectorShown: showSelectorOption,
          );
        }
      }
      if (edit.insertTextIsEmpty && !_hasAdditionalEdits(edit)) {
        // Upstream `createCombinedWorkspaceEdit` skips the per-range inserts
        // for empty text but still applies `additionalEdit.edits`
        // (`edit.ts:18-22`); with neither there is nothing to apply.
        return DropOrPasteEditResult(
          applied: false,
          edits: edits,
          activeEditIndex: index,
          ranges: ranges,
          errors: errors,
          reason: 'empty-edit',
        );
      }
      // Applying the edit changes content/selection itself; stop treating those
      // events as cancellation before running the command.
      controller.removeListener(onControllerChanged);
      final bool applied = await _applyEdit(
        controller,
        ranges: ranges,
        edit: edit,
      );
      // Upstream `PostEditWidgetManager.applyEditAndShowIfNeeded` shows the
      // post-edit selector only after the active edit applied and only when
      // there was more than one edit (`canShowWidget && allEdits.length > 1`).
      final bool showsSelector =
          applied && showSelectorOption && edits.length > 1;
      if (showsSelector) {
        _openSelector(
          _SelectorSession(
            mode: selectorMode,
            controller: controller,
            ranges: List<Range>.of(ranges),
            edits: List<DocumentDropEdit>.of(edits),
            activeEditIndex: index,
            documentVersion: document.getVersionId(),
            applied: true,
            resolveOnSelect: resolveAutomaticPasteEdit,
          ),
        );
      }
      return DropOrPasteEditResult(
        applied: applied,
        edit: applied ? edit : null,
        edits: edits,
        activeEditIndex: index,
        ranges: ranges,
        errors: errors,
        reason: applied ? null : 'not-applied',
        selectorShown: showsSelector,
        snippetSession: _snippetSession,
      );
    } finally {
      controller.removeListener(onControllerChanged);
      _finishOperation(op);
    }
  }

  /// Upstream `copyPasteController.ts:373-389` resolve callback, invoked only
  /// by the automatic paste path for the edit about to be applied (and again
  /// for an edit re-picked in the post-edit selector, like upstream's
  /// `onDidSelectEdit` -> `applyEditAndShowIfNeeded`).
  ///
  /// Returns [edit] unchanged when its provider has no
  /// `resolveDocumentPasteEdit` hook; returns null when [op] is cancelled while
  /// the resolver is pending. Errors propagate to the caller.
  Future<DocumentPasteEdit?> _resolvePasteEdit(
    DocumentPasteEdit edit,
    _Operation op, {
    required Position progressAnchor,
  }) async {
    final DocumentPasteEditProvider? provider = edit.provider;
    if (provider is! DocumentPasteEditResolver) return edit;
    final DocumentPasteEditResolver resolver =
        provider as DocumentPasteEditResolver;
    final Future<DocumentPasteEdit> resolveFuture = resolver
        .resolveDocumentPasteEdit(edit, op.tokenSource.token);
    final Future<DocumentPasteEdit?> raced =
        _raceCancellable<DocumentPasteEdit>(
          resolveFuture,
          op.cancelSignal.future,
        );
    final InlineProgressManager? progress = pasteProgressManager;
    final DocumentPasteEdit? resolved;
    if (progress == null) {
      resolved = await raced;
    } else {
      // Upstream `showWhile(..., "Resolving paste edit for '{0}'. Click to
      // cancel", ..., { cancel: () => ... }, 0)` (`copyPasteController.ts:380-382`):
      // a zero delay override and a cancel callback that settles the race.
      resolved = await progress.showWhile<DocumentPasteEdit?>(
        position: progressAnchor,
        title: BuiltInInlineProgress.resolvePasteEditTitle(edit.title),
        future: raced,
        onCancel: op.cancel,
        delayOverride: Duration.zero,
      );
    }
    if (resolved == null || op.isCancelled) return null;
    return _mergeResolvedPasteEdit(edit, resolved);
  }

  /// Applies a resolved edit the way upstream mutates the pending edit
  /// (`copyPasteController.ts:384-387`): `insertText` and `additionalEdit` come
  /// from [resolved]; everything else stays from the proposed [edit]
  /// (`edit.insertText = resolved.insertText; edit.additionalEdit =
  /// resolved.additionalEdit;`).
  static DocumentPasteEdit _mergeResolvedPasteEdit(
    DocumentPasteEdit edit,
    DocumentPasteEdit resolved,
  ) => DocumentPasteEdit(
    insertText: resolved.insertText,
    additionalEdit: resolved.additionalEdit,
    title: edit.title,
    kind: edit.kind,
    handledMimeType: edit.handledMimeType,
    yieldTo: edit.yieldTo,
    providerId: edit.providerId,
    provider: edit.provider,
  );

  /// Whether an edit carries `additionalEdit` operations.
  ///
  /// Upstream `createCombinedWorkspaceEdit` skips the per-range inserts when
  /// `insertText` is empty but still applies `edit.additionalEdit?.edits`
  /// (`edit.ts:18-22`); an edit with neither is a no-op.
  static bool _hasAdditionalEdits(DocumentDropEdit edit) {
    final WorkspaceEdit? additionalEdit = edit.additionalEdit;
    return additionalEdit != null && !additionalEdit.isEmpty;
  }

  /// Applies [edit] as one combined workspace edit, like upstream
  /// `createCombinedWorkspaceEdit` handed to
  /// `_bulkEditService.apply(..., { editor })` (`edit.ts:17-34`,
  /// `postEditWidget.ts:233`, `copyPasteController.ts:511-512`):
  ///
  ///   * when [DocumentDropEdit.insertText] is non-empty, one
  ///     `insertAsSnippet: true` edit at every normalised target range, in
  ///     target order: a plain string escaped with a trailing `$0`
  ///     (`SnippetParser.escape(text) + '$0'`), a
  ///     [DocumentDropEditSnippet] template verbatim (`edit.ts:24-30`);
  ///   * then `edit.additionalEdit?.edits` verbatim (upstream appends them
  ///     after the per-range inserts, `edit.ts:24-32`);
  ///   * when [DocumentDropEdit.insertText] is empty, only
  ///     `edit.additionalEdit?.edits` are applied (upstream skips the
  ///     per-range inserts, `edit.ts:18-22`).
  ///
  /// Through [WorkspaceEditApplier], the editor-document text group is applied
  /// by the snippet session when any of its edits has `insertAsSnippet`
  /// (upstream `EditorEditTask.apply` -> `SnippetController2.apply`): plain
  /// edits become escaped snippet templates and the session's placeholders
  /// become tab stops. Without a snippet edit the group goes through
  /// `editor.action.applyTextEdits` (upstream's non-snippet `EditorEditTask`
  /// branch). Text edits for other resources go through
  /// [modelForResource]'s documents (upstream `ModelEditTask`, snippet
  /// templates expanded with `SnippetParser.asInsertText`), and file edits
  /// through [fileOperationHost] (upstream `BulkFileEdits`). A failure
  /// (unresolved resource, version mismatch, vetoed/failed file operation,
  /// disposed controller) is reported as `false` without throwing, like
  /// `PostEditWidgetManager.handleError`.
  ///
  /// When the group ran through the snippet session, the session set the
  /// selection (first placeholder group, or the end of each inserted text for
  /// a placeholder-less snippet) and is kept in
  /// [DropIntoEditorController.activeSnippetSession] /
  /// [DropOrPasteEditResult.snippetSession]. Otherwise the selection collapses
  /// to the end of each inserted text, with the offsets mapped through every
  /// editor-side edit of the combined workspace edit (additional text edits
  /// included).
  ///
  /// `$CLIPBOARD` in a snippet template: `SnippetSession` resolves variables
  /// synchronously, so before applying the combined edit the method inspects
  /// the raw snippet edits (`insertTextSnippet` and `insertAsSnippet`
  /// `additionalEdit` operations, not escaped plain text) and, when one
  /// references `$CLIPBOARD`, awaits [MonacoClipboard.readText] on
  /// `controller.clipboard` and passes the snapshot to
  /// `snippetVariableResolverFactory(readClipboardText: ...)` (the same
  /// pre-read pattern as upstream `suggestModel.ts:600-602`, extended to the
  /// bulk-edit path whose synchronous `SnippetController2.apply` cannot await).
  /// Without an injected clipboard service the controller's synchronous
  /// `readClipboardText` seam applies; the optional
  /// [snippetVariableResolver] fills built-ins left unresolved, and
  /// null/empty clipboard text keeps `$CLIPBOARD` unresolved.
  Future<bool> _applyEdit(
    MonacoEditorController controller, {
    required List<Range> ranges,
    required DocumentDropEdit edit,
  }) async {
    final Document document = controller.model;
    final String eol = document.getEOL();
    final String? snippetText = edit.insertTextSnippet;
    final String plainText = snippetText == null
        ? (edit.insertText as String).replaceAll(RegExp(r'\r\n|\r|\n'), eol)
        : '';
    final bool isEmptyInsert = edit.insertTextIsEmpty;
    final WorkspaceEdit? additionalEdit = edit.additionalEdit;
    final bool hasAdditionalEdits =
        additionalEdit != null && !additionalEdit.isEmpty;
    if (isEmptyInsert && !hasAdditionalEdits) return false;

    final List<({int start, int end})> targets = isEmptyInsert
        ? const <({int start, int end})>[]
        : _normalizeTargets(document, ranges);
    if (!isEmptyInsert && targets.isEmpty) return false;

    // `createCombinedWorkspaceEdit` (`edit.ts:24-30`): every range gets
    // `insertAsSnippet: true`; a plain string is escaped and ends in `$0`, a
    // `{snippet}` template is used verbatim.
    final String insertTemplate =
        snippetText ?? '${SnippetParser.escape(plainText)}\$0';

    final List<MonacoTextEdit> insertEdits = <MonacoTextEdit>[];
    for (final ({int start, int end}) target in targets) {
      final Position start = document.getPositionAt(target.start);
      final Position end = document.getPositionAt(target.end);
      insertEdits.add(
        MonacoTextEdit(
          range: Range(
            start.lineNumber,
            start.column,
            end.lineNumber,
            end.column,
          ),
          newText: insertTemplate,
        ),
      );
    }

    // Upstream appends `edit.additionalEdit?.edits ?? []` after the per-range
    // inserts (`edit.ts:24-32`); the combined list is one bulk edit.
    final List<WorkspaceEditOperation> operations = <WorkspaceEditOperation>[
      for (final MonacoTextEdit textEdit in insertEdits)
        WorkspaceTextEdit(
          resource: editorResource,
          textEdit: textEdit,
          insertAsSnippet: true,
        ),
      ...?additionalEdit?.edits,
    ];
    if (operations.isEmpty) return false;

    // `$CLIPBOARD` in a snippet edit (`upstream ClipboardBasedVariableResolver`)
    // needs an already-awaited clipboard snapshot because `SnippetSession`
    // resolves variables synchronously. Upstream's suggestion path pre-reads
    // `clipboardService.readText()` when a snippet needs the clipboard
    // (`suggestModel.ts:600-602`); do the same here before the synchronous
    // `applySnippetEditsToEditor` callback. When the controller has no
    // injected clipboard service the override stays null, so the controller's
    // synchronous `readClipboardText` seam (then [snippetVariableResolver])
    // still applies. A read error/empty text leaves `$CLIPBOARD` unresolved,
    // like upstream `BrowserClipboardService.readText` returning `''`.
    // Only real snippet templates can resolve `$CLIPBOARD`: a plain-string
    // `insertText` was escaped above (`$` -> `\$`), so a `$CLIPBOARD` in it is
    // literal text and must not trigger the read (testing the escaped
    // `insertTemplate` would false-positive on `\$CLIPBOARD`). The per-range
    // inserts are the raw `snippetText`; `additionalEdit` snippet edits are
    // raw too.
    final bool needsClipboard =
        (snippetText != null &&
            SnippetParser.guessNeedsClipboard(snippetText)) ||
        (additionalEdit?.edits ?? const <WorkspaceEditOperation>[]).any(
          (WorkspaceEditOperation operation) =>
              operation is WorkspaceTextEdit &&
              (operation.insertAsSnippet ?? false) &&
              SnippetParser.guessNeedsClipboard(operation.textEdit.newText),
        );
    final String? Function()? readClipboardText;
    final MonacoClipboard? clipboard = controller.clipboard;
    if (needsClipboard && clipboard != null) {
      String? snapshot;
      try {
        snapshot = await clipboard.readText();
      } catch (_) {
        snapshot = null;
      }
      readClipboardText = () => snapshot;
    } else {
      readClipboardText = null;
    }

    // A new combined edit replaces the snippet session started by a previous
    // drop/paste (upstream `SnippetController2` would cancel/replace its
    // session when a new snippet edit applies).
    _snippetSession?.dispose();
    _setSnippetSession(null);
    _snippetModelVersionId = -1;
    // Upstream `SnippetController2._doInsert` records the model's alternative
    // version id before the insertion (`snippetController2.ts:153-155`) so an
    // undo back to the "before" state cancels snippet mode
    // (`_updateState`, `:236-240`). Recorded before the combined edit's
    // edits run; a drop/paste edit is a sequence of editor text groups, and
    // the first group's before-state is what undo returns to.
    final int modelVersionBeforeEdit = document.getAlternativeVersionId();
    // Applying snippet edits (`EditorEditTask.apply` -> `SnippetController2.apply`,
    // `snippetController2.ts:148-160`) also cancels the editor controller's
    // session from an earlier `editor.action.insertSnippet`.
    controller.cancelActiveSnippetSession();

    List<MonacoTextEdit>? appliedEditorEdits;
    List<({int start, int end})>? appliedEditorOffsets;
    SnippetSession? startedSession;
    final WorkspaceEditApplier applier = WorkspaceEditApplier(
      modelForResource: modelForResource,
      fileOperationHost: fileOperationHost,
    );
    try {
      final BulkEditResult result = await applier.apply(
        WorkspaceEdit(edits: operations),
        editorModel: document,
        editorResource: editorResource,
        applyToEditor: (List<MonacoTextEdit> edits) {
          // The insert edits open the combined edit, so the first editor-side
          // text group always contains them. Snapshot the old-document offsets
          // before the command mutates the document: they map the
          // inserted-text ends afterwards.
          if (appliedEditorEdits == null) {
            appliedEditorOffsets = <({int start, int end})>[
              for (final MonacoTextEdit textEdit in edits)
                _offsetsForRange(document, textEdit.range),
            ];
            appliedEditorEdits = edits;
          }
          // `editor.action.applyTextEdits` is the controller's public,
          // read-only guarded bulk edit command (upstream `EditorEditTask` ->
          // `editor.executeEdits`); it pushes one undo step.
          controller.executeCommand('editor.action.applyTextEdits', edits);
        },
        applySnippetEditsToEditor: (List<SnippetEdit> edits) {
          // Upstream `EditorEditTask.apply` -> `SnippetController2.apply`:
          // every editor-document edit of the combined edit runs as one
          // snippet session (`SnippetSession.applyEdits` applies the fragment
          // edits and selects the first placeholder group). A second snippet
          // group of the same combined edit (text group -> file edit -> text
          // group) cancels the session the first one started, like upstream
          // `SnippetController2._doInsert`'s `this.cancel()`.
          startedSession?.dispose();
          final SnippetSession? session = SnippetSession.applyEdits(
            controller,
            edits,
            // Upstream `SnippetController2.apply(ISnippetEdit[])`
            // (`snippetController2.ts:100-118`) ->
            // `createEditsAndSnippetsFromEdits` builds one
            // `SnippetVariableContext` per edit
            // (`snippetSession.ts:636-647`); the context carries the edit's
            // caller-supplied order/count and its LTR range so
            // `$CURSOR_INDEX`/`$TM_*` resolve per inserted range.
            resolverFactory: snippetVariableResolverFactory(
              hostResolver: snippetVariableResolver,
              readClipboardText: readClipboardText,
            ),
            // Plain multi-edit / workspace-edit / drop-paste path: literal
            // upstream `createEditsAndSnippetsFromEdits` (no per-edit
            // insertion-line whitespace; wave154).
            perEditLineLeadingWhitespace: false,
          );
          if (session == null) {
            throw StateError('snippet edits could not be applied');
          }
          startedSession = session;
        },
      );
      if (!result.isApplied) return false;
    } catch (_) {
      startedSession?.dispose();
      // Upstream `PostEditWidgetManager` catches a bulk-edit failure
      // (`handleError`) and reports the edit as not applied.
      return false;
    }

    if (startedSession != null) {
      // The snippet session already set the selection (first placeholder
      // group; or the end of each inserted text without placeholders) and is
      // exposed to the host on the controller/result.
      _setSnippetSession(startedSession);
      // The before-state version id the session compares against
      // (`snippetController2.ts:153-155,236-240`).
      _snippetModelVersionId = modelVersionBeforeEdit;
    } else if (insertEdits.isNotEmpty) {
      final List<MonacoTextEdit>? editorEdits = appliedEditorEdits;
      final List<({int start, int end})>? editorOffsets = appliedEditorOffsets;
      if (editorEdits != null &&
          editorOffsets != null &&
          editorEdits.length == editorOffsets.length) {
        _selectInsertedTextEnds(
          controller,
          targets: targets,
          insertEdits: insertEdits,
          editorEdits: editorEdits,
          editorOffsets: editorOffsets,
        );
      }
    }
    return true;
  }

  /// Collapses the selection to the end of each inserted text of a combined
  /// workspace edit, like the old plain-text-only path did.
  ///
  /// `editor.action.applyTextEdits` maps a caret inside a replaced range to a
  /// reversed selection covering the replacement; drop/paste have always
  /// landed the caret after the inserted text instead, so the same offsets are
  /// recomputed here through every editor-side edit of the combined edit
  /// (additional text edits included), in `WorkspaceEditApplier`'s sorted
  /// order.
  void _selectInsertedTextEnds(
    MonacoEditorController controller, {
    required List<({int start, int end})> targets,
    required List<MonacoTextEdit> insertEdits,
    required List<MonacoTextEdit> editorEdits,
    required List<({int start, int end})> editorOffsets,
  }) {
    final Document document = controller.model;
    final int newLength = document.getValue().length;
    final List<Selection> selections = <Selection>[];
    for (int i = 0; i < insertEdits.length; i++) {
      final MonacoTextEdit insertEdit = insertEdits[i];
      final int index = editorEdits.indexWhere(
        (MonacoTextEdit edit) => identical(edit, insertEdit),
      );
      int delta = 0;
      if (index > 0) {
        for (int j = 0; j < index; j++) {
          final ({int start, int end}) oldRange = editorOffsets[j];
          delta +=
              editorEdits[j].newText.length - (oldRange.end - oldRange.start);
        }
      }
      final int caretOffset =
          (targets[i].start + delta + insertEdit.newText.length).clamp(
            0,
            newLength,
          );
      selections.add(Selection.collapsed(document.getPositionAt(caretOffset)));
    }
    if (selections.isNotEmpty) controller.setSelections(selections);
  }

  List<Range> _dropTargetRanges(
    MonacoEditorController controller,
    Position position,
  ) {
    final List<Selection> selections = controller.selections;
    if (selections.isEmpty) return _collapsedRange(position);
    switch (targetStrategy) {
      case DropTargetStrategy.dropPoint:
        return _collapsedRange(position);
      case DropTargetStrategy.selections:
        return <Range>[for (final Selection s in selections) s.getRange()];
      case DropTargetStrategy.dropPointOrSelections:
        final int dropOffset = controller.model.getOffsetAt(
          position.lineNumber,
          position.column,
        );
        final bool onSelection = selections.any((Selection selection) {
          final ({int start, int end}) offsets = _selectionOffsets(
            controller.model,
            selection,
          );
          return dropOffset >= offsets.start && dropOffset <= offsets.end;
        });
        if (!onSelection) return _collapsedRange(position);
        return <Range>[for (final Selection s in selections) s.getRange()];
    }
  }

  List<Range> _selectionRanges(MonacoEditorController controller) {
    final List<Selection> selections = controller.selections;
    if (selections.isEmpty) {
      final Selection primary = controller.primarySelection;
      return <Range>[primary.getRange()];
    }
    return <Range>[for (final Selection s in selections) s.getRange()];
  }

  static List<Range> _collapsedRange(Position position) => <Range>[
    Range(
      position.lineNumber,
      position.column,
      position.lineNumber,
      position.column,
    ),
  ];

  static ({int start, int end}) _selectionOffsets(
    Document document,
    Selection selection,
  ) {
    final int start = document.getOffsetAt(
      selection.startLineNumber,
      selection.startColumn,
    );
    final int end = document.getOffsetAt(
      selection.endLineNumber,
      selection.endColumn,
    );
    return (start: start, end: end);
  }

  /// Normalises target ranges into sorted, non-overlapping document offsets.
  ///
  /// Identical positions and selections that overlap/touch the same start
  /// collapse into one edit, so the text is inserted once. Adjacent non-empty
  /// ranges stay separate (two carets remain two carets).
  List<({int start, int end})> _normalizeTargets(
    Document document,
    List<Range> ranges,
  ) {
    final List<({int start, int end})> raw = <({int start, int end})>[];
    for (final Range range in ranges) {
      raw.add(_offsetsForRange(document, range));
    }
    raw.sort((({int start, int end}) a, ({int start, int end}) b) {
      final int byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.end.compareTo(b.end);
    });
    final List<({int start, int end})> merged = <({int start, int end})>[];
    for (final ({int start, int end}) target in raw) {
      if (merged.isEmpty) {
        merged.add(target);
        continue;
      }
      final ({int start, int end}) last = merged.last;
      final bool sameStart = target.start == last.start;
      final bool overlaps = target.start < last.end;
      if (sameStart || overlaps) {
        final int end = target.end > last.end ? target.end : last.end;
        merged[merged.length - 1] = (start: last.start, end: end);
      } else {
        merged.add(target);
      }
    }
    return merged;
  }

  /// Validated, orientation-corrected old-document offsets of [range].
  static ({int start, int end}) _offsetsForRange(
    Document document,
    Range range,
  ) {
    final Position startPos = _clampPosition(
      document,
      Position(range.startLineNumber, range.startColumn),
    );
    final Position endPos = _clampPosition(
      document,
      Position(range.endLineNumber, range.endColumn),
    );
    int start = document.getOffsetAt(startPos.lineNumber, startPos.column);
    int end = document.getOffsetAt(endPos.lineNumber, endPos.column);
    if (end < start) {
      final int swap = start;
      start = end;
      end = swap;
    }
    return (start: start, end: end);
  }

  static Position _clampPosition(Document document, Position position) {
    final int lineCount = document.getLineCount();
    final int line = position.lineNumber.clamp(
      1,
      lineCount < 1 ? 1 : lineCount,
    );
    final int maxColumn = document.getLineMaxColumn(line);
    return Position(line, position.column.clamp(1, maxColumn));
  }

  static int _initialActiveIndex<T extends DocumentDropEdit>(
    List<T> edits,
    List<String> preferredKinds,
  ) {
    for (final String config in preferredKinds) {
      final HierarchicalKind desired = HierarchicalKind(config);
      final int index = edits.indexWhere(
        (T edit) => edit.kind != null && desired.contains(edit.kind!),
      );
      if (index >= 0) return index;
    }
    return 0;
  }

  static bool _providerMatchesPreference(
    DocumentPasteEditProvider provider,
    PastePreference preference,
  ) {
    if (preference.onlyKind != null) {
      final HierarchicalKind only = HierarchicalKind(preference.onlyKind!);
      return provider.providedPasteEditKinds.any(only.contains);
    }
    if (preference.preferredKinds != null) {
      return provider.providedPasteEditKinds.any(
        (HierarchicalKind provided) => preference.preferredKinds!.any(
          (String preferred) => HierarchicalKind(preferred).contains(provided),
        ),
      );
    }
    if (preference.providerId != null) {
      return provider.id == preference.providerId;
    }
    return true;
  }

  static bool _editMatchesPreference(
    DocumentPasteEdit edit,
    PastePreference preference,
  ) {
    if (preference.onlyKind != null) {
      return edit.kind != null &&
          HierarchicalKind(preference.onlyKind!).contains(edit.kind!);
    }
    if (preference.preferredKinds != null) {
      return edit.kind != null &&
          preference.preferredKinds!.any(
            (String preferred) =>
                HierarchicalKind(preferred).contains(edit.kind!),
          );
    }
    if (preference.providerId != null) {
      return edit.providerId == preference.providerId;
    }
    return true;
  }

  /// Upstream `CopyPasteController.showPasteAsNoEditMessage`
  /// (`copyPasteController.ts:311-319`):
  ///
  /// ```ts
  /// const kindLabel = 'only' in preference
  ///   ? preference.only.value
  ///   : 'preferences' in preference
  ///     ? (preference.preferences.length ? preference.preferences.map(preference => preference.value).join(', ') : localize('noPreferences', "empty"))
  ///     : preference.providerId;
  /// MessageController.get(this._editor)?.showMessage(localize('pasteAsError', "No paste edits for '{0}' found", kindLabel), selections[0].getStartPosition());
  /// ```
  ///
  /// `controller.messageController` is the port's `MessageController`: the
  /// [SemiCodeEditor]-backed views render the message inline, anchored at
  /// [ranges]' first start position. When no range was supplied the primary
  /// selection's start stands in for `selections[0].getStartPosition()`.
  static void _showPasteAsNoEditMessage(
    MonacoEditorController controller,
    List<Range> ranges,
    PastePreference preference,
  ) {
    final Position anchor = ranges.isNotEmpty
        ? ranges.first.getStartPosition()
        : controller.primarySelection.getStartPosition();
    controller.messageController.showMessage(
      pasteAsNoEditMessage(preference),
      anchor,
    );
  }

  static DropOrPasteEditResult _failure(String reason) =>
      DropOrPasteEditResult(applied: false, reason: reason);
}

/// Races [future] against [cancelFuture]; resolves to null when cancelled.
///
/// Errors from [future] that arrive after cancellation are swallowed here so
/// they never surface as unhandled asynchronous errors.
Future<T?> _raceCancellable<T>(
  Future<T> future,
  Future<void> cancelFuture, {
  void Function(T value)? onLateValue,
}) {
  final Completer<T?> completer = Completer<T?>();
  future.then(
    (T value) {
      if (!completer.isCompleted) {
        completer.complete(value);
      } else {
        // The provider finished after cancellation; release anything it handed
        // back so a late session cannot leak.
        onLateValue?.call(value);
      }
    },
    onError: (Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    },
  );
  cancelFuture.then((_) {
    if (!completer.isCompleted) completer.complete(null);
  });
  return completer.future;
}
