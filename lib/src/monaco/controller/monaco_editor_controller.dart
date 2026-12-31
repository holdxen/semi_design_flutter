// The controller: one place that owns a document, its cursors, options and
// commands. Widgets listen to it; commands mutate the model through it; the
// input bridge (M2) and the view layer both talk to this interface.
//
// Deliberately pure Dart: no Flutter imports, so cursor/command/document rules
// can be tested without a WidgetTester and reused by any host.
//
// Porting notes:
//  * The public shape follows docs/monaco_editor_api.md (M0). Internal classes
//    are private so the API surface stays reviewable.
//  * Cursor moves are routed through `CursorMove` (ported from
//    `common/cursor/cursorMoveCommands.ts`) and a `CursorCollection`.
//  * Model edits restore cursor state through the existing Document undo stack;
//    the Document reports post-edit/undo selection in its content event.

import 'dart:async';
import 'dart:math' as math;

import '../commands/column_selection_paste_command.dart';
import '../commands/command_catalog.dart';
import '../commands/context_key_service.dart';
import '../commands/structural_diff_command.dart';
import '../cursor_columns.dart' show toStatusbarColumn;
import '../language/auto_closing.dart' as auto_closing;
import '../language/collation.dart';
import '../language/completion.dart' show CompletionProvider, CompletionService;
import '../language/document_highlight.dart';
import '../language/electric_character.dart'
    show ElectricCharacterAction, findMatchingBracketUp;
import '../language/formatting.dart';
import '../language/language_features.dart';
import '../language/language_configuration.dart';
import '../language/linked_editing.dart';
import '../language/marker_service.dart';
import '../language/rename.dart';
import '../language/selection_range.dart';
import '../language/snippet.dart'
    show
        SnippetParser,
        SnippetVariableInfo,
        SnippetVariableOccurrenceResolver;
import '../language/snippet_choice_completions.dart';
import '../language/snippet_session.dart';
import '../language/structural_diff.dart';
import '../find/find_controller.dart';
import '../language/tokenization/tokenization_registry.dart';
import '../language/tokenization/tokenization_types.dart';
import '../language/tokenization/null_tokenize.dart'
    show NullTokenizeState, nullTokenize, nullTokenizeToken;
import 'edit_operation_result.dart';
import '../editor_view/bracket_matcher.dart';
import '../editor_view/monaco_builtin_themes.dart' show MonacoThemes;
import '../editor_view/text_model_tokens.dart'
    show ModelLineTokens, TextModelTokenization, kCheapTokenizationLengthLimit;
import '../editor_view/view_model.dart';
import '../textbuffer/decorations.dart' show DecorationSpec;
import '../textbuffer/document.dart';
import '../textbuffer/interval_tree.dart'
    show DecorationOptionsLike, TrackedRangeStickiness;
import '../textbuffer/model_types.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/piece_tree_types.dart' show FindMatch;
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart' show nextCharLength, prevCharLength;
import '../textbuffer/text_model_search.dart';
import '../textbuffer/word_character_classifier.dart'
    show
        WordCharacterClass,
        WordCharacterClassifier,
        getMapForWordSeparators,
        usualWordSeparators;
import '../support/clipboard_metadata_manager.dart';
import 'auto_closing_token_type.dart' show AutoClosingTokenTypeGate;
import 'clipboard.dart';
import 'column_selection.dart';
import 'caret_operations.dart';
import 'cursor_collection.dart';
import 'cursor_configuration.dart';
import 'cursor_movement.dart';
import 'editor_options.dart';
import 'editor_zoom.dart';
import 'in_place_replace.dart';
import 'inspect_tokens.dart' show InspectTokenTypes, inspectTokenTypeForScope;
import 'read_only_message.dart';
import 'reindent_operations.dart';
import 'insert_final_new_line.dart';
import 'line_selection.dart' as line_selection;
import 'lines_operations_tracking.dart';
import 'linked_editing.dart';
import 'marker_navigation.dart';
import 'move_lines_indent.dart';
import 'tab_focus_mode.dart';
import 'unusual_line_terminators.dart';
import 'word_highlighter.dart';
import 'word_part_operations.dart';
import 'word_part_operations.dart' as word_ops;

export 'cursor_configuration.dart'
    show CursorConfiguration, CursorShouldAutoCloseBefore;

/// A controller change notification. At least one flag is true.
final class MonacoEditorChange {
  const MonacoEditorChange({
    this.content = false,
    this.selection = false,
    this.options = false,
    this.language = false,
    this.decorations = false,
    this.markers = false,
    this.inspectTokens = false,
    this.model = false,
    this.userInitiated = false,
  });

  final bool content;
  final bool selection;
  final bool options;
  final bool language;

  /// Editor decorations changed without a content/selection change: the
  /// selection anchor was set, moved or cancelled, the word highlighter
  /// finished (or cleared) an occurrence query, linked editing updated its
  /// ranges, or the model's decoration tree changed through
  /// `Document.deltaDecorations`/`changeDecorations`. Views repaint on this
  /// flag; it is the Dart equivalent of Monaco's `onDidChangeModelDecorations`
  /// / `onDidChangeDecorations`.
  final bool decorations;

  /// Marker navigation state changed without a content/selection change: the
  /// marker popup was shown, updated or closed (`contrib/gotoError`). Views
  /// repaint the marker navigation widget on this flag.
  final bool markers;

  /// Token inspector state changed without a content/selection change: the
  /// `editor.action.inspectTokens` overlay was opened or closed
  /// (`standalone/browser/inspectTokens`). Views repaint the token inspector
  /// on this flag.
  final bool inspectTokens;

  /// The controller switched to a different [Document] through
  /// [MonacoEditorController.setModel] (upstream `onDidChangeModel`). Views
  /// rebuild their projection and drop model-bound overlay state on this flag;
  /// [content] and [selection] are also set so the model-derived state is
  /// refreshed like an edit followed by a cursor reset.
  final bool model;

  /// True when the change was produced by a command dispatched through
  /// [executeCommand] (keyboard input, actions), false for programmatic
  /// controller mutations such as the `value` setter.
  final bool userInitiated;

  @override
  String toString() =>
      'MonacoEditorChange(content: $content, '
      'selection: $selection, options: $options, language: $language, '
      'decorations: $decorations, markers: $markers, '
      'inspectTokens: $inspectTokens, model: $model, '
      'userInitiated: $userInitiated)';
}

typedef MonacoEditorListener = void Function(MonacoEditorChange change);

/// Executes a registered command with the optional argument.
typedef MonacoEditorCommandHandler = void Function(Object? argument);

/// 1:1: `IPasteEvent` (`src/vs/editor/browser/editorBrowser.ts:548-552`) —
/// the payload of [MonacoEditorController.addDidPasteListener].
///
/// Upstream also carries `languageId` (the `mode` a rich-text copy recorded,
/// `clipboardUtils.ts:63`) and the DOM `clipboardEvent`. The port never
/// serialises a rich-text mode onto the clipboard (its HTML flavour is kept
/// per controller as [MonacoEditorController.lastCopiedHtml]) and has no DOM
/// event, so both fields are absent — documented deviation; every upstream
/// consumer (`indentation.ts:400`, `formatActions.ts:200`) reads `range`.
final class MonacoPasteEvent {
  const MonacoPasteEvent({required this.range});

  /// `codeEditorWidget.ts:1211-1216`: the primary selection's start
  /// position before `viewModel.paste` to the primary selection's start
  /// position after it — one range per paste, never one per cursor.
  final Range range;
}

/// Built-in snippet variables derived from a per-edit / per-selection
/// [SnippetVariableContext], mirroring the resolvers upstream
/// `SnippetSession` composes for every selection / edit
/// (`snippetSession.ts:554-575,636-650`, `snippetVariables.ts:79-393`):
///
///  * `SelectionBasedVariableResolver` (`snippetVariables.ts:79-159`):
///    `SELECTION`/`TM_SELECTED_TEXT`, `TM_CURRENT_LINE`, `TM_CURRENT_WORD`,
///    `TM_LINE_INDEX`, `TM_LINE_NUMBER`, `CURSOR_INDEX`, `CURSOR_NUMBER`
///    from the selection's active end and the caller-supplied input order;
///  * `ModelBasedVariableResolver` (`:161-206`): `TM_FILENAME`,
///    `TM_FILENAME_BASE`, `TM_DIRECTORY`, `TM_DIRECTORY_BASE`,
///    `TM_FILEPATH`, `RELATIVE_FILEPATH` from the controller's
///    [MonacoEditorController.documentUri] (or its `documentName` fallback)
///    and [MonacoEditorController.workspaceFolder];
///  * `ClipboardBasedVariableResolver` (`:212-244`): `CLIPBOARD` from the
///    synchronous host snapshot, including `multiCursorPaste == spread` line
///    distribution;
///  * `CommentBasedVariableResolver` (`:245-269`): `LINE_COMMENT`,
///    `BLOCK_COMMENT_START`, `BLOCK_COMMENT_END` from the language
///    configuration of the language *at the selection's anchor position*
///    (`controller.getLanguageIdAtPosition(selection.selectionStartLineNumber,
///    selection.selectionStartColumn)`, upstream
///    `ITextModel.getLanguageIdAtPosition` →
///    `languageConfigurationService.getLanguageConfiguration(langId).comments`);
///    an embedded language token (for example HTML `<style>`/`<script>`
///    content) therefore uses that embedded language's comment rule, and a
///    position without embedded-language information falls back to
///    [MonacoEditorController.languageId];
///  * `TimeBasedVariableResolver` (`:270-327`): every `CURRENT_*` variable
///    from one clock snapshot per resolver (see
///    [SnippetTimeVariableResolver]);
///  * `WorkspaceBasedVariableResolver` (`:329-377`): `WORKSPACE_NAME` and
///    `WORKSPACE_FOLDER` from the host-supplied single-folder workspace (or
///    the multi-root `workspaceName` override);
///  * `RandomBasedVariableResolver` (`:379-393`): `RANDOM` (six decimal
///    digits), `RANDOM_HEX` (six lowercase hex digits) and `UUID`
///    (version-4 UUID, variant bits set), drawn from the injected random
///    source (`Random.secure()` by default).
///
/// Upstream's `CommentBasedVariableResolver` reads the language id at the
/// selection's anchor position from the model's token metadata. The port's
/// [Document] carries a single language, so the controller reconstructs the
/// language at a position from its token stream
/// ([MonacoEditorController.getLanguageIdAtPosition]): a token produced by an
/// embedded tokenizer (whose `TokenizedToken.language` is the embedded
/// support's postfix) maps back to the registered embedded language id; any
/// other token (or no registry/tokenizer) uses `controller.languageId`. The
/// comment rule is then read from [MonacoEditorController.languageConfigurationService]
/// for that language id, exactly like upstream (an embedded language without a
/// registered comment rule leaves the variables unresolved; there is no
/// fallback to the host language's tokens).
///
/// Wave124's `SnippetSession.applyEdits` / `SnippetSession.merge`, and a
/// fresh `SnippetSession.fromSource` / `start()` insertion (which builds one
/// context per editor selection), build one context per edit / selection and
/// call the factory with it, so the caller-supplied input order (`index`,
/// `count`) and the edit/selection `selection` (its `position*` is the active
/// end, like upstream) drive the selection and clipboard values. The
/// overtyping capturer is only the explicit `overtypingCapturer` passed to
/// the resolver/factory: upstream passes one only from the suggestion accept
/// path
/// (`suggestController.ts:451` `overtypingCapturer: this._overtypingCapturer.value`
/// into `snippetController.insert`); manual `insertSnippet` and drop/paste
/// edits leave `ISnippetSessionInsertOptions.overtypingCapturer` undefined.
/// The editor widget therefore passes the controller-owned
/// [MonacoEditorController.snippetOvertypingCapturer] to the suggestion
/// accept resolver calls only. Other state this port does not own (a synchronous
/// clipboard snapshot, the IANA timezone name, the workspace root, the
/// document URI and a test clock/RNG) is injected through the controller
/// constructor or the resolver/factory parameters; when it is absent the
/// variable stays unresolved, so the optional host resolver or a default can
/// still supply it.
class SnippetContextVariableResolver
    implements SnippetVariableResolver, SnippetVariableOccurrenceResolver {
  SnippetContextVariableResolver(
    this.context, {
    DateTime? now,
    DateTime Function()? clock,
    math.Random? random,
    String? timezoneName,
    String? Function()? readClipboardText,
    SnippetOvertypingCapturer? overtypingCapturer,
  }) : _time = SnippetTimeVariableResolver(
         now ?? (clock ?? context.controller.clock ?? DateTime.now)(),
         timezoneName: timezoneName ?? context.controller.timezoneName,
       ),
       _random = random ?? context.controller.random ?? math.Random.secure(),
       _readClipboardText =
           readClipboardText ?? context.controller.readClipboardText,
       // ignore: prefer_initializing_formals
       _overtypingCapturer = overtypingCapturer;

  /// The context the session built for the edit or selection being resolved.
  final SnippetVariableContext context;

  /// `TimeBasedVariableResolver`: one instant for every `CURRENT_*` value of
  /// this resolver, like upstream's `_date = new Date()` captured at
  /// construction.
  final SnippetTimeVariableResolver _time;

  /// `RandomBasedVariableResolver`'s source. Upstream uses `Math.random()`
  /// for `RANDOM`/`RANDOM_HEX` and `crypto.randomUUID()` for `UUID`; the port
  /// draws all three from this injected source (secure by default).
  final math.Random _random;

  /// Synchronous `CLIPBOARD` snapshot (upstream `readClipboardText`, the
  /// already-awaited `clipboardText` of `ISnippetSessionInsertOptions`).
  /// [readClipboardText] on the constructor wins over the controller's own
  /// [MonacoEditorController.readClipboardText] seam; a callback that returns
  /// null/empty still shadows the seam, so the built-in `CLIPBOARD` resolver
  /// stays unresolved and only the default or a host resolver can fill it.
  final String? Function()? _readClipboardText;

  /// `SelectionBasedVariableResolver._overtypingCapturer`
  /// (`snippetVariables.ts:85,95-106`): the text a keyboard type just
  /// replaced, used as the `$SELECTION`/`$TM_SELECTED_TEXT` value when the
  /// current selection is empty. Only the suggestion accept path supplies it
  /// (upstream `suggestController.ts:451`); manual `insertSnippet` and
  /// drop/paste pass none, so an empty selection stays unresolved there. The
  /// capturer is read at resolve time, so the snapshot the suggestion session
  /// retained is observed.
  final SnippetOvertypingCapturer? _overtypingCapturer;

  @override
  String? resolve(String name) =>
      resolveOccurrence(SnippetVariableInfo(name: name));

  /// The selection resolver reads the variable occurrence's template position
  /// (`variable.snippet`) for the multiline `$SELECTION`/`$TM_SELECTED_TEXT`
  /// indentation adjustment (`snippetVariables.ts:107-137`); other variables
  /// do not depend on the occurrence.
  @override
  String? resolveOccurrence(SnippetVariableInfo variable) {
    final String name = variable.name;
    final SnippetVariableContext ctx = context;
    final Selection selection = ctx.selection;
    switch (name) {
      case 'SELECTION':
      case 'TM_SELECTED_TEXT':
        // Upstream `SelectionBasedVariableResolver` (`snippetVariables.ts:95-106`):
        // an empty selection is undefined unless the overtyping capturer saved
        // the text that the selection held right before the keyboard type that
        // emptied it. The snapshot is indexed by the caller-supplied selection
        // order (`ctx.index`), like upstream `getLastOvertypedInfo(idx)`.
        final String selected = ctx.model.getValueInRange(ctx.range);
        String? value = selected.isEmpty ? null : selected;
        bool isMultiline =
            selection.startLineNumber != selection.endLineNumber;
        if (value == null && _overtypingCapturer != null) {
          final SnippetOvertypedInfo? info = _overtypingCapturer
              .getLastOvertypedInfo(ctx.index);
          if (info != null) {
            value = info.value;
            isMultiline = info.multiline;
          }
        }
        if (value == null) return null;
        if (value.isNotEmpty && isMultiline) {
          // Upstream `snippetVariables.ts:107-137`: a multiline selection
          // value is already indented for its original position, so add the
          // template's extra indentation to lines after the first. Compare the
          // template text's leading whitespace before this variable occurrence
          // (`variable.snippet.walk(...)`) with the editor line's leading
          // whitespace up to the selection start, and append the unmatched
          // suffix to every newline that does not start the first line.
          final String line = ctx.model.getLineContent(
            selection.startLineNumber,
          );
          final String lineLeadingWhitespace = getLeadingWhitespace(
            line,
            0,
            selection.startColumn - 1,
          );
          final String varLeadingWhitespace =
              variable.templateLeadingWhitespace;
          final int whitespaceCommonLength = _snippetCommonPrefixLength(
            varLeadingWhitespace,
            lineLeadingWhitespace,
          );
          final String extra = whitespaceCommonLength >=
                  varLeadingWhitespace.length
              ? ''
              : varLeadingWhitespace.substring(whitespaceCommonLength);
          value = value.replaceAllMapped(
            RegExp(r'(\r\n|\r|\n)(.*)'),
            (Match match) => '${match[1]}$extra${match[2]}',
          );
        }
        return value;
      case 'TM_CURRENT_LINE':
        return ctx.model.getLineContent(selection.positionLineNumber);
      case 'TM_CURRENT_WORD':
        // Upstream `model.getWordAtPosition(selection.getPosition())`, using
        // the language's configured `wordPattern` when one is registered.
        final WordAtPosition? word = getWordAtPosition(
          ctx.model,
          selection.getPosition(),
          wordPattern: ctx.controller.languageConfiguration?.wordPattern,
          wordPatternFlags:
              ctx.controller.languageConfiguration?.wordPatternFlags ?? '',
        );
        return word?.word;
      case 'TM_LINE_INDEX':
        return '${selection.positionLineNumber - 1}';
      case 'TM_LINE_NUMBER':
        return '${selection.positionLineNumber}';
      case 'CURSOR_INDEX':
        return '${ctx.index}';
      case 'CURSOR_NUMBER':
        return '${ctx.index + 1}';
      case 'TM_FILENAME':
        // Upstream `path.basename(model.uri.fsPath)`; the controller's
        // `documentPath` is the URI fs path (or `documentName` without one).
        final String? path = ctx.controller.documentPath;
        if (path == null || path.isEmpty) {
          return ctx.controller.documentBaseName;
        }
        return _snippetBasename(path);
      case 'TM_FILENAME_BASE':
        // Upstream: `name.lastIndexOf('.')`; a leading dot (".git") or no dot
        // keeps the whole name.
        final String? path = ctx.controller.documentPath;
        final String base = (path == null || path.isEmpty)
            ? ctx.controller.documentBaseName
            : _snippetBasename(path);
        final int dot = base.lastIndexOf('.');
        return dot <= 0 ? base : base.substring(0, dot);
      case 'TM_DIRECTORY':
        // Upstream `ModelBasedVariableResolver`: `dirname(fsPath) === '.'`
        // yields an empty string; otherwise the fs path of the directory.
        final String? path = ctx.controller.documentPath;
        if (path == null || path.isEmpty) return null;
        final String directory = _snippetDirname(path);
        return directory == '.' ? '' : directory;
      case 'TM_DIRECTORY_BASE':
        final String? path = ctx.controller.documentPath;
        if (path == null || path.isEmpty) return null;
        final String directory = _snippetDirname(path);
        return directory == '.' ? '' : _snippetBasename(directory);
      case 'TM_FILEPATH':
        final String? path = ctx.controller.documentPath;
        return (path == null || path.isEmpty) ? null : path;
      case 'RELATIVE_FILEPATH':
        // Upstream `labelService.getUriLabel(uri, {relative: true,
        // noPrefix: true})`: relative to the workspace root when the file is
        // inside it, the full fs path otherwise (and with no workspace).
        final String? path = ctx.controller.documentPath;
        if (path == null || path.isEmpty) return null;
        return _snippetRelativeFilePath(path, ctx.controller.workspaceFolder);
      case 'LINE_COMMENT':
      case 'BLOCK_COMMENT_START':
      case 'BLOCK_COMMENT_END':
        // Upstream `CommentBasedVariableResolver` (`snippetVariables.ts:245-269`):
        // `const langId = model.getLanguageIdAtPosition(
        //      selection.selectionStartLineNumber, selection.selectionStartColumn)`
        // (the anchor, not the normalized start or the active end), then
        // `languageConfigurationService.getLanguageConfiguration(langId).comments`.
        // The port derives that language id from the token stream (embedded
        // tokenizer tokens map back to their language id, otherwise
        // `controller.languageId`) and reads the service directly, so a
        // configuration registered after the controller was built is seen. An
        // empty token is falsy upstream (`|| undefined`), so it stays
        // unresolved.
        final String commentsLanguageId = ctx.controller
            .getLanguageIdAtPosition(
              selection.selectionStartLineNumber,
              selection.selectionStartColumn,
            );
        final CommentRule? comments =
            ctx.controller.languageConfigurationService
                .getLanguageConfiguration(commentsLanguageId)
                .underlyingConfig
                .comments;
        if (comments == null) return null;
        final String? token = switch (name) {
          'LINE_COMMENT' => comments.lineComment,
          'BLOCK_COMMENT_START' => comments.blockComment?.start,
          'BLOCK_COMMENT_END' => comments.blockComment?.end,
          _ => null,
        };
        return (token == null || token.isEmpty) ? null : token;
      case 'WORKSPACE_NAME':
        // Upstream `_resolveWorkspaceName`: single-folder basename, or the
        // `.code-workspace` config basename without its extension (the host
        // passes it as [MonacoEditorController.workspaceName]).
        final String? name = ctx.controller.workspaceName;
        if (name != null) return name;
        final String? folder = ctx.controller.workspaceFolder;
        if (folder == null || folder.isEmpty) return null;
        return _snippetBasename(
          _snippetTrimTrailingSeparators(_snippetFsPathFromResource(folder)),
        );
      case 'WORKSPACE_FOLDER':
        // Upstream `_resoveWorkspacePath`: the single-folder fs path (drive
        // letter normalized), or the multi-root config's directory.
        final String? folder = ctx.controller.workspaceFolder;
        if (folder == null || folder.isEmpty) return null;
        return _snippetNormalizeDriveLetter(
          _snippetTrimTrailingSeparators(_snippetFsPathFromResource(folder)),
        );
      case 'CLIPBOARD':
        // Upstream `ClipboardBasedVariableResolver`. The snippet pipeline is
        // synchronous, so the host provides an already-read snapshot.
        final String? text = _readClipboardText?.call();
        if (text == null || text.isEmpty) return null;
        if (ctx.controller.cursorConfiguration.multiCursorPaste ==
            MonacoMultiCursorPaste.spread) {
          // `spread` assigned each cursor a line when the non-blank line
          // count equals the cursor/edit count.
          final List<String> lines = text
              .split(RegExp(r'\r\n|\n|\r'))
              .where((String line) => line.trim().isNotEmpty)
              .toList(growable: false);
          if (lines.length == ctx.count &&
              ctx.index >= 0 &&
              ctx.index < lines.length) {
            return lines[ctx.index];
          }
        }
        return text;
      case 'RANDOM':
        // Upstream `Math.random().toString().slice(-6)` / docs: six decimal
        // digits. Drawn digit-by-digit here so the result is always six
        // digits (the JS slice can return fewer or include "0."/"e-").
        final StringBuffer digits = StringBuffer();
        for (int i = 0; i < 6; i++) {
          digits.write(_random.nextInt(10));
        }
        return digits.toString();
      case 'RANDOM_HEX':
        // Upstream `Math.random().toString(16).slice(-6)`: six lowercase
        // hexadecimal digits (drawn nibble-by-nibble for the same reason).
        final StringBuffer hex = StringBuffer();
        for (int i = 0; i < 6; i++) {
          hex.write(_random.nextInt(16).toRadixString(16));
        }
        return hex.toString();
      case 'UUID':
        // Upstream fallback `generateUuid()` (`base/common/uuid.ts:40-76`):
        // 16 random bytes, version 4 in byte 6, RFC 4122 variant in byte 8,
        // lowercase 8-4-4-4-12.
        final List<int> bytes = List<int>.generate(
          16,
          (_) => _random.nextInt(256),
        );
        bytes[6] = (bytes[6] & 0x0f) | 0x40;
        bytes[8] = (bytes[8] & 0x3f) | 0x80;
        String hex(int start, int length) {
          final StringBuffer buffer = StringBuffer();
          for (int i = start; i < start + length; i++) {
            buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
          }
          return buffer.toString();
        }

        return '${hex(0, 4)}-${hex(4, 2)}-${hex(6, 2)}-${hex(8, 2)}-${hex(10, 6)}';
    }
    // `TimeBasedVariableResolver` (`snippetVariables.ts:270-327`): all
    // `CURRENT_*` names, including `CURRENT_TIMEZONE_OFFSET` and the
    // host-supplied `CURRENT_TIMEZONE_NAME`.
    return _time.resolve(name);
  }
}

/// The per-context resolver wrapper the real insertion paths use: the built-in
/// [SnippetContextVariableResolver] first, then the optional host [hostResolver]
/// as a fallback for variables the built-ins do not derive.
///
/// This follows wave124's `_variableResolverFor` precedence: explicit
/// `variables` map entries win over every resolver, the factory's
/// (built-in) resolver is consulted before a shared host resolver. A host that
/// must override a built-in value passes it in the `variables` map; the host
/// resolver still fills a built-in the controller cannot derive (for example
/// `CLIPBOARD` without a synchronous snapshot, or `CURRENT_TIMEZONE_NAME`
/// without a host IANA zone). For `CLIPBOARD` the precedence is: [variables]
/// entry > the `readClipboardText` override passed here (a pre-read async
/// snapshot; null/empty shadows the seam) > the controller's synchronous
/// [MonacoEditorController.readClipboardText] seam > [hostResolver].
///
/// [overtypingCapturer] is the `SelectionBasedVariableResolver._overtypingCapturer`
/// argument upstream passes into a selection/edit composite. Upstream supplies
/// it only from the suggestion accept path (`suggestController.ts:451`); the
/// widget passes `controller.snippetOvertypingCapturer` there explicitly.
/// Manual `insertSnippet` and drop/paste resolvers omit it, so their empty
/// `$SELECTION` stays unresolved like upstream (`overtypingCapturer: undefined`).
SnippetVariableResolver snippetVariableResolverForContext(
  SnippetVariableContext context, {
  SnippetVariableResolver? hostResolver,
  DateTime? now,
  DateTime Function()? clock,
  math.Random? random,
  String? timezoneName,
  String? Function()? readClipboardText,
  SnippetOvertypingCapturer? overtypingCapturer,
}) {
  final SnippetVariableResolver builtIn = SnippetContextVariableResolver(
    context,
    now: now,
    clock: clock,
    random: random,
    timezoneName: timezoneName,
    readClipboardText: readClipboardText,
    overtypingCapturer: overtypingCapturer,
  );
  if (hostResolver == null) return builtIn;
  return CompositeSnippetVariableResolver(<SnippetVariableResolver>[
    builtIn,
    hostResolver,
  ]);
}

/// The [SnippetVariableResolverFactory] used by the editor's insertion paths
/// (snippet completion accept, drop/paste combined edits and
/// `MonacoEditorController.insertSnippet`): builds
/// [snippetVariableResolverForContext] for every edit / selection context the
/// session passes, with all built-ins of [SnippetContextVariableResolver].
///
/// [clock] / [random] / [timezoneName] / [readClipboardText] override the
/// controller-level host inputs for this factory. Like upstream
/// `createEditsAndSnippetsFromEdits` sharing one `TimeBasedVariableResolver`
/// across the edits of a batch (`snippetSession.ts:602`), the clock is read
/// once, on the first context, so every edit/selection of the factory sees
/// the same `CURRENT_*` instant. A non-null [readClipboardText] is the
/// already-awaited `$CLIPBOARD` snapshot for the whole batch (upstream
/// `readClipboardText` passed into every `ClipboardBasedVariableResolver`);
/// returning null/empty shadows the controller seam so the variable stays
/// unresolved by built-ins.
///
/// [overtypingCapturer], when given, is the capturer every per-edit /
/// per-selection resolver of this batch receives (upstream passes one
/// `overtypingCapturer` in `ISnippetSessionInsertOptions` to every
/// `SelectionBasedVariableResolver`). Only the suggestion accept path passes
/// it (upstream `suggestController.ts:451`); manual `insertSnippet` and
/// drop/paste omit it so their resolvers get no overtyping fallback.
SnippetVariableResolverFactory snippetVariableResolverFactory({
  SnippetVariableResolver? hostResolver,
  DateTime Function()? clock,
  math.Random? random,
  String? timezoneName,
  String? Function()? readClipboardText,
  SnippetOvertypingCapturer? overtypingCapturer,
}) {
  DateTime? capturedNow;
  math.Random? capturedRandom;
  return (SnippetVariableContext context) {
    final DateTime now = capturedNow ??=
        (clock ?? context.controller.clock ?? DateTime.now)();
    // Upstream's `RandomBasedVariableResolver` draws from one process-wide
    // `Math.random()`/`crypto` stream; one source per factory keeps a batch's
    // edit/selection contexts drawing distinct values from the same stream.
    math.Random? rng = random;
    rng ??= capturedRandom ??=
        context.controller.random ?? math.Random.secure();
    return snippetVariableResolverForContext(
      context,
      hostResolver: hostResolver,
      now: now,
      random: rng,
      timezoneName: timezoneName,
      readClipboardText: readClipboardText,
      overtypingCapturer: overtypingCapturer,
    );
  };
}

// ---------------------------------------------------------------------------
// Snippet variable path helpers (upstream `ModelBasedVariableResolver` uses
// `base/common/path` on `model.uri.fsPath`; the port has no `dart:io` path
// dependency in the controller and accepts either separator).
// ---------------------------------------------------------------------------

final RegExp _snippetDrivePathPattern = RegExp(r'^[A-Za-z]:[\\/]');
final RegExp _snippetUriSchemePattern = RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*$');

bool _snippetIsSeparator(int codeUnit) =>
    codeUnit == 0x2F || codeUnit == 0x5C; // '/' or '\'

/// The fs path of a resource URI, or the plain path itself, like upstream
/// `uri.fsPath` (`uriToFsPath`, `base/common/uri.ts:636-661`). Non-file
/// schemes use their decoded path component (`mem:fff.ts` -> `fff.ts`,
/// `http://host/a/b` -> `/a/b`); a `file://host/share` authority becomes a
/// UNC path; `/c:/...` loses its leading slash and drive casing like upstream
/// (`c:/...`).
String _snippetFsPathFromResource(String resource) {
  if (_snippetDrivePathPattern.hasMatch(resource)) return resource;
  final int colon = resource.indexOf(':');
  // A single-letter scheme is a Windows drive (`c:relative`), not a URI.
  if (colon > 1 && resource.length > colon + 1) {
    final String scheme = resource.substring(0, colon);
    if (_snippetUriSchemePattern.hasMatch(scheme)) {
      final Uri? uri = Uri.tryParse(resource);
      if (uri != null && uri.hasScheme) {
        String path = uri.path;
        try {
          path = Uri.decodeComponent(path);
        } on FormatException {
          // Malformed percent-encoding: keep the raw path like upstream's
          // `decodeURIComponentGraceful`.
        } on ArgumentError {
          // Same fallback for an argument-level decode rejection.
        }
        if (uri.scheme == 'file' &&
            uri.host.isNotEmpty &&
            path.length > 1) {
          return '//${uri.host}$path';
        }
        if (path.length >= 3 &&
            path.codeUnitAt(0) == 0x2F &&
            path.codeUnitAt(2) == 0x3A &&
            ((path.codeUnitAt(1) >= 0x41 && path.codeUnitAt(1) <= 0x5A) ||
                (path.codeUnitAt(1) >= 0x61 && path.codeUnitAt(1) <= 0x7A))) {
          // `file:///C:/far/boo` -> `c:/far/boo` (upstream lowercases the
          // drive letter unless `keepDriveLetterCasing`).
          return path[1].toLowerCase() + path.substring(2);
        }
        return path;
      }
    }
  }
  return resource;
}

String _snippetTrimTrailingSeparators(String path) {
  int end = path.length;
  while (end > 1 && _snippetIsSeparator(path.codeUnitAt(end - 1))) {
    // Keep a drive root such as `C:\`.
    if (end == 3 && path.codeUnitAt(1) == 0x3A) break;
    end--;
  }
  return path.substring(0, end);
}

/// Upstream `commonPrefixLength` (`base/common/strings.ts:469-478`), used by
/// `SelectionBasedVariableResolver`'s multiline indentation adjustment
/// (`snippetVariables.ts:132`).
int _snippetCommonPrefixLength(String a, String b) {
  final int len = a.length < b.length ? a.length : b.length;
  int i = 0;
  while (i < len && a.codeUnitAt(i) == b.codeUnitAt(i)) {
    i++;
  }
  return i;
}

/// Upstream `path.basename` for either separator: `a/b/` -> `b`, `/` -> ``,
/// `.git` -> `.git`.
String _snippetBasename(String path) {
  final String trimmed = _snippetTrimTrailingSeparators(path);
  if (trimmed.isEmpty || trimmed == '/' || trimmed == '\\') return '';
  int start = trimmed.length - 1;
  while (start >= 0 && !_snippetIsSeparator(trimmed.codeUnitAt(start))) {
    start--;
  }
  return trimmed.substring(start + 1);
}

/// Upstream `path.dirname` for either separator: `a/b` -> `a`, `a` -> `.`,
/// `/a` -> `/`, `C:/a` -> `C:/`.
String _snippetDirname(String path) {
  final String trimmed = _snippetTrimTrailingSeparators(path);
  if (trimmed.isEmpty) return '.';
  if (trimmed == '/' || trimmed == '\\') return trimmed;
  // Windows drive root such as `C:/` or `C:\`.
  if (trimmed.length == 3 &&
      trimmed.codeUnitAt(1) == 0x3A &&
      _snippetIsSeparator(trimmed.codeUnitAt(2))) {
    return trimmed;
  }
  int separator = -1;
  for (int i = trimmed.length - 2; i >= 0; i--) {
    if (_snippetIsSeparator(trimmed.codeUnitAt(i))) {
      separator = i;
      break;
    }
  }
  if (separator < 0) return '.';
  if (separator == 0) return trimmed.substring(0, 1);
  // Windows drive root: `C:/a` -> `C:/`, `C:\a` -> `C:\`.
  if (separator == 2 &&
      trimmed.codeUnitAt(1) == 0x3A &&
      _snippetIsSeparator(trimmed.codeUnitAt(2))) {
    return trimmed.substring(0, 3);
  }
  return _snippetTrimTrailingSeparators(trimmed.substring(0, separator));
}

bool _snippetIsAbsolutePath(String path) =>
    path.startsWith('/') ||
    path.startsWith('\\') ||
    _snippetDrivePathPattern.hasMatch(path);

/// Upstream `labelService.getUriLabel(uri, {relative: true, noPrefix: true})`:
/// relative to [workspaceFolder] when the file lies inside it, the full path
/// otherwise; no workspace keeps the full path. A workspace-relative
/// `documentName` (the port's URI-less fallback, e.g. `lib/main.dart`) is
/// treated as already relative.
String _snippetRelativeFilePath(String filePath, String? workspaceFolder) {
  if (workspaceFolder == null || workspaceFolder.isEmpty) return filePath;
  final String root = _snippetTrimTrailingSeparators(
    _snippetFsPathFromResource(workspaceFolder),
  );
  final String file = _snippetTrimTrailingSeparators(filePath);
  if (!_snippetIsAbsolutePath(file)) {
    return file.startsWith('./') ? file.substring(2) : file;
  }
  final String rootPosix = root.replaceAll('\\', '/');
  final String filePosix = file.replaceAll('\\', '/');
  // `extUriIgnorePathCase` on Windows: drive-letter paths compare without
  // case.
  final bool caseInsensitive = RegExp(r'^[A-Za-z]:').hasMatch(rootPosix);
  final String rootCompare = caseInsensitive
      ? rootPosix.toLowerCase()
      : rootPosix;
  final String fileCompare = caseInsensitive
      ? filePosix.toLowerCase()
      : filePosix;
  if (fileCompare == rootCompare) return '';
  final String prefix = rootCompare == '/' ? '/' : '$rootCompare/';
  if (!fileCompare.startsWith(prefix)) return filePath;
  final String relative = filePosix.substring(prefix.length);
  final bool usesBackslash = root.contains('\\') && !root.contains('/');
  return usesBackslash ? relative.replaceAll('/', '\\') : relative;
}

String _snippetNormalizeDriveLetter(String path) {
  if (path.length >= 2 &&
      path.codeUnitAt(1) == 0x3A &&
      ((path.codeUnitAt(0) >= 0x41 && path.codeUnitAt(0) <= 0x5A) ||
          (path.codeUnitAt(0) >= 0x61 && path.codeUnitAt(0) <= 0x7A))) {
    return path[0].toUpperCase() + path.substring(1);
  }
  return path;
}

/// Public editor controller. Obtain one with the factory constructor.
/// 1:1: `EditOperationType` (`cursorCommon.ts:34-41`) — "an operation type
/// that will be recorded for undo/redo purposes. The goal is to introduce an
/// undo stop when the controller switches between different operation types."
///
/// The port records it in `_prevEditOperationType`
/// (`cursor.ts:41,57,255,386`) and reads it where upstream reads
/// `prevEditOperationType`: the typing dispatch's
/// `shouldPushStackElementBetween` (`cursorTypeEditOperations.ts:1022-1034`)
/// and `deleteLeft`/`deleteRight`'s `prev !== DeletingLeft`/
/// `DeletingRight` (`cursorDeleteOperations.ts:172`, `:207`).
enum EditOperationType {
  /// `EditOperationType.Other` (`cursorCommon.ts:35`) — also the field's
  /// constructor value (`cursor.ts:57`) and its reset on an external content
  /// change (`cursor.ts:255`).
  other,

  /// `EditOperationType.DeletingLeft` (`cursorCommon.ts:37`) — set by the
  /// `deleteLeft` command after its batch (`coreCommands.ts:2068`).
  deletingLeft,

  /// `EditOperationType.DeletingRight` (`cursorCommon.ts:38`) — set by the
  /// `deleteRight` command after its batch (`coreCommands.ts:2092`).
  deletingRight,

  /// `EditOperationType.TypingOther` (`cursorCommon.ts:39`) — the type of
  /// every interceptor result except the space rules below
  /// (`cursorTypeEditOperations.ts:98,132,145,175,187,198,581,808`).
  typingOther,

  /// `EditOperationType.TypingFirstSpace` (`cursorCommon.ts:40`) — the first
  /// space of a run (`getTypingOperation`, `cursorTypeEditOperations.ts:
  /// 1015-1020`).
  typingFirstSpace,

  /// `EditOperationType.TypingConsecutiveSpace` (`cursorCommon.ts:41`) — a
  /// space after another space (`getTypingOperation`, same lines).
  typingConsecutiveSpace,
}

abstract interface class MonacoEditorController {
  factory MonacoEditorController({
    String? text,
    String languageId = 'plaintext',
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    LanguageConfigurationService? languageConfigurationService,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
    DocumentHighlightService? documentHighlightService,
    LinkedEditingRangeService? linkedEditingRangeService,
    RenameService? renameService,
    SelectionRangeService? selectionRangeService,
    String? documentName,
    String? documentUri,
    String? workspaceFolder,
    String? workspaceName,
    String? timezoneName,
    DateTime Function()? clock,
    math.Random? random,
    String? Function()? readClipboardText,
    MarkerService? markerService,
    MarkerSortOrder markerNavigationOrder = MarkerSortOrder.severity,
    Iterable<Object> Function()? markerModelsProvider,
    void Function(Object model, MarkerData marker)? onOpenMarkerDocument,
    MarkerEditorOpener? onOpenMarkerEditor,
    UnusualLineTerminatorsConfirmationService?
    unusualLineTerminatorsConfirmationService,
    void Function(UnusualLineTerminatorsPrompt prompt)?
    onUnusualLineTerminatorsPrompt,
  }) {
    if (languageConfigurationService != null &&
        languageConfigurations != null &&
        !identical(languageConfigurationService.registry,
            languageConfigurations)) {
      throw ArgumentError.value(
        languageConfigurations,
        'languageConfigurations',
        'must be the registry wrapped by languageConfigurationService',
      );
    }
    return _MonacoEditorController(
      text: text,
      languageId: languageId,
      options: options ?? MonacoEditorOptions.defaults,
      model: model,
      clipboard: clipboard,
      languageConfigurations: languageConfigurations,
      languageConfigurationService: languageConfigurationService,
      formattingService: formattingService,
      rangeFormattingService: rangeFormattingService,
      documentHighlightService: documentHighlightService,
      linkedEditingRangeService: linkedEditingRangeService,
      renameService: renameService,
      selectionRangeService: selectionRangeService,
      documentName: documentName,
      documentUri: documentUri,
      workspaceFolder: workspaceFolder,
      workspaceName: workspaceName,
      timezoneName: timezoneName,
      clock: clock,
      random: random,
      readClipboardText: readClipboardText,
      markerService: markerService,
      markerNavigationOrder: markerNavigationOrder,
      markerModelsProvider: markerModelsProvider,
      onOpenMarkerDocument: onOpenMarkerDocument,
      onOpenMarkerEditor: onOpenMarkerEditor,
      unusualLineTerminatorsConfirmationService:
          unusualLineTerminatorsConfirmationService,
      onUnusualLineTerminatorsPrompt: onUnusualLineTerminatorsPrompt,
    );
  }

  /// The document being edited. Externally supplied models stay caller-owned.
  Document get model;

  /// Switches the edited document (upstream `ICodeEditor.setModel`).
  ///
  /// The new [model] is caller-owned and is not disposed by the controller.
  /// Like upstream `onDidChangeModel`, switching:
  ///   * resets the cursor to 1:1 on the new model and clears cursor history;
  ///   * removes the selection anchor and ends word-highlight / linked-editing
  ///     sessions (their decorations belonged to the old model);
  ///   * hides model-bound overlays (inspect tokens, inline message) and
  ///     resets the in-place-replace highlight;
  ///   * re-subscribes the content listener and emits a change with
  ///     [MonacoEditorChange.model] (plus content/selection/decorations).
  ///
  /// Pass [languageId] to also switch the language; otherwise the current
  /// language id is kept. A controller created with an internal document
  /// disposes that old document only if the controller created it itself.
  void setModel(Document model, {String? languageId});

  /// Upstream `aria.alert` for controller-owned accessibility announcements
  /// (`contrib/anchorSelect` announces "Anchor set at {line}:{column}"). The
  /// hosting view forwards these to `SemanticsService.announce`; headless
  /// callers can listen directly.
  void addAnnouncementListener(void Function(String message) listener);

  /// Delivers [message] to the announcement listeners (upstream `aria.status`,
  /// the editor's live region, as the view-side seam the widget forwards to).
  void announceStatus(String message);
  void removeAnnouncementListener(void Function(String message) listener);

  /// Full text. Setting it applies the smallest common-prefix/suffix edit,
  /// closes the undo group, and preserves/clamps the current selections.
  String get value;
  set value(String value);

  String get languageId;
  set languageId(String value);

  /// Basename of the document (for example `main.dart`), or `Untitled`.
  /// Mirrors upstream `basename(model.uri)` used by the marker navigation
  /// widget title.
  String get documentBaseName;

  /// The document's URI when the host supplied one (for example
  /// `file:///work/lib/main.dart`); otherwise null and the controller's
  /// `documentName` stands in for `model.uri`. Built-in snippet variables
  /// derive their path values from [documentPath], which reads this URI's fs
  /// path first (upstream `model.uri.fsPath`).
  String? get documentUri;

  /// The document's file-system path, like upstream `model.uri.fsPath`: the
  /// fs path of [documentUri] when one is set, else the host-supplied
  /// `documentName`, else null. `file:///work/lib/main.dart` becomes
  /// `/work/lib/main.dart`; non-file schemes use their path component, like
  /// upstream `URI.fsPath` (`mem:fff.ts` -> `fff.ts`).
  String? get documentPath;

  /// The registry scoring candidate for [model] — the port's counterpart of
  /// the `MatchCandidate` that upstream's `LanguageFeatureRegistry
  /// ._updateScores` builds from the model (`languageFeatureRegistry.ts:
  /// 171-179`: `new MatchCandidate(model.uri, model.getLanguageId(), …)`,
  /// scored with `shouldSynchronizeModel(model)`, `model.ts:1629-1633`).
  ///
  /// The port's `Document` has no URI of its own, so [documentUri] is the
  /// honest stand-in for `model.uri` (null when the host supplied none, which
  /// zeroes every `scheme` / `pattern` / `globPattern` selector score — see
  /// [LanguageSelector.score]); the model's buffer length drives
  /// `isSynchronized` together with the model's `isForSimpleWidget`
  /// (`model.ts:1629-1633`), and the candidate language is the *model's*
  /// language id (upstream never scores against `getLanguageIdAtPosition`).
  LanguageFeatureCandidate get languageFeatureCandidate;

  /// The single-folder workspace root (a file-system path or a `file://` URI)
  /// for the built-in snippet variables `WORKSPACE_NAME`, `WORKSPACE_FOLDER`
  /// and `RELATIVE_FILEPATH`, like upstream `IWorkspaceContextService`'s
  /// first folder. Null means an empty workspace: the two `WORKSPACE_*`
  /// variables stay unresolved and `RELATIVE_FILEPATH` is the full document
  /// path.
  String? get workspaceFolder;

  /// Overrides the workspace name derived from [workspaceFolder]'s basename,
  /// for a multi-root `.code-workspace`: pass the config file's basename
  /// without the `.code-workspace` extension, like upstream
  /// `_resolveWorkspaceName`.
  String? get workspaceName;

  /// The host's IANA timezone name (for example `Asia/Shanghai`) for the
  /// snippet variable `CURRENT_TIMEZONE_NAME`. Dart has no IANA timezone
  /// lookup, so without it the variable stays unresolved and a host resolver
  /// or explicit `variables` entry can still supply it; upstream reads
  /// `Intl.DateTimeFormat().resolvedOptions().timeZone`.
  String? get timezoneName;

  /// The clock the built-in snippet variable resolver reads once to produce
  /// every `CURRENT_*` value (`DateTime.now` when null). Injectable for
  /// deterministic tests and hosts with their own clock.
  DateTime Function()? get clock;

  /// The random source for the built-in snippet variables `RANDOM`,
  /// `RANDOM_HEX` and `UUID` (`math.Random.secure()` when null). Injectable
  /// for deterministic tests.
  math.Random? get random;

  /// A synchronous clipboard snapshot for the built-in snippet variable
  /// `CLIPBOARD`.
  ///
  /// Upstream captures `clipboardText` through an `await
  /// clipboardService.readText()` before a snippet session resolves variables.
  /// The port's snippet session itself is synchronous, so the asynchronous
  /// paths (`insertSnippetAsync` / the `editor.action.insertSnippet` command,
  /// snippet completion accept, drop/paste edits) await
  /// [MonacoClipboard.readText] when `SnippetParser.guessNeedsClipboard` says
  /// the template needs `$CLIPBOARD`, and pass that snapshot as a per-call
  /// `readClipboardText` override. This controller-level callback covers
  /// callers of the synchronous `insertSnippet` / `SnippetSession` paths and
  /// runs when no per-call snapshot override was supplied (precedence:
  /// per-call snapshot > this seam > host resolver). Without any snapshot
  /// `CLIPBOARD` stays unresolved and `${CLIPBOARD:fallback}`, a host resolver
  /// or an explicit `variables` entry can still supply it.
  String? Function()? get readClipboardText;

  /// The host-injected clipboard service ([MonacoClipboard]) passed to the
  /// controller, or null when the controller owns the default handling.
  /// Snippet callers await [MonacoClipboard.readText] before a synchronous
  /// insertion when the template references `$CLIPBOARD` (upstream
  /// `IClipboardService` injection; `MainThreadTextEditor.insertSnippet`,
  /// `SuggestModel._onNewModel`).
  MonacoClipboard? get clipboard;

  /// Effective language configuration for [languageId], if any (M3).
  LanguageConfiguration? get languageConfiguration;

  /// Cached cursor-level configuration: the resolved language configuration
  /// and the cursor-relevant editor/model options (`cursorCommon.ts:51-248`,
  /// `viewModelImpl.ts:88`: upstream `viewModel.cursorConfig`).
  ///
  /// The instance is created on first access (so controller construction does
  /// not resolve a language configuration) and its snapshot is rebuilt (never
  /// re-read per field) when:
  ///   * the language configuration service reports an event affecting
  ///     [languageId] (a global null/empty event invalidates every language,
  ///     `e.affects(languageId)`; bracket overrides included),
  ///   * [languageId] switches to another language,
  ///   * [options] changes any cursor-relevant option, or
  ///   * the effective [tabSize] / [insertSpaces] change (option or detected
  ///     indentation updates, indentation conversion, [setModel]).
  ///
  /// The controller disposes the instance when it is disposed. Its service
  /// subscription dispatches the refresh before notifying
  /// [addLanguageConfigurationChangeListener] consumers.
  CursorConfiguration get cursorConfiguration;

  /// 1:1: `ICodeEditor.getConfiguredWordAtPosition(position)`
  /// (`codeEditorWidget.ts:465-470`): the `WordOperations.getWordAtPosition`
  /// body driven by the `wordSeparators` and `wordSegmenterLocales` options —
  /// word-navigation semantics, unlike the language-`wordPattern` model-level
  /// [getWordAtPosition] of `language/document_highlight.dart`.
  WordAtPosition? getConfiguredWordAtPosition(Position position);

  /// 1:1: `ICodeEditor.getStatusbarColumn(position)`
  /// (`codeEditorWidget.ts:655-661`): validate the position like
  /// `model.validatePosition` (`:657`), then report
  /// `CursorColumns.toStatusbarColumn(lineContent, column, tabSize)`
  /// (`:660`) — the "Col" value the status bar shows.
  int statusbarColumnOf(Position position);

  /// The service-wide language-configuration layer behind
  /// [languageConfiguration] and [languageConfigurationRegistry].
  ///
  /// Upstream injects `ILanguageConfigurationService` into the `TextModel`,
  /// the view model and the language-configuration contributions
  /// (`viewModelImpl.ts:76,88,528-536`, `textModel.ts:408-411`,
  /// `cursorCommon.ts:114,157-217`, `sectionHeaders.ts:55-63`). Its
  /// `onDidChange` event carries a null language id for global changes
  /// (`editor.language.brackets` overrides, `languageConfigurationRegistry.ts:
  /// 80-106`) and callers filter with `e.affects(languageId)` rather than an
  /// exact equality check; the resolved configuration is cached per language
  /// and invalidated by the service on registry/override changes.
  ///
  /// Pass one to the constructor to share a single cache and event stream
  /// between editors; otherwise the controller creates (and disposes) one
  /// wrapping [languageConfigurationRegistry].
  LanguageConfigurationService get languageConfigurationService;

  /// The language-configuration registry behind [languageConfiguration].
  ///
  /// Upstream exposes `ILanguageConfigurationService` to the model and its
  /// contributions (`viewModelImpl.ts:528-533`, `folding.ts:250`,
  /// `bracketMatching.ts:159`, `sectionHeaders.ts:55-63`). The port's
  /// controller owns the registry (wrapped by [languageConfigurationService]);
  /// the host can register or dispose a configuration while an editor is
  /// mounted, and the model's tokenization part (adopted by [attachViewModel],
  /// upstream `textModel.ts:408-411`) and the mounted view (tracked by
  /// [addLanguageConfigurationChangeListener]) react without a rebuild.
  LanguageConfigurationRegistry get languageConfigurationRegistry;

  /// Registers a listener for changes of the configuration of the current
  /// [languageId] in [languageConfigurationRegistry].
  ///
  /// Mirrors upstream `ITextModel.onDidChangeLanguageConfiguration`
  /// (`common/model.ts:1365`, forwarded from
  /// `common/model/tokens/tokenizationTextModelPart.ts:127-131`) and
  /// `ICodeEditor.onDidChangeModelLanguageConfiguration`, which the
  /// `viewModelImpl`, folding, bracket-matching and section-header
  /// contributions subscribe to. The controller filters the service event by
  /// the language it affects (`e.affects(languageId)`), so a change to another
  /// language never reaches a listener while a global event (null/empty
  /// language id) reaches every listener.
  void addLanguageConfigurationChangeListener(void Function() listener);

  /// Removes a listener added with [addLanguageConfigurationChangeListener].
  void removeLanguageConfigurationChangeListener(void Function() listener);

  /// Tokenization registry used by token-aware commands.
  ///
  /// Upstream `editor.action.reindentlines` reads
  /// `ITextModel.tokenization` to strip brackets inside string/regex/comment
  /// tokens and to leave lines that start inside a string untouched
  /// (issue #209859). A headless controller has no tokenizer, so this is
  /// optional; without it every character is treated as `Other`, which is
  /// upstream's `nullTokenize` fallback. Views that own a
  /// `LanguageTokenizationRegistry` attach it here.
  ///
  /// The registry is also where `InspectTokensController` listens for
  /// `TokenizationRegistry.onDidChange` (`inspectTokens.ts:49`): a support
  /// registration/unregistration closes an open token inspector
  /// (`hideInspectTokens`).
  LanguageTokenizationRegistry? get tokenizationRegistry;
  set tokenizationRegistry(LanguageTokenizationRegistry? value);

  /// The language id the model reports at ([lineNumber], [column]) — a port of
  /// upstream `ITextModel.getLanguageIdAtPosition`
  /// (`common/model/textModel.ts:2104-2106` →
  /// `tokens/tokenizationTextModelPart.ts:362-366`).
  ///
  /// Upstream reads the language slot of the token metadata covering the
  /// position: an embedded-language token yields the embedded language id,
  /// otherwise the model's language id. The port's [Document] carries one
  /// language and its token stream records the tokenizer's postfix rather
  /// than an encoded language id, so the token covering the position is
  /// tokenized (from the bound model's token store when a view is attached,
  /// else from [tokenizationRegistry]) and a token whose postfix differs from
  /// the current language support's postfix maps back to the registered
  /// language id that owns that postfix (for example HTML `<style>` tokens
  /// with postfix `css` → `css`, `<script>` tokens with postfix `js` →
  /// `javascript`). A position on an unscoped/text token, an unregistered
  /// language, no registry, or a tokenizer failure falls back to
  /// [languageId]. Out-of-range coordinates are clamped to the document.
  ///
  /// This is the per-position language lookup upstream's
  /// `CommentBasedVariableResolver` uses for `$LINE_COMMENT`,
  /// `$BLOCK_COMMENT_START` and `$BLOCK_COMMENT_END`
  /// (`snippetVariables.ts:250-254`).
  String getLanguageIdAtPosition(int lineNumber, int column);

  /// The view-owned `FindController` (`CommonFindController.get(editor)`
  /// upstream), or null before the view creates it. Hosts drive find
  /// programmatically through it, like upstream's `editor.getAction(...)`.
  FindController? get findController;
  set findController(FindController? value);

  MonacoEditorOptions get options;
  set options(MonacoEditorOptions value);

  bool get readOnly;

  // --- Inline message / read-only message (`contrib/message`,
  // `contrib/readOnlyMessage`) -------------------------------------------

  /// Inline message state rendered by the editor view. Upstream:
  /// `MessageController` driven by `ReadOnlyMessageController`.
  MonacoMessageController get messageController;

  /// `ICodeEditor.onDidAttemptReadOnlyEdit`: fires when an editing action or
  /// text input is attempted on a read-only model.
  void addAttemptReadOnlyEditListener(void Function() listener);
  void removeAttemptReadOnlyEditListener(void Function() listener);

  /// Upstream `CursorStateChangedEvent.reachedMaxCursorCount`
  /// (`viewModelEventDispatcher.ts:397-406`): reports once per cursor-set
  /// replacement that `multiCursorLimit` cut (`cursor.ts:122-128`), carrying
  /// the limit in effect — the value upstream's warning message prints
  /// ("The number of cursors has been limited to {0} …",
  /// `codeEditorWidget.ts:1813-1837`, whose prompt offers *Find and
  /// Replace* / *Increase Multi Cursor Limit*; oracle
  /// `codeEditorWidget.test.ts:113-141`).
  ///
  /// Delivery mirrors upstream's gate: the flag only rides a
  /// `CursorStateChangedEvent`, and `_emitStateChangedIfNecessary`
  /// (`cursor.ts:411-433`) emits that event when — and only when — the
  /// state changed, so a truncation that leaves the cursor set identical is
  /// silent.
  ///
  /// The port has no notification service, so the warning toast itself
  /// (message, docs link, actions) is out of scope: this listener is the
  /// port's equivalent seam — a host renders or ignores the warning from
  /// here.
  void addReachedMaxCursorCountListener(
    void Function(int multiCursorLimit) listener,
  );
  void removeReachedMaxCursorCountListener(
    void Function(int multiCursorLimit) listener,
  );

  /// `ICodeEditor.onDidPaste` (`editorBrowser.ts:731` →
  /// `codeEditorWidget.ts:149-150`) — fires once per paste with the pasted
  /// range (`codeEditorWidget.ts:1207-1218`), including block/column-
  /// selection pastes; never for plain typing.
  void addDidPasteListener(void Function(MonacoPasteEvent event) listener);
  void removeDidPasteListener(void Function(MonacoPasteEvent event) listener);

  /// Reports a read-only edit attempt coming from the view's input layer.
  /// No-op on a writable model. Exposed so a view can report printable key
  /// presses, which never reach [applyTextInput] on a read-only editor (the
  /// text input connection is closed).
  void reportReadOnlyEditAttempt();

  /// Effective indentation width (detected from the document when
  /// `detectIndentation` is enabled).
  int get tabSize;

  /// Effective `insertSpaces` (detected when `detectIndentation` is enabled).
  bool get insertSpaces;

  /// Theme/font/colour context for
  /// `editor.action.clipboardCopyWithSyntaxHighlightingAction`
  /// (`contrib/clipboard/browser/clipboard.ts`).
  ///
  /// Upstream `getRichTextToCopy` (`viewModelImpl.ts`) reads the model
  /// tokenization, the theme's token colour map and `EditorOption.fontInfo`; the
  /// pure-Dart controller owns none of them, so the hosting view installs this
  /// object. A headless controller (or a view without a highlighter) leaves it
  /// null, and the command degrades to a plain-text copy — the same outcome as
  /// upstream's `getRichTextToCopy` returning null when it has no colour map.
  MonacoRichTextCopyStyle? get richTextCopyStyle;
  set richTextCopyStyle(MonacoRichTextCopyStyle? value);

  /// Host seam for `IClipboardService.readFindText` / `writeFindText`
  /// (`findController.ts:441-459` `getGlobalBufferTerm` /
  /// `setGlobalBufferTerm`): the process-wide "find clipboard" text shared by
  /// every editor whose `editor.find.globalFindClipboard` is on. Both callbacks
  /// default to null — the host wires them; a null reader yields `''` and a
  /// null writer is a no-op. They are also used as the cross-editor shared
  /// buffer when no host is attached (a static default in
  /// [MonacoFindTextClipboard]).
  String Function()? readFindText;
  void Function(String text)? writeFindText;

  /// The `text/html` flavour produced by the most recent clipboard write
  /// (`editor.action.clipboardCopyAction` with
  /// `editor.copyWithSyntaxHighlighting`, and
  /// `editor.action.clipboardCopyWithSyntaxHighlightingAction`), or null when
  /// the last write carried plain text only.
  ///
  /// Hosts whose platform clipboard cannot take `text/html` (Flutter's
  /// `Clipboard.setData`) can read this value and forward it themselves; an
  /// injected [MonacoHtmlClipboard] receives it directly through
  /// `writeHtml`.
  String? get lastCopiedHtml;

  /// Primary cursor (the first selection).
  Selection get primarySelection;

  /// All cursors, primary first.
  List<Selection> get selections;
  void setSelections(List<Selection> selections);

  /// `viewModel.setCursorColumnSelectData` (`viewModelImpl.ts:1174-1176` →
  /// `cursor.ts:141-143`) — stores the rectangle identity a column-select
  /// command or the mouse column-select drag just produced. Copy/cut read it
  /// back as `isBlock` (`clipboardUtils.ts:49`); `setCursorStates` clears it
  /// on the next selection change (`cursor.ts:134`), which the port mirrors
  /// in `_emit`.
  ///
  /// Callers run `setSelections` first (upstream's `setCursorStates` clears
  /// the stored data before `coreCommands.ts:428` writes the fresh value).
  void setColumnSelectData(ColumnSelectData data);

  /// View projection used by wrapped-line movement. Supplied by the hosting
  /// widget; pure-headless controllers leave it null.
  void attachViewModel(ViewModel? viewModel);

  /// View hooks used by `cursorUndo`/`cursorRedo` to record and restore the
  /// viewport scroll offset, matching upstream `CursorUndoRedoController`
  /// (`StackElement` stores `scrollTop`/`scrollLeft`). Supplied by the hosting
  /// view; headless controllers leave the callbacks unset.
  void attachCursorHistoryScroll({
    double Function()? readTop,
    double Function()? readLeft,
    void Function(double scrollTop, double scrollLeft)? restore,
  });

  // --- Selection anchor (`contrib/anchorSelect`) ---------------------------

  /// The selection anchor position, or null when no anchor is set.
  ///
  /// Mirrors upstream `getDecorationRange(decorationId)` for the
  /// `selection-anchor` decoration: content edits move the anchor through the
  /// model's tracked-range stickiness
  /// (`TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges`).
  Position? get selectionAnchor;

  /// Mirrors the `selectionAnchorSet` context key.
  bool get selectionAnchorSet;

  /// `editor.action.setSelectionAnchor`: remembers the primary cursor position.
  void setSelectionAnchor();

  /// `editor.action.goToSelectionAnchor`: collapses the cursor onto the anchor.
  void goToSelectionAnchor();

  /// `editor.action.selectFromAnchorToCursor`: selects from the anchor to the
  /// primary cursor and clears the anchor.
  void selectFromAnchorToCursor();

  /// `editor.action.cancelSelectionAnchor`: removes the anchor.
  void cancelSelectionAnchor();

  // --- Word highlighter (`contrib/wordHighlighter`) ------------------------

  /// Document-highlight providers and occurrence querying for this editor.
  DocumentHighlightService get documentHighlightService;
  set documentHighlightService(DocumentHighlightService value);

  /// Replaces the highlight service; null restores the built-in default.
  void attachDocumentHighlightService(DocumentHighlightService? service);

  /// The word highlighter state (`highlights`, `currentWord`, `trigger`, ...).
  WordHighlighter get wordHighlighter;

  /// Mirrors the `hasWordHighlights` context key.
  bool get hasWordHighlights;

  /// Occurrent ranges currently highlighted under the primary cursor.
  List<DocumentHighlight> get wordHighlights;

  /// Stops word highlighting and drops any in-flight query.
  void stopWordHighlighting();

  /// Re-queries occurrences at the primary cursor; completes when the query
  /// (and its optional delay) has settled.
  Future<void> refreshWordHighlights();

  /// Mirrors `this.editor.revealRangeInCenterIfOutsideViewport(dest)` in
  /// `WordHighlighter.moveNext` / `moveBack`: the view reveals the destination
  /// occurrence in the middle of the viewport when it is off screen.
  void Function(Range range)?
  get onRevealWordHighlightInCenterIfOutsideViewport;
  set onRevealWordHighlightInCenterIfOutsideViewport(
    void Function(Range range)? value,
  );

  /// `viewModel.revealTopMostCursor` / `revealBottomMostCursor` reached from
  /// `contrib/multicursor` `InsertCursorAbove`/`Below`
  /// (`multicursor.ts:93,147`): the view reveals the newly added cursor — the
  /// top-most after adding above, the bottom-most after adding below.
  void Function(Position position)? get onRevealCursor;
  set onRevealCursor(void Function(Position position)? value);

  /// `CommonFindController.highlightFindOptions` as reached from
  /// `contrib/multicursor` `MultiCursorSession._highlightFindOptions()`: the
  /// view shows the Find options widget (or pulses the find bar's toggles)
  /// so the user can see which options the occurrence search used.
  void Function()? get onHighlightFindOptions;
  set onHighlightFindOptions(void Function()? value);

  /// Host locale used for `SortLinesCommand`'s collator. Upstream creates it
  /// with `safeIntl.Collator()` — no `locales` argument, so the **host**
  /// locale decides the repertoire (`sortLinesCommand.ts:16`). The view sets
  /// this from the widget locale; `null` keeps the captured `en-US` tables.
  String? get sortLinesLocale;
  set sortLinesLocale(String? value);

  /// Mirrors the view's find widget `matchCase`/`wholeWord` into the state the
  /// multicursor session reads (`getSelectionSearchOptions`).
  void setFindSelectionMatchOptions({
    required bool matchCase,
    required bool wholeWord,
  });

  // --- Linked editing (`contrib/linkedEditing`) ----------------------------

  /// Optional rename provider service used for `editorHasRenameProvider`.
  ///
  /// Upstream computes `EditorContextKeys.hasRenameProvider` from the shared
  /// language-features registry (`renameProvider.has(model)`); the Dart
  /// controller owns the same registry so the context key follows the current
  /// language and runtime provider changes.
  RenameService? get renameService;
  set renameService(RenameService? value);

  /// Mirrors `EditorContextKeys.hasRenameProvider`: true when the current
  /// language has at least one registered [RenameProvider].
  bool get hasRenameProvider;

  /// Mirrors `EditorContextKeys.hasDocumentFormattingProvider`: true when the
  /// current language has a document formatter or a range formatter (range
  /// providers act as synthetic document formatters, matching
  /// `DocumentFormattingService.documentFormattersFor`).
  bool get hasDocumentFormattingProvider;

  /// Linked-editing range providers and session querying for this editor.
  LinkedEditingRangeService get linkedEditingRangeService;
  set linkedEditingRangeService(LinkedEditingRangeService value);

  /// Replaces the linked-editing service; null restores the built-in default.
  void attachLinkedEditingRangeService(LinkedEditingRangeService? service);

  /// The linked-editing session (`ranges`, `updateRanges`, `settled`, ...).
  LinkedEditingSession get linkedEditing;

  /// Mirrors the `LinkedEditingInputVisible` context key.
  bool get linkedEditingInputVisible;

  /// Current linked ranges, reference range first. Empty when no session is
  /// active.
  List<Range> get linkedEditingRanges;

  /// `editor.action.linkedEditing`: force-starts (or refreshes) a session at
  /// the primary cursor, even when the `linkedEditing` option is off.
  Future<void> startLinkedEditing();

  /// `cancelLinkedEditingInput` / Escape: ends the active session.
  void stopLinkedEditing();

  // --- Smart select (`contrib/smartSelect`) --------------------------------

  /// Selection-range providers smart select expands through.
  SelectionRangeService get selectionRangeService;

  /// Replaces the selection-range service; null restores the built-in default.
  ///
  /// The language runtime owns one [SelectionRangeService] shared with its
  /// LSP and built-in providers, so a host attaches the same instance here.
  void attachSelectionRangeService(SelectionRangeService? service);

  /// Upstream `SmartSelectController.run(forward)`: expands (forward) or
  /// shrinks every cursor through the range stack built by the first call.
  ///
  /// The first call asks the selection-range providers for one chain per
  /// cursor; the stack is forgotten as soon as a cursor moves (upstream
  /// `onDidChangeCursorPosition`), so the next call rebuilds it. Completion
  /// covers the provider query and the selection update.
  Future<void> smartSelect({required bool expand});

  /// Internal `_executeSelectionRangeProvider` command
  /// (`contrib/smartSelect/browser/smartSelect.ts`): returns one
  /// selection-range chain per entry in [positions], ordered innermost first.
  ///
  /// Upstream's command takes `(resource, positions)` and resolves the model
  /// through `ITextModelService`; the controller already owns the model, so
  /// only [positions] are needed. The query goes through
  /// [selectionRangeService] — the same provider chain smart select and the
  /// language runtime share — with upstream's command options
  /// (`selectLeadingAndTrailingWhitespace: true`, `selectSubwords: true`).
  Future<List<List<Range>>> executeSelectionRangeProvider(
    List<Position> positions,
  );

  // --- Structural diff (`contrib/structuralDiff`) --------------------------

  /// `_executeStructuralDiffProvider`
  /// (`contrib/structuralDiff/common/structuralDiff.contribution.ts:17-40`),
  /// the bridge behind `vscode.executeStructuralDiffProvider`
  /// (`extHostApiCommands.ts:387-391`).
  ///
  /// Takes the two resource URIs the upstream command takes and returns the
  /// same value: a `StructuralDiffResult` computed by `StructuralDiffs.compute`
  /// against [structuralDiffCommand]'s provider registry, or null when no
  /// provider answers (`structuralDiff.ts:64-66`). The registered command id
  /// ([MonacoStructuralDiffCommands.executeStructuralDiffProvider]) validates
  /// the argument pair like upstream's `assertType` checks and runs this
  /// asynchronously; awaiting this method is how a caller (or a test) sees the
  /// result or the failure, since the port's command handlers are synchronous.
  Future<StructuralDiffResult?> executeStructuralDiffProvider(
    Uri originalResource,
    Uri modifiedResource,
  );

  /// The services `_executeStructuralDiffProvider` reads from upstream's
  /// `ServicesAccessor`: the structural-diff provider registry, the model
  /// resolver (`ITextModelService.createModelReference`), the text-diff
  /// computer (`IEditorWorkerService.computeDiff`) and the
  /// `diffEditor.maxComputationTime` reader.
  ///
  /// Every controller has a command of its own (it resolves only its own
  /// document, because the port has no model service). A
  /// [MonacoLanguageRuntime] installs its runtime-backed command —
  /// `runtime.services.structuralDiff` plus the runtime's URI registry — while
  /// attached and restores this one on detach, mirroring how `attachTo`
  /// installs the marker service.
  StructuralDiffCommand get structuralDiffCommand;
  set structuralDiffCommand(StructuralDiffCommand value);

  // --- Marker navigation (`contrib/gotoError`) -----------------------------

  /// Marker service the navigation commands read from.
  ///
  /// `MarkerList` is created from this service on the first navigation; hints
  /// are excluded, errors/warnings/infos are ordered by
  /// [markerNavigationOrder]. Null means the marker commands are no-ops.
  MarkerService? get markerService;

  /// Replaces the marker service. The active marker list and popup are dropped
  /// when the service changes (mirrors rebuilding `MarkerController` state).
  void attachMarkerService(MarkerService? service);

  /// `problems.sortOrder` equivalent: severity (upstream default) or position.
  MarkerSortOrder get markerNavigationOrder;
  set markerNavigationOrder(MarkerSortOrder value);

  /// Other models that may own markers for `nextInFiles` / `prevInFiles`.
  ///
  /// The multi-file list is ordered by resource name like upstream's
  /// `resource.toString()` ordering: controllers attached to a
  /// `MonacoLanguageRuntime` get the runtime's assigned model URI as the
  /// resource name (`MarkerList.resourceNameProvider`), while a provider-only
  /// list without resource names keeps the provider order. The current
  /// document is prepended when the provider omits it, so it is always
  /// included. Because `MarkerService` is keyed by the model object (not by a
  /// URI resource) and cannot enumerate its models, the host supplies the
  /// other open documents here; a null provider makes multi-file navigation
  /// equivalent to single-file.
  Iterable<Object> Function()? get markerModelsProvider;
  set markerModelsProvider(Iterable<Object> Function()? value);

  /// Invoked when a cross-file navigation selects a marker that belongs to
  /// another document (upstream `ICodeEditorService.openCodeEditor`). The local
  /// popup is closed and the current selection is left untouched; the host is
  /// expected to open the model and reveal the marker.
  ///
  /// This legacy notification-only callback is still called when
  /// [onOpenMarkerEditor] is also set. When only this callback is set, the
  /// hand-off remains host-driven (no automatic continuation).
  void Function(Object model, MarkerData marker)? get onOpenMarkerDocument;
  set onOpenMarkerDocument(
    void Function(Object model, MarkerData marker)? value,
  );

  /// Host seam mirroring `ICodeEditorService.openCodeEditor` for cross-resource
  /// marker navigation (`gotoError.ts:149-168`).
  ///
  /// The host opens or activates the editor showing the marker's model, reveals
  /// the marker (upstream collapses the selection onto the marker start), and
  /// returns that editor's [markerNavigationController]. The current popup is
  /// closed first; then the returned controller is closed and asked to
  /// `navigate(next, multiFile)` again, so the target shows its marker popup
  /// (and recursively continues across further resources). Returning `null`
  /// means no editor was opened (upstream `if (otherEditor)`).
  ///
  /// The callback may return synchronously or asynchronously. On controllers
  /// attached to a [MonacoLanguageRuntime], a default opener resolves the
  /// already-attached controller for the target model and collapses its
  /// selection onto the marker start, so multi-file navigation continues across
  /// resources automatically when neither this seam nor the legacy
  /// [onOpenMarkerDocument] callback is set. A non-null custom opener replaces
  /// that default; a legacy callback alone keeps the old host-driven hand-off.
  MarkerEditorOpener? get onOpenMarkerEditor;
  set onOpenMarkerEditor(MarkerEditorOpener? value);

  /// Mirrors `MarkerNavigationWidget.showAtMarker`'s
  /// `this.editor.revealPositionInCenterIfOutsideViewport(position,
  /// ScrollType.Smooth)`. The view wires this to its vertical reveal so the
  /// marker popup anchors in the middle of the viewport when it is off screen.
  void Function(Position position)? get onRevealMarkerInCenterIfOutsideViewport;
  set onRevealMarkerInCenterIfOutsideViewport(
    void Function(Position position)? value,
  );

  /// Mirrors `this.editor.focus()` in `MarkerNavigationWidget.showAtMarker`
  /// and `MarkerController.close(focusEditor = true)`: the host returns
  /// keyboard focus to the editor after the popup closes.
  void Function()? get onFocusEditorAfterMarkerNavigation;
  set onFocusEditorAfterMarkerNavigation(void Function()? value);

  /// Mirrors `onDidSelectRelatedInformation`'s `openCodeEditor` call: open
  /// [MarkerRelatedInformation.resource] and reveal its range collapsed to the
  /// start (upstream passes `selection: Range.lift(related).collapseToStart()`,
  /// `pinned: true, revealIfOpened: true`). The popup is then closed without
  /// taking focus back.
  void Function(MarkerRelatedInformation related)?
  get onOpenMarkerRelatedInformation;
  set onOpenMarkerRelatedInformation(
    void Function(MarkerRelatedInformation related)? value,
  );

  /// Mirrors upstream `MarkerController.navigate(next, multiFile)`.
  ///
  /// Cycles through the markers of the current document (`multiFile: false`)
  /// or of all provided models (`multiFile: true`), wrapping at both ends.
  /// Places a collapsed cursor on the marker start (or keeps the cursor when
  /// it already sits inside the marker), reveals it and shows the marker
  /// popup. Selecting a marker of another model closes the local popup, opens
  /// that document through [onOpenMarkerEditor] and continues navigation on
  /// its controller (upstream `gotoError.ts:149-168`). No markers → no-op
  /// returning null. Available on read-only models like upstream.
  MarkerCoordinate? navigateMarker({
    required bool next,
    bool multiFile = false,
  });

  /// Mirrors upstream `MarkerController.showAtMarker(marker)` ("go to this
  /// problem" from a problem list): re-anchor the marker list on [marker] and
  /// show its popup. Unlike [navigateMarker] the caller chooses the marker;
  /// the popup still collapses the cursor onto the marker.
  MarkerCoordinate? showMarkerAt(MarkerData marker);

  /// Mirrors `onDidSelectRelatedInformation`: ask the host to open [related]
  /// and close the popup without focusing the editor (`close(false)`).
  void openMarkerRelatedInformation(MarkerRelatedInformation related);

  /// Mirrors `closeMarkersNavigation` / `MarkerController.close`: hides the
  /// popup and drops the active marker list.
  void closeMarkersNavigation();

  /// Mirrors the `markersNavigationVisible` context key.
  bool get markersNavigationVisible;

  /// The popup state (marker, index/total, anchor position, stale flag), or
  /// null when the popup is hidden.
  MarkerNavigationState? get markerNavigation;

  /// Markers of the active marker list in navigation order; empty before the
  /// first navigation or when no marker service is attached.
  List<MarkerData> get markerNavigationMarkers;

  /// This controller's `MarkerController` contribution (`gotoError.ts`), used
  /// by [onOpenMarkerEditor] hosts to return the target editor's marker
  /// controller for cross-resource continuation.
  MarkerNavigationController get markerNavigationController;

  // --- In-place replace (`contrib/inPlaceReplace`) -------------------------

  /// `editor.action.inPlaceReplace.up`: replace the selection (or the word at
  /// the primary cursor) with the previous value in its number/value set.
  ///
  /// Returns false when the model is read-only, the selection spans multiple
  /// lines, there is no word at the cursor, or no replacement is available.
  bool replaceWithPreviousValue();

  /// `editor.action.inPlaceReplace.down`: replace with the next value.
  bool replaceWithNextValue();

  /// The `valueSetReplacement` highlight range shown for 350 ms after a
  /// replacement, or null when no highlight is active.
  Range? get inPlaceReplaceHighlight;

  // --- Inspect tokens (`standalone/browser/inspectTokens`) -----------------

  /// True while the token inspector overlay (`editor.action.inspectTokens`)
  /// is open.
  bool get inspectTokensVisible;

  /// `editor.action.inspectTokens`: opens the token inspector for the current
  /// line. Like upstream `InspectTokensController.launch`, calling this while
  /// the inspector is already open is a no-op.
  void showInspectTokens();

  /// Closes the token inspector (Escape, model/language change, view dispose).
  void hideInspectTokens();

  // --- Tab focus mode (`contrib/toggleTabFocusMode`) -----------------------

  /// Effective tab-focus mode: `options.tabFocusMode || MonacoTabFocus`.
  ///
  /// Mirrors upstream `editor.getOption(EditorOption.tabFocusMode)` and the
  /// `editorTabMovesFocus` context key. When true, Tab/Shift+Tab move focus
  /// out of the editor instead of inserting/outdenting; when false they are
  /// handled by the editor (see `tab`/`outdent`).
  bool get tabMovesFocus;

  /// Mirrors `EditorContextKeys.tabDoesNotMoveFocus` (`!editorTabMovesFocus`).
  bool get tabDoesNotMoveFocus;

  /// Writes the context keys derived from controller state (tab focus,
  /// read-only/writable, selection, feature context keys) into [context].
  ///
  /// Focus keys (`editorTextFocus`, `editorFocus`, `textInputFocus`) are owned
  /// by the view and are not touched. `SemiCodeEditor` and `MonacoEditorView`
  /// seed the focus keys and then call this method, so `editorTabMovesFocus` /
  /// `tabDoesNotMoveFocus` follow `tabMovesFocus` and the keymap routes Tab
  /// correctly (`tab`/`outdent` or the tab bridge's focus move).
  void applyContextKeys(ContextKeyService context);

  // --- Unusual line terminators (`contrib/unusualLineTerminators`) ---------

  /// Confirmation service used for `unusualLineTerminators: prompt`.
  ///
  /// Mirrors upstream `IDialogService.confirm`; when null, a prompt stays
  /// pending on the controller instead of removing text.
  UnusualLineTerminatorsConfirmationService?
  get unusualLineTerminatorsConfirmationService;
  set unusualLineTerminatorsConfirmationService(
    UnusualLineTerminatorsConfirmationService? value,
  );

  /// Replaces the confirmation service; null clears it.
  void attachUnusualLineTerminatorsConfirmationService(
    UnusualLineTerminatorsConfirmationService? service,
  );

  /// Callback invoked when a prompt is raised and no confirmation service is
  /// attached. The prompt also remains available through
  /// [unusualLineTerminatorsPrompt].
  void Function(UnusualLineTerminatorsPrompt prompt)?
  get onUnusualLineTerminatorsPrompt;
  set onUnusualLineTerminatorsPrompt(
    void Function(UnusualLineTerminatorsPrompt prompt)? value,
  );

  /// The prompt currently waiting for a host decision, or null.
  UnusualLineTerminatorsPrompt? get unusualLineTerminatorsPrompt;

  /// Whether the document currently contains U+2028 or U+2029.
  bool get hasUnusualLineTerminators;

  /// Current U+2028/U+2029 matches in document order.
  List<UnusualLineTerminatorMatch> get unusualLineTerminatorMatches;

  /// Runs the upstream detector check now.
  ///
  /// The future completes after any prompt raised by this check is answered
  /// and the resulting edit (if any) is applied. Calling it while a prompt is
  /// already pending or in flight is a no-op, matching upstream's
  /// `_isPresentingDialog` guard.
  Future<void> checkForUnusualLineTerminators();

  /// Completes when the most recently scheduled check has settled.
  Future<void> get unusualLineTerminatorsSettled;

  /// Removes every U+2028/U+2029, tracking the current selections.
  ///
  /// Mirrors `TextModel.removeUnusualLineTerminators(editor.getSelections())`
  /// with the controller's current selections. The edit is undoable as its own
  /// undo step and selection anchors/extents are mapped through the removals
  /// (direction preserved). Read-only controllers and documents without
  /// matches return false without editing.
  bool removeUnusualLineTerminators();

  /// Confirms [unusualLineTerminatorsPrompt] ("Remove Unusual Line
  /// Terminators"). Returns whether text was removed.
  Future<bool> confirmUnusualLineTerminators();

  /// Dismisses [unusualLineTerminatorsPrompt] ("Ignore") and remembers the
  /// decision for the document.
  void ignoreUnusualLineTerminators();

  /// Resolves [unusualLineTerminatorsPrompt] with the host's choice: `true`
  /// removes the terminators, `false` records the ignore state.
  Future<bool> resolveUnusualLineTerminatorsPrompt({required bool confirmed});

  bool get canUndo;
  bool get canRedo;
  void undo();
  void redo();

  /// Closes the current undo group (upstream `ICodeEditor.pushUndoStop`).
  ///
  /// Returns false on a read-only model, where upstream also refuses to push
  /// an undo stop. Hosts call this around a batch of [executeCommand]/
  /// [applyTextInput] calls that should undo as one step.
  bool pushUndoStop();

  /// Removes the most recent undo stop (upstream `ICodeEditor.popUndoStop`).
  ///
  /// Returns false on a read-only model. Only the stop is removed; the edits
  /// themselves stay in the undo stack.
  bool popUndoStop();

  /// 1:1: `Cursor.getPrevEditOperationType()` (`cursor.ts:317-319`) — the
  /// [EditOperationType] of the last edit operation (`cursor.ts:386`).
  ///
  /// The field survives undo-stack pushes (only a raw content change the
  /// cursor did not handle resets it, `cursor.ts:255`) and is what the next
  /// typing/delete operation consults for its `shouldPushStackElementBefore`.
  EditOperationType getPrevEditOperationType();

  /// `SimpleCharacterTypeOperation.getEdits`
  /// (`cursorTypeEditOperations.ts:557-570`) for a one-character typing edit
  /// of [ch]: the `EditOperationResult.type` upstream records at
  /// `cursor.ts:386` (`:565`, `getTypingOperation(ch, prev)`) and the
  /// `shouldPushStackElementBefore` `cursor.ts:361` consumes (`:567`,
  /// `shouldPushStackElementBetween(prev, opType)`; `After` stays false,
  /// `:568`).
  ///
  /// Both halves are read against the current [getPrevEditOperationType]
  /// — the field `Cursor.type` passes into `typeWithInterceptors`
  /// (`cursor.ts:578`) — so the caller must ask before it applies the edit.
  /// The input bridge needs this because the port drops the platform's copy
  /// of a caret-only replace (the overtype branch of `updateEditingValue`),
  /// which leaves `applyTextInput` with no edited text to derive the type
  /// from; the text-changing case still derives the same pair from its diff.
  ({EditOperationType type, bool pushBefore}) simpleCharacterTypeOperation(
    String ch,
  );

  /// Applies text coming from the platform input client (M2).
  ///
  /// [newText] is the full document text after the platform edit;
  /// [selectionAnchorOffset]/[selectionExtentOffset] are UTF-16 offsets in
  /// [newText]. Only the changed middle is applied to the model, and the edit
  /// is marked user-initiated. Consecutive calls append to the open undo group
  /// unless [closeUndoGroup] is true. Returns whether the document changed.
  ///
  /// [captureOvertyping], default true, feeds the selections the edit replaces
  /// to `SnippetOvertypingCapturer.onWillType` (upstream
  /// `editor.onWillType` fires for keyboard `_type` input only,
  /// `codeEditorWidget.ts:1187-1198`, `suggestOvertypingCapturer.ts:20-53`).
  /// Programmatic snippet insertion (`SnippetSession.start`) passes false so
  /// it neither snapshots nor clears an overtyped snapshot, like upstream
  /// `snippetController.insert`; the input bridge passes false for every
  /// composition edit as well, because `_compositionType`
  /// (`codeEditorWidget.ts:1200-1206`) and `_endComposition` (`:1178-1186`)
  /// never fire `_onWillType`.
  ///
  /// [isDoingComposition], default false, marks the platform edit as an IME
  /// composition edit (a preedit update or a composition commit) instead of
  /// ordinary keyboard typing. Upstream threads the flag through every
  /// operation of `TypeOperations.typeWithInterceptors`
  /// (`cursorTypeOperations.ts:165-197`), fed by `cursor.ts:578`
  /// (`!!this._compositionState`), and `AutoIndentOperation`
  /// (`cursorTypeEditOperations.ts:32`), `AutoClosingOpenCharTypeOperation`
  /// (`:157`), `SurroundSelectionOperation` (`:431`),
  /// `InterceptorElectricCharOperation` (`:492`) and `SimpleCharacterTypeOperation`
  /// (`:561`) all early-return or pick the non-overtype command while it is
  /// set; `compositionEndWithInterceptors` (`cursorTypeOperations.ts:75-163`)
  /// runs none of the auto-indent/electric/Enter steps either. The port maps
  /// that onto the typing interceptors that live in this seam — auto-indent
  /// and the electric-character interceptor for single-cursor edits, the
  /// simple-character overtype for the multi-cursor plan loop — so a
  /// committed composition character is inserted plainly. Auto-closing and
  /// surround run only for a composition *commit*, exactly like upstream: a
  /// preedit update is a `CompositionOperation`
  /// (`cursorTypeEditOperations.ts:804-827`) — a plain replace with no
  /// interceptor — while `compositionEndWithInterceptors`
  /// (`cursorTypeOperations.ts:75-163`) runs the auto-closing step
  /// (`chIsAlreadyTyped`, `cursorTypeOperations.ts:152-154`) and the surround
  /// check (`:110-148`); the bridge performs that step for the single-cursor
  /// commit before calling this. Passing false (the default) keeps ordinary
  /// typing byte-for-byte unchanged.
  ///
  /// [isCompositionCommit], default false, narrows [isDoingComposition] to
  /// the commit transition of a composition (the bridge passes true only for
  /// `wasComposing && !composingNow`). A preedit update keeps it false, which
  /// is what stops the multi-cursor plan loop from auto-closing/surrounding
  /// where upstream's `CompositionOperation` (`:804-827`) would insert
  /// plainly, and lets `CompositionEndOvertypeOperation`
  /// (`cursorTypeEditOperations.ts:413-426`) overtype on the commit only.
  /// Ordinary typing keeps both flags false, byte-for-byte unchanged.
  ///
  /// [editOperationResult] carries upstream's undo-stack push flags
  /// (`EditOperationResult.shouldPushStackElementBefore` /
  /// `shouldPushStackElementAfter`, `cursorCommon.ts:407-408`). Passing one
  /// hands the *before* push for this edit to the flags instead of the port's
  /// `_prepareEditGroup` group-type heuristic (`cursor.ts:361`), and adds the
  /// trailing push of `cursor.ts:389` on top of [closeUndoGroup]. The default
  /// `null` keeps the heuristic and the trailing push exactly as they were, so
  /// every existing call site is byte-for-byte unchanged; a producer that
  /// wants upstream's `After: false` simply passes `closeUndoGroup: false`
  /// alongside a result whose `shouldPushStackElementAfter` is false. Both
  /// flags are honoured even when the edit turns out to change no text
  /// (`cursor.ts:361` runs before the command batch and `:389` sits outside
  /// `if (result)`), which is how a caret-only composition commit carries
  /// `AutoClosingOvertypeWithInterceptorsOperation`'s `Before: true`
  /// (`cursorTypeOperations.ts:146-147`).
  ///
  /// [operationType] carries upstream's `EditOperationResult.type`
  /// (`cursorCommon.ts:405`) — the value `cursor.ts:386` records in
  /// `prevEditOperationType` after the edit. The default `null` derives it
  /// from the edited text like `getTypingOperation`
  /// (`cursorTypeEditOperations.ts:1015-1020`); a producer whose upstream
  /// result carries a different type (the bridge's surround branch,
  /// `cursorTypeEditOperations.ts:444`) passes it explicitly.
  bool applyTextInput(
    String newText, {
    required int selectionAnchorOffset,
    required int selectionExtentOffset,
    bool closeUndoGroup = false,
    bool captureOvertyping = true,
    bool isDoingComposition = false,
    bool isCompositionCommit = false,
    EditOperationResult? editOperationResult,
    EditOperationType? operationType,
  });

  /// `editor.edit(textEdit)` for inline suggestion acceptance
  /// (`InlineCompletionsModel.accept`, `inlineCompletionsModel.ts:955-983`):
  /// applies the non-overlapping [edits] as one undoable edit (the upstream
  /// `pushUndoStop()` before it is included, so an accept is its own undo
  /// step) and, when [resultingSelections] is supplied, sets them as the
  /// cursor state (`editor.setSelections(selections,
  /// 'inlineCompletionAccept')`). Returns false on a read-only controller or
  /// when [edits] is empty (in the latter case the selections are still set).
  bool applyInlineCompletionEdits(
    List<MonacoTextEdit> edits, {
    List<Selection>? resultingSelections,
  });

  /// Port of `AutoClosingOpenCharTypeOperation.getAutoClosingPair`
  /// (`cursorTypeEditOperations.ts:215-330`): whether typing the last
  /// character of [pair.open] at [caretOffset] should insert the closing token
  /// as well, including the token-type guards (`isCheapToTokenize` →
  /// `forceTokenization` → token before the caret → neutral-character probe).
  bool canAutoClosePair(CharacterPair pair, int caretOffset);

  /// The cached auto-closing pairs from the current `CursorConfiguration`
  /// snapshot (`autoClosingPairs`). Input consumers read this instead of
  /// resolving the language configuration lazily.
  List<CharacterPair> get autoClosingPairs;

  /// Port of `CursorTypeEditOperations._findAutoClosingPairOpen`
  /// (`cursorTypeEditOperations.ts:366-402`): the longest auto-closing pair
  /// whose opening token ends with the typed [ch] and whose preceding
  /// characters sit directly before [caretOffset] (the caret position before
  /// [ch] is typed), honoring `beforeText`.
  CharacterPair? findAutoClosingPairOpen(int caretOffset, String ch);

  /// Port of the `autoClosingOvertype` part of `isAutoClosingOvertype`
  /// (`cursorTypeEditOperations.ts:1048-1088`): whether typing [ch] at
  /// [caretOffset] skips over the existing closing character instead of
  /// inserting another one.
  bool canOvertypeCloseCharacter(String ch, int caretOffset);

  /// Port of `isAutoClosingPairDelete` (`cursorDeleteOperations.ts:69-160`):
  /// whether backspace at [caretOffset] (between an open and its close) may
  /// delete both characters.
  bool canDeleteAutoClosingPair(int caretOffset);

  /// Port of `SurroundSelectionOperation._isSurroundSelectionType`
  /// (`cursorTypeEditOperations.ts:430-487`): whether typing [pair] over the
  /// selection [startOffset]..[endOffset] surrounds it.
  bool canSurroundSelection(CharacterPair pair, int startOffset, int endOffset);

  /// Effective surrounding pairs (language `surroundingPairs`, falling back
  /// to `autoClosingPairs` when unset/empty).
  List<CharacterPair> get surroundingPairs;

  /// Records that the editor just auto-inserted [pair]'s closing token at
  /// [closeOffset] (the opening token starts at [openStart]).
  void noteAutoClosedPair({required int openStart, required int closeOffset});

  /// Runs a registered command. Unknown or read-only-blocked commands return
  /// false; known commands that ran (even when the cursor could not move)
  /// return true.
  bool executeCommand(String id, [Object? argument]);

  /// Ids of every command currently registered on this controller: built-ins
  /// whose prerequisites are present plus host commands added through
  /// [registerCommand].
  Set<String> get registeredCommandIds;

  /// Whether [id] currently has a handler.
  bool isCommandRegistered(String id);

  /// Metadata for every registered command, in catalog order followed by
  /// host-registered commands.
  ///
  /// Built-in metadata comes from [MonacoCommandCatalog.builtIn]. A host
  /// command registered with a [MonacoCommandMetadata] keeps that metadata;
  /// one registered without a descriptor is synthesized with the id as its
  /// title and category `扩展` so it still appears in quick command/help.
  /// Argument-only built-ins (for example `editor.action.applyTextEdits`) are
  /// present here but hidden from quick access by
  /// [MonacoCommandMetadata.showInQuickAccess].
  List<MonacoCommandMetadata> get commandMetadata;

  /// Registers (or replaces) a host command. Commands run through
  /// [executeCommand] and can be bound by extra keybinding rules.
  ///
  /// Pass [metadata] to expose the command in quick command/help with a
  /// proper title, category, aliases and availability condition. Its
  /// [MonacoCommandMetadata.id] must equal [id]. Without metadata the
  /// command is still listed, using the id as its title; its availability
  /// mirrors [allowReadOnly] (`!editorReadonly` when false).
  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
    MonacoCommandMetadata? metadata,
  });

  /// Removes a command previously registered with [registerCommand] (or via
  /// `Monaco.registerCommand`/`Monaco.addCommand`).
  ///
  /// Returns true when [id] had a handler. Built-in commands can be removed
  /// too; a view that stops hosting the editor uses this to remove the
  /// view-level actions it registered (fold/unfold, pickers, ...) so a
  /// host-owned controller no longer advertises commands whose widget is
  /// gone. Upstream command registrations are disposable in the same way.
  bool unregisterCommand(String id);

  /// Inserts a Monaco snippet at the current selection and starts (or merges
  /// into) the snippet session. See the implementation for the upstream
  /// `SnippetController2._doInsert` merge semantics.
  ///
  /// Built-in variables resolve from the selection(s), the controller's
  /// document/workspace identity and host inputs through
  /// [snippetVariableResolverFactory] / [SnippetContextVariableResolver]:
  /// the selection variables (`$CURSOR_INDEX`, `$CURSOR_NUMBER`,
  /// `$SELECTION`/`$TM_SELECTED_TEXT`, `$TM_CURRENT_LINE`,
  /// `$TM_CURRENT_WORD`, `$TM_LINE_INDEX`, `$TM_LINE_NUMBER`), the model/path
  /// variables (`$TM_FILENAME`, `$TM_FILENAME_BASE`, `$TM_DIRECTORY`,
  /// `$TM_DIRECTORY_BASE`, `$TM_FILEPATH`, `$RELATIVE_FILEPATH`), the comment
  /// tokens (`$LINE_COMMENT`, `$BLOCK_COMMENT_START`, `$BLOCK_COMMENT_END`)
  /// for the language at the selection's anchor position
  /// ([getLanguageIdAtPosition]; an embedded-language token such as HTML
  /// `<style>`/`<script>` content uses that embedded language's comment
  /// rule), `$SELECTION`/`$TM_SELECTED_TEXT` (manual `insertSnippet` passes no
  /// overtyping capturer, like upstream's default `overtypingCapturer:
  /// undefined`; only the suggestion accept path passes
  /// [snippetOvertypingCapturer]), `$CLIPBOARD` (from [readClipboardText]
  /// here, else the controller's
  /// synchronous [MonacoEditorController.readClipboardText] seam), all
  /// `$CURRENT_*` time variables, `$WORKSPACE_NAME`/`$WORKSPACE_FOLDER`, and
  /// `$RANDOM`/`$RANDOM_HEX`/`$UUID`. [variables] entries (the
  /// `editor.action.insertSnippet` argument's `variables`) win over every
  /// resolver; [resolver], when given, is consulted after the built-in
  /// resolver for the other host-defined variables and for built-ins the
  /// controller has no host input for.
  ///
  /// [readClipboardText] is a per-call synchronous `CLIPBOARD` snapshot
  /// override (an already-awaited async read, upstream
  /// `ISnippetSessionInsertOptions.clipboardText`). When non-null it wins over
  /// the controller's [MonacoEditorController.readClipboardText] seam for
  /// both a fresh session and an active-session merge; returning null/empty
  /// leaves `$CLIPBOARD` unresolved by the built-ins, so `${CLIPBOARD:fallback}`
  /// and the optional host [resolver] can still supply it. Pass `() => null`
  /// to shadow the controller seam when an async clipboard read returned null.
  /// This method itself never awaits; use [insertSnippetAsync] (or the
  /// `editor.action.insertSnippet` command) to have the controller await
  /// [MonacoEditorController.clipboard] first.
  SnippetSession insertSnippet(
    String source, {
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    String? Function()? readClipboardText,
  });

  /// Asynchronous counterpart of [insertSnippet], mirroring upstream
  /// `MainThreadTextEditor.insertSnippet` (`mainThreadEditor.ts:512-550`).
  ///
  /// When [SnippetParser.guessNeedsClipboard] reports that [source] references
  /// `$CLIPBOARD`, the controller has a [MonacoEditorController.clipboard]
  /// service, and no explicit [readClipboardText] override was supplied, this
  /// captures the document version and primary caret position, awaits
  /// `clipboard.readText()`, then re-validates that state (upstream
  /// `EditorState(Value | Position).validate` plus the model version check):
  /// if the controller was disposed or the value/primary caret changed while
  /// the read was pending, it returns null without inserting. Otherwise it
  /// inserts with the awaited text as the synchronous `readClipboardText`
  /// override, so the snapshot beats the controller's
  /// [MonacoEditorController.readClipboardText] seam and the host [resolver].
  /// A read error, null or empty text leaves `$CLIPBOARD` unresolved by the
  /// built-ins (defaults and the host resolver still apply).
  ///
  /// Templates without `$CLIPBOARD`, and controllers without an async
  /// clipboard service, insert synchronously before the returned future
  /// completes; no clipboard read happens in either case. When
  /// [readClipboardText] is non-null it is the already-read snapshot and no
  /// async read is performed (upstream `suggestModel.ts:600-602` only reads
  /// when no `clipboardText` was supplied).
  ///
  /// The built-in `editor.action.insertSnippet` command handler calls this
  /// method, so widget keybindings and the command palette get the async
  /// pre-read too; direct callers of the synchronous [insertSnippet] keep
  /// using the synchronous seam or their own snapshot override.
  Future<SnippetSession?> insertSnippetAsync(
    String source, {
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    String? Function()? readClipboardText,
  });

  /// The snippet session started by [insertSnippet] while snippet mode is
  /// active, else null. Views read it, together with their own completion
  /// session and the drop/paste controller's `activeSnippetSession`, to drive
  /// interactive snippet keys.
  SnippetSession? get activeSnippetSession;

  /// The controller-owned overtyping capturer (port of upstream
  /// `OvertypingCapturer`, `suggestOvertypingCapturer.ts:10-74`).
  ///
  /// Upstream `SuggestController` owns this contribution and passes it only to
  /// the snippet-suggestion accept path; the port has no suggest contribution
  /// on the controller, so the controller owns it, snapshots it from the
  /// platform text-input seam (`applyTextInput`) and exposes it here so the
  /// suggestion UI can call [SnippetOvertypingCapturer.lock] when a suggestion
  /// session triggers (`suggestModel.onDidTrigger`) and
  /// [SnippetOvertypingCapturer.unlock] when it is cancelled
  /// (`suggestModel.onDidCancel`). The built-in snippet variable resolver
  /// consults it for an empty `$SELECTION`/`$TM_SELECTED_TEXT` (the text the
  /// selection held before a keyboard type replaced it) when the suggestion
  /// accept path passes it explicitly (`suggestController.ts:451`).
  ///
  /// Port deviation: the capture runs for every changed `applyTextInput`
  /// (keyboard typing and IME composition alike; the widget's plain-text
  /// suggestion accept reuses that call), not only `codeEditorWidget._type`
  /// keyboard input, unless the caller passes `captureOvertyping: false`.
  /// The snippet-layer programmatic paths already opt out
  /// (`SnippetSession.start` / `chooseOption` / `_applyTransforms`, and the
  /// controller's `insertSnippet` / `_insertDroppedText`); the widget's
  /// plain-text suggestion accept is covered by the suggest-session lock held
  /// across `_acceptSuggestion`. Programmatic callers outside the snippet
  /// layer also pass the opt-out: find replace
  /// (`find/find_controller.dart` `replace`), diff revert
  /// (`diff/editor/diff_revert.dart`) and drag/drop text insertion
  /// (`editor_view/monaco_editor_view.dart`); upstream fires `onWillType` only
  /// for keyboard `_type`. The widget's
  /// snippet-accept paths pass this capturer as the explicit
  /// `overtypingCapturer` (`semi_code_editor.dart` `_acceptSuggestion`), and
  /// its suggest lifecycle calls [lock]/[unlock] (`_requestSuggestions` /
  /// `_hideSuggest`); manual `insertSnippet` and drop/paste do not pass it,
  /// matching upstream.
  SnippetOvertypingCapturer get snippetOvertypingCapturer;

  /// Cancels and disposes the snippet session started by [insertSnippet], like
  /// upstream `SnippetController2.cancel`. Returns whether a session was
  /// active.
  bool cancelActiveSnippetSession();

  /// Clears [activeSnippetSession] and disposes [session] when [session] is
  /// the controller's current snippet session. Returns whether it was owned.
  bool releaseSnippetSession(SnippetSession session);

  /// Upstream `leaveSnippet` command (`snippetController2.ts:378-390`):
  /// `cancel(true)` while `inSnippetMode` (disposes the controller-owned
  /// session and reduces selections to `[primarySelection]`).
  void leaveSnippet();

  /// Upstream `SnippetController2.cancel(resetSelection)`
  /// (`snippetController2.ts:296-315`) on the controller-owned session; with
  /// `resetSelection: true` reduces selections to `[primarySelection]`.
  void cancelSnippet({bool resetSelection = false});

  /// Upstream `acceptSnippet` command (`snippetController2.ts:391-399`):
  /// `finish()` while `inSnippetMode`. Has no default keybinding upstream.
  void acceptSnippet();

  /// Upstream `SnippetController2.finish` (`snippetController2.ts:290-294`):
  /// advances `next()` through remaining placeholders to the final tab stop
  /// and ends snippet mode (`cancel(false)`).
  void finishSnippet();

  /// Upstream `jumpToNextSnippetPlaceholder` (`snippetController2.ts:348-357`):
  /// `next()` while `InSnippetMode && HasNextTabstop` (the port's
  /// `modeState.inSnippetMode` already implies a next tab stop, `:248-251`).
  /// No-op when snippet mode is off, like upstream's `EditorCommand`
  /// precondition check (`editorExtensions.ts:314-326`).
  ///
  /// This is the `CompletionItem.command` the snippet-choice provider puts on
  /// every option (`snippetController2.ts:190-193`), so accepting an option
  /// replaces the choice range and then walks the session on.
  void jumpToNextSnippetPlaceholder();

  /// The completion service whose registry hosts the transient snippet-choice
  /// completion provider (upstream
  /// `languageFeaturesService.completionProvider`, the registry
  /// `SnippetController2` registers into at `snippetController2.ts:211-215`).
  ///
  /// Views sync it from the `completionService` they were built with, the way
  /// they sync [renameService]; `null` leaves the provider unregistered, so
  /// the choice picker can never open (the port has no suggest UI without a
  /// completion service either).
  CompletionService? get completionService;
  set completionService(CompletionService? value);

  /// The `snippetChoiceCompletions` provider
  /// (`snippetController2.ts:169`) while the current snippet session has a
  /// choice placeholder; null when there is no choice session.
  CompletionProvider? get snippetChoiceCompletionProvider;

  /// Whether [snippetChoiceCompletionProvider] is currently registered in
  /// [completionService]'s registry (`enable()` / `disable()`,
  /// `snippetController2.ts:197-216`). Views use it to restrict every suggest
  /// request to the choice provider while a choice is active, which is how
  /// the port reproduces upstream's `exclusive: true` registration.
  bool get snippetChoiceCompletionsRegistered;

  /// View hook: upstream `showSimpleSuggestions(this._editor, provider)`
  /// (`snippetController2.ts:283-287`), i.e.
  /// `SuggestController.triggerSuggest(onlyFrom: {provider}, auto: false,
  /// noFilter: true)` (`suggest.ts:434-438`). Set by the hosting view; called
  /// from a microtask when a choice tab stop becomes active (upstream's
  /// `queueMicrotask`), so the view can open its suggest widget.
  void Function()? get onShowSnippetChoiceSuggestions;
  set onShowSnippetChoiceSuggestions(void Function()? value);

  void addListener(MonacoEditorListener listener);
  void removeListener(MonacoEditorListener listener);

  /// Releases the listener, commands, cursors and (if internally created) the
  /// document. An externally supplied document is not disposed.
  void dispose();
}

class _CommandEntry {
  const _CommandEntry(this.handler, {required this.allowReadOnly});

  final MonacoEditorCommandHandler handler;
  final bool allowReadOnly;
}

class _MonacoEditorController implements MonacoEditorController {
  _MonacoEditorController({
    String? text,
    String languageId = 'plaintext',
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    LanguageConfigurationService? languageConfigurationService,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
    DocumentHighlightService? documentHighlightService,
    LinkedEditingRangeService? linkedEditingRangeService,
    RenameService? renameService,
    SelectionRangeService? selectionRangeService,
    String? documentName,
    this.documentUri,
    this.workspaceFolder,
    this.workspaceName,
    this.timezoneName,
    this.clock,
    this.random,
    this.readClipboardText,
    MarkerService? markerService,
    MarkerSortOrder markerNavigationOrder = MarkerSortOrder.severity,
    Iterable<Object> Function()? markerModelsProvider,
    void Function(Object model, MarkerData marker)? onOpenMarkerDocument,
    MarkerEditorOpener? onOpenMarkerEditor,
    UnusualLineTerminatorsConfirmationService?
    unusualLineTerminatorsConfirmationService,
    void Function(UnusualLineTerminatorsPrompt prompt)?
    onUnusualLineTerminatorsPrompt,
  }) : assert(
         !(text != null && model != null),
         'Pass either text or model to MonacoEditorController, not both.',
       ),
       _document = model ?? Document.create(text ?? ''),
       _ownsDocument = model == null,
       _languageId = languageId,
       _options = options ?? MonacoEditorOptions.defaults,
       _clipboard = clipboard,
       _formattingService = formattingService,
       _rangeFormattingService = rangeFormattingService,
       _renameService = renameService,
       _defaultSelectionRangeService = SelectionRangeService(),
       _documentName = documentName,
       _markerService = markerService,
       _markerNavigationOrder = markerNavigationOrder,
       _markerModelsProvider = markerModelsProvider,
       _onOpenMarkerDocument = onOpenMarkerDocument,
       _onOpenMarkerEditor = onOpenMarkerEditor,
       _unusualLineTerminatorsConfirmationService =
           unusualLineTerminatorsConfirmationService,
       _onUnusualLineTerminatorsPrompt = onUnusualLineTerminatorsPrompt {
    // Upstream resolves one `ILanguageConfigurationService` per editor
    // (`viewModelImpl.ts:76`, `textModel.ts:408-411`). Existing callers pass a
    // raw [LanguageConfigurationRegistry]; wrap it in a controller-owned
    // service so their registrations still propagate while the controller and
    // its projections get the service's resolved-configuration cache and
    // `LanguageConfigurationServiceChangeEvent.affects` semantics (global
    // events included). An injected service stays caller-owned, like upstream's
    // shared singleton.
    final LanguageConfigurationService service =
        languageConfigurationService ??
            LanguageConfigurationService(
              registry: languageConfigurations ?? defaultLanguageConfigurations,
            );
    _languageConfigurationService = service;
    _languageConfigurations = service.registry;
    _ownsLanguageConfigurationService = languageConfigurationService == null;
    _cursors = CursorCollection(_document);
    _lastCursorSelection = _cursors.selections;
    _lastKnownValue = _document.getValue();
    _lastKnownVersionId = _document.getVersionId();
    _pendingDecorationChange = false;
    _mightContainUnusualLineTerminators = containsUnusualLineTerminators(
      _lastKnownValue,
    );
    _documentListener = _handleDocumentChanged;
    _document.addContentListener(_documentListener);
    _document.addDecorationListener(_handleModelDecorationsChanged);
    _selectionRangeService =
        selectionRangeService ?? _defaultSelectionRangeService;
    _defaultDocumentHighlightService = DocumentHighlightService();
    _documentHighlightService =
        documentHighlightService ?? _defaultDocumentHighlightService;
    _wordHighlighter = WordHighlighter(
      controller: this,
      service: () => _documentHighlightService,
      onDecorationsChanged: () => _emit(decorations: true),
      // `model.uri.scheme` (`wordHighlighter.ts:621,528,763`): the port's
      // controller gets its model URI from `documentUri`; `file` otherwise.
      uriScheme: WordHighlighter.schemeOfDocumentUri(documentUri),
    );
    _defaultLinkedEditingRangeService = LinkedEditingRangeService();
    _linkedEditingRangeService =
        linkedEditingRangeService ?? _defaultLinkedEditingRangeService;
    _linkedEditing = LinkedEditingSession(
      controller: this,
      service: () => _linkedEditingRangeService,
      applyEdits: _applyLinkedEditingMirrorEdits,
      onDecorationsChanged: () => _emit(decorations: true),
    );
    // `textModel.ts:408-411`: the model subscribes to
    // `languageConfigurationService.onDidChange` for its whole lifetime and
    // forwards the event to the tokenization part (`e.affects(languageId)`,
    // `tokenizationTextModelPart.ts:127-131`). The controller owns that
    // subscription; `attachViewModel` binds each projection's tokenization
    // part to the same service.
    _languageConfigurationSubscription =
        _languageConfigurationService.onDidChange(
      _handleLanguageConfigurationServiceChanged,
    );
    _markerNavigation = MarkerNavigationController(
      markerService: () => _markerService,
      document: () => _document,
      cursorPosition: () => _cursors.primarySelection.getPosition(),
      collapseTo: (Position position) =>
          setSelections(<Selection>[Selection.collapsed(position)]),
      onChanged: () => _emit(markers: true),
      modelsProvider: () => _markerModelsProvider?.call() ?? const <Object>[],
      sortOrder: _markerNavigationOrder,
      onOpenMarkerDocument: _onOpenMarkerDocument,
      onOpenMarkerEditor: _onOpenMarkerEditor,
      revealInCenterIfOutsideViewport: (Position position) =>
          _onRevealMarkerInCenterIfOutsideViewport?.call(position),
      focusEditor: () => _onFocusEditorAfterMarkerNavigation?.call(),
      onOpenRelatedInformation: (MarkerRelatedInformation related) =>
          _onOpenMarkerRelatedInformation?.call(related),
    );
    _registerBuiltins();
    _detectIndentation();
    _linkedEditing.initialize();
    _lastTabMovesFocus =
        _options.tabFocusMode || MonacoTabFocus.instance.tabFocusMode;
    MonacoTabFocus.instance.addListener(_handleGlobalTabFocusChanged);
    // `UnusualLineTerminatorsDetector` creates itself after first render and
    // checks the initial model immediately.
    _scheduleUnusualLineTerminatorsCheck();
  }

  Document _document;
  bool _ownsDocument;
  String _languageId;
  MonacoEditorOptions _options;
  late CursorCollection _cursors;
  final MonacoClipboard? _clipboard;
  late final LanguageConfigurationService _languageConfigurationService;
  late final LanguageConfigurationRegistry _languageConfigurations;

  /// Whether [_languageConfigurationService] was created by this controller
  /// (and therefore must be disposed with it). An injected service belongs to
  /// its caller, like upstream's shared `ILanguageConfigurationService`.
  late final bool _ownsLanguageConfigurationService;
  LanguageTokenizationRegistry? _tokenizationRegistry;

  /// The service subscription that forwards language-configuration changes
  /// affecting the current language to [_languageConfigurationListeners].
  MonacoDisposable? _languageConfigurationSubscription;

  /// Cached cursor-level configuration (`viewModelImpl.ts:88` upstream
  /// `viewModel.cursorConfig`), kept in sync with language, options and
  /// detected-indentation changes and disposed with the controller.
  ///
  /// Created on first [cursorConfiguration] access so constructing a
  /// controller does not resolve a language configuration through the service
  /// cache (which would make the first `controller.languageConfiguration` read
  /// a cache hit instead of a service resolution). Once created it receives
  /// every relevant update; while it is null the getter builds a fresh
  /// snapshot from the current state.
  CursorConfiguration? _cursorConfiguration;

  /// Listeners for [MonacoEditorController.addLanguageConfigurationChangeListener].
  final List<void Function()> _languageConfigurationListeners =
      <void Function()>[];

  /// The registry listener `InspectTokensController` registers for
  /// `TokenizationRegistry.onDidChange` (`inspectTokens.ts:49`): any support
  /// change stops the widget. Tracked so a registry swap removes the old
  /// listener.
  void Function(TokenizationSupportChangedEvent)? _tokenizationChangeListener;
  FindController? _findController;
  final DocumentFormattingService? _formattingService;
  final DocumentRangeFormattingService? _rangeFormattingService;
  RenameService? _renameService;
  late final SelectionRangeService _defaultSelectionRangeService;
  late SelectionRangeService _selectionRangeService;
  late void Function(DocumentContentChangedEvent) _documentListener;
  late DocumentHighlightService _defaultDocumentHighlightService;
  late DocumentHighlightService _documentHighlightService;
  late final WordHighlighter _wordHighlighter;
  late LinkedEditingRangeService _defaultLinkedEditingRangeService;
  late LinkedEditingRangeService _linkedEditingRangeService;
  late final LinkedEditingSession _linkedEditing;
  final String? _documentName;
  @override
  final String? documentUri;
  @override
  final String? workspaceFolder;
  @override
  final String? workspaceName;
  @override
  final String? timezoneName;
  @override
  final DateTime Function()? clock;
  @override
  final math.Random? random;
  @override
  final String? Function()? readClipboardText;
  MarkerService? _markerService;
  MarkerSortOrder _markerNavigationOrder;
  Iterable<Object> Function()? _markerModelsProvider;
  void Function(Object model, MarkerData marker)? _onOpenMarkerDocument;
  MarkerEditorOpener? _onOpenMarkerEditor;
  void Function(Position position)? _onRevealMarkerInCenterIfOutsideViewport;
  void Function()? _onFocusEditorAfterMarkerNavigation;
  void Function(Range range)? _onRevealWordHighlightInCenterIfOutsideViewport;
  void Function(Position position)? _onRevealCursor;
  void Function()? _onHighlightFindOptions;
  bool _findSelectionMatchCase = false;
  bool _findSelectionWholeWord = false;
  String? _sortLinesLocale;

  void Function(MarkerRelatedInformation related)?
  _onOpenMarkerRelatedInformation;
  late final MarkerNavigationController _markerNavigation;
  UnusualLineTerminatorsConfirmationService?
  _unusualLineTerminatorsConfirmationService;
  void Function(UnusualLineTerminatorsPrompt prompt)?
  _onUnusualLineTerminatorsPrompt;
  UnusualLineTerminatorsPrompt? _pendingUnusualLineTerminatorsPrompt;
  bool _unusualPromptInFlight = false;
  bool _removingUnusualLineTerminators = false;
  bool _unusualCheckScheduled = false;
  Future<void>? _unusualCheckFuture;

  /// Mirrors upstream `TextBuffer.mightContainUnusualLineTerminators()`: set
  /// when an edit inserts U+2028/U+2029 and cleared by the removal pass, so
  /// ordinary typing never scans the document.
  bool _mightContainUnusualLineTerminators = false;
  late bool _lastTabMovesFocus;

  /// Decoration id of the `selection-anchor` tracked range, or null when no
  /// anchor is set. Mirrors `SelectionAnchorController.decorationId`.
  String? _selectionAnchorDecorationId;

  /// `contrib/inPlaceReplace`: the `valueSetReplacement` highlight range and
  /// its 350 ms removal timer.
  Range? _inPlaceReplaceHighlight;
  Timer? _inPlaceReplaceHighlightTimer;

  /// `standalone/browser/inspectTokens`: whether the token inspector overlay
  /// is open. The view renders the inspector; its lifetime is owned here so
  /// Escape, language changes and view disposal close it consistently.
  bool _inspectTokensVisible = false;
  final List<MonacoEditorListener> _listeners = <MonacoEditorListener>[];
  final List<void Function(String message)> _announcementListeners =
      <void Function(String message)>[];
  final Map<String, _CommandEntry> _commands = <String, _CommandEntry>{};
  final Map<String, MonacoCommandMetadata> _customMetadata =
      <String, MonacoCommandMetadata>{};

  /// Set while the controller itself is applying an edit and will publish the
  /// resulting selection itself. Prevents the document listener from emitting
  /// a half-finished state between buffer mutation and cursor restore.
  bool _suspendModelSync = false;
  bool _userCommandActive = false;

  /// Model decoration changes observed while a content edit is in flight.
  /// They are folded into the content notification instead of producing a
  /// second event, mirroring upstream where `onDidChangeModelContent` and
  /// `onDidChangeModelDecorations` fire for the same edit as separate events
  /// but the Dart port publishes one aggregated [MonacoEditorChange].
  bool _pendingDecorationChange = false;

  /// Document version last observed by the content listener; lets
  /// [_handleModelDecorationsChanged] distinguish a content edit (deferred)
  /// from a pure decoration change (emitted immediately).
  int _lastKnownVersionId = 0;
  final MonacoMessageController _messageController = MonacoMessageController();
  final List<void Function()> _attemptReadOnlyEditListeners =
      <void Function()>[];
  /// Listeners for
  /// [MonacoEditorController.addReachedMaxCursorCountListener].
  final List<void Function(int multiCursorLimit)>
      _reachedMaxCursorCountListeners = <void Function(int multiCursorLimit)>[];
  final List<void Function(MonacoPasteEvent event)> _didPasteListeners =
      <void Function(MonacoPasteEvent event)>[];
  SnippetSession? _snippetSession;
  /// Port of upstream `SnippetController2._modelVersionId`
  /// (`snippetController2.ts:72,154,236-240`): the model's alternative version
  /// id when the current session started. When a later selection/content
  /// state re-reads the same id (undo back to the "before" state), the session
  /// is cancelled. `-1` mirrors upstream's "no session" sentinel.
  int _snippetModelVersionId = -1;
  /// Upstream `_choiceCompletions` (`snippetController2.ts:75,220`): the
  /// `snippetChoiceCompletions` holder built by `insertSnippet` when the
  /// session has a choice placeholder, plus the `CompletionService` the
  /// registration goes into (see [MonacoEditorController.completionService]).
  SnippetChoiceCompletions? _choiceCompletions;
  /// Upstream `_currentChoice` (`snippetController2.ts:74`): the options list
  /// of the choice the picker was last shown for. Compared by identity like
  /// upstream's `_currentChoice !== activeChoice.choice` (`:277`), because
  /// every placeholder occurrence carries its own `List<String>` (the port's
  /// counterpart of the `Choice` marker of one placeholder).
  List<String>? _currentChoice;
  /// Upstream `showSimpleSuggestions` seam, see
  /// [MonacoEditorController.onShowSnippetChoiceSuggestions].
  void Function()? _onShowSnippetChoiceSuggestions;
  /// Upstream `languageFeaturesService.completionProvider`
  /// (`snippetController2.ts:211`).
  CompletionService? _completionService;
  /// Upstream `_doInsert` clears `_snippetListener` while inserting so the
  /// in-flight edits/selection updates do not cancel the session
  /// (`snippetController2.ts:140-142`). This counter ports that: greater than
  /// zero while a snippet insertion (merge or fresh start) is applying its
  /// edits, so [_updateSnippetStateOnChange] is a no-op.
  int _snippetStateUpdatesSuspended = 0;
  /// Controller-owned port of upstream's `SuggestController`-owned
  /// `OvertypingCapturer`; see [snippetOvertypingCapturer].
  final SnippetOvertypingCapturer _snippetOvertypingCapturer =
      SnippetOvertypingCapturer();
  String? _activeCommandId;
  String? _editGroupType;
  /// 1:1: `CursorsController._prevEditOperationType` (`cursor.ts:41`),
  /// initialized to `EditOperationType.Other` (`cursor.ts:57`).
  ///
  /// Unlike [_editGroupType], which every `pushStackElement` clears (the
  /// port's group-tag heuristic), this field survives pushes exactly like
  /// upstream: `cursor.ts:386` writes it after each executed edit operation
  /// and `cursor.ts:361`/`:389`'s pushes never touch it. It is reset only
  /// where upstream resets (`cursor.ts:255`).
  EditOperationType _prevEditOperationType = EditOperationType.other;

  /// True while an `EditOperationResult.followUp` (`cursor.ts:393-394`) is
  /// applying its own edit. Upstream's recursion goes straight from
  /// `_executeEditOperation` into `CommandExecutor.executeCommands`
  /// (`cursor.ts:394`) and never re-enters `typeWithInterceptors`
  /// (`cursorTypeOperations.ts:165-187`), so the typing interceptors below
  /// must stay out of the follow-up's edit — in particular
  /// `AutoIndentOperation`, which the port runs from the same place.
  /// The flag is false at every other time, so no other call site changes.
  bool _followUpEditActive = false;
  ViewModel? _viewModel;
  final List<_CursorHistoryEntry> _cursorUndoStack = <_CursorHistoryEntry>[];
  final List<_CursorHistoryEntry> _cursorRedoStack = <_CursorHistoryEntry>[];
  List<Selection> _lastCursorSelection = const <Selection>[];
  bool _replayingCursorHistory = false;
  double Function()? _cursorHistoryReadScrollTop;
  double Function()? _cursorHistoryReadScrollLeft;
  void Function(double scrollTop, double scrollLeft)?
  _cursorHistoryRestoreScroll;
  ColumnSelectData? _columnSelectData;
  List<Selection>? _columnSelectLastSelections;
  bool _preserveColumnSelectData = false;

  // The clipboard metadata (`isFromEmptySelection` / `isBlock` /
  // `multicursorText` — upstream `ClipboardStoredMetadata`,
  // `clipboardUtils.ts:116-123`) is no longer kept per controller: copy and
  // cut write it to the process-wide
  // `InMemoryClipboardMetadataManager.INSTANCE` (`clipboardUtils.ts:83-104`)
  // and paste reads it back, so a copy in one editor survives into a paste
  // in another. See `_writeClipboard` / `_paste`.

  /// `text/html` flavour of the last clipboard write (see [lastCopiedHtml]).
  String? _lastCopiedHtml;

  /// Theme/font/colour context for copy-with-syntax-highlighting.
  MonacoRichTextCopyStyle? _richTextCopyStyle;

  String Function()? _readFindText;
  void Function(String text)? _writeFindText;

  /// Smart select (`SmartSelectController._state`): one `SelectionRanges`
  /// stack per cursor, built once by the first expand/shrink and dropped when
  /// a cursor moves.
  List<_SmartSelectRanges>? _smartSelectState;

  /// The cursor positions that produced [_smartSelectState] (upstream
  /// `onDidChangeCursorPosition` compares the position the listener saw).
  List<Position>? _smartSelectPositions;

  /// Set while smart select applies its own selection, so the update does not
  /// forget the state it just moved through.
  bool _smartSelectIgnoreSelection = false;
  bool _disposed = false;
  int? _detectedTabSize;
  bool? _detectedInsertSpaces;

  /// Content of the document as of the last delivered content event. Used to
  /// map cursor positions through programmatic/external model edits.
  String _lastKnownValue = '';

  /// Closing characters that were inserted by auto-closing. Upstream tracks
  /// these as model decorations (`AutoClosedAction`); we keep their offsets
  /// and transform them through every content change.
  final List<_AutoClosedPair> _autoClosedPairs = <_AutoClosedPair>[];

  // ---------------------------------------------------------------------------
  // Reads / simple state
  // ---------------------------------------------------------------------------

  @override
  Document get model => _document;

  @override
  String get value => _document.getValue();

  @override
  String get languageId => _languageId;

  @override
  MonacoClipboard? get clipboard => _clipboard;

  @override
  LanguageConfiguration? get languageConfiguration =>
      _currentLanguageConfiguration();

  @override
  CursorConfiguration get cursorConfiguration {
    _checkNotDisposed();
    return _cursorConfiguration ??= CursorConfiguration(
      languageId: _languageId,
      languageConfigurationService: _languageConfigurationService,
      options: _options,
      tabSize: tabSize,
      insertSpaces: insertSpaces,
      // The controller owns the service dispatch so it can refresh the
      // snapshot before notifying its own listeners, like the view model
      // (`viewModelImpl.ts:88,528-536`).
      listenToService: false,
    );
  }

  @override
  WordAtPosition? getConfiguredWordAtPosition(Position position) {
    _checkNotDisposed();
    // `codeEditorWidget.ts:465-470` reads `EditorOption.wordSeparators` and
    // `EditorOption.wordSegmenterLocales` from the editor's option store; the
    // port's typed `wordSeparators` field and the `extraOptions`-backed
    // `CursorConfiguration.wordSegmenterLocales` are the same two values.
    return word_ops.getConfiguredWordAtPosition(
      _document,
      position,
      wordSeparators: _options.wordSeparators,
      wordSegmenterLocales: cursorConfiguration.wordSegmenterLocales,
    );
  }

  @override
  int statusbarColumnOf(Position position) {
    _checkNotDisposed();
    // `codeEditorWidget.ts:657`: `model.validatePosition(rawPosition)` first,
    // so an out-of-range line/column reads the clamped position's line.
    final Position validated = _validatePosition(
      position.lineNumber,
      position.column,
    );
    // `codeEditorWidget.ts:658-660`: tabSize from the model options, line
    // content from the validated position's line.
    return toStatusbarColumn(
      _document.getLineContent(validated.lineNumber),
      validated.column,
      tabSize,
    );
  }

  /// The resolved configuration for the current language through
  /// [_languageConfigurationService] (`cursorCommon.ts:157-217` reads the
  /// service, not the registry).
  ///
  /// The service resolves an unregistered language to an empty configuration
  /// (`languageConfigurationRegistry.ts:131-136`); the port's public
  /// [languageConfiguration] contract has always been `null` when the language
  /// has no registration, so that case is kept here. Any registered language
  /// reads the service's cached [ResolvedLanguageConfiguration] (including
  /// `editor.language.brackets` overrides).
  LanguageConfiguration? _currentLanguageConfiguration() {
    if (!_languageConfigurations.languageIds.contains(_languageId)) {
      return null;
    }
    return _languageConfigurationService
        .getLanguageConfiguration(_languageId)
        .underlyingConfig;
  }

  @override
  LanguageConfigurationService get languageConfigurationService =>
      _languageConfigurationService;

  @override
  LanguageConfigurationRegistry get languageConfigurationRegistry =>
      _languageConfigurations;

  @override
  LanguageTokenizationRegistry? get tokenizationRegistry =>
      _tokenizationRegistry;

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) {
    final int lineCount = _document.getLineCount();
    final int line = lineNumber.clamp(1, lineCount);
    final int clampedColumn = column.clamp(1, _document.getLineMaxColumn(line));
    final int offset = clampedColumn - 1;
    final LanguageTokenizationRegistry? registry = _tokenizationRegistry;
    final TokenizationSupport? support = registry?.supportFor(_languageId);
    if (registry == null || support == null) return _languageId;
    List<TokenizedToken>? tokens;
    // Bound `ITextModel.tokenization` (`TextModelTokenization`), the port's
    // equivalent of upstream's token store read (`getLineTokens` after
    // `forceTokenization`). Only the requested line is forced/read, like
    // `_reindentLineTokensProvider`.
    final TextModelTokenization? model = _viewModel?.model.tokenization;
    if (model != null && model.tokenizationSupport != null) {
      try {
        model.forceTokenization(line);
        tokens = model.getLineTokensWithoutTokenizing(line).tokens;
      } catch (_) {
        return _languageId;
      }
    } else {
      // Headless fallback: walk lines `1..line` with the registry's safe line
      // tokenizer (`safeTokenizeLine` catches tokenizer failures, applies the
      // line limit and the null-tokenizer fallback).
      TokenizerState? state;
      for (int current = 1; current <= line; current++) {
        final TokenizationLineResult result = registry.safeTokenizeLine(
          _document.getLineContent(current),
          languageId: _languageId,
          state: state,
        );
        if (current == line) tokens = result.tokens;
        state = result.endState;
      }
    }
    if (tokens != null) {
      for (final TokenizedToken token in tokens) {
        if (offset >= token.startIndex && offset < token.endIndex) {
          return _languageIdForTokenPostfix(token.language);
        }
      }
      // `LineTokens.findIndexInTokensArray` (`lineTokens.ts:64-86`): an offset
      // at (or past) the last token's end — the line-end column,
      // `getLineMaxColumn` — resolves to the last token, so upstream's
      // `getLanguageIdAtPosition` reports that token's language there too.
      if (tokens.isNotEmpty && offset >= tokens.last.endIndex) {
        return _languageIdForTokenPostfix(tokens.last.language);
      }
    }
    return _languageId;
  }

  /// Maps the port's [TokenizedToken.language] postfix back to an embedded
  /// language id for [getLanguageIdAtPosition].
  ///
  /// The port's classic token stream records the tokenizer's postfix
  /// (`TokenizationSupport.tokenPostfix`, for example `css`, `js`, `ts`)
  /// instead of upstream's encoded `LanguageId` in the token metadata. The
  /// current language's own postfix (including the empty plaintext postfix)
  /// means the token belongs to the top-level language. Otherwise an exact
  /// registered language-id match wins, then the registered language whose
  /// support owns that postfix (this is how HTML's embedded `js` tokens map
  /// to `javascript`); when nothing matches, the token is treated as the
  /// top-level language.
  String _languageIdForTokenPostfix(String postfix) {
    if (postfix.isEmpty) return _languageId;
    final LanguageTokenizationRegistry? registry = _tokenizationRegistry;
    if (registry == null) return _languageId;
    final TokenizationSupport? own = registry.supportFor(_languageId);
    if (own == null || postfix == own.tokenPostfix) return _languageId;
    if (registry.isRegistered(postfix) &&
        registry.supportFor(postfix)?.tokenPostfix == postfix) {
      return postfix;
    }
    for (final String id in registry.registeredLanguageIds) {
      if (id == _languageId) continue;
      if (registry.supportFor(id)?.tokenPostfix == postfix) return id;
    }
    return _languageId;
  }

  @override
  FindController? get findController => _findController;

  @override
  set findController(FindController? value) {
    _findController = value;
  }

  @override
  set tokenizationRegistry(LanguageTokenizationRegistry? value) {
    if (identical(value, _tokenizationRegistry)) return;
    final void Function(TokenizationSupportChangedEvent)? previous =
        _tokenizationChangeListener;
    if (previous != null) {
      _tokenizationRegistry?.removeChangeListener(previous);
    }
    _tokenizationRegistry = value;
    _tokenizationChangeListener = null;
    if (value != null) {
      final void Function(TokenizationSupportChangedEvent) listener =
          (TokenizationSupportChangedEvent event) {
            // `inspectTokens.ts:49`: `this._register(TokenizationRegistry.
            // onDidChange((e) => this.stop()))` — any support change closes the
            // widget. `handleChange` re-enters only if a listener throws, so it
            // is safe to hide here.
            if (_disposed) return;
            if (_inspectTokensVisible) hideInspectTokens();
          };
      value.addChangeListener(listener);
      _tokenizationChangeListener = listener;
    }
  }

  @override
  MonacoRichTextCopyStyle? get richTextCopyStyle => _richTextCopyStyle;

  @override
  set richTextCopyStyle(MonacoRichTextCopyStyle? value) {
    _richTextCopyStyle = value;
  }

  @override
  String Function()? get readFindText => _readFindText;

  @override
  set readFindText(String Function()? value) {
    _readFindText = value;
  }

  @override
  void Function(String text)? get writeFindText => _writeFindText;

  @override
  set writeFindText(void Function(String text)? value) {
    _writeFindText = value;
  }

  @override
  String? get lastCopiedHtml => _lastCopiedHtml;

  @override
  set languageId(String value) {
    _checkNotDisposed();
    if (value == _languageId) return;
    final bool wasInspecting = _inspectTokensVisible;
    _inspectTokensVisible = false;
    _languageId = value;
    // `viewModelImpl.ts:534-537`: a model language change recreates the
    // cursor configuration for the new language.
    _cursorConfiguration?.update(languageId: value);
    // Upstream `TextModel.setLanguage` (`textModel.ts:2089-2102`) updates the
    // model's language id through the tokenization part, so
    // `onDidChangeLanguage` and the language-configuration filter see the new
    // id. The projection's `TextModel` wraps the same `Document`; keep it in
    // sync.
    _viewModel?.model.setLanguage(value);
    // `InspectTokensController` stops on `onDidChangeModelLanguage`.
    _emit(language: true, inspectTokens: wasInspecting);
  }

  @override
  MonacoEditorOptions get options => _options;

  @override
  set options(MonacoEditorOptions value) {
    _checkNotDisposed();
    if (value == _options) return;
    final bool unusualLineTerminatorsChanged =
        value.unusualLineTerminators != _options.unusualLineTerminators;
    _options = value;
    _detectIndentation();
    // `viewModelImpl.ts:313-316`: `CursorConfiguration.shouldRecreate(e)`
    // rebuilds the snapshot for cursor-relevant option changes.
    _cursorConfiguration?.update(
      options: value,
      tabSize: tabSize,
      insertSpaces: insertSpaces,
    );
    _lastTabMovesFocus =
        value.tabFocusMode || MonacoTabFocus.instance.tabFocusMode;
    _emit(options: true);
    // Upstream `UnusualLineTerminatorsDetector` re-checks when
    // `EditorOption.unusualLineTerminators` changes.
    if (unusualLineTerminatorsChanged) {
      if (value.unusualLineTerminators == MonacoUnusualLineTerminators.auto &&
          _pendingUnusualLineTerminatorsPrompt != null) {
        // Switching from prompt to auto while a prompt is unanswered: the
        // prompt can no longer decide anything, so run the removal now.
        _pendingUnusualLineTerminatorsPrompt = null;
        unawaited(checkForUnusualLineTerminators());
      } else {
        _scheduleUnusualLineTerminatorsCheck();
      }
    }
  }

  @override
  bool get readOnly => _options.readOnly;

  @override
  MonacoMessageController get messageController => _messageController;

  @override
  void addAttemptReadOnlyEditListener(void Function() listener) {
    _attemptReadOnlyEditListeners.add(listener);
  }

  @override
  void removeAttemptReadOnlyEditListener(void Function() listener) {
    _attemptReadOnlyEditListeners.remove(listener);
  }

  @override
  void addReachedMaxCursorCountListener(
    void Function(int multiCursorLimit) listener,
  ) {
    _reachedMaxCursorCountListeners.add(listener);
  }

  @override
  void removeReachedMaxCursorCountListener(
    void Function(int multiCursorLimit) listener,
  ) {
    _reachedMaxCursorCountListeners.remove(listener);
  }

  @override
  void addDidPasteListener(void Function(MonacoPasteEvent event) listener) {
    _didPasteListeners.add(listener);
  }

  @override
  void removeDidPasteListener(void Function(MonacoPasteEvent event) listener) {
    _didPasteListeners.remove(listener);
  }

  @override
  void reportReadOnlyEditAttempt() => _notifyAttemptReadOnlyEdit();

  @override
  void addAnnouncementListener(void Function(String message) listener) {
    _announcementListeners.add(listener);
  }

  /// Delivers [message] to the announcement listeners without the editor view
  /// (upstream `aria.status` writes to the editor's live region, which the
  /// view owns; a view without a `FlutterView` still reaches hosts through
  /// this seam).
  @override
  void announceStatus(String message) => _announce(message);

  @override
  void removeAnnouncementListener(void Function(String message) listener) {
    _announcementListeners.remove(listener);
  }

  @override
  void addLanguageConfigurationChangeListener(void Function() listener) {
    _languageConfigurationListeners.add(listener);
  }

  @override
  void removeLanguageConfigurationChangeListener(void Function() listener) {
    _languageConfigurationListeners.remove(listener);
  }

  /// Upstream `TextModel` forwards a language-configuration change affecting
  /// its language to `onDidChangeLanguageConfiguration`
  /// (`textModel.ts:408-411`, `tokenizationTextModelPart.ts:127-131`). The
  /// controller subscribes to `languageConfigurationService.onDidChange` and
  /// filters with `e.affects(languageId)` (`:129`): a global event (null or
  /// empty language id) reaches every language, a language-scoped event only
  /// its own language.
  void _handleLanguageConfigurationServiceChanged(
    LanguageConfigurationServiceChangeEvent event,
  ) {
    if (_disposed || !event.affects(_languageId)) return;
    // `viewModelImpl.ts:528-536`: the cursor configuration is recreated
    // before the language-configuration change reaches view consumers, so
    // listeners observe the refreshed snapshot.
    _cursorConfiguration?.refresh();
    // Work on a snapshot so a listener may add/remove listeners safely.
    for (final void Function() listener
        in List<void Function()>.of(_languageConfigurationListeners)) {
      listener();
    }
  }

  /// Upstream `aria.alert`: notifies accessibility listeners. The editor view
  /// forwards these to `SemanticsService.announce`.
  void _announce(String message) {
    for (final void Function(String) listener in List<void Function(String)>.of(
      _announcementListeners,
    )) {
      listener(message);
    }
  }

  @override
  void setModel(Document model, {String? languageId}) {
    _checkNotDisposed();
    final bool languageChanged =
        languageId != null && languageId != _languageId;
    if (identical(model, _document)) {
      if (languageChanged) this.languageId = languageId;
      return;
    }
    final Document old = _document;
    final bool disposeOld = _ownsDocument;
    _document.removeDecorationListener(_handleModelDecorationsChanged);
    // End sessions whose state/decorations belong to the old model
    // (`onDidChangeModel` resets the anchor context key and stops the other
    // model-bound contributions).
    final String? anchorId = _selectionAnchorDecorationId;
    _selectionAnchorDecorationId = null;
    if (anchorId != null) {
      old.deltaDecorations(<String>[anchorId], const <DecorationSpec>[]);
    }
    _wordHighlighter.stop();
    _linkedEditing.cancel();
    // Upstream `SnippetController2` listens to `onDidChangeModel(() =>
    // this.cancel())` (`snippetController2.ts:226`): switching the model
    // cancels the active snippet session.
    if (_snippetSession != null) {
      final SnippetSession session = _snippetSession!;
      _cancelSnippetSession(session);
    }
    _messageController.closeMessage();
    _inPlaceReplaceHighlightTimer?.cancel();
    _inPlaceReplaceHighlightTimer = null;
    _inPlaceReplaceHighlight = null;
    _inspectTokensVisible = false;
    _pendingUnusualLineTerminatorsPrompt = null;
    _document.removeContentListener(_documentListener);
    _document = model;
    _ownsDocument = false;
    if (languageId != null) _languageId = languageId;
    _cursors = CursorCollection(_document);
    // `cursor.ts:255` — swapping the model is the `Flush` content change:
    // the previous operation type does not carry over.
    _prevEditOperationType = EditOperationType.other;
    _lastCursorSelection = _cursors.selections;
    _lastKnownValue = _document.getValue();
    _lastKnownVersionId = _document.getVersionId();
    _mightContainUnusualLineTerminators = containsUnusualLineTerminators(
      _lastKnownValue,
    );
    // The old projection's tokenization part was bound to this controller's
    // registry by `attachViewModel`; the view rebuilds (and re-attaches) a new
    // one after this event, so detach the stale subscription first.
    _viewModel?.model.tokenization.unbindLanguageConfigurationRegistry();
    _viewModel = null;
    _document.addContentListener(_documentListener);
    _document.addDecorationListener(_handleModelDecorationsChanged);
    _detectIndentation();
    // `viewModelImpl.ts:530-538`: language and model-option changes recreate
    // the cursor configuration; the controller's effective tab/indent values
    // are re-derived by `_detectIndentation` above.
    _cursorConfiguration?.update(
      languageId: _languageId,
      tabSize: tabSize,
      insertSpaces: insertSpaces,
    );
    _emit(
      content: true,
      selection: true,
      decorations: true,
      language: languageChanged,
      model: true,
    );
    if (disposeOld) old.dispose();
  }

  /// `ReadOnlyMessageController._onDidAttemptReadOnlyEdit`: shows
  /// `editor.readOnlyMessage`, or the upstream default, at the primary cursor.
  /// Then fires `onDidAttemptReadOnlyEdit` listeners.
  void _notifyAttemptReadOnlyEdit() {
    if (!_options.readOnly || _disposed) return;
    final String? configured = _options.readOnlyMessage;
    final String message = configured != null && configured.isNotEmpty
        ? configured
        : kReadOnlyEditorDefaultMessage;
    _messageController.showMessage(
      message,
      _cursors.primarySelection.getPosition(),
    );
    for (final void Function() listener in List<void Function()>.of(
      _attemptReadOnlyEditListeners,
    )) {
      listener();
    }
  }

  @override
  int get tabSize => _detectedTabSize ?? _options.tabSize;

  @override
  bool get insertSpaces => _detectedInsertSpaces ?? _options.insertSpaces;

  void _detectIndentation() {
    if (!_options.detectIndentation) {
      _detectedTabSize = null;
      _detectedInsertSpaces = null;
      return;
    }
    final ({int tabSize, bool insertSpaces}) guessed = _guessIndentation(
      _document,
      _options.tabSize,
      _options.insertSpaces,
    );
    _detectedTabSize = guessed.tabSize;
    _detectedInsertSpaces = guessed.insertSpaces;
  }

  /// 1:1 port of `guessIndentation` (`indentationGuesser.ts:105-211`):
  /// scan at most the first 10k lines, count tab-indented vs space-indented
  /// lines, vote for a tab size among `[2, 4, 6, 8, 3, 5, 7]` using the
  /// indentation deltas between consecutive non-empty lines, and prefer 2 over
  /// 4 when 2 has at least two thirds of 4's occurrences.
  static ({int tabSize, bool insertSpaces}) _guessIndentation(
    Document source,
    int defaultTabSize,
    bool defaultInsertSpaces,
  ) {
    const List<int> allowedTabSizeGuesses = <int>[2, 4, 6, 8, 3, 5, 7];
    const int maxAllowedTabSizeGuess = 8;
    final int linesCount = source.getLineCount() < 10000
        ? source.getLineCount()
        : 10000;
    int linesIndentedWithTabsCount = 0;
    int linesIndentedWithSpacesCount = 0;
    String previousLineText = '';
    int previousLineIndentation = 0;
    final List<int> spacesDiffCount = List<int>.filled(9, 0);

    for (int lineNumber = 1; lineNumber <= linesCount; lineNumber++) {
      final String currentLineText = source.getLineContent(lineNumber);
      bool currentLineHasContent = false;
      int currentLineIndentation = 0;
      int currentLineSpacesCount = 0;
      int currentLineTabsCount = 0;
      for (int j = 0; j < currentLineText.length; j++) {
        final int charCode = currentLineText.codeUnitAt(j);
        if (charCode == 0x09) {
          currentLineTabsCount++;
        } else if (charCode == 0x20) {
          currentLineSpacesCount++;
        } else {
          currentLineHasContent = true;
          currentLineIndentation = j;
          break;
        }
      }
      if (!currentLineHasContent) continue;
      if (currentLineTabsCount > 0) {
        linesIndentedWithTabsCount++;
      } else if (currentLineSpacesCount > 1) {
        linesIndentedWithSpacesCount++;
      }
      final ({int spacesDiff, bool looksLikeAlignment}) diff =
          _spacesDiffBetweenLines(
            previousLineText,
            previousLineIndentation,
            currentLineText,
            currentLineIndentation,
          );
      if (diff.looksLikeAlignment) {
        if (!(defaultInsertSpaces && defaultTabSize == diff.spacesDiff)) {
          continue;
        }
      }
      if (diff.spacesDiff <= maxAllowedTabSizeGuess) {
        spacesDiffCount[diff.spacesDiff]++;
      }
      previousLineText = currentLineText;
      previousLineIndentation = currentLineIndentation;
    }

    bool insertSpaces = defaultInsertSpaces;
    if (linesIndentedWithTabsCount != linesIndentedWithSpacesCount) {
      insertSpaces = linesIndentedWithTabsCount < linesIndentedWithSpacesCount;
    }
    int tabSize = defaultTabSize;
    if (insertSpaces) {
      int tabSizeScore = 0;
      for (final int possibleTabSize in allowedTabSizeGuesses) {
        final int possibleTabSizeScore = spacesDiffCount[possibleTabSize];
        if (possibleTabSizeScore > tabSizeScore) {
          tabSizeScore = possibleTabSizeScore;
          tabSize = possibleTabSize;
        }
      }
      if (tabSize == 4 &&
          spacesDiffCount[4] > 0 &&
          spacesDiffCount[2] > 0 &&
          spacesDiffCount[2] >= spacesDiffCount[4] * 2 / 3) {
        tabSize = 2;
      }
    }
    return (tabSize: tabSize, insertSpaces: insertSpaces);
  }

  /// 1:1 `spacesDiff` (`indentationGuesser.ts:24-93`).
  static ({int spacesDiff, bool looksLikeAlignment}) _spacesDiffBetweenLines(
    String a,
    int aLength,
    String b,
    int bLength,
  ) {
    int i;
    for (i = 0; i < aLength && i < bLength; i++) {
      if (a.codeUnitAt(i) != b.codeUnitAt(i)) break;
    }
    int aSpacesCnt = 0;
    int aTabsCount = 0;
    for (int j = i; j < aLength; j++) {
      if (a.codeUnitAt(j) == 0x20) {
        aSpacesCnt++;
      } else {
        aTabsCount++;
      }
    }
    int bSpacesCnt = 0;
    int bTabsCount = 0;
    for (int j = i; j < bLength; j++) {
      if (b.codeUnitAt(j) == 0x20) {
        bSpacesCnt++;
      } else {
        bTabsCount++;
      }
    }
    if (aSpacesCnt > 0 && aTabsCount > 0) {
      return (spacesDiff: 0, looksLikeAlignment: false);
    }
    if (bSpacesCnt > 0 && bTabsCount > 0) {
      return (spacesDiff: 0, looksLikeAlignment: false);
    }
    final int tabsDiff = (aTabsCount - bTabsCount).abs();
    final int spacesDiff = (aSpacesCnt - bSpacesCnt).abs();
    if (tabsDiff == 0) {
      bool looksLikeAlignment = false;
      if (spacesDiff > 0 &&
          0 <= bSpacesCnt - 1 &&
          bSpacesCnt - 1 < a.length &&
          bSpacesCnt < b.length) {
        if (b.codeUnitAt(bSpacesCnt) != 0x20 &&
            a.codeUnitAt(bSpacesCnt - 1) == 0x20) {
          if (a.codeUnitAt(a.length - 1) == 0x2C) {
            looksLikeAlignment = true;
          }
        }
      }
      return (spacesDiff: spacesDiff, looksLikeAlignment: looksLikeAlignment);
    }
    if (spacesDiff % tabsDiff == 0) {
      return (spacesDiff: spacesDiff ~/ tabsDiff, looksLikeAlignment: false);
    }
    return (spacesDiff: 0, looksLikeAlignment: false);
  }

  @override
  Selection get primarySelection => _cursors.primarySelection;

  @override
  List<Selection> get selections => _cursors.selections;

  @override
  void setSelections(List<Selection> selections) {
    _checkNotDisposed();
    final List<Selection> before = _cursors.selections;
    _setCursorStates(selections);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true);
    }
  }

  /// Upstream `CursorConfiguration.multiCursorLimit` (`cursorCommon.ts:69`),
  /// read from the cached [cursorConfiguration] snapshot so a live option
  /// change reaches the next cursor set: upstream recreates the snapshot when
  /// `EditorOption.multiCursorLimit` changes (`cursorCommon.ts:94`), and the
  /// value itself comes from
  /// `EditorIntOption multiCursorLimit, 'multiCursorLimit', 10000, 1, 100000`
  /// (`editorOptions.ts:6662-6663`).
  ///
  /// Upstream's `EditorIntOption.validate` clamp
  /// (`editorOptions.ts:1320-1322` → `clampedInt` `:1286-1297`) now lives
  /// where the port reads the option (`cursor_configuration.dart`
  /// `_clampedIntOption`), so — like upstream's cursor layer, which reads
  /// `cursorConfig.multiCursorLimit` straight (`cursor.ts:125`) — this
  /// getter needs no clamp of its own.
  int get _multiCursorLimit => cursorConfiguration.multiCursorLimit;

  /// The port's mirror of the truncation at the top of `Cursor.setStates`
  /// (`common/cursor/cursor.ts:122-128`): upstream slices the incoming state
  /// array to its FIRST `multiCursorLimit` entries *before*
  /// `CursorCollection.setStates` / `normalize` run and only then reports
  /// `reachedMaxCursorCount`.
  ///
  /// Every whole-cursor-set replacement in this controller funnels through
  /// here, exactly as every upstream replacement funnels through
  /// `Cursor.setStates` (upstream `CursorCollection.setSelections`
  /// `cursorCollection.ts:97-99` has no caller outside that class). The port's
  /// `CursorCollection` preserves the order it is handed — its `_normalize`
  /// (`cursor_collection.dart:252-317`) merges only and never re-sorts — so
  /// the kept states are the head of the caller's list, matching upstream's
  /// `states.slice(0, multiCursorLimit)`. Callers whose list is a 1:1 mapping
  /// of the current cursors can never exceed the limit once the invariant
  /// holds, so they are unaffected.
  ///
  /// A slice reports the truncation through [_reportReachedMaxCursorCount],
  /// the port's `reachedMaxCursorCount` seam.
  void _setCursorStates(List<Selection> selections) {
    final int limit = _multiCursorLimit;
    if (selections.length <= limit) {
      _cursors.setSelections(selections);
      return;
    }
    final List<Selection> before = _cursors.selections;
    _cursors.setSelections(selections.sublist(0, limit));
    _reportReachedMaxCursorCount(before);
  }

  /// Publishes a truncation to the [addReachedMaxCursorCountListener]
  /// listeners — the port's equivalent of upstream's warning prompt
  /// (`codeEditorWidget.ts:1813-1837`; see the interface docs).
  ///
  /// [before] is the selection list from before the replacement. Upstream
  /// computes the flag in `Cursor.setStates` (`cursor.ts:122-128`) but only
  /// delivers it on a `CursorStateChangedEvent`, which
  /// `_emitStateChangedIfNecessary` (`cursor.ts:411-433`) emits when — and
  /// only when — the state changed: `:413-416` returns early when nothing
  /// changed and `:424-431` carries `reachedMaxCursorCount` out, so a
  /// truncation whose head equals the current state produces no event and
  /// no prompt. [before] applies that same gate here.
  void _reportReachedMaxCursorCount(List<Selection> before) {
    if (_disposed) return;
    if (Selection.selectionsArrEqual(before, _cursors.selections)) return;
    for (final void Function(int multiCursorLimit) listener
        in List<void Function(int multiCursorLimit)>.of(
          _reachedMaxCursorCountListeners,
        )) {
      listener(_multiCursorLimit);
    }
  }

  @override
  void attachViewModel(ViewModel? viewModel) {
    if (identical(_viewModel, viewModel)) return;
    // A view model owns a `TextModel` that wraps the edited `Document`. That
    // model's tokenization part is the port's `ITokenizationTextModelPart`,
    // whose upstream `TextModel` subscribes to
    // `languageConfigurationService.onDidChange` for its whole lifetime
    // (`textModel.ts:408-411`). Bind it here so every mounted projection of
    // this controller (standalone editor, plain view, diff pane) gets the
    // model-level subscription, and detach the previous projection's.
    _viewModel?.model.tokenization.unbindLanguageConfigurationRegistry();
    _viewModel = viewModel;
    if (viewModel == null) return;
    // The editor's language id and the model's language id are the same thing
    // upstream (`TextModel` is the editor's model). The port's view model wraps
    // the shared `Document` in a fresh `TextModel` defaulting to `plaintext`;
    // sync it before binding so `e.affects(languageId)` matches the editor's
    // language (`TextModel.setLanguage` also resets tokens like upstream).
    viewModel.model.setLanguage(_languageId);
    viewModel.model.tokenization.bindLanguageConfigurationService(
      _languageConfigurationService,
    );
  }

  @override
  void attachCursorHistoryScroll({
    double Function()? readTop,
    double Function()? readLeft,
    void Function(double scrollTop, double scrollLeft)? restore,
  }) {
    _cursorHistoryReadScrollTop = readTop;
    _cursorHistoryReadScrollLeft = readLeft;
    _cursorHistoryRestoreScroll = restore;
  }

  // ---------------------------------------------------------------------------
  // Selection anchor (`contrib/anchorSelect/browser/anchorSelect.ts`)
  // ---------------------------------------------------------------------------

  @override
  Position? get selectionAnchor {
    final String? id = _selectionAnchorDecorationId;
    if (id == null) return null;
    return _document.getDecorationRange(id)?.getStartPosition();
  }

  @override
  bool get selectionAnchorSet => selectionAnchor != null;

  @override
  void setSelectionAnchor() {
    _checkNotDisposed();
    // Upstream `editor.getPosition()`: the primary cursor's active end.
    final Position position = _cursors.primarySelection.getPosition();
    final String? previous = _selectionAnchorDecorationId;
    final List<String> ids = _document.deltaDecorations(
      <String>[if (previous != null) previous],
      <DecorationSpec>[
        DecorationSpec(
          range: Range(
            position.lineNumber,
            position.column,
            position.lineNumber,
            position.column,
          ),
          options: const DecorationOptionsLike(
            className: 'selection-anchor',
            // Upstream `TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges`:
            // typing at the anchor moves it after the inserted text, just like
            // a cursor; edits before/after shift or leave it in place.
            stickiness: TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
          ),
        ),
      ],
    );
    _selectionAnchorDecorationId = ids.first;
    _emit(decorations: true);
    // Upstream `alert(localize('anchorSet', "Anchor set at {0}:{1}", ...))`.
    _announce('Anchor set at ${position.lineNumber}:${position.column}');
  }

  @override
  void goToSelectionAnchor() {
    _checkNotDisposed();
    final Position? anchor = selectionAnchor;
    if (anchor == null) return;
    // Upstream `editor.setPosition(anchorPosition.getStartPosition())`:
    // collapses every cursor onto the anchor.
    setSelections(<Selection>[Selection.collapsed(anchor)]);
    // Accessibility announcement for the jump (the port extends upstream's
    // set-only `alert` to the navigation command so screen-reader users hear
    // where the anchor moved the caret).
    _announce('Anchor at ${anchor.lineNumber}:${anchor.column}');
  }

  @override
  void selectFromAnchorToCursor() {
    _checkNotDisposed();
    final Position? anchor = selectionAnchor;
    if (anchor == null) return;
    final Position cursor = _cursors.primarySelection.getPosition();
    // `Selection.fromPositions(anchor, cursor)` keeps the anchor as the
    // selection anchor and the cursor as the active end, even when the cursor
    // is before the anchor (a reversed selection).
    setSelections(<Selection>[
      Selection(
        anchor.lineNumber,
        anchor.column,
        cursor.lineNumber,
        cursor.column,
      ),
    ]);
    cancelSelectionAnchor();
  }

  @override
  void cancelSelectionAnchor() {
    final String? id = _selectionAnchorDecorationId;
    if (id == null) return;
    _selectionAnchorDecorationId = null;
    _document.deltaDecorations(<String>[id], const <DecorationSpec>[]);
    _emit(decorations: true);
  }

  // ---------------------------------------------------------------------------
  // Word highlighter (`contrib/wordHighlighter/browser/wordHighlighter.ts`)
  // ---------------------------------------------------------------------------

  @override
  DocumentHighlightService get documentHighlightService =>
      _documentHighlightService;

  @override
  set documentHighlightService(DocumentHighlightService value) {
    _checkNotDisposed();
    if (identical(value, _documentHighlightService)) return;
    _documentHighlightService = value;
    unawaited(_wordHighlighter.refresh());
  }

  @override
  void attachDocumentHighlightService(DocumentHighlightService? service) {
    final DocumentHighlightService next =
        service ?? _defaultDocumentHighlightService;
    if (identical(next, _documentHighlightService)) return;
    _documentHighlightService = next;
    unawaited(_wordHighlighter.refresh());
  }

  @override
  WordHighlighter get wordHighlighter => _wordHighlighter;

  @override
  bool get hasWordHighlights => _wordHighlighter.hasHighlights;

  @override
  List<DocumentHighlight> get wordHighlights => _wordHighlighter.highlights;

  @override
  void stopWordHighlighting() {
    _wordHighlighter.stop();
  }

  @override
  Future<void> refreshWordHighlights() => _wordHighlighter.trigger();

  @override
  void Function(Range range)?
  get onRevealWordHighlightInCenterIfOutsideViewport =>
      _onRevealWordHighlightInCenterIfOutsideViewport;

  @override
  set onRevealWordHighlightInCenterIfOutsideViewport(
    void Function(Range range)? value,
  ) {
    _onRevealWordHighlightInCenterIfOutsideViewport = value;
  }

  @override
  void Function(Position position)? get onRevealCursor => _onRevealCursor;

  @override
  set onRevealCursor(void Function(Position position)? value) {
    _onRevealCursor = value;
  }

  @override
  String? get sortLinesLocale => _sortLinesLocale;

  @override
  set sortLinesLocale(String? value) {
    _sortLinesLocale = value;
  }

  @override
  void Function()? get onHighlightFindOptions => _onHighlightFindOptions;

  @override
  void setFindSelectionMatchOptions({
    required bool matchCase,
    required bool wholeWord,
  }) {
    if (_findSelectionMatchCase == matchCase &&
        _findSelectionWholeWord == wholeWord) {
      return;
    }
    _findSelectionMatchCase = matchCase;
    _findSelectionWholeWord = wholeWord;
  }

  @override
  set onHighlightFindOptions(void Function()? value) {
    _onHighlightFindOptions = value;
  }

  // ---------------------------------------------------------------------------
  // Linked editing (`contrib/linkedEditing/browser/linkedEditing.ts`)
  // ---------------------------------------------------------------------------

  @override
  RenameService? get renameService => _renameService;

  @override
  set renameService(RenameService? value) {
    _checkNotDisposed();
    if (identical(value, _renameService)) return;
    _renameService = value;
  }

  // `codeEditorWidget.ts:2418`: `renameProvider.has(model)` inside `_update()`
  // — candidate-scored (`languageFeatureRegistry.ts:92-94` -> `_updateScores`,
  // `:171-203`), never the language-id-only `hasProvidersFor`, which cannot
  // see a `pattern` / `globPattern` / `scheme` constraint
  // (`language_features.dart:1341-1342`). The value feeds
  // `EditorContextKeys.hasRenameProvider` (`editorHasRenameProvider` /
  // `hasRenameProvider` below) and the `RenameAction` precondition.
  @override
  bool get hasRenameProvider =>
      _renameService?.registry
          .hasProvidersForCandidate(languageFeatureCandidate) ??
      false;

  @override
  bool get hasDocumentFormattingProvider {
    final DocumentFormattingService service =
        _formattingService ?? DocumentFormattingService();
    // `codeEditorWidget.ts:2421`: `documentFormattingEditProvider.has(model) ||
    // documentRangeFormattingEditProvider.has(model)` — candidate-scored, so a
    // glob/scoped registration this document does not match must not enable
    // the Format Document menu entry.
    return service
        .documentFormattersFor(
          _languageId,
          rangeFormattingService: _rangeFormattingService,
          candidate: languageFeatureCandidate,
        )
        .isNotEmpty;
  }

  @override
  LinkedEditingRangeService get linkedEditingRangeService =>
      _linkedEditingRangeService;

  @override
  set linkedEditingRangeService(LinkedEditingRangeService value) {
    _checkNotDisposed();
    if (identical(value, _linkedEditingRangeService)) return;
    _linkedEditingRangeService = value;
    // Providers may have changed; clear the session and re-query when enabled.
    _linkedEditing.reinitialize();
  }

  @override
  void attachLinkedEditingRangeService(LinkedEditingRangeService? service) {
    final LinkedEditingRangeService next =
        service ?? _defaultLinkedEditingRangeService;
    if (identical(next, _linkedEditingRangeService)) return;
    _linkedEditingRangeService = next;
    _linkedEditing.reinitialize();
  }

  @override
  LinkedEditingSession get linkedEditing => _linkedEditing;

  @override
  bool get linkedEditingInputVisible => _linkedEditing.isActive;

  @override
  List<Range> get linkedEditingRanges => _linkedEditing.ranges;

  @override
  Future<void> startLinkedEditing() => _linkedEditing.start();

  @override
  void stopLinkedEditing() {
    _linkedEditing.cancel();
  }

  // ---------------------------------------------------------------------------
  // Marker navigation (`contrib/gotoError/browser/gotoError.ts`,
  // `markerNavigationService.ts`)
  // ---------------------------------------------------------------------------

  @override
  MarkerService? get markerService => _markerService;

  @override
  void attachMarkerService(MarkerService? service) {
    _checkNotDisposed();
    if (identical(service, _markerService)) return;
    _markerService = service;
    // The active MarkerList is bound to the old service; drop it and the popup.
    _markerNavigation.reset();
  }

  @override
  MarkerSortOrder get markerNavigationOrder => _markerNavigationOrder;

  @override
  set markerNavigationOrder(MarkerSortOrder value) {
    _checkNotDisposed();
    if (value == _markerNavigationOrder) return;
    _markerNavigationOrder = value;
    _markerNavigation.sortOrder = value;
  }

  @override
  Iterable<Object> Function()? get markerModelsProvider =>
      _markerModelsProvider;

  @override
  set markerModelsProvider(Iterable<Object> Function()? value) {
    _checkNotDisposed();
    if (identical(value, _markerModelsProvider)) return;
    _markerModelsProvider = value;
    // The multi-file list's model set changed; drop the active list.
    _markerNavigation.reset();
  }

  @override
  void Function(Object model, MarkerData marker)? get onOpenMarkerDocument =>
      _onOpenMarkerDocument;

  @override
  set onOpenMarkerDocument(
    void Function(Object model, MarkerData marker)? value,
  ) {
    _onOpenMarkerDocument = value;
    _markerNavigation.onOpenMarkerDocument = value;
  }

  @override
  MarkerEditorOpener? get onOpenMarkerEditor => _onOpenMarkerEditor;

  @override
  set onOpenMarkerEditor(MarkerEditorOpener? value) {
    _onOpenMarkerEditor = value;
    _markerNavigation.onOpenMarkerEditor = value;
  }

  @override
  void Function(Position position)?
  get onRevealMarkerInCenterIfOutsideViewport =>
      _onRevealMarkerInCenterIfOutsideViewport;

  @override
  set onRevealMarkerInCenterIfOutsideViewport(
    void Function(Position position)? value,
  ) {
    _onRevealMarkerInCenterIfOutsideViewport = value;
    _markerNavigation.revealInCenterIfOutsideViewport = value;
  }

  @override
  void Function()? get onFocusEditorAfterMarkerNavigation =>
      _onFocusEditorAfterMarkerNavigation;

  @override
  set onFocusEditorAfterMarkerNavigation(void Function()? value) {
    _onFocusEditorAfterMarkerNavigation = value;
    _markerNavigation.focusEditor = value;
  }

  @override
  void Function(MarkerRelatedInformation related)?
  get onOpenMarkerRelatedInformation => _onOpenMarkerRelatedInformation;

  @override
  set onOpenMarkerRelatedInformation(
    void Function(MarkerRelatedInformation related)? value,
  ) {
    _onOpenMarkerRelatedInformation = value;
    _markerNavigation.onOpenRelatedInformation = value;
  }

  @override
  MarkerCoordinate? showMarkerAt(MarkerData marker) {
    _checkNotDisposed();
    return _markerNavigation.showAtMarker(marker);
  }

  @override
  void openMarkerRelatedInformation(MarkerRelatedInformation related) {
    _checkNotDisposed();
    _markerNavigation.selectRelatedInformation(related);
  }

  @override
  MarkerCoordinate? navigateMarker({
    required bool next,
    bool multiFile = false,
  }) {
    _checkNotDisposed();
    return _markerNavigation.navigate(next: next, multiFile: multiFile);
  }

  @override
  void closeMarkersNavigation() {
    _checkNotDisposed();
    _markerNavigation.close();
  }

  @override
  bool get markersNavigationVisible => _markerNavigation.visible;

  @override
  MarkerNavigationState? get markerNavigation => _markerNavigation.state;

  @override
  List<MarkerData> get markerNavigationMarkers => _markerNavigation.markers;

  @override
  MarkerNavigationController get markerNavigationController =>
      _markerNavigation;

  // ---------------------------------------------------------------------------
  // Tab focus mode (`contrib/toggleTabFocusMode/browser/toggleTabFocusMode.ts`)
  // ---------------------------------------------------------------------------

  @override
  bool get tabMovesFocus =>
      _options.tabFocusMode || MonacoTabFocus.instance.tabFocusMode;

  @override
  bool get tabDoesNotMoveFocus => !tabMovesFocus;

  @override
  void applyContextKeys(ContextKeyService context) {
    final bool readOnly = _options.readOnly;
    final List<Selection> selections = _cursors.selections;
    final SnippetSession? snippetSession = _snippetSession;
    final SnippetModeState snippetMode =
        snippetSession != null && snippetSession.isActive
        ? snippetSession.modeState
        : SnippetModeState.none;
    context.setAll(<String, Object?>{
      'editorReadOnly': readOnly,
      'editorReadonly': readOnly,
      'writable': !readOnly,
      'editorHasSelection': selections.any(
        (Selection s) =>
            s.startLineNumber != s.endLineNumber ||
            s.startColumn != s.endColumn,
      ),
      'editorHasMultipleSelections': selections.length > 1,
      'columnSelection': _options.columnSelection,
      'editorColumnSelection': _options.columnSelection,
      'editorTabMovesFocus': tabMovesFocus,
      'tabDoesNotMoveFocus': tabDoesNotMoveFocus,
      'editorLangId': _languageId,
      // `contrib/folding` binds `foldingEnabled` from the `editor.folding`
      // option; fold/unfold commands and their keybindings are gated on it.
      'foldingEnabled': _options.folding,
      'selectionAnchorSet': selectionAnchorSet,
      'hasWordHighlights': hasWordHighlights,
      // Upstream `EditorContextKeys.hasRenameProvider` is the RawContextKey
      // constant name; its context-key string is `editorHasRenameProvider`.
      // The bare alias keeps the Dart/TS constant name usable in `when`
      // expressions too.
      'editorHasRenameProvider': hasRenameProvider,
      'hasRenameProvider': hasRenameProvider,
      'LinkedEditingInputVisible': linkedEditingInputVisible,
      'markersNavigationVisible': markersNavigationVisible,
      'messageVisible': _messageController.isVisible,
      // `SnippetController2` context keys (`snippetController2.ts:58-61`,
      // `:253-256`) for the controller-owned session (`_snippetSession`).
      // `SnippetSession.modeState` is all-false when the session is no longer
      // in snippet mode (`cancel`/`finish`/dispose clears `_snippetSession`,
      // which also makes all four keys false). The widget and drop/paste
      // holders' sessions are not visible to this controller method.
      'inSnippetMode': snippetMode.inSnippetMode,
      'hasPrevTabstop': snippetMode.hasPrevTabstop,
      'hasNextTabstop': snippetMode.hasNextTabstop,
      'inSnippetChoice': snippetMode.inSnippetChoice,
    });
  }

  /// `EditorConfiguration` listens to the global `TabFocus` emitter and only
  /// emits when the *effective* `tabFocusMode` (option OR global) changes.
  void _handleGlobalTabFocusChanged(bool globalTabFocusMode) {
    if (_disposed) return;
    final bool next = _options.tabFocusMode || globalTabFocusMode;
    if (next == _lastTabMovesFocus) return;
    _lastTabMovesFocus = next;
    _emit(options: true);
  }

  // ---------------------------------------------------------------------------
  // Unusual line terminators
  // (`contrib/unusualLineTerminators/browser/unusualLineTerminators.ts`)
  // ---------------------------------------------------------------------------

  @override
  UnusualLineTerminatorsConfirmationService?
  get unusualLineTerminatorsConfirmationService =>
      _unusualLineTerminatorsConfirmationService;

  @override
  set unusualLineTerminatorsConfirmationService(
    UnusualLineTerminatorsConfirmationService? value,
  ) {
    _checkNotDisposed();
    _unusualLineTerminatorsConfirmationService = value;
  }

  @override
  void attachUnusualLineTerminatorsConfirmationService(
    UnusualLineTerminatorsConfirmationService? service,
  ) {
    _checkNotDisposed();
    _unusualLineTerminatorsConfirmationService = service;
  }

  @override
  void Function(UnusualLineTerminatorsPrompt prompt)?
  get onUnusualLineTerminatorsPrompt => _onUnusualLineTerminatorsPrompt;

  @override
  set onUnusualLineTerminatorsPrompt(
    void Function(UnusualLineTerminatorsPrompt prompt)? value,
  ) {
    _checkNotDisposed();
    _onUnusualLineTerminatorsPrompt = value;
  }

  @override
  UnusualLineTerminatorsPrompt? get unusualLineTerminatorsPrompt =>
      _pendingUnusualLineTerminatorsPrompt;

  @override
  bool get hasUnusualLineTerminators =>
      documentContainsUnusualLineTerminators(_document);

  @override
  List<UnusualLineTerminatorMatch> get unusualLineTerminatorMatches =>
      findUnusualLineTerminators(_document);

  @override
  Future<void> get unusualLineTerminatorsSettled async {
    // A pending prompt is not waited for: it needs a host decision. This only
    // waits for the scheduled check chain itself to settle.
    Future<void>? current = _unusualCheckFuture;
    for (int i = 0; i < 32; i++) {
      if (current == null) return;
      await current;
      final Future<void>? next = _unusualCheckFuture;
      if (identical(next, current)) return;
      current = next;
    }
  }

  @override
  Future<void> checkForUnusualLineTerminators() {
    _checkNotDisposed();
    final Future<void> future = _runUnusualLineTerminatorsCheck();
    _unusualCheckFuture = future;
    return future;
  }

  /// Schedules the detector on a microtask, mirroring upstream's deferred
  /// `onDidChangeModelContent` delivery (the Dart document listener runs
  /// synchronously inside `pushEditOperations`).
  void _scheduleUnusualLineTerminatorsCheck() {
    if (_disposed || _unusualCheckScheduled) return;
    // A pending/in-flight prompt already covers the current document state:
    // the confirmation removes every current match, and on "Ignore" the model
    // is remembered. Re-checking on each edit would only spam the host.
    if (_pendingUnusualLineTerminatorsPrompt != null ||
        _unusualPromptInFlight) {
      return;
    }
    _unusualCheckScheduled = true;
    final Future<void> future = Future<void>.microtask(() async {
      _unusualCheckScheduled = false;
      await _runUnusualLineTerminatorsCheck();
    });
    _unusualCheckFuture = future;
  }

  Future<void> _runUnusualLineTerminatorsCheck() async {
    if (_disposed) return;
    final MonacoUnusualLineTerminators mode = _options.unusualLineTerminators;
    if (mode == MonacoUnusualLineTerminators.off) return;
    if (_options.readOnly) return;
    if (isUnusualLineTerminatorsIgnored(_document)) return;
    if (!_mightContainUnusualLineTerminators) return;
    final List<UnusualLineTerminatorMatch> matches = findUnusualLineTerminators(
      _document,
    );
    if (matches.isEmpty) {
      // The user removed them manually: clear the cached flag so future typing
      // does not keep rescanning.
      _mightContainUnusualLineTerminators = false;
      return;
    }
    if (mode == MonacoUnusualLineTerminators.auto) {
      removeUnusualLineTerminators();
      return;
    }
    // Upstream `_isPresentingDialog` guard: avoid spamming the user while the
    // previous prompt is still unanswered.
    if (_pendingUnusualLineTerminatorsPrompt != null ||
        _unusualPromptInFlight) {
      return;
    }
    final UnusualLineTerminatorsPrompt prompt = UnusualLineTerminatorsPrompt(
      documentName: documentBaseName,
      matchCount: matches.length,
    );
    final UnusualLineTerminatorsConfirmationService? service =
        _unusualLineTerminatorsConfirmationService;
    if (service == null) {
      _pendingUnusualLineTerminatorsPrompt = prompt;
      _onUnusualLineTerminatorsPrompt?.call(prompt);
      return;
    }
    _unusualPromptInFlight = true;
    bool confirmed;
    try {
      confirmed = await service.confirm(prompt);
    } catch (_) {
      // A failing dialog must not remove text. Keep the prompt pending so the
      // host can still resolve it (or retry on the next content change).
      _unusualPromptInFlight = false;
      if (_disposed) return;
      _pendingUnusualLineTerminatorsPrompt = prompt;
      _onUnusualLineTerminatorsPrompt?.call(prompt);
      return;
    }
    _unusualPromptInFlight = false;
    if (_disposed) return;
    if (!confirmed) {
      // Upstream writes `ignoreUnusualLineTerminators` for the model.
      setUnusualLineTerminatorsIgnored(_document, true);
      return;
    }
    removeUnusualLineTerminators();
  }

  @override
  String get documentBaseName {
    final String? name = _documentName;
    if (name == null || name.isEmpty) return 'Untitled';
    int lastSeparator = -1;
    for (int i = 0; i < name.length; i++) {
      final int codeUnit = name.codeUnitAt(i);
      if (codeUnit == 0x2F || codeUnit == 0x5C) lastSeparator = i;
    }
    final String base = lastSeparator < 0
        ? name
        : name.substring(lastSeparator + 1);
    return base.isEmpty ? 'Untitled' : base;
  }

  @override
  String? get documentPath {
    final String? uri = documentUri;
    if (uri != null && uri.isNotEmpty) {
      return _snippetFsPathFromResource(uri);
    }
    final String? name = _documentName;
    return (name == null || name.isEmpty) ? null : name;
  }

  @override
  LanguageFeatureCandidate get languageFeatureCandidate =>
      LanguageFeatureCandidate.forDocument(
        languageId: languageId,
        documentUri: documentUri,
        modelValueLength: model.getValueLengthInRange(model.getFullModelRange()),
        isForSimpleWidget: model.isForSimpleWidget,
      );

  @override
  bool removeUnusualLineTerminators() {
    _checkNotDisposed();
    if (_options.readOnly) return false;
    _pendingUnusualLineTerminatorsPrompt = null;
    final List<UnusualLineTerminatorMatch> matches = findUnusualLineTerminators(
      _document,
    );
    if (matches.isEmpty) {
      _mightContainUnusualLineTerminators = false;
      return false;
    }
    final List<Selection> before = _cursors.selections;
    // Map the non-normalized anchor and active ends through the single-char
    // deletions, preserving selection direction (upstream reads the tracked
    // cursor markers after `pushEditOperations(selections, edits, () => null)`).
    int mapOffset(int oldOffset) {
      int removed = 0;
      for (final UnusualLineTerminatorMatch match in matches) {
        if (oldOffset > match.offset) {
          removed++;
        } else {
          break;
        }
      }
      return oldOffset - removed;
    }

    final List<({int anchor, int extent})> mappedOffsets =
        <({int anchor, int extent})>[
          for (final Selection selection in before)
            (
              anchor: mapOffset(
                _document.getOffsetAt(
                  selection.selectionStartLineNumber,
                  selection.selectionStartColumn,
                ),
              ),
              extent: mapOffset(
                _document.getOffsetAt(
                  selection.positionLineNumber,
                  selection.positionColumn,
                ),
              ),
            ),
        ];
    final List<ValidAnnotatedEditOperation> operations =
        <ValidAnnotatedEditOperation>[
          for (final UnusualLineTerminatorMatch match in matches)
            ValidAnnotatedEditOperation(
              null,
              match.range,
              null,
              false,
              false,
              false,
            ),
        ];
    // Upstream's `TextModel.removeUnusualLineTerminators` relies on the
    // editor's open undo group. The Dart command runs at model-open/prompt
    // boundaries, so wrap it in explicit undo stops to keep the removal a
    // separate, reversible step.
    _document.pushStackElement();
    _editGroupType = null;
    _removingUnusualLineTerminators = true;
    _suspendModelSync = true;
    List<Selection>? after;
    try {
      _document.pushEditOperations(before, operations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> selections = <Selection>[
          for (final ({int anchor, int extent}) offsets in mappedOffsets)
            _selectionFromOffsets(offsets.anchor, offsets.extent),
        ];
        _setCursorStates(selections);
        after = _cursors.selections;
        return after;
      });
      _document.pushStackElement();
      _editGroupType = null;
    } finally {
      _suspendModelSync = false;
      _removingUnusualLineTerminators = false;
    }
    final List<Selection> resulting = after ?? _cursors.selections;
    _mightContainUnusualLineTerminators = false;
    _emit(
      content: true,
      selection: !Selection.selectionsArrEqual(before, resulting),
      userInitiated: _userCommandActive,
    );
    return true;
  }

  @override
  Future<bool> confirmUnusualLineTerminators() =>
      resolveUnusualLineTerminatorsPrompt(confirmed: true);

  @override
  void ignoreUnusualLineTerminators() {
    _checkNotDisposed();
    _pendingUnusualLineTerminatorsPrompt = null;
    setUnusualLineTerminatorsIgnored(_document, true);
  }

  @override
  Future<bool> resolveUnusualLineTerminatorsPrompt({
    required bool confirmed,
  }) async {
    _checkNotDisposed();
    if (!confirmed) {
      ignoreUnusualLineTerminators();
      return false;
    }
    _pendingUnusualLineTerminatorsPrompt = null;
    return removeUnusualLineTerminators();
  }

  @override
  bool get canUndo => _document.canUndo;

  @override
  bool get canRedo => _document.canRedo;

  // ---------------------------------------------------------------------------
  // Edits
  // ---------------------------------------------------------------------------

  @override
  set value(String value) {
    _checkNotDisposed();
    final String oldValue = _document.getValue();
    if (value == oldValue) return;
    // `cursor.ts:255` — a programmatic value set is a raw content change
    // the cursor did not initiate through its own edit handling.
    _prevEditOperationType = EditOperationType.other;

    // Smallest single edit: strip the common prefix and suffix. This keeps
    // unchanged regions, decorations and folding ranges stable.
    int prefix = 0;
    final int minLength = oldValue.length < value.length
        ? oldValue.length
        : value.length;
    while (prefix < minLength &&
        oldValue.codeUnitAt(prefix) == value.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < oldValue.length - prefix &&
        suffix < value.length - prefix &&
        oldValue.codeUnitAt(oldValue.length - 1 - suffix) ==
            value.codeUnitAt(value.length - 1 - suffix)) {
      suffix++;
    }

    final int oldEndOffset = oldValue.length - suffix;
    final String inserted = value.substring(prefix, value.length - suffix);
    final Position startPosition = _document.getPositionAt(prefix);
    final Position endPosition = _document.getPositionAt(oldEndOffset);
    final int delta = inserted.length - (oldEndOffset - prefix);

    final List<Selection> before = _cursors.selections;
    // Offsets must be read from the pre-edit buffer; after the edit they no
    // longer refer to the same positions.
    final List<({int anchor, int active})> beforeOffsets =
        <({int anchor, int active})>[
          for (final Selection selection in before)
            (
              anchor: _document.getOffsetAt(
                selection.getStartPosition().lineNumber,
                selection.getStartPosition().column,
              ),
              active: _document.getOffsetAt(
                selection.getPosition().lineNumber,
                selection.getPosition().column,
              ),
            ),
        ];
    List<Selection>? after;

    _suspendModelSync = true;
    try {
      _document.pushEditOperations(
        before,
        <ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(
              startPosition.lineNumber,
              startPosition.column,
              endPosition.lineNumber,
              endPosition.column,
            ),
            inserted.isEmpty ? null : inserted,
            false,
            false,
            false,
          ),
        ],
        (List<IValidEditOperation> inverse) {
          // Runs after the buffer was mutated, so the new document can resolve
          // offsets. The mapping keeps anchors/carets before the edit, pulls
          // positions inside the replaced range to its start, and shifts
          // positions after it by the length delta.
          final List<Selection> mapped = <Selection>[];
          for (final ({int anchor, int active}) offsets in beforeOffsets) {
            final Position anchor = _mapOffsetThroughEdit(
              offsets.anchor,
              prefix: prefix,
              oldEndOffset: oldEndOffset,
              delta: delta,
            );
            final Position active = _mapOffsetThroughEdit(
              offsets.active,
              prefix: prefix,
              oldEndOffset: oldEndOffset,
              delta: delta,
            );
            mapped.add(
              Selection(
                anchor.lineNumber,
                anchor.column,
                active.lineNumber,
                active.column,
              ),
            );
          }
          _setCursorStates(mapped);
          after = _cursors.selections;
          return after;
        },
      );
      // A programmatic value replacement is one undo step, not part of an
      // open typing group.
      _document.pushStackElement();
    } finally {
      _suspendModelSync = false;
    }

    final List<Selection> afterSelections = after ?? _cursors.selections;
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      afterSelections,
    );
    _emit(content: true, selection: selectionChanged);
  }

  Position _mapOffsetThroughEdit(
    int oldOffset, {
    required int prefix,
    required int oldEndOffset,
    required int delta,
  }) {
    // `oldOffset` is expressed against the pre-edit buffer; the document has
    // already applied the edit when this runs. Positions before the edit keep
    // the same offsets; positions at/after the replaced range shift by delta.
    if (oldOffset < prefix) return _document.getPositionAt(oldOffset);
    if (oldOffset == oldEndOffset) {
      return _document.getPositionAt(oldEndOffset + delta);
    }
    if (oldOffset > oldEndOffset) {
      return _document.getPositionAt(oldOffset + delta);
    }
    // Strictly inside the replaced range: collapse to its start.
    return _document.getPositionAt(prefix);
  }

  @override
  bool applyTextInput(
    String newText, {
    required int selectionAnchorOffset,
    required int selectionExtentOffset,
    bool closeUndoGroup = false,
    bool captureOvertyping = true,
    bool isDoingComposition = false,
    bool isCompositionCommit = false,
    EditOperationResult? editOperationResult,
    EditOperationType? operationType,
  }) {
    _checkNotDisposed();
    final String oldValue = _document.getValue();
    if (readOnly && newText != oldValue) {
      // Upstream `ViewModelImpl._executeCursorEdit` fires ReadOnlyEditAttempt
      // from `type`/`paste`/`executeEdits` on a read-only model.
      _notifyAttemptReadOnlyEdit();
      return false;
    }
    // Upstream `OvertypingCapturer` listens to `editor.onWillType`
    // (`suggestOvertypingCapturer.ts:20-53`), fired by `codeEditorWidget._type`
    // for keyboard text before `viewModel.type` applies it. `applyTextInput`
    // is the port's platform text-input seam, so the changed input snapshots
    // the selections it is about to replace before the edit runs. The capturer
    // skips this while locked (suggestion session open) and clears its
    // snapshot when no selection is non-empty, like upstream. Programmatic
    // callers pass `captureOvertyping: false` because upstream's
    // `snippetController.insert`/`executeEdits` is not a keyboard `_type` and
    // therefore never fires `onWillType`: the snippet session's own
    // `applyTextInput` calls, the controller's `insertSnippet` and
    // `_insertDroppedText`, and non-keyboard callers outside this layer
    // (find replace, diff revert, drag/drop text insertion); see
    // [snippetOvertypingCapturer].
    if (newText != oldValue && captureOvertyping) {
      _snippetOvertypingCapturer.onWillType(_document, _cursors.selections);
    }
    final bool textChanged = newText != oldValue;
    final List<Selection> before = _cursors.selections;
    List<Selection>? after;

    if (!textChanged) {
      // With multiple cursors the platform only mirrors the primary selection;
      // a selection-only update must not collapse the other cursors.
      if (_cursors.length == 1) {
        _setCursorStates(<Selection>[
          _selectionFromOffsets(selectionAnchorOffset, selectionExtentOffset),
        ]);
      }
      // `cursor.ts:361` pushes before the command batch and `cursor.ts:389`
      // after it *independently of whether the commands produced an edit*, so
      // a supplied result owns both pushes here too (the port's composition
      // commit that only moved the caret — the skip-over interceptor
      // `AutoClosingOvertypeWithInterceptorsOperation`,
      // `cursorTypeEditOperations.ts:145-146`, reached from
      // `cursorTypeOperations.ts:152-155` — is exactly this case).
      if (editOperationResult?.shouldPushStackElementBefore ?? false) {
        _document.pushStackElement();
        _editGroupType = null;
      }
      // `cursor.ts:386` — record the operation type after the batch and
      // before `cursor.ts:389`'s trailing push, gated exactly like upstream's
      // `if (result)`. The port applies no text change here, but a producer
      // whose upstream commands really did run still records its type:
      // skip-over's `ReplaceCommand` over the doubled close token
      // (`cursorTypeEditOperations.ts:130`/`:144`) is a real operation, so
      // `CommandExecutor.executeCommands` returns a non-null result
      // (`cursor.ts:794-796`) while the port drops the platform's copy. With
      // no declared type the field stays untouched, which is upstream's
      // `_executeEditOperation(null)` (`cursor.ts:355-357`) and the
      // zero-operation batch (`cursor.ts:789-796`) — a caret-only move
      // leaves `_prevEditOperationType` alone on both sides.
      if (operationType != null) {
        _prevEditOperationType = operationType;
      }
      if (closeUndoGroup ||
          (editOperationResult?.shouldPushStackElementAfter ?? false)) {
        _document.pushStackElement();
        _editGroupType = null;
      }
      final bool selectionChanged = !Selection.selectionsArrEqual(
        before,
        _cursors.selections,
      );
      if (selectionChanged) {
        _emit(selection: true, userInitiated: true);
      }
      return false;
    }

    int prefix = 0;
    final int minLength = oldValue.length < newText.length
        ? oldValue.length
        : newText.length;
    while (prefix < minLength &&
        oldValue.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < oldValue.length - prefix &&
        suffix < newText.length - prefix &&
        oldValue.codeUnitAt(oldValue.length - 1 - suffix) ==
            newText.codeUnitAt(newText.length - 1 - suffix)) {
      suffix++;
    }
    final int oldEndOffset = oldValue.length - suffix;
    final String inserted = newText.substring(prefix, newText.length - suffix);
    final String oldChanged = oldValue.substring(prefix, oldEndOffset);

    if (_cursors.length > 1) {
      // Apply the same platform edit to every cursor. For IME/composition the
      // changed text sits immediately before each caret (the pre-edit text is
      // not selected). Look back by `oldChanged` only when the primary cursor
      // was collapsed: if the primary replaced a non-empty selection, secondary
      // collapsed cursors must insert/replace at their own selection instead of
      // deleting matching text before them.
      final List<_EditPlan> plans = <_EditPlan>[];
      final List<CharacterPair> pairs = _autoClosingPairs();
      final List<({int index, int openLength})> autoClosed =
          <({int index, int openLength})>[];
      final List<Selection> selectionsSnapshot = _cursors.selections;
      final ({int start, int end}) primaryOffsets = _selectionOffsets(
        selectionsSnapshot.first,
      );
      final bool primaryWasCollapsed =
          primaryOffsets.start == primaryOffsets.end;
      // The flags of the composition-end/typing interceptor this branch runs
      // (`cursorTypeEditOperations.ts:176-177`, `:146-147`,
      // `cursorTypeOperations.ts:147-148`): the plans below are built *by*
      // the interceptor, so unlike the single-cursor path — where the bridge
      // pre-adjusts the text and has to carry the flags itself — the result is
      // known here and is handed to `_applyUserEditPlans` in place of the
      // caller's (`null` keeps the caller's result / the heuristic).
      EditOperationResult? interceptorPush;
      // The upstream `EditOperationType` of that interceptor's result
      // (`EditOperationResult.type`, `cursorCommon.ts:405`) — what
      // `cursor.ts:386` records after the batch.
      EditOperationType? interceptorType;
      // Cursor indices whose plan inserted a closing token together with the
      // typed character — the set `typeAndAutoCloseWithUndoStop`'s `followUp`
      // (`cursorTypeEditOperations.ts:190-200`) may insert a *second* edit
      // for. Recorded per cursor because the port closes pairs per cursor
      // while upstream resolves one pair for the whole batch.
      final List<bool> autoCloseFired = List<bool>.filled(
        selectionsSnapshot.length,
        false,
      );
      for (int i = 0; i < selectionsSnapshot.length; i++) {
        final Selection selection = selectionsSnapshot[i];
        final ({int start, int end}) offsets = _selectionOffsets(selection);
        int start = offsets.start;
        int end = offsets.end;
        int editStart = start;
        int editEnd = end;
        String text = inserted;
        int caretBase = start + inserted.length;
        int? autoCaretExtent;
        // Upstream `typeWithInterceptors` tries `EnterOperation` FIRST
        // (`cursorTypeOperations.ts:167`) and `EnterOperation.getEdits` maps
        // `_enter` over every selection (`cursorTypeEditOperations.ts:
        // 577-581`), so a `'\n'` delivered as keyboard text replaces each
        // cursor's own selection with the Enter text — the same per-cursor
        // plan `_insertNewline` builds for the action route. Returning a
        // result here means nothing later in the chain runs for this batch
        // (auto-closing/surround/overtype/electric can never match `'\n'`
        // anyway), which is why the look-back and interceptor attempts below
        // are skipped. The gates are the single-cursor ones: `ch === '\n'`
        // (`:576`), `source === 'keyboard'` (`cursor.ts:567` → the seam's
        // `captureOvertyping`), `!isDoingComposition` (`:576`) and
        // `!_followUpEditActive` (`cursor.ts:394`).
        if (inserted == '\n' &&
            captureOvertyping &&
            !isDoingComposition &&
            !_followUpEditActive) {
          plans.add(_enterEditPlan(start: start, end: end));
          // `cursorTypeEditOperations.ts:582-583`: Enter's own result owns
          // the batch's pushes (`Before: true`, `After: false`), replacing
          // the caller's like every other first-match interceptor above.
          interceptorPush = const EditOperationResult(
            shouldPushStackElementBefore: true,
          );
          // `EditOperationResult(TypingOther, …)` (`cursorTypeEditOperations
          // .ts:579-585`).
          interceptorType = EditOperationType.typingOther;
          continue;
        }
        if (oldChanged.isNotEmpty &&
            offsets.start == offsets.end &&
            (i == 0 || primaryWasCollapsed)) {
          final int candidateStart = offsets.start - oldChanged.length;
          if (candidateStart >= 0 &&
              oldValue.substring(candidateStart, offsets.start) == oldChanged) {
            editStart = candidateStart;
            editEnd = offsets.start;
            caretBase = editStart + inserted.length;
          }
        }
        // A preedit update is upstream's `CompositionOperation`
        // (`cursorTypeEditOperations.ts:804-827`): a plain replace with no
        // auto-closing, surround or skip-over interceptor. Only the commit
        // (`compositionEndWithInterceptors`, `cursorTypeOperations.ts:75-163`)
        // runs them (`chIsAlreadyTyped: true, isDoingComposition: false`,
        // `:152-154`), so the gate opens for ordinary typing and for
        // `isCompositionCommit`, and stays shut for a preedit update.
        final bool compositionEndInterceptors =
            !isDoingComposition || isCompositionCommit;
        // Set when this cursor's plan is the first half of upstream
        // `typeAndAutoCloseWithUndoStop` (`cursorTypeEditOperations.ts:
        // 185-201`): an interceptor already owns the edit, so the
        // `SimpleCharacterTypeOperation` overtype step below must not run for
        // it (upstream `typeWithInterceptors` returns the first match,
        // `cursorTypeOperations.ts:165-187`). Without the flag the follow-up
        // split — which leaves `text == inserted` — would look "unadjusted"
        // to the overtype gate.
        bool autoCloseWithUndoStop = false;
        if (inserted.length == 1 &&
            pairs.isNotEmpty &&
            compositionEndInterceptors) {
          final String ch = inserted;
          String? autoText;
          int? autoCaret;
          int? autoOpenLength;
          bool handled = false;
          EditOperationResult? planPush;
          EditOperationType? planType;
          if (start == end) {
            // Overtype/skip over an existing closing token. This happens
            // before auto-closing an opening token, like upstream
            // `typeWithInterceptors`.
            if (canOvertypeCloseCharacter(ch, end)) {
              autoText = '';
              autoCaret = end + ch.length;
              handled = true;
              // Both skip-over producers return `TypingOther`: the typing
              // `AutoClosingOvertypeOperation` (`cursorTypeEditOperations
              // .ts:132`) and the commit's
              // `AutoClosingOvertypeWithInterceptorsOperation` (`:145`).
              // Declare it for both, the way the input bridge's
              // single-cursor skip-over branch does; only the push differs
              // (typing `:133-134` is the conditional
              // `shouldPushStackElementBetween(prev, TypingOther)` the
              // heuristic already approximates → no result, commit
              // `:145-147` is `true`/`false`).
              planType = EditOperationType.typingOther;
              if (isCompositionCommit) {
                planPush = const EditOperationResult(
                  shouldPushStackElementBefore: true,
                );
              }
            }
            if (!handled) {
              final CharacterPair? pair = _findAutoClosingPairOpen(
                pairs,
                end,
                ch,
              );
              if (pair != null && canAutoClosePair(pair, end)) {
                // `AutoClosingOpenCharTypeOperation`
                // (`cursorTypeEditOperations.ts:176-177`): `true`/`false`,
                // for typing (`chIsAlreadyTyped: false`) and for the commit
                // (`chIsAlreadyTyped: true`,
                // `cursorTypeOperations.ts:152-154`) alike.
                planPush = const EditOperationResult(
                  shouldPushStackElementBefore: true,
                );
                // `AutoClosingOpenCharTypeOperation` returns `TypingOther`
                // (`cursorTypeEditOperations.ts:175,187`).
                planType = EditOperationType.typingOther;
                if (oldValue.startsWith(pair.close, end)) {
                  // The close token already follows the caret: only the typed
                  // character itself is inserted (for a multi-character open
                  // the preceding characters are already in the document).
                  autoText = ch;
                  autoCaret = start + ch.length;
                } else if (pair.open.length > ch.length &&
                    !isCompositionCommit) {
                  // `AutoClosingOpenCharTypeOperation` →
                  // `typeAndAutoCloseWithUndoStop`
                  // (`cursorTypeEditOperations.ts:166-169, 185-201`): with
                  // `chIsAlreadyTyped: false` (ordinary typing) and an opening
                  // token longer than the typed character, upstream types `ch`
                  // as its own edit carrying `shouldPushStackElementBefore:
                  // true, shouldPushStackElementAfter: true` (`:188-189`) and
                  // hands the closing token to the `followUp` (`:190-200`),
                  // which runs as a *second* edit with `false`/`false`. That
                  // split is what makes the first `Undo` of issue #338693
                  // remove only the auto-closed characters
                  // (`cursor.test.ts:4768`). A composition commit passes
                  // `chIsAlreadyTyped: true`
                  // (`cursorTypeOperations.ts:152-154`)
                  // and keeps the single `true`/`false` batch below.
                  autoText = ch;
                  autoCaret = start + ch.length;
                  autoOpenLength = pair.open.length;
                  autoCloseFired[i] = true;
                  autoCloseWithUndoStop = true;
                  planPush = EditOperationResult(
                    shouldPushStackElementBefore: true,
                    shouldPushStackElementAfter: true,
                    followUp: _autoCloseFollowUp(
                      ch: ch,
                      closeToken: pair.close,
                      autoCloseFired: autoCloseFired,
                      expectedVersionId: _document.getVersionId() + 1,
                    ),
                  );
                  planType = EditOperationType.typingOther;
                } else {
                  // The typed character plus the closing token; for a
                  // single-character open this is `open + close`. Multi-
                  // character opens are already partly in the document, so
                  // only `ch` is inserted before the close
                  // (`TypeWithAutoClosingCommand` with
                  // `insertOpenCharacter: false`, after the open char was
                  // typed).
                  autoText = '$ch${pair.close}';
                  autoCaret = start + ch.length;
                  autoOpenLength = pair.open.length;
                }
              }
            }
          } else {
            // Typing an opening token over a selection surrounds it using
            // the language's surroundingPairs.
            for (final CharacterPair pair in surroundingPairs) {
              if (pair.open != ch) continue;
              if (!canSurroundSelection(pair, start, end)) continue;
              final String selected = oldValue.substring(start, end);
              autoText = '${pair.open}$selected${pair.close}';
              // Like upstream SurroundSelectionCommand, keep the surrounded
              // text selected instead of collapsing the caret.
              autoCaret = start + pair.open.length;
              autoCaretExtent = autoCaret + selected.length;
              handled = true;
              // Typing: `SurroundSelectionOperation` (`:445-446`,
              // `true`/`true`); a commit: the
              // `CompositionSurroundSelectionCommand` producer
              // (`cursorTypeOperations.ts:147-148`, `true`/`false`).
              planPush = isCompositionCommit
                  ? const EditOperationResult(shouldPushStackElementBefore: true)
                  : const EditOperationResult(
                      shouldPushStackElementBefore: true,
                      shouldPushStackElementAfter: true,
                    );
              // The typing surround's own type is `Other`
              // (`cursorTypeEditOperations.ts:444`), the commit
              // producer's `TypingOther` (`cursorTypeOperations.ts:146-147`).
              planType = isCompositionCommit
                  ? EditOperationType.typingOther
                  : EditOperationType.other;
              break;
            }
          }
          if (autoText != null) {
            text = autoText;
            editStart = start;
            editEnd = autoText.isEmpty ? start : end;
            caretBase = autoCaret!;
            if (autoOpenLength != null) {
              autoClosed.add((index: i, openLength: autoOpenLength));
            }
            if (planPush != null) {
              interceptorPush = planPush;
              interceptorType = planType;
            }
          }
        }
        // Overtype: replace text after the caret on this line when nothing was
        // auto-closed/skipped and no selection is present. Ordinary typing
        // replaces the next grapheme — `SimpleCharacterTypeOperation` picks
        // `ReplaceOvertypeCommand` from
        // `config.inputMode === 'overtype' && !isDoingComposition`
        // (`cursorTypeEditOperations.ts:561`), with `inputMode` refreshed by
        // `editor.action.toggleOvertypeInsertMode`. A composition commit
        // instead runs `CompositionEndOvertypeOperation` (`:413-426`), which
        // deletes `insertedText.length` characters after the committed range
        // (`ReplaceOvertypeCommandOnCompositionEnd`, `replaceCommand.ts:
        // 138-163` + `addPositiveOffsetToModelPosition` `:191-215` clamped to
        // the line). A preedit update does neither: it is a plain
        // `CompositionOperation` (`:804-827`).
        final bool alreadyAdjusted =
            text != inserted ||
            editStart != offsets.start ||
            editEnd != offsets.end;
        final bool overtypeAllowed = !isDoingComposition || isCompositionCommit;
        if (!alreadyAdjusted &&
            !autoCloseWithUndoStop &&
            overtypeAllowed &&
            cursorConfiguration.inputMode == 'overtype' &&
            offsets.start == offsets.end &&
            inserted.isNotEmpty &&
            !inserted.contains('\n') &&
            oldChanged.isEmpty) {
          final Position caret = _document.getPositionAt(end);
          final int lineEnd = _document.getOffsetAt(
            caret.lineNumber,
            _document.getLineMaxColumn(caret.lineNumber),
          );
          final int deleteCount = isDoingComposition
              ? inserted.length
              : nextCharLength(oldValue, end);
          // Both upstream commands clamp to the line: `ReplaceOvertypeCommand`
          // replaces the next grapheme only when it is on this line, and
          // `addPositiveOffsetToModelPosition` (`replaceCommand.ts:191-215`)
          // followed by the `endPosition.lineNumber > initialEndLineNumber`
          // clamp (`:151-153`) stops at `getLineMaxColumn`.
          final int deleteEnd = end + deleteCount < lineEnd
              ? end + deleteCount
              : lineEnd;
          if (deleteCount > 0 && deleteEnd > end) {
            editEnd = deleteEnd;
            caretBase = start + inserted.length;
          }
        }
        // A composition commit's delta is the composition-end interceptor's
        // own edit — the closing token the bridge inserted *after* the
        // committed character (`compositionEndWithInterceptors`,
        // `cursorTypeOperations.ts:152-154`). It lands before the caret, so
        // the caret stays where the committed text ended instead of advancing
        // past the inserted token (`TypeWithAutoClosingCommand`'s
        // `columnDeltaOffset = -closeCharacter.length`,
        // `cursorTypeEditOperations.ts:964-976`). The check is deliberately
        // narrow: only an untouched pure insertion at a collapsed cursor whose
        // delta is exactly the closing token for the character already before
        // the caret moves the caret; every other plan keeps
        // `start + inserted.length`.
        if (isCompositionCommit &&
            text == inserted &&
            editStart == start &&
            editEnd == end &&
            start == end &&
            oldChanged.isEmpty &&
            inserted.isNotEmpty &&
            end > 0) {
          final CharacterPair? committedPair = _findAutoClosingPairOpen(
            pairs,
            end,
            oldValue.substring(end - 1, end),
          );
          if (committedPair != null &&
              committedPair.close == inserted &&
              canAutoClosePair(committedPair, end)) {
            caretBase = start;
            autoClosed.add(
              (index: i, openLength: committedPair.open.length),
            );
          }
        }
        plans.add(
          _EditPlan(
            start: editStart,
            end: editEnd,
            text: text,
            caretBase: caretBase,
            caretExtentBase: autoCaretExtent,
          ),
        );
      }
      if (interceptorPush == null && editOperationResult == null) {
        // The typing dispatch's `shouldPushStackElementBetween(prev,
        // getTypingOperation(text, prev))` (`cursorTypeEditOperations.ts:
        // 1015-1034`) in the state `_prepareEditGroup` cannot represent:
        // right after a flags-driven push `_editGroupType` is null while
        // upstream's `prevEditOperationType` survives it (`cursor.ts:386`).
        // The consult also runs while the tag still holds the open
        // `'typing'` group (wave187 report §6, item 3): the group-type
        // heuristic merges every keystroke into one element, but upstream
        // splits before a first space (`normalizeOperationType` `'space'`
        // vs `TypingOther`, `:1031-1033`) and after two spaces
        // (`'space'` vs `TypingOther` again), while
        // `previousTypingOperation === TypingFirstSpace` (`:1027`) keeps
        // the text after a single space merged.
        if ((_editGroupType == null || _editGroupType == 'typing') &&
            _shouldPushStackElementBetween(
              _prevEditOperationType,
              _getTypingOperation(inserted, _prevEditOperationType),
            )) {
          _document.pushStackElement();
          _editGroupType = null;
        }
      }
      // The prev type this batch derives its own from. `_applyUserEditPlans`
      // records `cursor.ts:641`'s `Other` for a batch that carried no
      // producer result (wave189, gap (c)), while upstream's
      // `getTypingOperation(str, prev)` (`cursorTypeEditOperations.ts:567`)
      // reads the field as it stood *before* this operation
      // (`cursor.ts:578` passes `this._prevEditOperationType` in).
      final EditOperationType prevBeforeBatch = _prevEditOperationType;
      final bool plansApplied = _applyUserEditPlans(
        plans,
        groupType: _activeCommandId ?? 'typing',
        // An interceptor this branch ran owns the pushes for the batch —
        // upstream returns exactly one `EditOperationResult` per operation
        // and the interceptor *is* the operation here. It wins over the
        // caller's result, which is what the bridge passes when it already
        // pre-adjusted the text (in that case this loop does not fire again
        // for the same cursor, so the two never disagree in practice).
        editOperationResult: interceptorPush ?? editOperationResult,
      );
      if (plansApplied) {
        // `cursor.ts:386` — record the operation type after the batch and
        // before the trailing push/follow-up of `:389`/`:393-394`. A
        // caller-supplied `EditOperationResult.none` is upstream's
        // `_executeEditOperation(null)` (`cursor.ts:355-357`), which leaves
        // the field untouched.
        final EditOperationResult? batchResult =
            interceptorPush ?? editOperationResult;
        if (operationType != null) {
          _prevEditOperationType = operationType;
        } else if (!identical(batchResult, EditOperationResult.none)) {
          _prevEditOperationType =
              interceptorType ??
              (isDoingComposition || isCompositionCommit
                  ? EditOperationType.typingOther
                  : _getTypingOperation(inserted, prevBeforeBatch));
        }
      }
      if (closeUndoGroup) {
        _document.pushStackElement();
        _editGroupType = null;
      }
      // `cursor.ts:393-394` — once `:389`'s `After` push has closed the
      // element the batch opened, run the result's `followUp` with the
      // post-edit selections (`this.getSelections()`). It runs before the
      // `noteAutoClosedPair` markers below because those are derived from
      // the post-follow-up carets (upstream collects its auto-closed ranges
      // from the follow-up's own commands, `cursor.ts:371-386`), and only
      // when the batch actually produced an edit (`if (result && ...)`).
      if (plansApplied) {
        _runFollowUp((interceptorPush ?? editOperationResult)?.followUp);
      }
      if (autoClosed.isNotEmpty) {
        final List<Selection> after = _cursors.selections;
        for (final ({int index, int openLength}) marker in autoClosed) {
          if (marker.index >= after.length) continue;
          final Selection selection = after[marker.index];
          final int closeOffset = _document.getOffsetAt(
            selection.positionLineNumber,
            selection.positionColumn,
          );
          noteAutoClosedPair(
            openStart: closeOffset - marker.openLength,
            closeOffset: closeOffset,
          );
        }
      }
      return true;
    }

    int editStart = prefix;
    int editEnd = oldEndOffset;
    String editText = inserted;
    int selectionOffsetDelta = 0;
    // The undo-stack pushes for this edit. A caller-supplied result (the
    // bridge's per-interceptor flags) already owns them; the auto-indent and
    // electric interceptors below replace it with their own result where
    // upstream would have produced that result instead — but only when no
    // earlier interceptor did, because upstream `typeWithInterceptors` returns
    // the first operation that matches
    // (`cursorTypeOperations.ts:165-187`: Enter → AutoIndent → auto-closing →
    // surround → electric).
    EditOperationResult? typingStackPush = editOperationResult;
    // Upstream `typeWithInterceptors(isDoingComposition, ...)` passes the
    // flag into `EnterOperation` (`cursorTypeOperations.ts:167`,
    // `cursorTypeEditOperations.ts:576`), `AutoIndentOperation` (`:172`,
    // `:32`) and `InterceptorElectricCharOperation` (`:192`, `:492`); each
    // early-returns while an IME composition is active, and
    // `compositionEndWithInterceptors` (`cursorTypeOperations.ts:75-163`) runs
    // no auto-indent or electric step either. A composition edit therefore
    // falls through both attempts to the plain insert that
    // `SimpleCharacterTypeOperation` would produce. The bridge passes the
    // flag for IME commits (`text_input_bridge.dart`), ordinary typing keeps
    // the default `false` and this branch byte-for-byte.
    // `!_followUpEditActive`: the recursive `_executeEditOperation`
    // (`cursor.ts:394`) runs the follow-up's commands directly and never
    // through `typeWithInterceptors`, so neither interceptor fires for it.
    // Upstream `typeWithInterceptors` tries `EnterOperation` FIRST
    // (`cursorTypeOperations.ts:167`): a `'\n'` delivered as keyboard text
    // through this seam runs `EnterOperation.getEdits`
    // (`cursorTypeEditOperations.ts:573-587`) — auto-indent, electric and the
    // rest of the chain only ever see the character when Enter declined it.
    // The gates mirror upstream one for one:
    //   * `inserted == '\n'` — `ch === '\n'` (`:576`); `Cursor.type` splits
    //     keyboard text into characters before the chain (`cursor.ts:569-578`),
    //     so a platform edit of exactly one newline is one `ch`.
    //   * `captureOvertyping` — `Cursor.type` runs the chain only for
    //     `source === 'keyboard'` (`cursor.ts:567,578`) and falls back to
    //     `typeWithoutInterceptors` (`:580-585`, as does `Cursor.paste`
    //     `:609-615`); on this seam the keyboard signal is the same flag the
    //     overtyping capturer consumes, which every programmatic caller
    //     (paste/drop, snippet, find-replace, diff revert) passes as false.
    //   * `!isDoingComposition` — `!isDoingComposition && ch === '\n'`
    //     (`:576`), and `compositionEndWithInterceptors` has no Enter step
    //     (`cursorTypeOperations.ts:75-163`).
    //   * `!_followUpEditActive` — `cursor.ts:394` never re-enters
    //     `typeWithInterceptors` for a follow-up.
    // Enter's own result (`:582-583`: `Before: true`, `After: false`) takes
    // over from the caller's — upstream returns the first operation that
    // matches, and no later interceptor can match `'\n'` either.
    bool enterTyped = false;
    // Which operation produced `typingStackPush` below — the three that
    // live in this method replace the caller's result with their own, so
    // their upstream `EditOperationResult.type` wins at `cursor.ts:386`.
    bool autoIndentTyped = false;
    bool electricTyped = false;
    if (inserted == '\n' &&
        captureOvertyping &&
        !isDoingComposition &&
        !_followUpEditActive) {
      // The plan covers the same range this edit already replaced
      // (`[prefix, oldEndOffset)` is exactly what the platform swapped for
      // the raw newline, i.e. the caret or the selection it overwrote), so
      // only the text and the caret move.
      final _EditPlan enterPlan = _enterEditPlan(
        start: prefix,
        end: oldEndOffset,
      );
      editText = enterPlan.text;
      // The platform's post-edit selection sits right behind the raw `'\n'`
      // it inserted (`prefix + inserted.length`); `_enter` may insert the EOL
      // plus an indentation run, so shift both offsets by the difference.
      selectionOffsetDelta = enterPlan.caretBase - (prefix + inserted.length);
      typingStackPush = const EditOperationResult(
        shouldPushStackElementBefore: true,
      );
      enterTyped = true;
    }
    if (!enterTyped &&
        oldChanged.isEmpty &&
        inserted.length == 1 &&
        !isDoingComposition &&
        !_followUpEditActive) {
      final ({int start, int end, String text, int caretDelta})?
      autoIndentEdit = _typingAutoIndentEdit(
        oldValue: oldValue,
        prefix: prefix,
        oldEndOffset: oldEndOffset,
        inserted: inserted,
      );
      if (autoIndentEdit != null) {
        editStart = autoIndentEdit.start;
        editEnd = autoIndentEdit.end;
        editText = autoIndentEdit.text;
        selectionOffsetDelta = autoIndentEdit.caretDelta;
        autoIndentTyped = true;
        // `cursorTypeEditOperations.ts:97` — `AutoIndentOperation` always
        // returns `shouldPushStackElementBefore: true,
        // shouldPushStackElementAfter: false`, so the re-indent opens its own
        // undo element (`cursor.ts:361`) and leaves it open (`cursor.ts:389`
        // pushes nothing). Exception: when the input bridge already resolved a
        // *multi-character* auto-close, upstream does not run this branch's
        // `EditOperationResult` at all —
        // `_getIndentationAndAutoClosingPairEdits`
        // sees `autoClosingPair.open.length > ch.length` and delegates to
        // `typeAndAutoCloseWithUndoStop` instead (`:86-99`), whose result is
        // `Before: true`, `After: true` plus the `followUp`. The port composes
        // the two the same way: keep the caller's `followUp`, promote `After`
        // to true so `cursor.ts:389` closes the typing element before it runs.
        final EditOperationFollowUp? pendingFollowUp =
            typingStackPush?.followUp;
        typingStackPush = EditOperationResult(
          shouldPushStackElementBefore: true,
          shouldPushStackElementAfter: pendingFollowUp != null,
          followUp: pendingFollowUp,
        );
      } else if (typingStackPush == null) {
        // Upstream `TypeOperations.typeWithInterceptors` chains
        // `InterceptorElectricCharOperation` after `AutoIndentOperation`
        // (and after the auto-closing/surround interceptors) and before
        // `SimpleCharacterTypeOperation`
        // (`cursorTypeOperations.ts:165-187`). The port's auto-closing and
        // surround interceptors run earlier in the input bridge, so this
        // slot — after the auto-indent attempt, before the plain insert —
        // keeps the same relative order for the two interceptors that live
        // here; the `typingStackPush == null` guard skips it when the bridge
        // already returned an earlier interceptor's result (upstream would
        // never reach `InterceptorElectricCharOperation` then).
        final ({int start, int end, String text, int caretDelta})?
        electricEdit = _typingElectricCharEdit(
          caretOffset: prefix,
          ch: inserted,
          selections: before,
        );
        if (electricEdit != null) {
          editStart = electricEdit.start;
          editEnd = electricEdit.end;
          editText = electricEdit.text;
          selectionOffsetDelta = electricEdit.caretDelta;
          electricTyped = true;
          // `cursorTypeEditOperations.ts:546-547`: the re-indent is its own
          // undo boundary *after* the edit (`shouldPushStackElementAfter:
          // true`, `cursor.ts:389`) but does not close whatever element is
          // open before it (`shouldPushStackElementBefore: false`,
          // `cursor.ts:361`), so it can merge with a preceding delete the way
          // upstream lets it.
          typingStackPush = const EditOperationResult(
            shouldPushStackElementBefore: false,
            shouldPushStackElementAfter: true,
          );
        }
      }
    }
    final Position editStartPosition = _document.getPositionAt(editStart);
    final Position editEndPosition = _document.getPositionAt(editEnd);

    _suspendModelSync = true;
    try {
      if (typingStackPush != null) {
        // Upstream `_executeEditOperation` (`cursor.ts:361`): the operation
        // result owns the push *before* the command batch, so the port's
        // `_prepareEditGroup` group-type heuristic does not run for it.
        if (typingStackPush.shouldPushStackElementBefore) {
          _document.pushStackElement();
          _editGroupType = null;
        }
      } else {
        // The typing dispatch's `shouldPushStackElementBetween(prev,
        // getTypingOperation(text, prev))` (`cursorTypeEditOperations.ts:
        // 1015-1034`) in the state `_prepareEditGroup` cannot represent:
        // right after a flags-driven push `_editGroupType` is null while
        // upstream's `prevEditOperationType` survives it (`cursor.ts:386`).
        // The consult also runs while the tag still holds the open
        // `'typing'` group (wave187 report §6, item 3): the group-type
        // heuristic merges every keystroke into one element, but upstream
        // splits before a first space (`normalizeOperationType` `'space'`
        // vs `TypingOther`, `:1031-1033`) and after two spaces, while
        // `previousTypingOperation === TypingFirstSpace` (`:1027`) keeps
        // the text after a single space merged.
        if ((_editGroupType == null || _editGroupType == 'typing') &&
            _shouldPushStackElementBetween(
              _prevEditOperationType,
              _getTypingOperation(inserted, _prevEditOperationType),
            )) {
          _document.pushStackElement();
          _editGroupType = null;
        }
        _prepareEditGroup(_activeCommandId ?? 'typing');
      }
      _document.pushEditOperations(
        before,
        <ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(
              editStartPosition.lineNumber,
              editStartPosition.column,
              editEndPosition.lineNumber,
              editEndPosition.column,
            ),
            editText.isEmpty ? null : editText,
            false,
            false,
            false,
          ),
        ],
        (List<IValidEditOperation> inverse) {
          // The platform's offsets are against the post-edit text, so resolve
          // them after the buffer has been updated.
          _setCursorStates(<Selection>[
            _selectionFromOffsets(
              selectionAnchorOffset + selectionOffsetDelta,
              selectionExtentOffset + selectionOffsetDelta,
            ),
          ]);
          after = _cursors.selections;
          return after;
        },
      );
      // `cursor.ts:386` — record the operation type after the batch and
      // before `cursor.ts:389`'s trailing push. An
      // `EditOperationResult.none` is upstream's `_executeEditOperation(null)`
      // (`cursor.ts:355-357`), which leaves the field untouched; a caller
      // that knows better passes [operationType].
      if (enterTyped || autoIndentTyped) {
        // `EditOperationResult(TypingOther, …)` — Enter
        // (`cursorTypeEditOperations.ts:579-585`), AutoIndent (`:98`).
        _prevEditOperationType = EditOperationType.typingOther;
      } else if (electricTyped) {
        // `_typeInterceptorElectricChar` returns
        // `getTypingOperation(typeText, prev)` (`:546`).
        _prevEditOperationType = _getTypingOperation(
          editText,
          _prevEditOperationType,
        );
      } else if (operationType != null) {
        _prevEditOperationType = operationType;
      } else if (!identical(typingStackPush, EditOperationResult.none)) {
        _prevEditOperationType = isDoingComposition || isCompositionCommit
            // `CompositionOperation` (`:808`) and the composition-end
            // producers (`cursorTypeOperations.ts:145-147`) return
            // `TypingOther`.
            ? EditOperationType.typingOther
            // `SimpleCharacterTypeOperation` (`:567`) /
            // `TypeWithoutInterceptorsOperation` (`:836`).
            : _getTypingOperation(editText, _prevEditOperationType);
      }
      // `cursor.ts:389` pushes the stack element after the batch, whether or
      // not the commands produced an edit. `closeUndoGroup` is the platform's
      // own explicit group close and stays independent of the flags.
      if (closeUndoGroup ||
          (typingStackPush?.shouldPushStackElementAfter ?? false)) {
        _document.pushStackElement();
        _editGroupType = null;
      }
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      after ?? _cursors.selections,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    // `cursor.ts:393-394` — the `followUp` slot of `_executeEditOperation`
    // sits after `cursor.ts:389`'s push (which ran inside the try above) and
    // after the batch's own content notification, so this edit's content
    // event precedes the follow-up's exactly like upstream's two
    // `pushEditOperations` calls. The callback receives the *post-edit*
    // selections (`this.getSelections()`).
    _runFollowUp(typingStackPush?.followUp);
    return true;
  }

  /// `cursor.ts:393-394`: `if (result && opResult.followUp) {
  /// this._executeEditOperation(opResult.followUp(this.getSelections()),
  /// editReason); }`.
  ///
  /// [followUp] is invoked with the selections as they stand *after* the edit
  /// that carried it. The callback owns the whole follow-up operation — its
  /// own `Before`/`After` pushes and its own commands — and normally applies
  /// them through a nested [applyTextInput], which recurses into this same
  /// slot for the follow-up's own `followUp` (upstream's
  /// `_executeEditOperation` recursion). [_followUpEditActive] keeps the
  /// typing interceptors out of that nested edit, because upstream never
  /// re-enters `typeWithInterceptors` from `cursor.ts:394`.
  void _runFollowUp(EditOperationFollowUp? followUp) {
    if (followUp == null) return;
    final bool previous = _followUpEditActive;
    _followUpEditActive = true;
    try {
      followUp(_cursors.selections);
    } finally {
      _followUpEditActive = previous;
    }
  }

  /// The `followUp` half of upstream's `typeAndAutoCloseWithUndoStop`
  /// (`cursorTypeEditOperations.ts:185-201`), for the multi-cursor typing path
  /// (the single-cursor path builds the same closure in
  /// `text_input_bridge.dart`'s `_autoClose`).
  ///
  /// Upstream (`:191-198`) re-reads the model when the callback runs and only
  /// auto-closes when *exactly one* edit landed since the result was built
  /// (`model.getVersionId() === expectedVersionId`), the selection count still
  /// matches the `typeCommands`, every selection is a caret past `ch.length`,
  /// and the `ch.length` characters before each caret are still `ch`. Anything
  /// else returns null, i.e. no second edit. The port mirrors each guard and
  /// additionally skips the cursors whose plan never carried a closing token
  /// ([autoCloseFired]) — the port resolves the pair per cursor while
  /// upstream
  /// resolves one pair for the whole batch.
  ///
  /// The edit it applies is upstream's
  /// `new TypeWithAutoClosingCommand(selection, ch, false, close)`
  /// (`:199`): insert the closing token at the caret and leave the caret
  /// in front of it (`columnDeltaOffset = -closeCharacter.length`,
  /// `:973`). Its own result is `false`/`false` (`:198-200`), so it opens a
  /// fresh undo element right after `cursor.ts:389` closed the typing element
  /// and leaves that element open — which is exactly what makes the first
  /// `Undo` remove only the auto-closed characters.
  EditOperationFollowUp _autoCloseFollowUp({
    required String ch,
    required String closeToken,
    required List<bool> autoCloseFired,
    required int expectedVersionId,
  }) {
    return (List<Selection> postEditSelections) {
      if (_document.getVersionId() != expectedVersionId) return;
      if (postEditSelections.length != autoCloseFired.length) return;
      final String current = _document.getValue();
      final List<_EditPlan> followUpPlans = <_EditPlan>[];
      for (int i = 0; i < postEditSelections.length; i++) {
        if (!autoCloseFired[i]) continue;
        final Selection selection = postEditSelections[i];
        final bool isCaret =
            selection.selectionStartLineNumber ==
                selection.positionLineNumber &&
            selection.selectionStartColumn == selection.positionColumn;
        if (!isCaret) return;
        if (selection.positionColumn <= ch.length) return;
        final int caret = _document.getOffsetAt(
          selection.positionLineNumber,
          selection.positionColumn,
        );
        if (current.substring(caret - ch.length, caret) != ch) return;
        followUpPlans.add(
          _EditPlan(
            start: caret,
            end: caret,
            text: closeToken,
            caretBase: caret,
          ),
        );
      }
      if (followUpPlans.isEmpty) return;
      final bool applied = _applyUserEditPlans(
        followUpPlans,
        editOperationResult: const EditOperationResult(),
      );
      // `cursor.ts:386` for the follow-up's own result: its type is
      // `TypingOther` (`cursorTypeEditOperations.ts:196-200`), recorded
      // even though the result pushes nothing.
      if (applied) _prevEditOperationType = EditOperationType.typingOther;
    };
  }

  Selection _selectionFromOffsets(int anchorOffset, int extentOffset) {
    final int length = _document.getValue().length;
    final int anchor = anchorOffset.clamp(0, length);
    final int extent = extentOffset.clamp(0, length);
    final Position anchorPosition = _document.getPositionAt(anchor);
    final Position extentPosition = _document.getPositionAt(extent);
    return Selection(
      anchorPosition.lineNumber,
      anchorPosition.column,
      extentPosition.lineNumber,
      extentPosition.column,
    );
  }

  @override
  void undo() {
    _checkNotDisposed();
    _document.undo();
  }

  @override
  void redo() {
    _checkNotDisposed();
    _document.redo();
  }

  @override
  bool pushUndoStop() {
    _checkNotDisposed();
    if (readOnly) return false;
    _document.pushStackElement();
    _editGroupType = null;
    return true;
  }

  @override
  bool popUndoStop() {
    _checkNotDisposed();
    if (readOnly) return false;
    _document.popStackElement();
    return true;
  }

  @override
  EditOperationType getPrevEditOperationType() => _prevEditOperationType;

  @override
  ({EditOperationType type, bool pushBefore}) simpleCharacterTypeOperation(
    String ch,
  ) {
    // `cursorTypeEditOperations.ts:565-568`: `const opType =
    // getTypingOperation(ch, prevEditOperationType)` and
    // `shouldPushStackElementBefore: shouldPushStackElementBetween(
    // prevEditOperationType, opType)` with `shouldPushStackElementAfter:
    // false`. `_prevEditOperationType` is the field `cursor.ts:578` passes
    // in, read before the batch runs (`cursor.ts:361` pushes first, `:386`
    // records the type afterwards).
    final EditOperationType opType = _getTypingOperation(
      ch,
      _prevEditOperationType,
    );
    return (
      type: opType,
      pushBefore: _shouldPushStackElementBetween(
        _prevEditOperationType,
        opType,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Document events
  // ---------------------------------------------------------------------------

  /// Model decoration tree changed (`onDidChangeModelDecorations`): forward a
  /// `decorations` change so views and hosts observe annotations added through
  /// `Document.deltaDecorations`/`changeDecorations` without polling.
  void _handleModelDecorationsChanged() {
    if (_disposed) return;
    // A content edit shifts tracked decoration ranges; the document notifies
    // decoration listeners before the content listener. Defer to the content
    // notification so one edit produces one aggregated change event.
    if (_document.getVersionId() != _lastKnownVersionId) {
      _pendingDecorationChange = true;
      return;
    }
    _emit(decorations: true);
  }

  void _handleDocumentChanged(DocumentContentChangedEvent event) {
    final String oldValue = _lastKnownValue;
    _lastKnownValue = _document.getValue();
    _lastKnownVersionId = _document.getVersionId();
    final bool decorationsChanged = _pendingDecorationChange;
    _pendingDecorationChange = false;
    // The transient `valueSetReplacement` highlight is not a tracked
    // decoration in this port. Clear it on any content change so an edit made
    // during the 350 ms window cannot leave a stale range behind; the
    // in-place replacement sets its own fresh highlight after this handler.
    _inPlaceReplaceHighlightTimer?.cancel();
    _inPlaceReplaceHighlightTimer = null;
    _inPlaceReplaceHighlight = null;
    // Track `mightContainUnusualLineTerminators` like the piece-tree buffer
    // does: an edit that inserts LS/PS flips the flag; the removal pass clears
    // it. Undo restores the flag but, like upstream, does not run the detector.
    if (!_removingUnusualLineTerminators) {
      if (!_mightContainUnusualLineTerminators) {
        for (final DocumentContentChange change in event.changes) {
          if (containsUnusualLineTerminators(change.text)) {
            _mightContainUnusualLineTerminators = true;
            break;
          }
        }
      }
      if (!event.isUndoing && _mightContainUnusualLineTerminators) {
        _scheduleUnusualLineTerminatorsCheck();
      }
    }
    // Linked editing reacts to the concrete change list before the cursor
    // restoration below; decoration ranges were already shifted by the model.
    _linkedEditing.handleDocumentContent(event);
    if (event.isUndoing || event.isRedoing) {
      _autoClosedPairs.clear();
    } else {
      _transformAutoClosedPairs(event.changes);
    }
    if (_suspendModelSync) return;
    // `cursor.ts:252-255` — a raw content change the cursor did not handle
    // itself (`_isHandling` false upstream) resets the operation type; the
    // port's `_suspendModelSync` is the same guard (external `applyEdits`,
    // and undo/redo — `event.isUndoing` arrives here too).
    _prevEditOperationType = EditOperationType.other;
    final List<Selection> before = _cursors.selections;
    if (event.resultingSelection != null) {
      _cursors.restoreSelections(event.resultingSelection);
    } else if (event.changes.isNotEmpty) {
      // An external/programmatic `model.applyEdits` (undo/redo use
      // `resultingSelection`): map cursor positions through the changes
      // instead of merely clamping them, so editors built on an external
      // Document keep sensible cursors.
      _setCursorStates(
        _mapSelectionsThroughChanges(before, oldValue, event.changes),
      );
    } else {
      _cursors.clampToDocument();
    }
    _pruneAutoClosedPairs();
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      _cursors.selections,
    );
    _emit(
      content: true,
      selection: selectionChanged,
      decorations: decorationsChanged,
      userInitiated: _userCommandActive,
    );
  }

  /// Offsets in [text] for a model position. Used only to deduplicate the
  /// pre-edit cursor coordinates of an external content change.
  int _offsetAtInText(String text, int lineNumber, int column) {
    int line = 1;
    int lineStart = 0;
    for (int i = 0; i < text.length && line < lineNumber; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        line++;
        lineStart = i + 1;
      }
    }
    return (lineStart + column - 1).clamp(0, text.length);
  }

  List<Selection> _mapSelectionsThroughChanges(
    List<Selection> selections,
    String oldValue,
    List<DocumentContentChange> changes,
  ) {
    final List<DocumentContentChange> sorted =
        List<DocumentContentChange>.of(changes)..sort(
          (DocumentContentChange a, DocumentContentChange b) =>
              a.rangeOffset.compareTo(b.rangeOffset),
        );
    int mapOffset(int offset) {
      int delta = 0;
      for (final DocumentContentChange change in sorted) {
        final int start = change.rangeOffset;
        final int oldEnd = start + change.rangeLength;
        if (offset <= start) break;
        if (offset >= oldEnd) {
          delta += change.text.length - change.rangeLength;
          continue;
        }
        return start + delta;
      }
      return offset + delta;
    }

    final List<Selection> mapped = <Selection>[];
    for (final Selection selection in selections) {
      final int anchor = mapOffset(
        _offsetAtInText(
          oldValue,
          selection.selectionStartLineNumber,
          selection.selectionStartColumn,
        ),
      );
      final int extent = mapOffset(
        _offsetAtInText(
          oldValue,
          selection.positionLineNumber,
          selection.positionColumn,
        ),
      );
      mapped.add(_selectionFromOffsets(anchor, extent));
    }
    return mapped;
  }

  void _transformAutoClosedPairs(List<DocumentContentChange> changes) {
    if (_autoClosedPairs.isEmpty || changes.isEmpty) return;
    final List<DocumentContentChange> sorted =
        List<DocumentContentChange>.of(changes)..sort(
          (DocumentContentChange a, DocumentContentChange b) =>
              a.rangeOffset.compareTo(b.rangeOffset),
        );
    for (final DocumentContentChange change in sorted) {
      final int start = change.rangeOffset;
      final int oldEnd = start + change.rangeLength;
      final int delta = change.text.length - change.rangeLength;
      int? map(int offset) {
        if (offset < start) return offset;
        if (offset >= oldEnd) return offset + delta;
        return null;
      }

      _autoClosedPairs.removeWhere((_AutoClosedPair pair) {
        final int? open = map(pair.openStart);
        final int? close = map(pair.closeStart);
        if (open == null || close == null) return true;
        pair.openStart = open;
        pair.closeStart = close;
        return false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Commands
  // ---------------------------------------------------------------------------

  @override
  Set<String> get registeredCommandIds =>
      Set<String>.unmodifiable(_commands.keys);

  @override
  bool isCommandRegistered(String id) => _commands.containsKey(id);

  @override
  List<MonacoCommandMetadata> get commandMetadata {
    final List<MonacoCommandMetadata> result = <MonacoCommandMetadata>[];
    final Set<String> seen = <String>{};
    for (final MonacoCommandMetadata builtIn
        in MonacoCommandCatalog.builtIn.descriptors) {
      if (!_commands.containsKey(builtIn.id)) continue;
      final MonacoCommandMetadata descriptor =
          _customMetadata[builtIn.id] ?? builtIn;
      result.add(descriptor);
      seen.add(descriptor.id);
    }
    // Host commands that are not in the built-in catalog, in registration
    // order. A command registered without metadata still gets a descriptor so
    // quick command covers everything the controller can run.
    for (final String id in _commands.keys) {
      if (!seen.add(id)) continue;
      final MonacoCommandMetadata? custom = _customMetadata[id];
      result.add(
        custom ??
            MonacoCommandMetadata(
              id: id,
              title: id,
              category: '扩展',
              when: _commands[id]!.allowReadOnly ? null : '!editorReadonly',
            ),
      );
    }
    return result;
  }

  void _registerBuiltins() {
    // Navigation commands. `select` variants keep the anchor; the others
    // collapse onto the moved caret. Every move closes the current undo group,
    // matching `viewModel.model.pushStackElement()` in Monaco's core commands.
    _moveCommand('cursorLeft', CursorMove.left);
    _moveCommand('cursorLeftSelect', CursorMove.left, extend: true);
    _moveCommand('cursorRight', CursorMove.right);
    _moveCommand('cursorRightSelect', CursorMove.right, extend: true);
    _moveCommand('cursorUp', CursorMove.up);
    _moveCommand('cursorUpSelect', CursorMove.up, extend: true);
    _moveCommand('cursorDown', CursorMove.down);
    _moveCommand('cursorDownSelect', CursorMove.down, extend: true);
    _moveCommand('cursorHome', CursorMove.lineStartNonWhitespace);
    _moveCommand(
      'cursorHomeSelect',
      CursorMove.lineStartNonWhitespace,
      extend: true,
    );
    _moveCommand('cursorLineStart', CursorMove.lineStart);
    _moveCommand('cursorLineStartSelect', CursorMove.lineStart, extend: true);
    _moveCommand('cursorEnd', CursorMove.cursorEnd);
    _moveCommand('cursorEndSelect', CursorMove.cursorEnd, extend: true);
    _moveCommand('cursorLineEnd', CursorMove.lineEnd);
    _moveCommand('cursorLineEndSelect', CursorMove.lineEnd, extend: true);
    _moveCommand('cursorWordLeft', CursorMove.wordLeft);
    _moveCommand('cursorWordLeftSelect', CursorMove.wordLeft, extend: true);
    // `cursorWordRight` is upstream `CursorWordRight`, i.e. `WordEnd`
    // navigation: it stops at the *end* of the next word (Ctrl/Cmd+Right).
    _register(
      'cursorWordRight',
      (Object? _) => _moveWordNavigation(
        left: false,
        navigation: WordNavigationType.wordEnd,
        extend: false,
      ),
      allowReadOnly: true,
    );
    _register(
      'cursorWordRightSelect',
      (Object? _) => _moveWordNavigation(
        left: false,
        navigation: WordNavigationType.wordEnd,
        extend: true,
      ),
      allowReadOnly: true,
    );
    // `contrib/wordOperations`: the remaining `MoveWordCommand` ids.
    // `cursorWordStart*`/`cursorWordEnd*` are the Visual-Studio-compatible
    // stops; the `cursorWordAccessibility*` family ignores the configured
    // `wordSeparators` and uses the default ones, matching upstream
    // `CursorWordAccessibilityLeft._move`.
    for (final bool extend in const <bool>[false, true]) {
      _register(
        extend ? 'cursorWordStartLeftSelect' : 'cursorWordStartLeft',
        (Object? _) => _moveWordNavigation(
          left: true,
          navigation: WordNavigationType.wordStart,
          extend: extend,
        ),
        allowReadOnly: true,
      );
      _register(
        extend ? 'cursorWordEndLeftSelect' : 'cursorWordEndLeft',
        (Object? _) => _moveWordNavigation(
          left: true,
          navigation: WordNavigationType.wordEnd,
          extend: extend,
        ),
        allowReadOnly: true,
      );
      _register(
        extend ? 'cursorWordStartRightSelect' : 'cursorWordStartRight',
        (Object? _) => _moveWordNavigation(
          left: false,
          navigation: WordNavigationType.wordStart,
          extend: extend,
        ),
        allowReadOnly: true,
      );
      _register(
        extend ? 'cursorWordEndRightSelect' : 'cursorWordEndRight',
        (Object? _) => _moveWordNavigation(
          left: false,
          navigation: WordNavigationType.wordEnd,
          extend: extend,
        ),
        allowReadOnly: true,
      );
      _register(
        extend
            ? 'cursorWordAccessibilityLeftSelect'
            : 'cursorWordAccessibilityLeft',
        (Object? _) => _moveWordNavigation(
          left: true,
          navigation: WordNavigationType.wordAccessibility,
          extend: extend,
          useDefaultWordSeparators: true,
        ),
        allowReadOnly: true,
      );
      _register(
        extend
            ? 'cursorWordAccessibilityRightSelect'
            : 'cursorWordAccessibilityRight',
        (Object? _) => _moveWordNavigation(
          left: false,
          navigation: WordNavigationType.wordAccessibility,
          extend: extend,
          useDefaultWordSeparators: true,
        ),
        allowReadOnly: true,
      );
    }
    // Word-part movement (`contrib/wordPartOperations`). Unlike the plain
    // word moves, these stop at camel/snake/kebab boundaries too and, when
    // extending, keep the original anchor.
    _register(
      'cursorWordPartLeft',
      (Object? _) => _moveWordPart(left: true, extend: false),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartLeftSelect',
      (Object? _) => _moveWordPart(left: true, extend: true),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartStartLeft',
      (Object? _) => _moveWordPart(left: true, extend: false),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartStartLeftSelect',
      (Object? _) => _moveWordPart(left: true, extend: true),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartRight',
      (Object? _) => _moveWordPart(left: false, extend: false),
      allowReadOnly: true,
    );
    _register(
      'cursorWordPartRightSelect',
      (Object? _) => _moveWordPart(left: false, extend: true),
      allowReadOnly: true,
    );
    _register(
      'expandLineSelection',
      (Object? _) => _expandLineSelection(),
      allowReadOnly: true,
    );
    _moveCommand('cursorPageUp', CursorMove.pageUp);
    _moveCommand('cursorPageUpSelect', CursorMove.pageUp, extend: true);
    _moveCommand('cursorPageDown', CursorMove.pageDown);
    _moveCommand('cursorPageDownSelect', CursorMove.pageDown, extend: true);
    _moveCommand('cursorTop', CursorMove.documentStart);
    _moveCommand('cursorTopSelect', CursorMove.documentStart, extend: true);
    _moveCommand('cursorBottom', CursorMove.documentEnd);
    _moveCommand('cursorBottomSelect', CursorMove.documentEnd, extend: true);

    _register(
      'editor.action.selectAll',
      (Object? _) => _selectAll(),
      allowReadOnly: true,
    );
    _register(
      'cancelSelection',
      (Object? _) => _cancelSelection(),
      allowReadOnly: true,
    );
    _register(
      'removeSecondaryCursors',
      (Object? _) => _removeSecondaryCursors(),
      allowReadOnly: true,
    );
    // `contrib/anchorSelect`: selection commands, allowed on read-only models.
    _register(
      'editor.action.setSelectionAnchor',
      (Object? _) => setSelectionAnchor(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.goToSelectionAnchor',
      (Object? _) => goToSelectionAnchor(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.selectFromAnchorToCursor',
      (Object? _) => selectFromAnchorToCursor(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.cancelSelectionAnchor',
      (Object? _) => cancelSelectionAnchor(),
      allowReadOnly: true,
    );
    // `contrib/wordHighlighter`: navigation and on-demand trigger. All three
    // are cursor/decoration actions, so they stay available on read-only
    // models like upstream.
    _register(
      'editor.action.wordHighlight.next',
      (Object? _) => _wordHighlighter.moveNext(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.wordHighlight.prev',
      (Object? _) => _wordHighlighter.moveBack(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.wordHighlight.trigger',
      (Object? _) => unawaited(_wordHighlighter.trigger()),
      allowReadOnly: true,
    );
    // `contrib/gotoError`: all four navigation actions only move the cursor
    // and show a read-only popup, so they stay available on read-only models
    // like upstream (the actions carry no writable precondition).
    _register(
      'editor.action.marker.next',
      (Object? _) => navigateMarker(next: true),
      allowReadOnly: true,
    );
    _register(
      'editor.action.marker.prev',
      (Object? _) => navigateMarker(next: false),
      allowReadOnly: true,
    );
    _register(
      'editor.action.marker.nextInFiles',
      (Object? _) => navigateMarker(next: true, multiFile: true),
      allowReadOnly: true,
    );
    _register(
      'editor.action.marker.prevInFiles',
      (Object? _) => navigateMarker(next: false, multiFile: true),
      allowReadOnly: true,
    );
    // Upstream `closeMarkersNavigation` has the `markersNavigationVisible`
    // precondition; the keybinding carries that `when` and the handler is a
    // harmless no-op while hidden.
    _register(
      'closeMarkersNavigation',
      (Object? _) => closeMarkersNavigation(),
      allowReadOnly: true,
    );
    // `contrib/linkedEditing`: `editor.action.linkedEditing` has the
    // `writable && hasRenameProvider` precondition upstream (the keybinding and
    // command catalog carry both context keys; the handler repeats the rename
    // check so direct `executeCommand` calls cannot bypass it).
    // `cancelLinkedEditingInput` only runs while the session is visible (the
    // context key guards its Escape binding) and is safe on read-only models.
    _register('editor.action.linkedEditing', (Object? _) {
      if (!hasRenameProvider) return;
      unawaited(_linkedEditing.start());
    }, allowReadOnly: false);
    _register(
      'cancelLinkedEditingInput',
      (Object? _) => _linkedEditing.cancel(),
      allowReadOnly: true,
    );
    _register('undo', (Object? _) => _document.undo(), allowReadOnly: false);
    _register('redo', (Object? _) => _document.redo(), allowReadOnly: false);
    _register(
      'editor.action.insertSnippet',
      _insertSnippetCommand,
      allowReadOnly: false,
    );
    // `contrib/snippet/browser/snippetController2.ts:378-400`: `EditorCommand`s
    // whose precondition is `SnippetController2.InSnippetMode` (`inSnippetMode`),
    // with no `writable` precondition. Upstream `EditorCommand.runCommand`
    // (`editorExtensions.ts:314-326`) checks the precondition before invoking
    // the contribution handler (so an out-of-mode `executeCommand` no-ops while
    // the command itself is still registered and resolves), and folds the
    // precondition into the keybinding `when`. `leaveSnippet`/`acceptSnippet`
    // public methods apply the same precondition check.
    _register(
      'leaveSnippet',
      (Object? _) => leaveSnippet(),
      allowReadOnly: true,
    );
    _register(
      'acceptSnippet',
      (Object? _) => acceptSnippet(),
      allowReadOnly: true,
    );
    // `snippetController2.ts:348-357`: `jumpToNextSnippetPlaceholder` is an
    // `EditorCommand` with the `InSnippetMode && HasNextTabstop` precondition
    // and no `writable` precondition. The port's Tab keybinding routes
    // through `_insertTab` instead (upstream binds Tab to this command), so
    // the command id itself is only reached by the snippet-choice
    // completion's `command` (`:190-193`) and by `executeCommand` callers.
    _register(
      'jumpToNextSnippetPlaceholder',
      (Object? _) => jumpToNextSnippetPlaceholder(),
      allowReadOnly: true,
    );

    _register(
      'deleteLeft',
      (Object? _) => _deleteByCharacter(left: true),
      allowReadOnly: false,
    );
    _register(
      'deleteRight',
      (Object? _) => _deleteByCharacter(left: false),
      allowReadOnly: false,
    );
    _register(
      'deleteWordLeft',
      (Object? _) => _deleteByWord(left: true),
      allowReadOnly: false,
    );
    _register(
      'deleteWordRight',
      (Object? _) => _deleteByWord(left: false),
      allowReadOnly: false,
    );
    _register(
      'deleteWordPartLeft',
      (Object? _) => _deleteWordPart(left: true),
      allowReadOnly: false,
    );
    _register(
      'deleteWordPartRight',
      (Object? _) => _deleteWordPart(left: false),
      allowReadOnly: false,
    );
    // `contrib/wordOperations` `DeleteWordCommand` ids. The `...Start/End...`
    // variants do not use the whitespace heuristic (`whitespaceHeuristics`
    // false upstream) and pick `WordStart`/`WordEnd` navigation; the bare
    // `deleteWordLeft/Right` above already cover the heuristic variants.
    _register(
      'deleteWordStartLeft',
      (Object? _) => _deleteWordNavigation(
        left: true,
        navigation: WordNavigationType.wordStart,
      ),
      allowReadOnly: false,
    );
    _register(
      'deleteWordEndLeft',
      (Object? _) => _deleteWordNavigation(
        left: true,
        navigation: WordNavigationType.wordEnd,
      ),
      allowReadOnly: false,
    );
    _register(
      'deleteWordStartRight',
      (Object? _) => _deleteWordNavigation(
        left: false,
        navigation: WordNavigationType.wordStart,
      ),
      allowReadOnly: false,
    );
    _register(
      'deleteWordEndRight',
      (Object? _) => _deleteWordNavigation(
        left: false,
        navigation: WordNavigationType.wordEnd,
      ),
      allowReadOnly: false,
    );
    // `deleteInsideWord` accepts `{ onlyWord?: boolean }`.
    _register(
      'deleteInsideWord',
      (Object? argument) => _deleteInsideWord(
        onlyWord: _deleteInsideWordOnlyWordArgument(argument),
      ),
      allowReadOnly: false,
    );
    _register('tab', (Object? _) => _insertTab(), allowReadOnly: false);
    _register(
      'editor.action.insertLineBefore',
      (Object? _) => _insertLine(before: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertLineAfter',
      (Object? _) => _insertLine(before: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.jumpToBracket',
      (Object? _) => _jumpToBracket(),
      allowReadOnly: true,
    );
    // `contrib/fontZoom/browser/fontZoom.ts`: the three actions mutate the
    // global `EditorZoom` level, so they apply to every mounted editor.
    // Upstream has no precondition and no keybinding, so they stay available
    // on read-only models.
    _register(
      'editor.action.fontZoomIn',
      (Object? _) =>
          EditorZoom.instance.setZoomLevel(EditorZoom.instance.zoomLevel + 1),
      allowReadOnly: true,
    );
    _register(
      'editor.action.fontZoomOut',
      (Object? _) =>
          EditorZoom.instance.setZoomLevel(EditorZoom.instance.zoomLevel - 1),
      allowReadOnly: true,
    );
    _register(
      'editor.action.fontZoomReset',
      (Object? _) => EditorZoom.instance.setZoomLevel(0),
      allowReadOnly: true,
    );
    // `contrib/bracketMatching/browser/bracketMatching.ts`: Select to Bracket
    // accepts `{ selectBrackets: boolean }` (default true) and Remove Brackets
    // edits the model, so it carries the writable precondition.
    _register(
      'editor.action.selectToBracket',
      (Object? argument) =>
          _selectToBracket(selectBrackets: _selectBracketsArgument(argument)),
      allowReadOnly: true,
    );
    _register(
      'editor.action.removeBrackets',
      (Object? _) => _removeBrackets(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertNewline',
      (Object? _) => _insertNewline(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertFinalNewLine',
      (Object? _) => _insertFinalNewLine(),
      allowReadOnly: false,
    );
    // `contrib/inPlaceReplace`: the `.up` action replaces with the previous
    // value (`run(source, false)` upstream) and `.down` with the next value
    // (`run(source, true)`). Both carry the `writable` precondition.
    _register(
      'editor.action.inPlaceReplace.up',
      (Object? _) => replaceWithPreviousValue(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.inPlaceReplace.down',
      (Object? _) => replaceWithNextValue(),
      allowReadOnly: false,
    );
    // `standalone/browser/inspectTokens`: the action has no precondition, so
    // it also runs on read-only models (it only inspects).
    _register(
      'editor.action.inspectTokens',
      (Object? _) => showInspectTokens(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.commentLine',
      (Object? _) => _commentSelection(toggle: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.addCommentLine',
      (Object? _) => _commentSelection(addOnly: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.removeCommentLine',
      (Object? _) => _commentSelection(removeOnly: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.blockComment',
      (Object? _) => _blockComment(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.indentLines',
      (Object? _) => _changeLineIndent(indent: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.outdentLines',
      (Object? _) => _changeLineIndent(indent: false),
      allowReadOnly: false,
    );
    _register(
      'outdent',
      (Object? _) => _changeLineIndent(indent: false),
      allowReadOnly: false,
    );
    // `contrib/indentation`: `ReindentLinesAction` reindents the whole
    // document, `ReindentSelectedLinesAction` the selected lines plus the line
    // above the selection (unless the selection starts on line 1).
    _register(
      'editor.action.reindentlines',
      (Object? _) => _reindentLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.reindentselectedlines',
      (Object? _) => _reindentSelectedLines(),
      allowReadOnly: false,
    );
    // `contrib/indentation`: the two indentation-conversion actions rewrite
    // every line's leading whitespace and then update the model's
    // `insertSpaces`; `DetectIndentation` re-runs `guessIndentation` from the
    // content and has no precondition upstream.
    _register(
      'editor.action.indentationToSpaces',
      (Object? _) => _convertIndentation(tabsToSpaces: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.indentationToTabs',
      (Object? _) => _convertIndentation(tabsToSpaces: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.detectIndentation',
      (Object? _) => _detectIndentationFromContent(),
      allowReadOnly: true,
    );
    // The remaining actions in `indentation.ts` — `IndentUsingTabs`
    // (`editor.action.indentUsingTabs`), `IndentUsingSpaces`
    // (`editor.action.indentUsingSpaces`) and `ChangeTabDisplaySize`
    // (`editor.action.changeTabDisplaySize`) — open an `IQuickInputService`
    // picker for the tab size (1..8). This port has no quick-input service, so
    // they stay unregistered and `executeCommand` returns false for them.
    _register(
      'editor.action.deleteLines',
      (Object? _) => _deleteSelectedLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveLinesUpAction',
      (Object? _) => _moveSelectedLines(up: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveLinesDownAction',
      (Object? _) => _moveSelectedLines(up: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.copyLinesUpAction',
      (Object? _) => _copySelectedLines(up: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.copyLinesDownAction',
      (Object? _) => _copySelectedLines(up: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.joinLines',
      (Object? _) => _joinSelectedLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.sortLinesAscending',
      (Object? _) => _sortSelectedLines(ascending: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.sortLinesDescending',
      (Object? _) => _sortSelectedLines(ascending: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.removeDuplicateLines',
      (Object? _) => _removeDuplicateLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.reverseLines',
      (Object? _) => _reverseLines(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToUppercase',
      (Object? _) => _transformSelection((String s) => s.toUpperCase()),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToLowercase',
      (Object? _) => _transformSelection((String s) => s.toLowerCase()),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToTitlecase',
      (Object? _) => _transformSelection(_titleCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToSnakecase',
      (Object? _) => _transformSelection(_snakeCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToKebabcase',
      (Object? _) => _transformSelection(_kebabCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToCamelcase',
      (Object? _) => _transformSelection(_camelCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transformToPascalcase',
      (Object? _) => _transformSelection(_pascalCase),
      allowReadOnly: false,
    );
    _register(
      'editor.action.duplicateSelection',
      (Object? _) => _duplicateSelection(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.transpose',
      (Object? _) => _transpose(),
      allowReadOnly: false,
    );
    // `contrib/caretOperations`: transpose the two letters around each empty
    // cursor, and move single-line selected text one character left/right
    // (the latter are exposed without default keybindings upstream).
    _register(
      'editor.action.transposeLetters',
      (Object? _) => _transposeLetters(),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveCarretLeftAction',
      (Object? _) => _moveCaret(left: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveCarretRightAction',
      (Object? _) => _moveCaret(left: false),
      allowReadOnly: false,
    );
    // Upstream's ids use the historical "Carret" typo; register the corrected
    // spelling as an alias too so Dart callers do not have to remember it.
    _register(
      'editor.action.moveCaretLeftAction',
      (Object? _) => _moveCaret(left: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.moveCaretRightAction',
      (Object? _) => _moveCaret(left: false),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertCursorAbove',
      (Object? _) => _addCursor(up: true),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertCursorBelow',
      (Object? _) => _addCursor(up: false),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectUp',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.up),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectDown',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.down),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectPageUp',
      (Object? argument) => _columnSelect(
        direction: _ColumnSelectDirection.up,
        steps: _pageSizeFromViewportLines(argument),
      ),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectPageDown',
      (Object? argument) => _columnSelect(
        direction: _ColumnSelectDirection.down,
        steps: _pageSizeFromViewportLines(argument),
      ),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectLeft',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.left),
      allowReadOnly: false,
    );
    _register(
      'cursorColumnSelectRight',
      (Object? _) => _columnSelect(direction: _ColumnSelectDirection.right),
      allowReadOnly: false,
    );
    _register(
      'editor.action.insertCursorAtEndOfEachLineSelected',
      (Object? _) => _insertCursorAtLineEnds(),
      allowReadOnly: true,
    );
    _register(
      'editor.action.addSelectionToNextFindMatch',
      (Object? _) => _addOccurrence(forward: true),
      allowReadOnly: true,
    );
    _register(
      'editor.action.addSelectionToPreviousFindMatch',
      (Object? _) => _addOccurrence(forward: false),
      allowReadOnly: true,
    );
    // `editor.action.moveSelectionToNextFindMatch` /
    // `editor.action.moveSelectionToPreviousFindMatch`: the last selection is
    // *replaced* by the next/previous match instead of a new one being added.
    _register(
      'editor.action.moveSelectionToNextFindMatch',
      (Object? _) => _moveSelectionToFindMatch(forward: true),
      allowReadOnly: true,
    );
    _register(
      'editor.action.moveSelectionToPreviousFindMatch',
      (Object? _) => _moveSelectionToFindMatch(forward: false),
      allowReadOnly: true,
    );
    _register(
      'editor.action.selectHighlights',
      (Object? _) => _selectAllOccurrences(),
      allowReadOnly: true,
    );
    // `editor.action.changeAll` is upstream `CompatChangeAll`, an alias of
    // "Select All Occurrences of Find Match" with a different precondition
    // (`writable && editorTextFocus`) and keybinding (CtrlCmd+F2).
    _register(
      'editor.action.changeAll',
      (Object? _) => _selectAllOccurrences(),
      allowReadOnly: false,
    );
    // `editor.action.addCursorsToTop` / `...Bottom` (`InsertCursorAtEndOfLineSelected`
    // / `InsertCursorAtTopOfLineSelected` in `contrib/multicursor`).
    _register(
      'editor.action.addCursorsToTop',
      (Object? _) => _addCursorsToLineEdge(toTop: true),
      allowReadOnly: true,
    );
    _register(
      'editor.action.addCursorsToBottom',
      (Object? _) => _addCursorsToLineEdge(toTop: false),
      allowReadOnly: true,
    );
    // `editor.action.focusNextCursor` / `editor.action.focusPreviousCursor`:
    // rotate the cursor states so the next/previous cursor becomes primary.
    // Upstream returns early on a read-only cursor configuration.
    _register('editor.action.focusNextCursor', (Object? _) {
      if (readOnly) return;
      _focusCursor(next: true);
    }, allowReadOnly: true);
    _register('editor.action.focusPreviousCursor', (Object? _) {
      if (readOnly) return;
      _focusCursor(next: false);
    }, allowReadOnly: true);
    _register('cursorUndo', (Object? _) => _cursorUndo(), allowReadOnly: true);
    _register('cursorRedo', (Object? _) => _cursorRedo(), allowReadOnly: true);
    // `contrib/message/browser/messageController.ts`: `leaveEditorMessage`
    // closes the inline message; Escape is bound while `messageVisible`.
    _register(
      'leaveEditorMessage',
      (Object? _) => _messageController.closeMessage(),
      allowReadOnly: true,
    );
    // Upstream `hasDocumentFormattingProvider` is true when either a document
    // or a range formatting provider exists; range providers act as synthetic
    // document formatters.
    if (_formattingService != null || _rangeFormattingService != null) {
      _register(
        'editor.action.formatDocument',
        (Object? _) => _formatDocument(),
        allowReadOnly: false,
      );
    }
    if (_rangeFormattingService != null) {
      _register(
        'editor.action.formatSelection',
        (Object? _) => _formatSelection(),
        allowReadOnly: false,
      );
    }
    _register('editor.action.applyTextEdits', (Object? argument) {
      if (argument is List<MonacoTextEdit>) {
        _applyMonacoTextEdits(argument);
      }
    }, allowReadOnly: false);
    _register('editor.action.dropText', (Object? argument) {
      if (argument is String && argument.isNotEmpty) {
        _insertDroppedText(argument);
      }
    }, allowReadOnly: false);
    _register('editor.action.toggleOvertypeInsertMode', (Object? _) {
      _options = _options.copyWith(overtype: !_options.overtype);
      // Upstream `InputMode.setInputMode` fires `onDidChangeInputMode`, which
      // recomputes the editor configuration (`editorConfiguration.ts:100,132`)
      // and therefore refreshes `CursorConfiguration.inputMode`
      // (`cursorCommon.ts:183-185`). Keep the cached snapshot in sync while
      // preserving the effective (detected/overridden) model options.
      _cursorConfiguration?.update(
        options: _options,
        tabSize: tabSize,
        insertSpaces: insertSpaces,
      );
      _emit(options: true, userInitiated: true);
    }, allowReadOnly: true);
    _register(
      'editor.action.smartSelect.expand',
      (Object? _) => unawaited(smartSelect(expand: true)),
      allowReadOnly: true,
    );
    // 1:1: `CommandsRegistry.registerCommandAlias('editor.action.smartSelect.grow',
    // 'editor.action.smartSelect.expand')` (`smartSelect.ts:176`) — the old
    // command id; the same handler and preconditions as `expand`.
    _register(
      'editor.action.smartSelect.grow',
      (Object? _) => unawaited(smartSelect(expand: true)),
      allowReadOnly: true,
    );
    _register(
      'editor.action.smartSelect.shrink',
      (Object? _) => unawaited(smartSelect(expand: false)),
      allowReadOnly: true,
    );
    // `smartSelect.ts` `CommandsRegistry.registerCommand(
    // '_executeSelectionRangeProvider', ...)`: the command is internal
    // (extension/provider-test bridge) and has no precondition upstream, so
    // it stays available on a read-only model. Its argument is the positions
    // array (upstream `[resource, positions]`; the controller owns the model),
    // validated like upstream's
    // `assertType(isArrayOf(positions, p => Position.isIPosition(p)))`.
    // The command handlers are synchronous in this port, so the asynchronous
    // chain result is exposed through
    // [executeSelectionRangeProvider] instead of a returned promise.
    _register(MonacoSmartSelectCommands.executeSelectionRangeProvider, (
      Object? argument,
    ) {
      final List<Position>? positions = _selectionRangeCommandPositions(
        argument,
      );
      if (positions == null) return;
      unawaited(executeSelectionRangeProvider(positions));
    }, allowReadOnly: true);
    // `structuralDiff.contribution.ts:17-40` `CommandsRegistry.registerCommand(
    // '_executeStructuralDiffProvider', ...)`: the extension/provider bridge
    // behind `vscode.executeStructuralDiffProvider` (`extHostApiCommands.ts:387`),
    // registered unconditionally upstream with no precondition, so it stays
    // available on a read-only model too. Its argument is the
    // `[original, modified]` URI pair (upstream takes them as two command
    // arguments; the port's handlers take one), validated like upstream's
    // `assertType(URI.isUri(...))` pair by `StructuralDiffCommand.resourcesOf`.
    // The handler reads [structuralDiffCommand] per invocation so a
    // `MonacoLanguageRuntime` installed on attach is the one that runs; the
    // asynchronous result/failure is exposed through
    // [executeStructuralDiffProvider] (and reported through
    // `StructuralDiffs.onUnexpectedError`) because the command handlers are
    // synchronous in this port.
    _register(
      MonacoStructuralDiffCommands.executeStructuralDiffProvider,
      (Object? argument) => structuralDiffCommand.handleArgument(argument),
      allowReadOnly: true,
    );
    // `standalone/browser/toggleHighContrast/toggleHighContrast.ts`: a
    // standalone theme action with no precondition, so it stays available on a
    // read-only model. A host keybinding resolves through the command registry
    // to this handler, and quick command discovers it through the catalog.
    _register(
      'editor.action.toggleHighContrast',
      (Object? _) => MonacoThemes.toggleHighContrast(),
      allowReadOnly: true,
    );
    // `contrib/toggleTabFocusMode/browser/toggleTabFocusMode.ts`: toggles the
    // process-wide `TabFocus` mode. Upstream has no precondition, so this is
    // allowed on read-only editors. `MonacoTabFocus.toggle()` records the
    // upstream alert text on `MonacoTabFocus.instance.lastAnnouncement`.
    _register(
      'editor.action.toggleTabFocusMode',
      (Object? _) => MonacoTabFocus.instance.toggle(),
      allowReadOnly: true,
    );

    if (_clipboard != null) {
      _register(
        'editor.action.clipboardCopyAction',
        (Object? _) => _copy(),
        allowReadOnly: true,
      );
      _register(
        'editor.action.clipboardCutAction',
        (Object? _) => _cut(),
        allowReadOnly: false,
      );
      _register(
        'editor.action.clipboardPasteAction',
        (Object? _) => _paste(),
        allowReadOnly: false,
      );
      // `contrib/clipboard/browser/clipboard.ts`
      // `ExecCommandCopyWithSyntaxHighlightingAction`: no precondition upstream
      // (`precondition: undefined`), so it also runs on a read-only model
      // (copying never edits). The action forces
      // `CopyOptions.forceCopyWithSyntaxHighlighting` and then performs the
      // regular copy, which writes both the plain-text and `text/html`
      // flavours; it returns early when the selection is empty and
      // `emptySelectionClipboard` is off.
      _register(
        MonacoClipboardCommands.copyWithSyntaxHighlighting,
        (Object? _) => _copy(forceSyntaxHighlighting: true),
        allowReadOnly: true,
      );
    }
  }

  void _moveCommand(String id, CursorMove move, {bool extend = false}) {
    _register(id, (Object? argument) {
      _document.pushStackElement();
      // Upstream resolves every `CursorMove` page unit (`cursorPageUp`/
      // `cursorPageDown`, registered with `PAGE_SIZE_MARKER` at
      // `coreCommands.ts:797,813,865,881`) as `dynamicArgs.pageSize ||
      // viewModel.cursorConfig.pageSize` (`coreCommands.ts:676`), where
      // `cursorConfig.pageSize = max(1, floor(height / lineHeight) - 2)`
      // (`cursorCommon.ts:129`). The view's argument carries the raw
      // `viewportLines = floor(height / lineHeight)` (`view_layout.dart:903`),
      // so convert it here. Downstream's `viewportLines` parameters are only
      // read for page steps (`cursor_movement.dart:171,180` and
      // `_positionMoverFor` below), so the page size passes through them.
      final int viewportLines = _pageSizeFromViewportLines(argument);
      final bool changed = _cursors.moveSelections(
        move,
        extend: extend,
        viewportLines: viewportLines,
        wordSeparators: _options.wordSeparators,
        // Upstream disables WordStartFast with multiple cursors so cursors do
        // not stop at different positions.
        wordStartFast: _cursors.length <= 1,
        positionMover: _positionMoverFor(move, viewportLines),
      );
      if (changed) {
        _emit(selection: true, userInitiated: _userCommandActive);
      }
    }, allowReadOnly: true);
  }

  /// Wrapped/folded-aware replacement for vertical moves and smart Home.
  ///
  /// The controller itself is view-agnostic; the hosting widget attaches the
  /// ViewModel so model positions can be converted to view lines first.
  Position Function(Position position, CursorColumnMemory memory)?
  _positionMoverFor(CursorMove move, int viewportLines) {
    final ViewModel? viewModel = _viewModel;
    if (viewModel == null) return null;
    switch (move) {
      case CursorMove.up:
      case CursorMove.down:
      case CursorMove.pageUp:
      case CursorMove.pageDown:
      case CursorMove.lineStartNonWhitespace:
      case CursorMove.cursorEnd:
        break;
      default:
        return null;
    }
    return (Position position, CursorColumnMemory memory) {
      final Position viewPosition = viewModel.modelToViewPosition(position);
      if (move == CursorMove.lineStartNonWhitespace) {
        final ViewLine line = viewModel.getLine(viewPosition.lineNumber);
        final String content = line.content;
        int firstNonWhitespace = 0;
        while (firstNonWhitespace < content.length &&
            (content.codeUnitAt(firstNonWhitespace) == 0x20 ||
                content.codeUnitAt(firstNonWhitespace) == 0x09)) {
          firstNonWhitespace++;
        }
        final int targetColumn = firstNonWhitespace == 0
            ? 1
            : (viewPosition.column == firstNonWhitespace + 1
                  ? 1
                  : firstNonWhitespace + 1);
        memory.clear();
        return viewModel.viewToModelPosition(
          Position(viewPosition.lineNumber, targetColumn),
        );
      }
      if (move == CursorMove.cursorEnd) {
        final int viewLineMax = viewModel.getLineMaxColumn(
          viewPosition.lineNumber,
        );
        final int modelLineMax = _document.getLineMaxColumn(
          position.lineNumber,
        );
        final bool atEndOfViewLine = viewPosition.column == viewLineMax;
        final bool atEndOfWrappedLine =
            viewLineMax - viewPosition.column == modelLineMax - position.column;
        memory.clear();
        if (atEndOfViewLine || atEndOfWrappedLine) {
          return Position(position.lineNumber, modelLineMax);
        }
        return viewModel.viewToModelPosition(
          Position(viewPosition.lineNumber, viewLineMax),
        );
      }
      final bool page =
          move == CursorMove.pageUp || move == CursorMove.pageDown;
      final bool up = move == CursorMove.up || move == CursorMove.pageUp;
      final int step = page ? (viewportLines < 1 ? 1 : viewportLines) : 1;
      final int targetLine = (viewPosition.lineNumber + (up ? -step : step))
          .clamp(1, viewModel.viewLineCount);
      if (targetLine == viewPosition.lineNumber) return position;
      final int goalColumn = memory.preferredColumn ?? viewPosition.column;
      final int targetColumn = goalColumn.clamp(
        1,
        viewModel.getLineMaxColumn(targetLine),
      );
      memory.remember(goalColumn);
      return viewModel.viewToModelPosition(Position(targetLine, targetColumn));
    };
  }

  int _viewportLinesFromArgument(Object? argument) {
    if (argument is int) return argument;
    if (argument is Map) {
      final Object? value = argument['viewportLines'];
      if (value is int) return value;
    }
    return 0;
  }

  /// The page step for the paged `cursorMove` commands and for
  /// `cursorColumnSelectPageUp/PageDown`: 1:1
  /// `CursorConfiguration.pageSize` (`cursorCommon.ts:129`),
  /// `Math.max(1, Math.floor(layoutInfo.height / this.lineHeight) - 2)`,
  /// consumed by `ColumnSelection.columnSelectUp/Down` when paged
  /// (`cursorColumnSelection.ts:107,113`) and by `CursorMoveBasedCommand`
  /// for the `PAGE_SIZE_MARKER` units (`coreCommands.ts:670-677`).
  ///
  /// The hosting view passes `viewportLines = floor(height / lineHeight)`
  /// (`view_layout.dart:903` `lineCountForViewportHeight`) as the command
  /// argument, so the upstream page size is that value minus 2, clamped to
  /// 1. A missing argument reads as 0 and therefore clamps to 1 — the
  /// port's existing no-layout fallback (upstream always has layout info).
  int _pageSizeFromViewportLines(Object? argument) {
    final int pageSize = _viewportLinesFromArgument(argument) - 2;
    return pageSize < 1 ? 1 : pageSize;
  }

  // ---------------------------------------------------------------------------
  // Clipboard and basic edit commands (M2)
  // ---------------------------------------------------------------------------

  ({int start, int end}) _selectionOffsets(Selection selection) {
    final int anchor = _document.getOffsetAt(
      selection.getStartPosition().lineNumber,
      selection.getStartPosition().column,
    );
    final int extent = _document.getOffsetAt(
      selection.getPosition().lineNumber,
      selection.getPosition().column,
    );
    return anchor <= extent
        ? (start: anchor, end: extent)
        : (start: extent, end: anchor);
  }

  /// `ReplaceOvertypeCommand.getEditOperations`
  /// (`common/commands/replaceCommand.ts:56-68`): in overtype mode a paste
  /// replaces the selection (or the caret line position) plus
  /// `text.length - 1` characters after the selection's end — `text.length`
  /// after an empty selection. `addPositiveOffsetToModelPosition`
  /// (`replaceCommand.ts:214-238`) may walk past the initial end line, but the
  /// result is clamped to that line's max column, so only characters on the
  /// line where the selection ends are overwritten.
  ///
  /// Returns the pre-edit offset at which the replaced range ends; the cursor
  /// lands at `start + text.length` in the post-edit document
  /// (`computeCursorState` reads the inverse edit range's end).
  int _overtypeReplaceEndOffset(Selection selection, String text) {
    final ({int start, int end}) offsets = _selectionOffsets(selection);
    final int initialEndLineNumber = selection.endLineNumber;
    final Position initialEndPosition = _document.getPositionAt(offsets.end);
    final int offsetDelta =
        text.length + (offsets.start == offsets.end ? 0 : -1);
    if (offsetDelta < 0) {
      // Upstream's `addPositiveOffsetToModelPosition` throws on a negative
      // delta (an empty paste over a non-empty selection). Keep the plain
      // replace range instead of surfacing the exception from a paste.
      return offsets.end;
    }
    Position endPosition = _addPositiveOffsetToModelPosition(
      initialEndPosition,
      offsetDelta,
    );
    if (endPosition.lineNumber > initialEndLineNumber) {
      endPosition = Position(
        initialEndLineNumber,
        _document.getLineMaxColumn(initialEndLineNumber),
      );
    }
    return _document.getOffsetAt(endPosition.lineNumber, endPosition.column);
  }

  /// 1:1: `addPositiveOffsetToModelPosition` (`replaceCommand.ts:214-238`),
  /// shared with `ColumnSelectionPasteCommand`'s overtype branch (the upstream
  /// helper is a module-level function of `replaceCommand.ts` too).
  Position _addPositiveOffsetToModelPosition(Position position, int offset) =>
      addPositiveOffsetToModelPosition(_document, position, offset);

  /// `viewModel.setCursorColumnSelectData` (`viewModelImpl.ts:1174-1176` →
  /// `cursor.ts:141-143`) — a plain setter for the rectangle identity.
  ///
  /// The port additionally records [_columnSelectLastSelections] alongside
  /// it: upstream's stored data is valid for the current cursor states until
  /// the next `setCursorStates` (`cursor.ts:134`), and the keyboard
  /// `_columnSelect` prev-data check needs the port's validity shadow to
  /// accept the stored value for the same states (a mouse-dragged rectangle
  /// must continue as the anchor of the next `cursorColumnSelect*`, exactly
  /// like `ColumnSelectCommand` does with
  /// `viewModel.getCursorColumnSelectData()` — `coreCommands.ts:422`).
  @override
  void setColumnSelectData(ColumnSelectData data) {
    _columnSelectData = data;
    _columnSelectLastSelections = _cursors.selections;
  }

  /// Ranges and metadata copied/cut for the current selection set. An empty
  /// selection copies/cuts the current line, including its line break unless
  /// it is the last line (Monaco's empty-selection clipboard behaviour).
  ///
  /// [isBlock] of the returned record is 1:1: `const isBlock =
  /// viewModel.getCursorColumnSelectData().isReal` (`clipboardUtils.ts:49`) —
  /// true only while the selection set came
  /// from a real column select (`_columnSelectData`, `cursor.ts:289-302`).
  ({
    List<({int start, int end})> ranges,
    String text,
    bool fromEmptySelection,
    List<String>? multicursorText,
    bool isBlock,
  })
  _clipboardPayload() {
    final String value = _document.getValue();
    final String eol = _document.getEOL();
    final List<({int start, int end})> ranges = <({int start, int end})>[];
    final List<String> texts = <String>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) {
        ranges.add(offsets);
        texts.add(
          value.substring(
            offsets.start.clamp(0, value.length),
            offsets.end.clamp(0, value.length),
          ),
        );
        continue;
      }
      if (!_options.emptySelectionClipboard) {
        // Upstream `cut` cannot cut an empty selection when the option is off.
        continue;
      }
      final int lineNumber = selection.getPosition().lineNumber;
      final int lineCount = _document.getLineCount();
      final int lineStart = _document.getOffsetAt(lineNumber, 1);
      final int lineEnd = lineNumber < lineCount
          ? _document.getOffsetAt(lineNumber + 1, 1)
          : _document.getOffsetAt(
              lineNumber,
              _document.getLineMaxColumn(lineNumber),
            );
      ranges.add((start: lineStart, end: lineEnd));
      texts.add(
        value.substring(
          lineStart.clamp(0, value.length),
          lineEnd.clamp(0, value.length),
        ),
      );
    }
    final bool fromEmptySelection =
        _cursors.selections.length == 1 &&
        _selectionOffsets(_cursors.selections.first).start ==
            _selectionOffsets(_cursors.selections.first).end;
    return (
      ranges: ranges,
      text: texts.join(eol),
      fromEmptySelection: fromEmptySelection,
      multicursorText: _cursors.selections.length > 1 ? texts : null,
      isBlock: _columnSelectData?.isReal ?? false,
    );
  }

  void _writeClipboard(
    String text, {
    bool fromEmptySelection = false,
    List<String>? multicursorText,
    bool isBlock = false,
    String? html,
  }) {
    // `storeMetadataInMemory` / `generateDataToCopyAndStoreInMemory`
    // (`clipboardUtils.ts:17-30`): every write records the metadata under
    // the copied text in the process-wide singleton, so ANY editor of the
    // process reads it back on the next matching paste (`:96-103,310`).
    // Before wave189 these four values lived on the controller instance and
    // a copy in editor A was lost to a paste in editor B.
    InMemoryClipboardMetadataManager.INSTANCE.set(
      text,
      ClipboardStoredMetadata(
        isFromEmptySelection: fromEmptySelection,
        isBlock: isBlock,
        multicursorText: multicursorText,
      ),
    );
    _lastCopiedHtml = html;
    final MonacoClipboard? clipboard = _clipboard;
    if (clipboard == null) return;
    // Upstream `ClipboardEventUtils.setTextData` sets `Mimes.text` and, when it
    // has one, `text/html` (+ `vscode-editor-data`) in the same clipboard
    // write. Only a clipboard that advertises the HTML flavour takes both;
    // otherwise the plain text is written and the HTML stays observable on
    // [lastCopiedHtml] (documented deviation: Flutter's Clipboard has no
    // `text/html` flavour).
    if (html != null && clipboard is MonacoHtmlClipboard) {
      unawaited(clipboard.writeHtml(text, html).catchError((Object _) {}));
      return;
    }
    unawaited(clipboard.writeText(text).catchError((Object _) {}));
  }

  /// `editor.action.clipboardCopyAction` / `_cut` / the
  /// copy-with-syntax-highlighting action.
  ///
  /// [forceSyntaxHighlighting] mirrors upstream's
  /// `CopyOptions.forceCopyWithSyntaxHighlighting`; it is set only by
  /// `editor.action.clipboardCopyWithSyntaxHighlightingAction`.
  void _copy({bool forceSyntaxHighlighting = false}) {
    final ({int start, int end}) primary = _selectionOffsets(
      _cursors.primarySelection,
    );
    if (!_options.emptySelectionClipboard && primary.start == primary.end) {
      return;
    }
    final payload = _clipboardPayload();
    if (payload.ranges.isEmpty) return;
    _writeClipboard(
      payload.text,
      fromEmptySelection: payload.fromEmptySelection,
      multicursorText: payload.multicursorText,
      isBlock: payload.isBlock,
      html: _richTextToCopyHtml(payload.text, force: forceSyntaxHighlighting),
    );
  }

  /// `getRichTextToCopy` (`viewModelImpl.ts:1058`) plus the `getDataToCopy`
  /// gate from `browser/controller/editContext/clipboardUtils.ts`.
  ///
  /// Returns the `<div style="...">` HTML for [copiedText], or null when the
  /// copy should carry plain text only:
  ///   * no installed [richTextCopyStyle] (headless controller / no theme) —
  ///     upstream returns null when it has no colour map;
  ///   * a plaintext model — upstream returns null for
  ///     `PLAINTEXT_LANGUAGE_ID`;
  ///   * more than one selection — upstream `getRichTextToCopy` has "no
  ///     multiple selection support at this time";
  ///   * the regular copy path with `editor.copyWithSyntaxHighlighting` off or
  ///     with `sourceText.length >= 65536` (the forced action has no such
  ///     limit).
  String? _richTextToCopyHtml(String copiedText, {required bool force}) {
    final MonacoRichTextCopyStyle? style = _richTextCopyStyle;
    if (style == null) return null;
    if (_languageId == monacoPlainTextLanguageId) return null;
    if (_cursors.selections.length != 1) return null;
    if (!force) {
      // `EditorOption.copyWithSyntaxHighlighting` defaults to true; it is read
      // through the option map because `MonacoEditorOptions` exposes no typed
      // field for it yet.
      if (_options.optionValue('copyWithSyntaxHighlighting') == false) {
        return null;
      }
      if (copiedText.length >= 65536) return null;
    }

    int startLineNumber = _cursors.primarySelection.startLineNumber;
    int startColumn = _cursors.primarySelection.startColumn;
    int endLineNumber = _cursors.primarySelection.endLineNumber;
    int endColumn = _cursors.primarySelection.endColumn;
    if (startLineNumber == endLineNumber && startColumn == endColumn) {
      if (!_options.emptySelectionClipboard) return null;
      // Upstream expands an empty range to the whole line (without its EOL).
      startColumn = 1; // `getLineMinColumn` is always 1 upstream.
      endColumn = _document.getLineMaxColumn(endLineNumber);
    }

    final LanguageTokenizationRegistry? registry = _tokenizationRegistry;
    final List<MonacoClipboardToken> Function(int lineNumber, String text)?
    tokensForLine = style.tokensForLine;
    if (tokensForLine == null && registry == null) {
      // No tokenizer and no view-supplied runs: upstream has no colour map to
      // render either, so fall back to plain text (recorded deviation).
      return null;
    }
    final TokenizedDocument? tokenized = tokensForLine == null
        ? registry!.tokenize(_document.getValue(), languageId: _languageId)
        : null;
    if (tokensForLine == null && tokenized == null) return null;

    return monacoClipboardRichTextToHtml(
      startLineNumber: startLineNumber,
      startColumn: startColumn,
      endLineNumber: endLineNumber,
      endColumn: endColumn,
      lineContent: _document.getLineContent,
      tokensForLine: (int lineNumber, String lineText) {
        if (tokensForLine != null) return tokensForLine(lineNumber, lineText);
        final TokenizedLine line = tokenized!.lines[lineNumber - 1];
        return monacoClipboardTokenRunsFromTokenization(
          tokens: line.tokens,
          foreground: style.defaultForeground,
        );
      },
      defaultForeground: style.defaultForeground,
      defaultBackground: style.defaultBackground,
      fontFamily: style.fontFamily,
      defaultFontFamily: style.defaultFontFamily,
      fontWeight: style.fontWeight,
      fontSize: style.fontSize,
      lineHeight: style.lineHeight,
      tabSize: style.tabSize,
      useNbsp: style.useNbsp,
    );
  }

  void _cut() {
    final ({int start, int end}) primary = _selectionOffsets(
      _cursors.primarySelection,
    );
    if (!_options.emptySelectionClipboard && primary.start == primary.end) {
      return;
    }
    final payload = _clipboardPayload();
    if (payload.ranges.isEmpty) return;
    _writeClipboard(
      payload.text,
      fromEmptySelection: payload.fromEmptySelection,
      multicursorText: payload.multicursorText,
      isBlock: payload.isBlock,
    );
    _applyUserEditPlans(<_EditPlan>[
      for (final ({int start, int end}) range in payload.ranges)
        _EditPlan(
          start: range.start,
          end: range.end,
          text: '',
          caretBase: range.start,
        ),
    ]);
  }

  void _paste() {
    final MonacoClipboard? clipboard = _clipboard;
    if (clipboard == null) return;
    unawaited(
      clipboard
          .readText()
          .then((String? text) {
            if (_disposed || text == null) return;
            // `codeEditorWidget.ts:1211` — the pasted range starts at the
            // primary selection's start position before `viewModel.paste`.
            final Position startPosition = _cursors.primarySelection
                .getStartPosition();
            final String eol = _document.getEOL();
            final String normalized = text.replaceAll(
              RegExp(r'\r\n|\r|\n'),
              eol,
            );
            // `createClipboardPasteEvent` (`clipboardUtils.ts:309-310`): the
            // metadata comes from the serialized `vscode-editor-data`
            // flavour — which the port does not write (documented residual)
            // — or, failing that, from the process-wide
            // `InMemoryClipboardMetadataManager.INSTANCE` keyed by the
            // EXACT pasted text (`:96-103`; a mismatch clears the slot).
            // Before wave189 the port kept these values per controller, so a
            // copy in editor A was invisible to a paste in editor B.
            final ClipboardStoredMetadata? metadata =
                InMemoryClipboardMetadataManager.INSTANCE.get(text);
            final bool pasteOnNewLine =
                metadata != null &&
                metadata.isFromEmptySelection &&
                _options.emptySelectionClipboard;
            final List<String>? multicursorText = metadata?.multicursorText;
            final List<Selection> selections = List<Selection>.of(
              _cursors.selections,
            );
            // `PasteOperation._distributedPaste` / `_simplePaste`
            // (`cursorTypeEditOperations.ts:763-768,790-795`): in overtype
            // input mode with `editor.overtypeOnPaste` on, paste replaces with
            // `ReplaceOvertypeCommand` instead of `ReplaceCommand`
            // (`replaceCommand.ts:35-77`). `overtypeOnPaste` and the
            // insert/overtype mode both come from the cached cursor snapshot;
            // the value is refreshed by the options setter and by
            // `editor.action.toggleOvertypeInsertMode`.
            final CursorConfiguration pasteConfig = cursorConfiguration;
            final bool shouldOvertypeOnPaste =
                pasteConfig.overtypeOnPaste &&
                pasteConfig.inputMode == 'overtype';

            // `PasteOperation.getEdits` (`cursorTypeEditOperations.ts:711-724`):
            // `distributeBlockToCursor = isBlock && config.multiCursorPaste ===
            // 'spread' && selections.length === 1` (`:712`) short-circuits to
            // `_blockPaste` *before* the multi-cursor distribute logic runs, so
            // a rectangular copy lands as a column of rows at one cursor even
            // though it also carries `multicursorText`. `isBlock` is the
            // clipboard metadata written by `_copy`/`_cut`
            // (`clipboardUtils.ts:41,49`), read back only when the pasted
            // text still matches what was last written.
            final bool isBlock = metadata?.isBlock ?? false;
            if (isBlock &&
                pasteConfig.multiCursorPaste ==
                    MonacoMultiCursorPaste.spread &&
                selections.length == 1) {
              final bool applied = _blockPaste(
                pasteConfig,
                selections.single,
                normalized,
                shouldOvertypeOnPaste: shouldOvertypeOnPaste,
              );
              // `cursor.ts:386` — the paste's `EditOperationResult` carries
              // `EditOperationType.Other` (`cursorTypeEditOperations.ts:729`)
              // and the batch applied, so the field the next typing dispatch
              // consults is reset from the stale pre-paste typing value.
              if (applied) _prevEditOperationType = EditOperationType.other;
              // `codeEditorWidget.ts:1213-1217` — fire after
              // `viewModel.paste`, with the range from the pre-paste start
              // to the post-paste start of the primary selection (block
              // paste included: `columnSelectionPaste.test.ts:495`).
              _fireDidPaste(startPosition);
              return;
            }

            final List<_EditPlan> plans = <_EditPlan>[];

            List<String>? distributed;
            if (selections.length > 1 &&
                multicursorText != null &&
                multicursorText.length == selections.length) {
              distributed = <String>[
                for (final String part in multicursorText)
                  part.replaceAll(RegExp(r'\r\n|\r|\n'), eol),
              ];
            } else if (selections.length > 1 &&
                !pasteOnNewLine &&
                _options.multiCursorPaste == MonacoMultiCursorPaste.spread) {
              String trimmed = normalized;
              if (trimmed.endsWith('\n')) {
                trimmed = trimmed.substring(0, trimmed.length - 1);
              }
              if (trimmed.endsWith('\r')) {
                trimmed = trimmed.substring(0, trimmed.length - 1);
              }
              final List<String> lines = trimmed.split(RegExp(r'\r\n|\r|\n'));
              if (lines.length == selections.length) {
                distributed = lines;
              }
            }

            if (distributed != null) {
              // `cursorTypeEditOperations.ts:718` — upstream sorts the
              // selections by range start for *both* halves of
              // `_distributePasteToCursors` (the `multicursorText branch and
              // the `spread` line-count branch) before building the
              // per-cursor `ReplaceCommand`s, so row *i* always lands on the
              // *i*-th cursor in document order regardless of the order the
              // cursor set was created in.
              selections.sort(
                (Selection a, Selection b) =>
                    _selectionOffsets(a).start
                        .compareTo(_selectionOffsets(b).start),
              );
              for (int i = 0; i < selections.length; i++) {
                final ({int start, int end}) offsets = _selectionOffsets(
                  selections[i],
                );
                final String pastedPart = distributed[i];
                plans.add(
                  _EditPlan(
                    start: offsets.start,
                    end: shouldOvertypeOnPaste
                        ? _overtypeReplaceEndOffset(selections[i], pastedPart)
                        : offsets.end,
                    text: pastedPart,
                    caretBase: offsets.start + pastedPart.length,
                  ),
                );
              }
            } else {
              final bool effectivePasteOnNewLine =
                  pasteOnNewLine &&
                  selections.every(
                    (Selection s) =>
                        s.startLineNumber == s.endLineNumber &&
                        s.startColumn == s.endColumn,
                  ) &&
                  normalized.endsWith('\n');
              for (final Selection selection in selections) {
                final ({int start, int end}) offsets = _selectionOffsets(
                  selection,
                );
                if (effectivePasteOnNewLine) {
                  final int lineStart = _document.getOffsetAt(
                    selection.getPosition().lineNumber,
                    1,
                  );
                  plans.add(
                    _EditPlan(
                      start: lineStart,
                      end: lineStart,
                      text: normalized,
                      caretBase: lineStart,
                    ),
                  );
                } else {
                  plans.add(
                    _EditPlan(
                      start: offsets.start,
                      end: shouldOvertypeOnPaste
                          ? _overtypeReplaceEndOffset(selection, normalized)
                          : offsets.end,
                      text: normalized,
                      caretBase: offsets.start + normalized.length,
                    ),
                  );
                }
              }
            }
            final bool applied = _applyUserEditPlans(plans);
            // `cursor.ts:386` — `_simplePaste` / `_distributedPaste` carry
            // `EditOperationType.Other` (`cursorTypeEditOperations.ts:770,
            // 797`), recorded once the batch applied and before the fire
            // below, exactly like upstream's order inside
            // `_executeEditOperation` (`:386` precedes `:389`'s trailing
            // push, and `pushStackElement` never touches the field).
            if (applied) _prevEditOperationType = EditOperationType.other;
            // `codeEditorWidget.ts:1213-1217` — fire `onDidPaste` once per
            // paste, right after `viewModel.paste`. The upstream
            // `source === 'keyboard'` gate is always true for the port's
            // single paste entry (`editor.action.clipboardPasteAction` ←
            // `clipboard.ts:326` and the edit-context delegate
            // `codeEditorWidget.ts:1932` both pass `'keyboard'`).
            _fireDidPaste(startPosition);
            // `contrib/indentation`'s `AutoIndentOnPaste` listens to
            // `editor.onDidPaste(({ range }) => this.trigger(range))`
            // (`indentation.ts:400`); the port's ported consumer runs from
            // the same paste path with the edit plan it just applied, because
            // it needs the plan's padded rows, not only the event range
            // (documented residual: the event range alone is wrong for a
            // padded block paste — wave187 report §6.1).
            if (applied) _autoIndentOnPasteAfterPaste(plans, normalized);
          })
          .catchError((Object _) {}),
    );
  }

  /// `codeEditorWidget.ts:1213-1217` — delivers one `onDidPaste` event for
  /// a completed paste: the range spans [startPosition] (the primary
  /// selection's start before `viewModel.paste`) to the primary selection's
  /// start after it. Listeners receive a copy of the list so they may
  /// unsubscribe during dispatch (upstream `Emitter` semantics).
  void _fireDidPaste(Position startPosition) {
    final Position endPosition = _cursors.primarySelection.getStartPosition();
    final MonacoPasteEvent event = MonacoPasteEvent(
      range: Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      ),
    );
    for (final void Function(MonacoPasteEvent event) listener
        in List<void Function(MonacoPasteEvent event)>.of(_didPasteListeners)) {
      listener(event);
    }
  }

  /// `PasteOperation._blockPaste` (`cursorTypeEditOperations.ts:725-733`).
  ///
  /// Splits [text] into rows, builds a [ColumnSelectionPasteCommand] with the
  /// cursor snapshot's `tabSize` and the `shouldOvertypeOnPaste` gate
  /// (`config.overtypeOnPaste && config.inputMode === 'overtype'`, `:727`),
  /// and applies its edit operations as one batch carrying upstream's
  /// undo-stack push flags (`EditOperationResult` `shouldPushStackElementBefore:
  /// true` / `shouldPushStackElementAfter: true`, `:730-731`).
  ///
  /// `strings.splitLines(text)` (`:726`) and the controller's
  /// `text.split(RegExp(r'\r\n|\r|\n'))` agree row for row: both split on
  /// `\r\n`, `\n` or `\r` and both keep a trailing empty row, and [text] here
  /// is already EOL-normalised to the document (`normalized`), so no row
  /// content changes.
  bool _blockPaste(
    CursorConfiguration config,
    Selection selection,
    String text, {
    required bool shouldOvertypeOnPaste,
  }) {
    final ColumnSelectionPasteCommand command = ColumnSelectionPasteCommand(
      selection: selection,
      text: text.split(RegExp(r'\r\n|\r|\n')),
      tabSize: config.tabSize,
      overtype: shouldOvertypeOnPaste,
    );
    final List<ColumnPasteEditOperation> operations = command
        .getEditOperations(_document);
    final List<_EditPlan> plans = <_EditPlan>[
      for (final ColumnPasteEditOperation operation in operations)
        _EditPlan(
          start: operation.startOffset,
          end: operation.endOffset,
          text: operation.text,
          caretBase: operation.startOffset + operation.text.length,
        ),
    ];
    // `computeCursorState` (`columnSelectionPasteCommand.ts:70-73`) collapses
    // the whole batch onto the end of the last edit operation it added, so the
    // per-plan carets above are overridden. That offset only becomes a
    // position once `_buffer.applyEdits` has run, hence the `adjustSelections`
    // hook rather than an eager `resultingSelections`.
    final int caretOffset = command.computeCursorState(_document, operations);
    return _applyUserEditPlans(
      plans,
      editOperationResult: const EditOperationResult(
        shouldPushStackElementBefore: true,
        shouldPushStackElementAfter: true,
      ),
      adjustSelections: (List<Selection> _) => <Selection>[
        _selectionFromOffsets(caretOffset, caretOffset),
      ],
    );
  }

  void _deleteByCharacter({required bool left}) {
    final String value = _document.getValue();
    final int length = value.length;
    final List<_EditPlan> plans = <_EditPlan>[];
    final EditOperationType deleteType = left
        ? EditOperationType.deletingLeft
        : EditOperationType.deletingRight;
    if (left) {
      // Upstream `deleteLeft` checks this BEFORE anything else: whether every
      // caret sits between an auto-closing pair and `autoClosingDelete` allows
      // removing both chars (`cursorDeleteOperations.ts:167-169`), which
      // bypasses the `prev` consult at `:172` entirely.
      bool allAutoClosingPair = _cursors.selections.isNotEmpty;
      for (final Selection selection in _cursors.selections) {
        final ({int start, int end}) offsets = _selectionOffsets(selection);
        if (offsets.start != offsets.end ||
            !canDeleteAutoClosingPair(offsets.start)) {
          allAutoClosingPair = false;
          break;
        }
      }
      if (allAutoClosingPair) {
        for (final Selection selection in _cursors.selections) {
          final int caret = _selectionOffsets(selection).start;
          final int start = caret - 1 < 0 ? 0 : caret - 1;
          final int end = caret + 1 > length ? length : caret + 1;
          plans.add(
            _EditPlan(start: start, end: end, text: '', caretBase: start),
          );
        }
        // `_runAutoClosingPairDelete` returns `[true, commands]`
        // unconditionally (`cursorDeleteOperations.ts:151-164`, the flag's
        // value at `:163`): the pair delete pushes a stack element before
        // the batch no matter what `prevEditOperationType` says or which
        // group the port's `_editGroupType` still holds — consecutive pair
        // deletes are separate undo steps upstream (wave187 report §6,
        // item 2).
        _document.pushStackElement();
        _editGroupType = null;
        _applyUserEditPlans(plans);
        // `coreCommands.ts:2068` sets the type after the batch.
        _prevEditOperationType = deleteType;
        return;
      }
    }
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) {
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: '',
            caretBase: offsets.start,
          ),
        );
      } else if (left && offsets.start > 0) {
        final int length = prevCharLength(value, offsets.start);
        final int start = offsets.start - (length < 1 ? 1 : length);
        plans.add(
          _EditPlan(
            start: start,
            end: offsets.start,
            text: '',
            caretBase: start,
          ),
        );
      } else if (!left && offsets.end < length) {
        final int charLength = nextCharLength(value, offsets.start);
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.start + (charLength < 1 ? 1 : charLength),
            text: '',
            caretBase: offsets.start,
          ),
        );
      }
    }
    // `cursorDeleteOperations.ts:172` (`deleteLeft`) / `:22` (`deleteRight`)
    // + `coreCommands.ts:2063-2066`: the Before push is
    // `prev !== DeletingLeft/Right`, computed BEFORE the command batch. The
    // port's `_editGroupType` carries the group while it holds it; right
    // after a flags-driven push it is null and only
    // `_prevEditOperationType` still knows the previous operation (G7 —
    // the wave184 §3 "Known trade"). On top of that consult the cross-line
    // force (`cursorDeleteOperations.ts:183-185` for `deleteLeft`, `:34-36`
    // for `deleteRight`): a delete range spanning lines pushes
    // unconditionally even when `prev` is the same deleting type — wave187
    // report §6, item 1.
    bool shouldPushStackElementBefore =
        _editGroupType == null && _prevEditOperationType != deleteType;
    if (!shouldPushStackElementBefore) {
      for (final _EditPlan plan in plans) {
        if (_document.getPositionAt(plan.start).lineNumber !=
            _document.getPositionAt(plan.end).lineNumber) {
          shouldPushStackElementBefore = true;
          break;
        }
      }
    }
    if (shouldPushStackElementBefore) {
      _document.pushStackElement();
      _editGroupType = null;
    }
    if (plans.isEmpty) {
      // `coreCommands.ts:2068`/`:2092` set the type unconditionally, even
      // when every command was a no-op (cursor at the start of the file).
      // The Before push above already ran when `prev` asked for it, exactly
      // like upstream: `shouldPushStackElementBefore` is computed before the
      // loop and empty ranges only skip the cross-line force
      // (`cursorDeleteOperations.ts:177-181`).
      _prevEditOperationType = deleteType;
      return;
    }
    _applyUserEditPlans(plans);
    _prevEditOperationType = deleteType;
  }

  void _deleteByWord({required bool left}) {
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) {
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: '',
            caretBase: offsets.start,
          ),
        );
        continue;
      }
      final Position caret = selection.getPosition();
      if (_tryAutoClosingPairDelete(caret, plans)) continue;
      final String lineText = _document.getLineContent(caret.lineNumber);
      if (left) {
        // `_deleteWordLeftWhitespace`: if the caret directly follows a run of
        // whitespace, delete only that run.
        if (caret.column > 1) {
          int index = caret.column - 2;
          if (_isWhitespace(lineText.codeUnitAt(index))) {
            final int runEnd = index + 1;
            while (index > 0 && _isWhitespace(lineText.codeUnitAt(index - 1))) {
              index--;
            }
            final int startOffset = _document.getOffsetAt(
              caret.lineNumber,
              index + 1,
            );
            final int endOffset = _document.getOffsetAt(
              caret.lineNumber,
              runEnd + 1,
            );
            plans.add(
              _EditPlan(
                start: startOffset,
                end: endOffset,
                text: '',
                caretBase: startOffset,
              ),
            );
            continue;
          }
        }
        final Position target = moveCursor(
          _document,
          caret,
          move: CursorMove.wordLeft,
          wordStartFast: false,
          wordSeparators: _options.wordSeparators,
        );
        final int targetOffset = _document.getOffsetAt(
          target.lineNumber,
          target.column,
        );
        if (targetOffset < offsets.start) {
          plans.add(
            _EditPlan(
              start: targetOffset,
              end: offsets.start,
              text: '',
              caretBase: targetOffset,
            ),
          );
        }
      } else {
        // `_deleteWordRightWhitespace`: if the caret sits on whitespace, delete
        // that run (without crossing the line break).
        if (caret.column <= lineText.length) {
          int index = caret.column - 1;
          if (_isWhitespace(lineText.codeUnitAt(index))) {
            final int runStart = index;
            while (index + 1 < lineText.length &&
                _isWhitespace(lineText.codeUnitAt(index + 1))) {
              index++;
            }
            final int startOffset = _document.getOffsetAt(
              caret.lineNumber,
              runStart + 1,
            );
            final int endOffset = _document.getOffsetAt(
              caret.lineNumber,
              index + 2,
            );
            plans.add(
              _EditPlan(
                start: startOffset,
                end: endOffset,
                text: '',
                caretBase: startOffset,
              ),
            );
            continue;
          }
        }
        final Position target = _nextWordEnd(caret);
        final int targetOffset = _document.getOffsetAt(
          target.lineNumber,
          target.column,
        );
        if (targetOffset > offsets.end) {
          plans.add(
            _EditPlan(
              start: offsets.end,
              end: targetOffset,
              text: '',
              caretBase: offsets.end,
            ),
          );
        }
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  bool _isWhitespace(int c) => c == 0x20 || c == 0x09;

  @override
  List<CharacterPair> get autoClosingPairs =>
      cursorConfiguration.autoClosingPairs;

  List<CharacterPair> _autoClosingPairs() =>
      autoClosingPairs;

  /// Port of `AutoClosingOpenCharTypeOperation.getAutoClosingPair`
  /// (`cursorTypeEditOperations.ts:215-330`): whether typing the last
  /// character of [pair.open] at [caretOffset] should insert pair.
  ///
  /// Reads the cached [cursorConfiguration] snapshot only: the quote / bracket
  /// / comment strategy selects the mode and the matching
  /// `shouldAutoCloseBefore` predicate (`cursorCommon.ts:151-155,203-219`),
  /// comment pairs are identified by `blockCommentStartToken`
  /// (`cursorTypeEditOperations.ts:245-253`), and the language's
  /// `autoCloseBefore` set and `autoClosingPairs` (including `beforeText`) come
  /// from the same cached resolution. The `wordSeparators` quote guard uses
  /// the snapshot's option value.
  ///
  /// The token guards run after the non-token guards (upstream's order):
  /// [AutoClosingTokenTypeGate] applies the cheap tokenization limit (a caret
  /// line at/above 2048 is refused without forcing; shorter invalid lines are
  /// caught up through the caret line because the port has no background
  /// tokenizer), checks the standard token type at `column - 2` against
  /// `pair.notIn`, then probes the token type of
  /// `pair.findNeutralCharacter()` inserted at the caret
  /// (`getTokenTypeIfInsertingCharacter`). It uses the attached model's
  /// `ITextModel.tokenization` when available, else the controller's
  /// [tokenizationRegistry] line walk (only lines 1..caretLine, never
  /// full-document tokenization); without a tokenizer every token is `Other`.
  @override
  bool canAutoClosePair(CharacterPair pair, int caretOffset) {
    final CursorConfiguration config = cursorConfiguration;
    final int offset = caretOffset.clamp(0, _document.getValue().length);
    final Position position = _document.getPositionAt(offset);
    final String line = _document.getLineContent(position.lineNumber);
    final String text = _document.getValue();
    final String textAfterCaret = offset < text.length
        ? text.substring(offset)
        : '';
    final String typedChar = pair.open.isEmpty
        ? ''
        : pair.open.substring(pair.open.length - 1);
    final bool isQuotePair = auto_closing.isQuote(typedChar);
    final String? blockCommentStartToken = config.blockCommentStartToken;
    final bool isCommentPair =
        blockCommentStartToken != null &&
        blockCommentStartToken.isNotEmpty &&
        pair.open.contains(blockCommentStartToken);
    final MonacoAutoClosingBehavior mode = isCommentPair
        ? config.autoClosingComments
        : isQuotePair
        ? config.autoClosingQuotes
        : config.autoClosingBrackets;
    final bool Function(String ch) shouldAutoCloseBefore = isCommentPair
        ? config.shouldAutoCloseBefore.comment
        : isQuotePair
        ? config.shouldAutoCloseBefore.quote
        : config.shouldAutoCloseBefore.bracket;
    final bool pairAllowed = auto_closing.shouldAutoClosePair(
      pair: pair,
      lineContent: line,
      caretOffsetInLine: position.column - 1,
      pairs: config.autoClosingPairs,
      mode: mode,
      shouldAutoCloseBefore: shouldAutoCloseBefore,
      wordSeparators: config.wordSeparators,
      textAfterCaret: textAfterCaret,
      checkBracketBalance: !isQuotePair && !isCommentPair,
    );
    if (!pairAllowed) return false;
    // Upstream token guards (`cursorTypeEditOperations.ts:301-324`): cheap
    // tokenization, token before the caret (`pair.shouldAutoClose`), neutral
    // character probe (`getTokenTypeIfInsertingCharacter`).
    return AutoClosingTokenTypeGate(
      document: _document,
      languageId: _languageId,
      modelTokenization: _viewModel?.model.tokenization,
      registry: _tokenizationRegistry,
    ).allows(pair, position);
  }

  /// 1:1-ish `CursorTypeEditOperations._findAutoClosingPairOpen`
  /// (`cursorTypeEditOperations.ts:366-402`): picks the longest auto-closing
  /// pair whose opening token ends with the typed [ch] and whose characters
  /// before [ch] immediately precede the caret, honoring `beforeText` while
  /// selecting the candidate. This is what lets multi-character opening tokens
  /// match (for example HTML's `<!--` / `-->`, classified as a comment pair
  /// through `blockCommentStartToken`, or JavaScript's `${` / `}`).
  @override
  CharacterPair? findAutoClosingPairOpen(int caretOffset, String ch) =>
      _findAutoClosingPairOpen(_autoClosingPairs(), caretOffset, ch);

  CharacterPair? _findAutoClosingPairOpen(
    List<CharacterPair> pairs,
    int caretOffset,
    String ch,
  ) {
    if (ch.isEmpty) return null;
    final Position caret = _document.getPositionAt(caretOffset);
    final String line = _document.getLineContent(caret.lineNumber);
    final String lineBefore = line.substring(0, caret.column - 1);
    CharacterPair? result;
    for (final CharacterPair pair in pairs) {
      if (pair.open.length < ch.length || !pair.open.endsWith(ch)) continue;
      // Upstream keeps the first candidate of the longest open length.
      if (result != null && pair.open.length <= result.open.length) continue;
      final String openPrefix = pair.open.substring(
        0,
        pair.open.length - ch.length,
      );
      if (!lineBefore.endsWith(openPrefix)) continue;
      if (!auto_closing.matchesBeforeText(pair, lineBefore + ch)) continue;
      result = pair;
    }
    return result;
  }

  @override
  List<CharacterPair> get surroundingPairs =>
      cursorConfiguration.surroundingPairList;

  void _pruneAutoClosedPairs() {
    if (_autoClosedPairs.isEmpty) return;
    final String value = _document.getValue();
    _autoClosedPairs.removeWhere((_AutoClosedPair pair) {
      if (pair.openStart < 0 ||
          pair.closeStart > value.length ||
          pair.openStart + pair.openLength > pair.closeStart) {
        return true;
      }
      for (final Selection selection in _cursors.selections) {
        final ({int start, int end}) offsets = _selectionOffsets(selection);
        if (offsets.start >= pair.openStart + pair.openLength &&
            offsets.end <= pair.closeStart) {
          return false;
        }
      }
      return true;
    });
  }

  @override
  void noteAutoClosedPair({required int openStart, required int closeOffset}) {
    _autoClosedPairs.add(
      _AutoClosedPair(
        openStart: openStart,
        openLength: closeOffset - openStart,
        closeStart: closeOffset,
      ),
    );
  }

  @override
  bool canOvertypeCloseCharacter(String ch, int caretOffset) {
    final CursorConfiguration config = cursorConfiguration;
    if (config.autoClosingOvertype == MonacoAutoClosingOvertype.never) {
      return false;
    }
    if (ch.length != 1) return false;
    final List<CharacterPair> pairs = config.autoClosingPairs;
    // Upstream `autoClosingPairsCloseSingleChar`: only pairs whose open and
    // close are both one character participate in overtype.
    if (!pairs.any(
      (CharacterPair p) =>
          p.open.length == 1 && p.close.length == 1 && p.close == ch,
    )) {
      return false;
    }
    final String value = _document.getValue();
    if (caretOffset < 0 || caretOffset >= value.length) return false;
    if (value.codeUnitAt(caretOffset) != ch.codeUnitAt(0)) return false;
    final Position position = _document.getPositionAt(caretOffset);
    final String lineText = _document.getLineContent(position.lineNumber);
    // Do not over-type quotes after a backslash.
    final bool chIsQuote = auto_closing.isQuote(ch);
    final int before = position.column > 2
        ? lineText.codeUnitAt(position.column - 2)
        : 0;
    if (before == 0x5C /* backslash */ && chIsQuote) return false;
    if (config.autoClosingOvertype == MonacoAutoClosingOvertype.auto) {
      _pruneAutoClosedPairs();
      return _autoClosedPairs.any(
        (_AutoClosedPair pair) => pair.closeStart == caretOffset,
      );
    }
    return true;
  }

  @override
  bool canDeleteAutoClosingPair(int caretOffset) {
    final CursorConfiguration config = cursorConfiguration;
    final String mode = config.autoClosingDelete;
    if (mode == 'never') return false;
    if (config.autoClosingBrackets == MonacoAutoClosingBehavior.never &&
        config.autoClosingQuotes == MonacoAutoClosingBehavior.never) {
      return false;
    }
    final String value = _document.getValue();
    if (caretOffset <= 0 || caretOffset >= value.length) return false;
    final Position position = _document.getPositionAt(caretOffset);
    final String lineText = _document.getLineContent(position.lineNumber);
    final int beforeIndex = position.column - 2;
    final int afterIndex = position.column - 1;
    if (beforeIndex < 0 || afterIndex >= lineText.length) return false;
    final String before = lineText.substring(beforeIndex, beforeIndex + 1);
    final String after = lineText.substring(afterIndex, afterIndex + 1);
    bool found = false;
    for (final CharacterPair pair in config.autoClosingPairs) {
      if (pair.open.length != 1 || pair.close.length != 1) continue;
      if (pair.open != before || pair.close != after) continue;
      final bool isQuote = auto_closing.isQuote(pair.open);
      if (isQuote) {
        if (config.autoClosingQuotes == MonacoAutoClosingBehavior.never) {
          continue;
        }
      } else {
        if (config.autoClosingBrackets == MonacoAutoClosingBehavior.never) {
          continue;
        }
      }
      found = true;
      break;
    }
    if (!found) return false;
    if (mode == 'auto') {
      _pruneAutoClosedPairs();
      return _autoClosedPairs.any(
        (_AutoClosedPair pair) =>
            pair.closeStart == caretOffset && pair.openStart == caretOffset - 1,
      );
    }
    return true;
  }

  @override
  bool canSurroundSelection(
    CharacterPair pair,
    int startOffset,
    int endOffset,
  ) {
    if (endOffset <= startOffset) return false;
    final CursorConfiguration config = cursorConfiguration;
    final bool isQuote = auto_closing.isQuote(pair.open);
    final MonacoAutoSurround surround = config.autoSurround;
    if (surround == MonacoAutoSurround.never) return false;
    if (isQuote) {
      if (surround != MonacoAutoSurround.quotes &&
          surround != MonacoAutoSurround.languageDefined) {
        return false;
      }
    } else {
      if (surround != MonacoAutoSurround.brackets &&
          surround != MonacoAutoSurround.languageDefined) {
        return false;
      }
    }
    // Upstream `_isSurroundSelectionType`: the typed character must be a key
    // of `config.surroundingPairs` (`open -> close`), not of autoClosingPairs.
    if (config.surroundingPairs[pair.open] != pair.close) {
      return false;
    }
    final String value = _document.getValue();
    final int start = startOffset.clamp(0, value.length);
    final int end = endOffset.clamp(start, value.length);
    final String selected = value.substring(start, end);
    // Reject a whitespace-only selection (`[^ 	]` per selected line).
    if (!RegExp(r'[^ \t\r\n]').hasMatch(selected)) return false;
    // Typing a quote on top of another quote disables surround selection.
    if (isQuote && end - start == 1 && auto_closing.isQuote(selected)) {
      return false;
    }
    return true;
  }

  /// Used by `deleteWordLeft` (upstream `CursorDeleteOperations` runs the same
  /// auto-closing-pair delete check at the start of word deletion).
  bool _tryAutoClosingPairDelete(Position caret, List<_EditPlan> plans) {
    final String value = _document.getValue();
    final int caretOffset = _document.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    if (!canDeleteAutoClosingPair(caretOffset)) return false;
    final Position startPosition = _document.getPositionAt(caretOffset - 1);
    final Position endPosition = _document.getPositionAt(caretOffset + 1);
    final String before = value.substring(caretOffset - 1, caretOffset);
    final String after = value.substring(caretOffset, caretOffset + 1);
    for (final CharacterPair pair in _autoClosingPairs()) {
      if (pair.open == before && pair.close == after) {
        final int start = _document.getOffsetAt(
          startPosition.lineNumber,
          startPosition.column,
        );
        final int end = _document.getOffsetAt(
          endPosition.lineNumber,
          endPosition.column,
        );
        plans.add(
          _EditPlan(start: start, end: end, text: '', caretBase: start),
        );
        return true;
      }
    }
    return false;
  }

  /// 1:1-ish `deleteWordRight` with `WordEnd` navigation: delete through the
  /// end of the next word, skipping leading whitespace.
  Position _nextWordEnd(Position position) {
    final WordCharacterClassifier classifier = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final int lineCount = _document.getLineCount();
    int line = position.lineNumber;
    int index = position.column - 1;
    while (true) {
      final String text = _document.getLineContent(line);
      while (index < text.length &&
          classifier.get(text.codeUnitAt(index)) ==
              WordCharacterClass.whitespace) {
        index++;
      }
      if (index >= text.length) {
        if (line >= lineCount) return Position(line, text.length + 1);
        line++;
        index = 0;
        continue;
      }
      final int targetClass = classifier.get(text.codeUnitAt(index));
      while (index < text.length &&
          classifier.get(text.codeUnitAt(index)) == targetClass) {
        index++;
      }
      return Position(line, index + 1);
    }
  }

  Future<void> _formatDocument() async {
    final DocumentFormattingService service =
        _formattingService ?? DocumentFormattingService();
    final int version = _document.getVersionId();
    final Selection selection = _cursors.primarySelection;
    final CancellationTokenSource cts = CancellationTokenSource();
    void onEditorChange(MonacoEditorChange change) {
      if (change.content || change.selection) cts.cancel();
    }

    addListener(onEditorChange);
    final List<MonacoTextEdit>? edits = await service.provideFormatting(
      controller: this,
      token: cts.token,
      rangeFormattingService: _rangeFormattingService,
    );
    removeListener(onEditorChange);
    final bool cancelled = cts.isCancelled;
    cts.dispose();
    // `EditorStateCancellationTokenSource` cancels when the model value or
    // selection changes while the provider is running (or the editor is
    // disposed).
    if (_disposed ||
        cancelled ||
        edits == null ||
        edits.isEmpty ||
        _document.getVersionId() != version ||
        !_cursors.primarySelection.equalsSelection(selection)) {
      return;
    }
    _applyFormattingEdits(edits);
  }

  Future<void> _formatSelection() async {
    final DocumentRangeFormattingService? service = _rangeFormattingService;
    if (service == null) return;
    final int version = _document.getVersionId();
    final List<Selection> selections = List<Selection>.of(_cursors.selections);
    // `FormatSelectionAction`: an empty selection formats its whole line.
    final List<Range> ranges = <Range>[
      for (final Selection selection in selections)
        if (selection.getRange().isEmptyRange())
          Range(
            selection.startLineNumber,
            1,
            selection.startLineNumber,
            _document.getLineMaxColumn(selection.startLineNumber),
          )
        else
          selection.getRange(),
    ];
    final CancellationTokenSource cts = CancellationTokenSource();
    void onEditorChange(MonacoEditorChange change) {
      if (change.content || change.selection) cts.cancel();
    }

    addListener(onEditorChange);
    final List<MonacoTextEdit>? edits = await service.provideFormatting(
      controller: this,
      ranges: ranges,
      token: cts.token,
    );
    removeListener(onEditorChange);
    final bool cancelled = cts.isCancelled;
    cts.dispose();
    if (_disposed ||
        cancelled ||
        edits == null ||
        edits.isEmpty ||
        _document.getVersionId() != version ||
        !Selection.selectionsArrEqual(selections, _cursors.selections)) {
      return;
    }
    _applyFormattingEdits(edits);
  }

  /// 1:1 `TextModel._validatePosition` (surrogate-pair aware).
  Position _validatePosition(int rawLineNumber, int rawColumn) {
    final int lineCount = _document.getLineCount();
    if (rawLineNumber < 1) return const Position(1, 1);
    if (rawLineNumber > lineCount) {
      return Position(lineCount, _document.getLineMaxColumn(lineCount));
    }
    final int lineNumber = rawLineNumber;
    if (rawColumn <= 1) return Position(lineNumber, 1);
    final String lineContent = _document.getLineContent(lineNumber);
    final int maxColumn = lineContent.length + 1;
    if (rawColumn >= maxColumn) return Position(lineNumber, maxColumn);
    final int charCodeBefore = lineContent.codeUnitAt(rawColumn - 2);
    if (charCodeBefore >= 0xD800 && charCodeBefore <= 0xDBFF) {
      return Position(lineNumber, rawColumn - 1);
    }
    return Position(lineNumber, rawColumn);
  }

  /// 1:1 `TextModel.validateRange` with surrogate-pair expansion. Out-of-range
  /// positions are clamped and ranges that split a high/low surrogate pair are
  /// expanded to include the whole pair.
  Range _validateRange(Range range) {
    final Position start = _validatePosition(
      range.startLineNumber,
      range.startColumn,
    );
    final Position end = _validatePosition(
      range.endLineNumber,
      range.endColumn,
    );
    final int startLineNumber = start.lineNumber;
    final int startColumn = start.column;
    final int endLineNumber = end.lineNumber;
    final int endColumn = end.column;
    final String startLineText = _document.getLineContent(startLineNumber);
    final bool startInsideSurrogatePair =
        startColumn > 1 &&
        startColumn - 2 < startLineText.length &&
        startLineText.codeUnitAt(startColumn - 2) >= 0xD800 &&
        startLineText.codeUnitAt(startColumn - 2) <= 0xDBFF;
    final String endLineText = _document.getLineContent(endLineNumber);
    final bool endInsideSurrogatePair =
        endColumn > 1 &&
        endColumn <= endLineText.length &&
        endLineText.codeUnitAt(endColumn - 2) >= 0xD800 &&
        endLineText.codeUnitAt(endColumn - 2) <= 0xDBFF;
    if (!startInsideSurrogatePair && !endInsideSurrogatePair) {
      return Range(startLineNumber, startColumn, endLineNumber, endColumn);
    }
    if (startLineNumber == endLineNumber && startColumn == endColumn) {
      final int col = startColumn - 1 < 1 ? 1 : startColumn - 1;
      return Range(startLineNumber, col, endLineNumber, col);
    }
    if (startInsideSurrogatePair && endInsideSurrogatePair) {
      return Range(
        startLineNumber,
        startColumn - 1,
        endLineNumber,
        endColumn + 1,
      );
    }
    if (startInsideSurrogatePair) {
      return Range(startLineNumber, startColumn - 1, endLineNumber, endColumn);
    }
    return Range(startLineNumber, startColumn, endLineNumber, endColumn + 1);
  }

  /// `FormattingEdit.execute(editor, edits, addUndoStops: true)` for explicit
  /// format commands: one undo element with undo stops before and after, and
  /// selections tracked through the batch.
  void _applyFormattingEdits(List<MonacoTextEdit> edits) {
    _applyMonacoTextEdits(edits, formatEdits: true);
  }

  @override
  bool applyInlineCompletionEdits(
    List<MonacoTextEdit> edits, {
    List<Selection>? resultingSelections,
  }) {
    _checkNotDisposed();
    if (readOnly) {
      _notifyAttemptReadOnlyEdit();
      return false;
    }
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final MonacoTextEdit edit in edits) {
      final Range validated = _validateRange(edit.range);
      final int start = _document.getOffsetAt(
        validated.startLineNumber,
        validated.startColumn,
      );
      final int end = _document.getOffsetAt(
        validated.endLineNumber,
        validated.endColumn,
      );
      if (end < start) continue;
      plans.add(
        _EditPlan(
          start: start,
          end: end,
          text: edit.newText,
          caretBase: start + edit.newText.length,
        ),
      );
    }
    if (plans.isEmpty) {
      if (resultingSelections != null) setSelections(resultingSelections);
      return false;
    }
    plans.sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    _applyUserEditPlans(
      plans,
      resultingSelections: resultingSelections,
      pushUndoStopBefore: true,
      groupType: 'inlineCompletionAccept',
    );
    return true;
  }

  void _applyMonacoTextEdits(
    List<MonacoTextEdit> edits, {
    bool formatEdits = false,
  }) {
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final MonacoTextEdit edit in edits) {
      final Range validated = _validateRange(edit.range);
      final int start = _document.getOffsetAt(
        validated.startLineNumber,
        validated.startColumn,
      );
      final int end = _document.getOffsetAt(
        validated.endLineNumber,
        validated.endColumn,
      );
      if (end < start) continue;
      plans.add(
        _EditPlan(start: start, end: end, text: edit.newText, caretBase: start),
      );
    }
    if (plans.isEmpty) return;
    plans.sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    final List<({int anchor, int extent})> offsets =
        _mapTrackedOffsetsThroughPlans(plans);
    _applyUserEditPlans(
      plans,
      resultingOffsets: offsets,
      pushUndoStopBefore: formatEdits,
      groupType: formatEdits ? 'formatEditsCommand' : null,
    );
  }

  void _insertDroppedText(String text) {
    final String eol = _document.getEOL();
    final String normalized = text.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
    final String value = _document.getValue();
    final ({int start, int end}) offsets = _selectionOffsets(
      _cursors.primarySelection,
    );
    final String next =
        value.substring(0, offsets.start) +
        normalized +
        value.substring(offsets.end);
    final int caret = offsets.start + normalized.length;
    applyTextInput(
      next,
      selectionAnchorOffset: caret,
      selectionExtentOffset: caret,
      closeUndoGroup: true,
      // Drop/paste text insertion is programmatic, not keyboard `_type`.
      captureOvertyping: false,
    );
  }

  /// Inserts a Monaco snippet at the current selection and starts its tab-stop
  /// session. The returned session can be advanced with Tab/Shift+Tab.
  ///
  /// Upstream `SnippetController2._doInsert` (`snippetController2.ts:132-228`):
  /// when a snippet session is already in snippet mode and the new insertion
  /// is a string template, the template is merged into the active placeholder
  /// (`SnippetSession.merge`, `snippetSession.ts:728-765`) instead of replacing
  /// the session. A session that is no longer in snippet mode (for example at
  /// its final tab stop) is cancelled first, like upstream
  /// `SnippetController2._updateState` (`snippetController2.ts:230-261`).
  @override
  SnippetSession insertSnippet(
    String source, {
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    String? Function()? readClipboardText,
  }) {
    _checkNotDisposed();
    // Upstream `_doInsert` clears `_snippetListener` before it inserts
    // (`snippetController2.ts:140-142`), which disposes the registration the
    // previous choice holder had pushed into it; the holder is rebuilt below
    // (`:165-220`), exactly like upstream's fresh `_choiceCompletions`.
    _clearChoiceCompletions();
    final SnippetSession? active = _snippetSession;
    if (active != null && active.modeState.inSnippetMode) {
      // Upstream `_doInsert`: `this._session.merge(template, opts)`
      // (`snippetController2.ts:153-160`). Arrays/`ISnippetEdit[]` cancel the
      // session first (`:148-151`); the port's apply-edits path
      // (`SnippetSession.applyEdits`, used by drop/paste) disposes its previous
      // session itself. The listeners are suspended during the merge, like
      // `_doInsert`'s `this._snippetListener.clear()` (`:140-142`), and the
      // state is re-evaluated once after it (upstream `_updateState`, `:223`).
      _snippetStateUpdatesSuspended++;
      try {
        active.merge(
          source,
          variables: variables,
          // `merge` builds one `SnippetVariableContext` per selection
          // (upstream `createEditsAndSnippetsFromSelections`,
          // `snippetSession.ts:554-575`), so `$CURSOR_INDEX`/`$TM_*` vary per
          // cursor like upstream's per-selection composite resolver. The
          // caller's snapshot override must reach that per-selection factory so
          // a nested `$CLIPBOARD` resolves from the awaited text too (upstream
          // `merge` builds its `ClipboardBasedVariableResolver` with the same
          // `readClipboardText` as a fresh insert, `snippetSession.ts:554-575`).
          resolverFactory: snippetVariableResolverFactory(
            hostResolver: resolver,
            readClipboardText: readClipboardText,
          ),
        );
      } finally {
        _snippetStateUpdatesSuspended--;
      }
      if (!active.modeState.inSnippetMode) {
        active.dispose();
        _snippetSession = null;
        _snippetModelVersionId = -1;
      } else {
        // The merged template may carry a choice placeholder; `_doInsert`
        // re-runs `_updateState` after the merge (`snippetController2.ts:223`),
        // whose `_handleChoice` tail (`:261-296`) registers and shows it.
        _syncChoiceCompletions();
        _handleChoice();
      }
      return active;
    }
    _snippetSession?.dispose();
    _snippetModelVersionId = -1;
    // A fresh `insertSnippet` inserts at every editor selection, like upstream
    // `SnippetSession.createEditsAndSnippetsFromSelections`
    // (`snippetSession.ts:505-583`): `start()` parses, whitespace-adjusts and
    // resolves one fragment per selection, each with its own
    // `SnippetVariableContext` (caller-supplied selection index, selection
    // count and selection). The per-selection factory mirrors upstream's
    // per-selection `CompositeSnippetVariableResolver`
    // (`snippetSession.ts:554-575`): the selection/model/path/clipboard/
    // comment/time/workspace/random built-ins of `snippetVariables.ts` are
    // rebuilt for every context, so `$CURSOR_INDEX`/`$CURSOR_NUMBER`,
    // `$SELECTION`/`$TM_SELECTED_TEXT`, `$TM_CURRENT_LINE`/`$TM_CURRENT_WORD`,
    // `$TM_LINE_NUMBER`/`$TM_LINE_INDEX`, comment tokens and clipboard spread
    // follow the cursor they are inserted at. The single-selection case is the
    // same path with caller order 0 of a batch of 1; a host `resolver` stays
    // the factory's fallback (explicit `variables` win over the built-ins,
    // built-ins win over the host resolver), exactly like the merge path
    // above.
    final SnippetSession session = SnippetSession.fromSource(
      controller: this,
      source: source,
      variables: variables,
      resolverFactory: snippetVariableResolverFactory(
        hostResolver: resolver,
        readClipboardText: readClipboardText,
      ),
    );
    _snippetSession = session;
    // Upstream `_doInsert` (`snippetController2.ts:153-155`): a fresh session
    // records the model's alternative version id as `_modelVersionId`, so a
    // later undo back to the "before" state cancels snippet mode
    // (`_updateState`, `:236-240`). Recorded before `start()` so the state the
    // insertion begins from is the compared one.
    _snippetModelVersionId = _document.getAlternativeVersionId();
    // The listeners are suspended while `start()` applies the snippet edit
    // and selects the first placeholder group, like `_doInsert`'s
    // `this._snippetListener.clear()` (`snippetController2.ts:140-142`); the
    // state is re-evaluated once afterwards (`:223`, `_updateState`).
    _snippetStateUpdatesSuspended++;
    try {
      session.start();
    } finally {
      _snippetStateUpdatesSuspended--;
    }
    _syncChoiceCompletions();
    // Upstream `_doInsert` ends with `_updateState`, which cancels a snippet
    // without placeholders or one that starts at its final tab stop
    // (`snippetController2.ts:242-251`). The returned session stays readable
    // but is no longer the controller's active snippet session.
    if (_snippetSession != null) _updateSnippetState();
    return session;
  }

  @override
  Future<SnippetSession?> insertSnippetAsync(
    String source, {
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    String? Function()? readClipboardText,
  }) async {
    _checkNotDisposed();
    final MonacoClipboard? clipboard = _clipboard;
    if (clipboard == null ||
        readClipboardText != null ||
        !SnippetParser.guessNeedsClipboard(source)) {
      // No async read needed: insert synchronously, before this async method
      // returns its (already completed) future (`suggestModel.ts:600-602`
      // and `MainThreadTextEditor.insertSnippet` only read when the template
      // needs the clipboard and no pre-read snapshot exists).
      return insertSnippet(
        source,
        variables: variables,
        resolver: resolver,
        readClipboardText: readClipboardText,
      );
    }
    // Upstream `MainThreadTextEditor.insertSnippet` (`mainThreadEditor.ts:522-529`):
    // capture `EditorState(Value | Position)` before awaiting the clipboard.
    final int modelVersionId = _document.getVersionId();
    final Position position = primarySelection.getPosition();
    String? snapshot;
    try {
      snapshot = await clipboard.readText();
    } catch (_) {
      // A read failure is an unavailable clipboard: `$CLIPBOARD` stays
      // unresolved by the built-ins (defaults and the host resolver apply).
      snapshot = null;
    }
    if (_disposed) return null;
    // `state.validate` + `getVersionId() !== modelVersionId`: abort if the
    // document value or primary caret moved during the await.
    if (_document.getVersionId() != modelVersionId ||
        primarySelection.getPosition() != position) {
      return null;
    }
    return insertSnippet(
      source,
      variables: variables,
      resolver: resolver,
      // The awaited snapshot wins over the controller's synchronous seam even
      // when null/empty; a host resolver or `${CLIPBOARD:default}` can still
      // supply the value.
      readClipboardText: () => snapshot,
    );
  }

  /// The snippet session started by [insertSnippet] while snippet mode is
  /// active, else null. Upstream `SnippetController2` is the editor's single
  /// snippet controller (`snippetController2.ts:70`); the widget reads this
  /// session, together with its own completion session and the drop/paste
  /// controller's [DropIntoEditorController.activeSnippetSession], so
  /// Tab/Shift+Tab/Escape handle whichever session is in snippet mode (see
  /// [SnippetSession.modeState]).
  @override
  SnippetSession? get activeSnippetSession => _snippetSession;

  @override
  SnippetOvertypingCapturer get snippetOvertypingCapturer =>
      _snippetOvertypingCapturer;

  /// Cancels and disposes the snippet session started by [insertSnippet], like
  /// upstream `SnippetController2.cancel` (`snippetController2.ts:296-315`).
  /// Returns whether a session was active. Called when a snippet completion,
  /// drop or paste replaces the session: upstream has one snippet session per
  /// editor (`snippetController2.ts:148-160`).
  @override
  bool cancelActiveSnippetSession() {
    final SnippetSession? session = _snippetSession;
    if (session == null) return false;
    _snippetSession = null;
    _snippetModelVersionId = -1;
    _clearChoiceCompletions();
    final bool wasActive = session.isActive;
    session.dispose();
    return wasActive;
  }

  /// Leaves snippet mode like upstream's `leaveSnippet` command
  /// (`snippetController2.ts:378-390`): runs `ctrl.cancel(true)` while the
  /// `inSnippetMode` precondition holds (`modeState.inSnippetMode` on the
  /// controller-owned session). The session is disposed, the snippet mode
  /// context keys reset to false, and the editor selections are reduced to
  /// `[getSelection()]` (primary selection only, range/direction preserved).
  /// The inserted snippet text stays in place (this is not an undo).
  @override
  void leaveSnippet() {
    _checkNotDisposed();
    final SnippetSession? session = _snippetSession;
    if (session == null || !session.modeState.inSnippetMode) return;
    cancelSnippet(resetSelection: true);
  }

  /// Port of `SnippetController2.cancel(resetSelection)` (`snippetController2.ts:296-315`)
  /// for the controller-owned session: clears `_snippetSession` and
  /// `_modelVersionId`, disposes the session (which resets `inSnippetMode`,
  /// `hasPrevTabstop`, `hasNextTabstop` and `inSnippetChoice` to false through
  /// [applyContextKeys] / `SnippetSession.modeState`), and, when
  /// [resetSelection] is true, runs upstream's
  /// `this._editor.setSelections([this._editor.getSelection()!])` (`:309-314`),
  /// keeping only the primary selection object unchanged.
  ///
  /// Like upstream `cancel`, this method itself is not gated on `inSnippetMode`;
  /// pass `resetSelection: false` for upstream `cancel()` (the default), which
  /// leaves selections untouched. [leaveSnippet] and the `leaveSnippet` command
  /// use `resetSelection: true`.
  @override
  void cancelSnippet({bool resetSelection = false}) {
    _checkNotDisposed();
    final SnippetSession? session = _snippetSession;
    _snippetSession = null;
    _snippetModelVersionId = -1;
    _clearChoiceCompletions();
    session?.dispose();
    if (resetSelection) {
      final Selection primary = _cursors.primarySelection;
      setSelections(<Selection>[primary]);
    }
  }

  /// Accepts snippet mode like upstream's `acceptSnippet` command
  /// (`snippetController2.ts:391-399`): runs `ctrl.finish()` while
  /// `SnippetController2.InSnippetMode` holds. Upstream has no keybinding for
  /// `acceptSnippet` (its `kbOpts` is commented out); only the command id is
  /// registered. See [finishSnippet].
  @override
  void acceptSnippet() => finishSnippet();

  /// Port of `SnippetController2.finish` (`snippetController2.ts:290-294`):
  /// `while (this._inSnippet.get()) { this.next(); }` for the controller-owned
  /// session.
  ///
  /// Upstream `next()` calls `session.next()` and then `_updateState()`
  /// (`:319-322`); arriving at the final placeholder makes `_updateState`
  /// (`:248-251`) call `model.pushStackElement()` and `cancel()` (`cancel(false)`
  /// by default, so selections land on and stay at `$0`). In this port
  /// `SnippetSession.next()` moves onto the last group (`$0` sorts last in
  /// `_orderedStops`) and leaves `modeState.inSnippetMode` false there, so the
  /// loop stops after `$0` is selected and runs the same stack-element push +
  /// session cancel here. Each `session.next()` increments `_active` by one
  /// bounded by `_orderedStops.length`, so the loop is provably finite; a
  /// defensive `!session.next()` break covers a session that refuses to move.
  @override
  void finishSnippet() {
    _checkNotDisposed();
    final SnippetSession? session = _snippetSession;
    if (session == null || !session.modeState.inSnippetMode) return;
    while (identical(_snippetSession, session) &&
        session.modeState.inSnippetMode) {
      if (!session.next()) break;
    }
    if (identical(_snippetSession, session)) {
      if (!session.modeState.inSnippetMode) _document.pushStackElement();
      _cancelSnippetSession(session);
    }
  }

  /// Port of upstream `jumpToNextSnippetPlaceholder`
  /// (`snippetController2.ts:348-357`): the `EditorCommand` handler runs
  /// `ctrl.next()` behind the `InSnippetMode && HasNextTabstop` precondition,
  /// checked here as `modeState.inSnippetMode` (`_updateState` already
  /// implies `HasNextTabstop`, `:248-251`).
  ///
  /// The snippet-choice provider puts this command on every option
  /// (`snippetController2.ts:190-193`), so accepting one replaces the choice
  /// range and then walks the session to the next tab stop
  /// (`suggestController.ts:459-471` runs the accepted item's `command`).
  @override
  void jumpToNextSnippetPlaceholder() {
    _checkNotDisposed();
    final SnippetSession? session = _snippetSession;
    if (session == null || !session.modeState.inSnippetMode) return;
    session.next();
    if (identical(_snippetSession, session) &&
        !session.modeState.inSnippetMode) {
      _cancelSnippetSession(session);
      return;
    }
    // Upstream `next()` runs `_updateState()` after the move
    // (`snippetController2.ts:318-321`); only the `_handleChoice` tail
    // (`:261-296`) is left to run here, the cancel conditions were evaluated
    // above.
    _handleChoice();
  }

  @override
  CompletionService? get completionService => _completionService;

  @override
  set completionService(CompletionService? value) {
    if (identical(value, _completionService)) return;
    _completionService = value;
    // A live registration belongs to the previous registry; drop it and
    // re-evaluate so an active choice re-registers in the new one (upstream
    // keeps one editor-scoped `languageFeaturesService` for the whole editor
    // lifetime, `snippetController2.ts:211-215`, so it never has to move).
    _choiceCompletions?.disable();
    _currentChoice = null;
    if (value != null) _handleChoice();
  }

  @override
  CompletionProvider? get snippetChoiceCompletionProvider =>
      _choiceCompletions?.provider;

  @override
  bool get snippetChoiceCompletionsRegistered =>
      _choiceCompletions?.isRegistered ?? false;

  @override
  void Function()? get onShowSnippetChoiceSuggestions =>
      _onShowSnippetChoiceSuggestions;

  @override
  set onShowSnippetChoiceSuggestions(void Function()? value) {
    _onShowSnippetChoiceSuggestions = value;
  }

  /// Clears [activeSnippetSession] and disposes [session] when [session] is
  /// the controller's current snippet session (upstream
  /// `SnippetController2` disposes its session when snippet mode ends,
  /// `snippetController2.ts:248-251,296-315`). Returns whether it was owned.
  @override
  bool releaseSnippetSession(SnippetSession session) {
    if (!identical(_snippetSession, session)) return false;
    _snippetSession = null;
    _snippetModelVersionId = -1;
    _clearChoiceCompletions();
    session.dispose();
    return true;
  }

  void _insertSnippetCommand(Object? argument) {
    final ({String source, Map<String, String> variables})? parsed =
        _parseInsertSnippetCommandArgument(argument);
    if (parsed == null) return;
    // Upstream `MainThreadTextEditor.insertSnippet` (`mainThreadEditor.ts:512-535`)
    // pre-reads the clipboard asynchronously only when
    // `SnippetParser.guessNeedsClipboard(template)` and the controller has a
    // clipboard service; `insertSnippetAsync` performs that read. Every other
    // invocation takes the synchronous `insertSnippet` path here unchanged:
    // no await, no read, and the same synchronous effect and exception
    // semantics as before. A `$CLIPBOARD` invocation with an async clipboard
    // service completes after the read (and is aborted if the value/primary
    // caret changed meanwhile).
    final MonacoClipboard? clipboard = _clipboard;
    if (clipboard == null ||
        !SnippetParser.guessNeedsClipboard(parsed.source)) {
      insertSnippet(parsed.source, variables: parsed.variables);
      return;
    }
    unawaited(insertSnippetAsync(parsed.source, variables: parsed.variables));
  }

  ({String source, Map<String, String> variables})?
  _parseInsertSnippetCommandArgument(Object? argument) {
    if (argument is String) {
      return (source: argument, variables: const <String, String>{});
    }
    if (argument is Map<Object?, Object?>) {
      final Object? source = argument['snippet'] ?? argument['template'];
      if (source is! String) return null;
      final Object? rawVariables = argument['variables'];
      final Map<String, String> variables = <String, String>{};
      if (rawVariables is Map) {
        for (final Object? key in rawVariables.keys) {
          final Object? value = rawVariables[key];
          if (key is String && value is String) {
            variables[key] = value;
          }
        }
      }
      return (source: source, variables: variables);
    }
    return null;
  }

  void _insertTab() {
    final SnippetSession? snippet = _snippetSession;
    if (snippet != null && !snippet.modeState.inSnippetMode) {
      // Upstream `SnippetController2._updateState` cancels as soon as snippet
      // mode ends (`snippetController2.ts:230-261`); a session left at the
      // final placeholder or outside its placeholders must not become active
      // again if a later selection re-enters a placeholder. (Selection-driven
      // cancels now run from the controller notifier; this stays as the
      // before-insert guard, like upstream `_doInsert` clears its listeners
      // and re-evaluates state.)
      _cancelSnippetSession(snippet);
    }
    if (snippet != null && snippet.modeState.inSnippetMode) {
      // Upstream `jumpToNextSnippetPlaceholder` (`snippetController2.ts:348-357`)
      // runs only while `InSnippetMode && HasNextTabstop`; reaching the final
      // tab stop cancels snippet mode (`_updateState`, `:248-251`), so a later
      // Tab indents normally.
      snippet.next();
      // `next()` moved the selection synchronously; the notifier's
      // `_updateState` already cancelled the session when the final placeholder
      // was reached, so `_snippetSession` is null here. Re-check defensively.
      if (identical(_snippetSession, snippet) &&
          !snippet.modeState.inSnippetMode) {
        _cancelSnippetSession(snippet);
      } else {
        // Upstream `SnippetController2.next` ends with `_updateState()`
        // (`snippetController2.ts:318-321`), whose `_handleChoice` tail
        // (`:261-296`) re-evaluates the choice picker after the move.
        _handleChoice();
      }
      return;
    }
    final bool insertSpaces = this.insertSpaces;
    final int tabSize = this.tabSize;
    final List<_EditPlan> plans = <_EditPlan>[];
    final Set<int> linesToIndent = <int>{};
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      final Position startPosition = _document.getPositionAt(offsets.start);
      if (offsets.start == offsets.end) {
        final String lineText = _document.getLineContent(
          startPosition.lineNumber,
        );
        if (lineText.trim().isEmpty) {
          final String? good = _goodIndentForLine(startPosition.lineNumber);
          if (good != null && !lineText.startsWith(good)) {
            final int lineStart = _document.getOffsetAt(
              startPosition.lineNumber,
              1,
            );
            plans.add(
              _EditPlan(
                start: lineStart,
                end: lineStart + lineText.length,
                text: good,
                caretBase: lineStart + good.length,
              ),
            );
            continue;
          }
        }
        final int visibleColumn = _visibleColumnAt(
          lineText,
          startPosition.column - 1,
          tabSize,
        );
        final int spacesToNextStop = tabSize - (visibleColumn % tabSize);
        final String indent = insertSpaces ? ' ' * spacesToNextStop : '\t';
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.end,
            text: indent,
            caretBase: offsets.start + indent.length,
          ),
        );
        continue;
      }
      if (selection.startLineNumber == selection.endLineNumber) {
        final int lineMax = _document.getLineMaxColumn(
          selection.startLineNumber,
        );
        if (selection.startColumn != 1 || selection.endColumn != lineMax) {
          final String lineText = _document.getLineContent(
            selection.startLineNumber,
          );
          final int visibleColumn = _visibleColumnAt(
            lineText,
            selection.startColumn - 1,
            tabSize,
          );
          final int spacesToNextStop = tabSize - (visibleColumn % tabSize);
          final String indent = insertSpaces ? ' ' * spacesToNextStop : '\t';
          plans.add(
            _EditPlan(
              start: offsets.start,
              end: offsets.end,
              text: indent,
              caretBase: offsets.start + indent.length,
            ),
          );
          continue;
        }
      }
      int startLine = selection.startLineNumber;
      int endLine = selection.endLineNumber;
      if (endLine > startLine && selection.endColumn == 1) endLine--;
      for (int line = startLine; line <= endLine; line++) {
        linesToIndent.add(line);
      }
    }
    if (linesToIndent.isNotEmpty) {
      _changeLineIndent(indent: true, lines: linesToIndent.toList()..sort());
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  int _visibleColumnAt(String lineText, int columnZeroBased, int tabSize) {
    final int limit = columnZeroBased.clamp(0, lineText.length);
    int column = 0;
    for (int i = 0; i < limit; i++) {
      column += lineText.codeUnitAt(i) == 0x09
          ? tabSize - (column % tabSize)
          : 1;
    }
    return column;
  }

  void _insertLine({required bool before}) {
    final String eol = _document.getEOL();
    final Set<int> handledLines = <int>{};
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final Position position = selection.getPosition();
      if (!handledLines.add(position.lineNumber)) continue;
      final String content = _document.getLineContent(position.lineNumber);
      final String indent = _leadingWhitespace(content);
      if (before) {
        final int lineStart = _document.getOffsetAt(position.lineNumber, 1);
        final String inserted = '$indent$eol';
        plans.add(
          _EditPlan(
            start: lineStart,
            end: lineStart,
            text: inserted,
            caretBase: lineStart + indent.length,
          ),
        );
      } else {
        final int lineEnd = _document.getOffsetAt(
          position.lineNumber,
          _document.getLineMaxColumn(position.lineNumber),
        );
        final String inserted = '$eol$indent';
        plans.add(
          _EditPlan(
            start: lineEnd,
            end: lineEnd,
            text: inserted,
            caretBase: lineEnd + eol.length + indent.length,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  /// `BracketMatchingController.jumpToBracket` (`bracketMatching.ts`):
  /// match the bracket next to the cursor; with no match fall back to the
  /// enclosing brackets and then to the next bracket in the text.
  void _jumpToBracket() {
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[];
    bool changed = false;
    for (final Selection selection in before) {
      final Position caret = selection.getPosition();
      final int caretOffset = _document.getOffsetAt(
        caret.lineNumber,
        caret.column,
      );
      final ({Position open, Position close})? match = findMatchingBrackets(
        _document,
        caret,
      );
      Position? target;
      if (match != null) {
        final int openOffset = _document.getOffsetAt(
          match.open.lineNumber,
          match.open.column,
        );
        final int closeOffset = _document.getOffsetAt(
          match.close.lineNumber,
          match.close.column,
        );
        // Upstream: `brackets[0].containsPosition(position) &&
        // !brackets[1].containsPosition(position)` -> close, else close
        // contains -> open. A bracket range is one character, and
        // `containsPosition` includes its end position.
        final bool inOpen =
            caretOffset >= openOffset && caretOffset <= openOffset + 1;
        final bool inClose =
            caretOffset >= closeOffset && caretOffset <= closeOffset + 1;
        if (inOpen && !inClose) {
          target = match.close;
        } else if (inClose) {
          target = match.open;
        }
      }
      target ??= findEnclosingBrackets(_document, caret)?.close;
      target ??= findNextBracket(_document, caret);
      if (target == null ||
          (target.lineNumber == caret.lineNumber &&
              target.column == caret.column)) {
        next.add(selection);
        continue;
      }
      next.add(Selection.collapsed(target));
      changed = true;
    }
    if (!changed) return;
    _setCursorStates(next);
    _emit(selection: true, userInitiated: true);
  }

  /// Reads the `selectBrackets` argument of Select to Bracket
  /// (upstream metadata: `{ args: [{ selectBrackets: boolean }] }`).
  bool _selectBracketsArgument(Object? argument) {
    if (argument is bool) return argument;
    if (argument is Map) {
      final Object? value = argument['selectBrackets'];
      if (value is bool) return value;
    }
    return true;
  }

  /// `BracketMatchingController.selectToBracket` (`bracketMatching.ts`).
  ///
  /// Selects the pair of brackets around the cursor (or the enclosing /
  /// next pair when the cursor is not next to one). With `selectBrackets`
  /// false the selection covers only the text inside the brackets; when the
  /// cursor sits on the closing bracket the selection is reversed, matching
  /// upstream.
  void _selectToBracket({bool selectBrackets = true}) {
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[];
    bool changed = false;
    for (final Selection selection in before) {
      final Position caret = selection.getPosition();
      final int caretOffset = _document.getOffsetAt(
        caret.lineNumber,
        caret.column,
      );
      ({Position open, Position close})? pair = findMatchingBrackets(
        _document,
        caret,
      );
      if (pair == null) {
        pair = findEnclosingBrackets(_document, caret);
        if (pair == null) {
          final Position? nextBracket = findNextBracket(_document, caret);
          if (nextBracket != null) {
            pair = findMatchingBrackets(_document, nextBracket);
          }
        }
      }
      if (pair == null) {
        next.add(selection);
        continue;
      }
      final int openOffset = _document.getOffsetAt(
        pair.open.lineNumber,
        pair.open.column,
      );
      final int closeOffset = _document.getOffsetAt(
        pair.close.lineNumber,
        pair.close.column,
      );
      // `open.getEndPosition()` / `close.getEndPosition()` are the offsets
      // after the bracket characters.
      Position selectFrom = _document.getPositionAt(
        selectBrackets ? openOffset : openOffset + 1,
      );
      Position selectTo = _document.getPositionAt(
        selectBrackets ? closeOffset + 1 : closeOffset,
      );
      final bool onClose =
          caretOffset >= closeOffset && caretOffset <= closeOffset + 1;
      if (onClose) {
        final Position tmp = selectFrom;
        selectFrom = selectTo;
        selectTo = tmp;
      }
      next.add(
        Selection(
          selectFrom.lineNumber,
          selectFrom.column,
          selectTo.lineNumber,
          selectTo.column,
        ),
      );
      changed = true;
    }
    if (!changed) return;
    _setCursorStates(next);
    _emit(selection: true, userInitiated: true);
  }

  /// `BracketMatchingController.removeBrackets` (`bracketMatching.ts`):
  /// deletes the matched (or enclosing) bracket pair for every cursor in its
  /// own undo step.
  void _removeBrackets() {
    final List<MonacoTextEdit> edits = <MonacoTextEdit>[];
    final Set<String> seen = <String>{};
    for (final Selection selection in _cursors.selections) {
      final Position position = selection.getPosition();
      final ({Position open, Position close})? pair =
          findMatchingBrackets(_document, position) ??
          findEnclosingBrackets(_document, position);
      if (pair == null) continue;
      for (final Position bracket in <Position>[pair.open, pair.close]) {
        final Range range = Range(
          bracket.lineNumber,
          bracket.column,
          bracket.lineNumber,
          bracket.column + 1,
        );
        final String key = '${range.startLineNumber}:${range.startColumn}';
        if (!seen.add(key)) continue;
        edits.add(MonacoTextEdit(range: range, newText: ''));
      }
    }
    if (edits.isEmpty) return;
    pushUndoStop();
    _applyMonacoTextEdits(edits);
    pushUndoStop();
  }

  String _leadingWhitespace(String content) {
    int end = 0;
    while (end < content.length &&
        (content.codeUnitAt(end) == 0x20 || content.codeUnitAt(end) == 0x09)) {
      end++;
    }
    return content.substring(0, end);
  }

  bool _matchesPattern(String? pattern, String text, [String flags = '']) {
    if (pattern == null || pattern.isEmpty) return false;
    return languageRegexHasMatch(pattern, text, flags);
  }

  /// OnEnterRule patterns are optional upstream; an unset/empty pattern
  /// matches everything (the old `new RegExp('')` behavior).
  bool _matchesRulePattern(String? pattern, String text, [String flags = '']) {
    if (pattern == null || pattern.isEmpty) return true;
    return _matchesPattern(pattern, text, flags);
  }

  String _unshiftIndent(String indentation) {
    if (indentation.isEmpty) return indentation;
    if (!insertSpaces) {
      return indentation.startsWith('\t')
          ? indentation.substring(1)
          : indentation;
    }
    int end = indentation.length;
    int remove = tabSize;
    while (remove > 0 && end > 0 && indentation.codeUnitAt(end - 1) == 0x20) {
      end--;
      remove--;
    }
    return indentation.substring(0, end);
  }

  /// Port of the `decreaseIndentPattern` branch of `getIndentActionForType`
  /// (`autoIndent.ts:360-420`): typing a character that makes the line match
  /// `decreaseIndentPattern` outdents the line to its inherited indentation.
  ///
  /// Reads the cached [cursorConfiguration] snapshot (`config.autoIndent`,
  /// `cursorTypeEditOperations.ts:50`), refreshed on option and
  /// language-configuration changes.
  ({int start, int end, String text, int caretDelta})? _typingAutoIndentEdit({
    required String oldValue,
    required int prefix,
    required int oldEndOffset,
    required String inserted,
  }) {
    if (cursorConfiguration.autoIndent != MonacoAutoIndent.full) return null;
    if (inserted.length != 1 || oldEndOffset != prefix) return null;
    final LanguageConfiguration? config = languageConfiguration;
    final IndentationRules? rules = config?.indentationRules;
    if (rules == null) return null;
    final Position position = _document.getPositionAt(prefix);
    final String lineText = _document.getLineContent(position.lineNumber);
    final String currentIndent = _leadingWhitespace(lineText);
    final int lineStart = _document.getOffsetAt(position.lineNumber, 1);
    if (prefix - lineStart < currentIndent.length) return null;
    final String beforeLine = oldValue.substring(lineStart, prefix);
    final String afterLine = oldValue.substring(
      prefix,
      lineStart + lineText.length,
    );
    final String textAround = beforeLine + afterLine;
    final String textAroundWithCharacter = beforeLine + inserted + afterLine;
    if (_matchesPattern(
          rules.decreaseIndentPattern,
          textAround,
          rules.decreaseIndentFlags,
        ) ||
        !_matchesPattern(
          rules.decreaseIndentPattern,
          textAroundWithCharacter,
          rules.decreaseIndentFlags,
        )) {
      return null;
    }
    final ({String indent, bool actionIndent}) inherited =
        _inheritIndentForLine(position.lineNumber);
    String indentation = inherited.indent;
    if (!inherited.actionIndent) {
      // `getIndentActionForType` outdents through the `indentConverter`
      // `unshiftIndent` it is handed (`autoIndent.ts:396-405` →
      // `cursorTypeEditOperations.ts:1105-1108`), i.e.
      // `ShiftCommand.unshiftIndent(indentation, indentation.length + count,
      // tabSize, indentSize, insertSpaces)` (`shiftCommand.ts:43-58`), which
      // *recomputes* the indent from the visible column instead of trimming
      // characters. The local `_unshiftIndent` only trims, so it never moves a
      // tab-indented line under the default `insertSpaces: true` and the
      // fixture of `cursor.test.ts:4839` (`\tbegi` → `begin`) would decline.
      indentation = unshiftIndent(
        indentation,
        tabSize: tabSize,
        indentSize: tabSize,
        insertSpaces: insertSpaces,
      );
    }
    if (indentation == currentIndent) return null;
    final String codeBefore = beforeLine.substring(currentIndent.length);
    final String newText = indentation + codeBefore + inserted;
    return (
      start: lineStart,
      end: prefix,
      text: newText,
      caretDelta: indentation.length - currentIndent.length,
    );
  }

  /// 1:1-ish `InterceptorElectricCharOperation.getEdits` /
  /// `_isTypeInterceptorElectricChar` / `_typeInterceptorElectricChar`
  /// (`cursorTypeEditOperations.ts:487-545`): typing the last character of
  /// a closing bracket on a line whose text before the caret is only
  /// whitespace re-indents that line to the level of the line holding the
  /// matching open bracket (`electricCharacter.ts` +
  /// `model.bracketPairs.findMatchingBracketUp`).
  ///
  /// Upstream guards, in order:
  ///  * exactly one selection and the caret line is cheap to tokenize
  ///    (`_isTypeInterceptorElectricChar`, `:501-506`; the port applies the
  ///    same short-line catch-up as `AutoClosingTokenTypeGate` because it
  ///    has no background tokenizer — see `auto_closing_token_type.dart`);
  ///  * the typed character is one of `config.electricChars` and the
  ///    selection is empty (`:509`);
  ///  * `forceTokenization` + `getLineTokens` + `config.onElectricCharacter`
  ///    with exceptions swallowed (`onUnexpectedError` → null, `:515-521`);
  ///  * `findMatchingBracketUp` from `(line, (lineText + ch).lastIndexOf(
  ///    matchOpenBracket) + 1)` (`:525-531`); no match, or a match on the
  ///    same line, means no change (`:532-536`);
  ///  * otherwise replace `(line, 1) .. (line, position.column)` with
  ///    `normalizeIndentation(matchLineIndentation) + prefix + ch`
  ///    (`:537-544`), where `prefix` runs from the line's first non-blank
  ///    column to the caret (`getLineFirstNonWhitespaceColumn(...) ||
  ///    position.column` — 0 is falsy, so an all-whitespace line uses the
  ///    caret column).
  ///
  /// Returns null when the interceptor does not apply, so the caller falls
  /// through to the plain insert exactly like upstream's
  /// `SimpleCharacterTypeOperation` (`cursorTypeOperations.ts:186`).
  /// Multi-cursor typing never reaches this method: the `_cursors.length > 1`
  /// branch above runs first, mirroring the `selections.length === 1` guard.
  ///
  /// Port notes: the upstream interceptor also skips IME composition
  /// (`isDoingComposition`, `:492`) and `compositionEndWithInterceptors`
  /// (`cursorTypeOperations.ts:75-163`) runs no electric step either; since
  /// wave181 the platform seam carries that flag (`applyTextInput`'s
  /// `isDoingComposition`, fed by the input bridge's composition paths), so
  /// the caller above skips this method for composition edits instead of
  /// re-indenting a committed electric character (the wave180 residual).
  /// Since wave183 the caller also takes upstream's undo-stack push pair for
  /// the edit this method produces — `shouldPushStackElementBefore: false`,
  /// `shouldPushStackElementAfter: true`
  /// (`cursorTypeEditOperations.ts:546-547`, consumed at `cursor.ts:361` and
  /// `:389`) — instead of the port's typing undo group
  /// (`_prepareEditGroup('typing')`).
  ({int start, int end, String text, int caretDelta})?
  _typingElectricCharEdit({
    required int caretOffset,
    required String ch,
    required List<Selection> selections,
  }) {
    // `_isTypeInterceptorElectricChar` (`:501-506`): one selection only —
    // multiple cursors typing brackets would interfere with bracket matching.
    if (selections.length != 1) return null;
    final CursorConfiguration config = cursorConfiguration;
    if (!config.electricChars.contains(ch)) return null;
    // `_typeInterceptorElectricChar` (`:509`): the selection must be empty.
    final ({int start, int end}) selection = _selectionOffsets(
      selections.single,
    );
    if (selection.start != selection.end) return null;
    // Port plumbing: upstream types at `selection.getPosition()`, so the
    // platform edit must be the insertion of `ch` at that collapsed caret —
    // otherwise the common prefix used as the edit position is not where
    // upstream would run the interceptor.
    if (selection.start != caretOffset) return null;

    final Position position = _document.getPositionAt(caretOffset);
    final int lineNumber = position.lineNumber;
    final _ElectricLineTokensReader reader = _electricLineTokensReader();
    final ({bool notCheap, List<TokenizedToken>? tokens}) line = reader
        .caretLineTokens(lineNumber);
    // Upstream's `isCheapToTokenize` refusal: without a background
    // tokenizer the port only refuses a line at/above the cheap limit.
    if (line.notCheap) return null;

    final String lineText = _document.getLineContent(lineNumber);
    final ElectricCharacterAction? action;
    try {
      action = config.onElectricCharacter(
        character: ch,
        lineContent: lineText,
        tokens: line.tokens ?? const <TokenizedToken>[],
        column: position.column,
      );
    } catch (_) {
      // Upstream `catch (e) { onUnexpectedError(e); return null; }` (`:518-521`).
      return null;
    }
    if (action == null) return null;

    // `endColumn = (lineTokens.getLineContent() + ch).lastIndexOf(
    // matchOpenBracket) + 1` (`:526`), then validated like
    // `textModel.validatePosition` (`bracketPairsImpl.ts:136`) — JS
    // `lastIndexOf` is case-sensitive against the lower-cased bracket text,
    // so a letter-case mismatch lands on column 1 exactly as upstream's
    // clamped position does.
    final int lastIndex = (lineText + ch).lastIndexOf(
      action.matchOpenBracket,
    );
    final int endColumn = (lastIndex + 1).clamp(
      1,
      _document.getLineMaxColumn(lineNumber),
    );

    final Range? match = _findMatchingBracketUp(
      reader,
      action.matchOpenBracket,
      Position(lineNumber, endColumn),
    );
    if (match == null) return null;
    if (match.startLineNumber == lineNumber) {
      // Matched something on the same line => no change in indentation
      // (`:533-535`).
      return null;
    }

    final String matchLine = _document.getLineContent(match.startLineNumber);
    final String newIndentation = config.normalizeIndentation(
      _leadingWhitespace(matchLine),
    );
    // `model.getLineFirstNonWhitespaceColumn(lineNumber) || position.column`
    // (`:538`): 0 (an all-whitespace line) is falsy upstream, so the caret
    // column wins.
    final int firstNonBlank = _document.getLineFirstNonWhitespaceColumn(
      lineNumber,
    );
    final int firstNonBlankColumn = firstNonBlank == 0
        ? position.column
        : firstNonBlank;
    final int from = firstNonBlankColumn - 1;
    final int to = position.column - 1;
    // JS `String.substring` swaps a start after the end; the port mirrors
    // the swap instead of throwing (reachable when the caret sits inside
    // the leading whitespace and the line's first non-blank column is
    // further right).
    final int prefixStart = from <= to ? from : to;
    final int prefixEnd = from <= to ? to : from;
    final String prefixText = lineText.substring(
      prefixStart.clamp(0, lineText.length),
      prefixEnd.clamp(0, lineText.length),
    );
    final String typeText = newIndentation + prefixText + ch;
    final int lineStart = _document.getOffsetAt(lineNumber, 1);
    // Replace `(line, 1) .. (line, position.column)` (upstream
    // `ReplaceCommand`, `:541-543`); `caretDelta` moves the platform's
    // post-insert caret to the end of the replacement text.
    return (
      start: lineStart,
      end: caretOffset,
      text: typeText,
      caretDelta: lineStart + typeText.length - (caretOffset + 1),
    );
  }

  /// One reader per interceptor run so the bound-model store reads (or the
  /// headless registry walk) are shared between the caret-line gate and the
  /// upward bracket search.
  _ElectricLineTokensReader _electricLineTokensReader() =>
      _ElectricLineTokensReader(
        document: _document,
        languageId: _languageId,
        modelTokenization: _viewModel?.model.tokenization,
        registry: _tokenizationRegistry,
        languageIdOfToken: (TokenizedToken token) =>
            _languageIdForTokenPostfix(token.language),
      );

  /// 1:1-ish `model.bracketPairs.findMatchingBracketUp(bracket, position,
  /// 500)` (`cursorTypeEditOperations.ts:527-531`) over the port's document
  /// (`electric_character.dart` carries the AST/budget deviations).
  ///
  /// The bracket groups come from the cursor configuration's
  /// `RichEditBrackets`; upstream resolves them through the *position*
  /// language's configuration (`bracketPairsImpl.ts:138-152`), which for the
  /// port's single-language cursor snapshot is the model language.
  Range? _findMatchingBracketUp(
    _ElectricLineTokensReader reader,
    String bracket,
    Position position,
  ) {
    final CursorConfiguration config = cursorConfiguration;
    return findMatchingBracketUp(
      document: _document,
      richEditBrackets: config.richEditBrackets,
      bracket: bracket,
      position: position,
      languageId: getLanguageIdAtPosition(
        position.lineNumber,
        position.column,
      ),
      lineTokens: reader.lineTokens,
      languageIdOfToken: (TokenizedToken token) =>
          _languageIdForTokenPostfix(token.language),
    );
  }

  /// 1:1-ish `getInheritIndentForLine`: the previous non-empty line's
  /// indentation, shifted by `indentationRules.increaseIndentPattern` /
  /// `decreaseIndentPattern`. Falls back to the bracket heuristic when the
  /// language has no indentation rules.
  ({String indent, bool actionIndent}) _inheritIndentForLine(int lineNumber) {
    final LanguageConfiguration? config = languageConfiguration;
    final IndentationRules? rules = config?.indentationRules;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    for (int line = lineNumber - 1; line >= 1; line--) {
      final String content = _document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      final String leading = _leadingWhitespace(content);
      if (rules != null) {
        if (_matchesPattern(
          rules.increaseIndentPattern,
          content,
          rules.increaseIndentFlags,
        )) {
          return (indent: leading + indentUnit, actionIndent: true);
        }
        if (_matchesPattern(
          rules.decreaseIndentPattern,
          content,
          rules.decreaseIndentFlags,
        )) {
          return (indent: leading, actionIndent: false);
        }
        return (indent: leading, actionIndent: false);
      }
      final String trimmed = content.trimRight();
      for (final CharacterPair pair
          in config?.brackets ?? const <CharacterPair>[]) {
        if (trimmed.endsWith(pair.open)) {
          return (indent: leading + indentUnit, actionIndent: true);
        }
      }
      if (trimmed.endsWith('{') ||
          trimmed.endsWith('[') ||
          trimmed.endsWith('(')) {
        return (indent: leading + indentUnit, actionIndent: true);
      }
      return (indent: leading, actionIndent: false);
    }
    return (indent: '', actionIndent: false);
  }

  /// Used by Tab on an empty/whitespace-only line: upstream `TabOperation`
  /// calls `_goodIndentForLine`, which uses the language indentation rules
  /// (`increaseIndentPattern` from the previous non-empty line) rather than a
  /// hard-coded bracket heuristic.
  String? _goodIndentForLine(int lineNumber) {
    final LanguageConfiguration? config = languageConfiguration;
    final IndentationRules? rules = config?.indentationRules;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    for (int line = lineNumber - 1; line >= 1; line--) {
      final String content = _document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      final String leading = _leadingWhitespace(content);
      if (rules != null) {
        if (_matchesPattern(
          rules.increaseIndentPattern,
          content,
          rules.increaseIndentFlags,
        )) {
          return leading + indentUnit;
        }
        if (_matchesPattern(
          rules.decreaseIndentPattern,
          content,
          rules.decreaseIndentFlags,
        )) {
          return _unshiftIndent(leading);
        }
      }
      final String trimmed = content.trimRight();
      for (final CharacterPair pair
          in config?.brackets ?? const <CharacterPair>[]) {
        if (trimmed.endsWith(pair.open)) return leading + indentUnit;
      }
      if (trimmed.endsWith('{') ||
          trimmed.endsWith('[') ||
          trimmed.endsWith('(')) {
        return leading + indentUnit;
      }
      return leading;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // In-place replace (`contrib/inPlaceReplace`)
  // ---------------------------------------------------------------------------

  @override
  Range? get inPlaceReplaceHighlight => _inPlaceReplaceHighlight;

  @override
  bool replaceWithPreviousValue() => _executeInPlaceReplace(up: false);

  @override
  bool replaceWithNextValue() => _executeInPlaceReplace(up: true);

  /// Port of `InPlaceReplaceController.run(source, up)` plus
  /// `InPlaceReplaceCommand.computeCursorState`.
  ///
  /// Upstream runs the value-set lookup in the editor worker and revalidates
  /// the editor state afterwards; this port is synchronous, so there is no
  /// in-flight request to cancel or revalidate. Everything else follows the
  /// upstream order:
  ///  1. only the primary selection is considered; a multi-line selection is
  ///     rejected (`startLineNumber !== endLineNumber`);
  ///  2. a collapsed selection is extended by one character for the
  ///     selection candidate, then the word at the selection start is tried;
  ///  3. `diff = value.length - selectionLength`; when `diff > 1` the
  ///     selection is extended by `diff - 1` before the command runs;
  ///  4. `pushUndoStop()` before and after the edit makes it its own undo
  ///     step;
  ///  5. the `InPlaceReplaceCommand` edit is tracked and its cursor state is
  ///     computed from the post-edit range: a non-empty selection selects the
  ///     typed text, an empty one keeps the caret at
  ///     `min(originalPositionColumn, insertedEndColumn)`;
  ///  6. the `valueSetReplacement` highlight covers the inserted value (or
  ///     the replaced range when it was longer) and clears after 350 ms,
  ///     with a new replacement restarting the timer.
  bool _executeInPlaceReplace({required bool up}) {
    _checkNotDisposed();
    if (_options.readOnly) return false;
    final Selection primary = _cursors.primarySelection;
    if (primary.startLineNumber != primary.endLineNumber) {
      // Can't accept a multiline selection.
      return false;
    }
    final Range selectionRange = Range(
      primary.startLineNumber,
      primary.startColumn,
      primary.endLineNumber,
      primary.endColumn,
    );
    final String? wordPattern = languageConfiguration?.wordPattern;
    final String wordPatternFlags =
        languageConfiguration?.wordPatternFlags ?? '';
    final InplaceReplaceSupportResult? result = navigateValueSetAtPosition(
      model: _document,
      range: selectionRange,
      up: up,
      wordPattern: wordPattern,
      wordPatternFlags: wordPatternFlags,
    );
    if (result == null || result.value.isEmpty) return false;

    final String value = result.value;
    final Range editRange = result.range;

    // Selection adjustment (`InPlaceReplaceController.run`): a collapsed
    // selection is expanded to cover the whole new value when that covers
    // more than one character, so the command's cursor-state computer sees a
    // non-empty selection and selects the inserted text.
    Selection selection = primary;
    final int diff =
        value.length - (selection.endColumn - selection.startColumn);
    if (diff > 1) {
      selection = Selection(
        selection.startLineNumber,
        selection.startColumn,
        selection.endLineNumber,
        selection.endColumn + diff - 1,
      );
    }

    // `highlightRange = result.range` with endColumn = startColumn + value
    // length. The same range is the post-edit range of the inserted text
    // (`inverseEditOperations[0].range` upstream), so the cursor state never
    // depends on the buffer's inverse-range bookkeeping.
    final Range insertedRange = Range(
      editRange.startLineNumber,
      editRange.startColumn,
      editRange.endLineNumber,
      editRange.startColumn + value.length,
    );

    final List<Selection> before = <Selection>[primary];
    final ValidAnnotatedEditOperation operation = ValidAnnotatedEditOperation(
      null,
      editRange,
      value,
      false,
      false,
      // `builder.addTrackedEditOperation(...)`.
      true,
    );

    // `this.editor.pushUndoStop();` before the command.
    _document.pushStackElement();
    _editGroupType = null;
    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(
        before,
        <ValidAnnotatedEditOperation>[operation],
        (List<IValidEditOperation> inverse) {
          final Selection next;
          if (selection.startLineNumber != selection.endLineNumber ||
              selection.startColumn != selection.endColumn) {
            // Preserve selection and extend to the typed text:
            // `new Selection(srcRange.endLine, srcRange.endColumn - text.length,
            //   srcRange.endLine, srcRange.endColumn)`.
            next = Selection(
              insertedRange.endLineNumber,
              insertedRange.endColumn - value.length,
              insertedRange.endLineNumber,
              insertedRange.endColumn,
            );
          } else {
            // Empty selection: keep the caret at
            // `min(originalSelection.positionColumn, srcRange.endColumn)`.
            final int column = math.min(
              selection.positionColumn,
              insertedRange.endColumn,
            );
            next = Selection(
              insertedRange.endLineNumber,
              column,
              insertedRange.endLineNumber,
              column,
            );
          }
          after = <Selection>[next];
          _setCursorStates(after!);
          return after;
        },
      );
      // `this.editor.pushUndoStop();` after the command.
      _document.pushStackElement();
      _editGroupType = null;
    } finally {
      _suspendModelSync = false;
    }

    final List<Selection> resulting = after ?? _cursors.selections;
    _inPlaceReplaceHighlight = insertedRange;
    _inPlaceReplaceHighlightTimer?.cancel();
    _inPlaceReplaceHighlightTimer = Timer(
      const Duration(milliseconds: 350),
      () {
        _inPlaceReplaceHighlightTimer = null;
        if (_disposed || _inPlaceReplaceHighlight == null) return;
        _inPlaceReplaceHighlight = null;
        _emit(decorations: true);
      },
    );
    _emit(
      content: true,
      selection: !Selection.selectionsArrEqual(before, resulting),
      decorations: true,
      userInitiated: _userCommandActive,
    );
    return true;
  }

  // ---------------------------------------------------------------------------
  // Inspect tokens (`standalone/browser/inspectTokens`)
  // ---------------------------------------------------------------------------

  @override
  bool get inspectTokensVisible => _inspectTokensVisible;

  @override
  void showInspectTokens() {
    _checkNotDisposed();
    // `InspectTokensController.launch()` returns when a widget already exists;
    // re-running the action does not toggle it off.
    if (_inspectTokensVisible) return;
    _inspectTokensVisible = true;
    _emit(inspectTokens: true, userInitiated: _userCommandActive);
  }

  @override
  void hideInspectTokens() {
    if (!_inspectTokensVisible) return;
    _inspectTokensVisible = false;
    // A view may call this while it is being disposed after its listener was
    // removed; `_emit` still updates other listeners (for example a second
    // editor sharing this controller) and is a no-op when the controller is
    // disposed.
    if (!_disposed) _emit(inspectTokens: true);
  }

  /// `editor.action.insertFinalNewLine` (`contrib/insertFinalNewLine`).
  ///
  /// Upstream's action wraps `InsertFinalNewLineCommand` in `pushUndoStop()`
  /// before and after, so the insertion is its own undo step. The command
  /// unconditionally inserts the model EOL at the end of the last line — even
  /// when the document already ends with a terminator or is empty (upstream
  /// HEAD after #324194) — and tracks the active selection. Tracking leaves
  /// every selection where it was: the edit happens at or after the last
  /// position in the document, and a caret at the very end sticks to the
  /// previous character (`GrowsOnlyWhenTypingBefore`). Read-only models are
  /// rejected by the command gate (`writable` precondition upstream).
  void _insertFinalNewLine() {
    final InsertFinalNewLineEdit edit = insertFinalNewLineEdit(_document);
    final List<Selection> before = _cursors.selections;
    final ValidAnnotatedEditOperation operation = ValidAnnotatedEditOperation(
      null,
      Range(edit.lineNumber, edit.column, edit.lineNumber, edit.column),
      edit.text,
      false,
      false,
      false,
    );
    // `pushUndoStop()` before the command: close any open typing group.
    _document.pushStackElement();
    _editGroupType = null;
    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(
        before,
        <ValidAnnotatedEditOperation>[operation],
        (List<IValidEditOperation> inverse) {
          _setCursorStates(before);
          after = _cursors.selections;
          return after;
        },
      );
      // `pushUndoStop()` after the command.
      _document.pushStackElement();
      _editGroupType = null;
    } finally {
      _suspendModelSync = false;
    }
    final List<Selection> resulting = after ?? _cursors.selections;
    _emit(
      content: true,
      selection: !Selection.selectionsArrEqual(before, resulting),
      userInitiated: true,
    );
  }

  /// `EnterOperation._enter` (`cursorTypeEditOperations.ts:589-666`) for the
  /// single pre-edit range `[start, end)`.
  ///
  /// Thin wrapper over [_enterEditPlans] for the platform text route inside
  /// [applyTextInput], which needs the plan itself (its `text` and
  /// `caretBase`) instead of an already-applied edit.
  _EditPlan _enterEditPlan({required int start, required int end}) =>
      _enterEditPlans(<({int start, int end})>[
        (start: start, end: end),
      ]).single;

  /// The `_EditPlan`s `EnterOperation.getEdits` builds for [ranges]
  /// (`cursorTypeEditOperations.ts:577-581` maps `_enter` over every
  /// selection): the shared body of both Enter routes — the action route
  /// (`_insertNewline`, reached from `performAction(TextInputAction.newline)`
  /// → `editor.action.insertNewline`) and the platform text route (a `'\n'`
  /// delivered through [applyTextInput], wave186), so the two produce
  /// byte-identical documents, carets and undo grouping.
  List<_EditPlan> _enterEditPlans(List<({int start, int end})> ranges) {
    final LanguageConfiguration? config = languageConfiguration;
    final String eol = _document.getEOL();
    final bool insertSpaces = this.insertSpaces;
    final int tabSize = this.tabSize;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    final List<_EditPlan> plans = <_EditPlan>[];
    // `EnterOperation._enter`: `config.autoIndent`
    // (`cursorTypeEditOperations.ts:590-628`).
    final MonacoAutoIndent autoIndent = cursorConfiguration.autoIndent;
    final bool advancedOrFull =
        autoIndent == MonacoAutoIndent.advanced ||
        autoIndent == MonacoAutoIndent.full;
    final bool bracketsOrMore =
        autoIndent == MonacoAutoIndent.brackets || advancedOrFull;
    // Upstream `ResolvedLanguageConfiguration._onEnterSupport`
    // (`languageConfigurationRegistry.ts:373-378,425-434`): when none of
    // `brackets` / `indentationRules` / `onEnterRules` is declared (or the
    // language is unregistered so the underlying config is `{}`), `onEnter`
    // returns null and `getEnterAction` (`enterAction.ts:31-34`) returns null.
    // `EnterOperation._enter` then skips its bracket/onEnter branches and
    // inserts `'\n' + indentation` because `getIndentForEnter`
    // (`autoIndent.ts:304-316`) also returns null without `indentRulesSupport`
    // (`cursorTypeEditOperations.ts:598-666`).
    final bool hasOnEnterSupport =
        config?.hasOnEnterSupportSource ?? false;

    for (final ({int start, int end}) offsets in ranges) {
      final Position startPosition = _document.getPositionAt(offsets.start);
      final String lineContent = _document.getLineContent(
        startPosition.lineNumber,
      );
      final String currentIndent = _leadingWhitespace(lineContent);
      final int caretIndex = (startPosition.column - 1).clamp(
        0,
        lineContent.length,
      );
      // `strings.getLeadingWhitespace(lineText).substring(0, startColumn - 1)`
      // (`cursorTypeEditOperations.ts:596,626`).
      final String inheritedIndent = currentIndent.substring(
        0,
        currentIndent.length > caretIndex ? caretIndex : currentIndent.length,
      );
      final String before = lineContent.substring(0, caretIndex);
      final String after = lineContent.substring(caretIndex);
      final String previousLineText = startPosition.lineNumber > 1
          ? _document.getLineContent(startPosition.lineNumber - 1)
          : '';

      bool handled = false;
      OnEnterAction action = OnEnterAction.none;
      String appendText = '';
      int removeText = 0;

      // (1) onEnterRules, only at autoIndent >= advanced.
      if (hasOnEnterSupport && advancedOrFull) {
        for (final OnEnterRule rule
            in config?.onEnterRules ?? const <OnEnterRule>[]) {
          if (!_matchesRulePattern(
            rule.afterPattern,
            before,
            rule.afterPatternFlags,
          )) {
            continue;
          }
          if (!_matchesRulePattern(
            rule.beforePattern,
            after,
            rule.beforePatternFlags,
          )) {
            continue;
          }
          if (rule.previousLineText != null &&
              !_matchesRulePattern(
                rule.previousLineText,
                previousLineText,
                rule.previousLineFlags,
              )) {
            continue;
          }
          action = rule.action;
          appendText = rule.appendText ?? '';
          removeText = rule.removeText ?? 0;
          handled = true;
          break;
        }
      }

      // (2)/(4) bracket special cases, only at autoIndent >= brackets and
      // when `_onEnterSupport` exists. Inside `OnEnterSupport`, `brackets`
      // falls back to `()`, `{}`, `[]` only when undeclared (`onEnter.ts:28-34`
      // JS `||`: explicit `brackets: []` stays empty).
      if (hasOnEnterSupport && !handled && bracketsOrMore) {
        final List<CharacterPair> brackets = config?.declaredBrackets ??
            const <CharacterPair>[
              CharacterPair('(', ')'),
              CharacterPair('{', '}'),
              CharacterPair('[', ']'),
            ];
        bool beforeOpen = false;
        bool afterClose = false;
        if (before.isNotEmpty && before.trimRight().isNotEmpty) {
          for (final CharacterPair pair in brackets) {
            if (pair.open.isNotEmpty &&
                before.trimRight().endsWith(pair.open)) {
              beforeOpen = true;
              break;
            }
          }
        }
        if (after.isNotEmpty && after.trimLeft().isNotEmpty) {
          for (final CharacterPair pair in brackets) {
            if (pair.close.isNotEmpty &&
                after.trimLeft().startsWith(pair.close)) {
              afterClose = true;
              break;
            }
          }
        }
        if (beforeOpen && afterClose) {
          action = OnEnterAction.indentOutdent;
          handled = true;
        } else if (beforeOpen) {
          action = OnEnterAction.indent;
          handled = true;
        }
      }

      String nextIndent = inheritedIndent;
      String inserted;
      int caretBase;
      if (autoIndent == MonacoAutoIndent.none) {
        inserted = eol;
        caretBase = offsets.start + inserted.length;
      } else if (autoIndent == MonacoAutoIndent.keep) {
        nextIndent = inheritedIndent;
        inserted = eol + nextIndent;
        caretBase = offsets.start + inserted.length;
      } else if (handled) {
        String indentation = currentIndent;
        if (removeText > 0) {
          final int end = indentation.length - removeText;
          indentation = end <= 0 ? '' : indentation.substring(0, end);
        }
        String append;
        if (appendText.isEmpty) {
          append =
              (action == OnEnterAction.indent ||
                  action == OnEnterAction.indentOutdent)
              ? indentUnit
              : '';
        } else if (action == OnEnterAction.indent) {
          append = indentUnit + appendText;
        } else {
          append = appendText;
        }
        if (action == OnEnterAction.indentOutdent) {
          final String increasedIndent = indentation + append;
          final String normalIndent = indentation;
          inserted = '$eol$increasedIndent$eol$normalIndent';
          // Cursor lands on the first (indented) new line.
          caretBase = offsets.start + eol.length + increasedIndent.length;
        } else {
          if (action == OnEnterAction.outdent) {
            nextIndent = _unshiftIndent(indentation) + append;
          } else {
            nextIndent = indentation + append;
          }
          inserted = eol + nextIndent;
          caretBase = offsets.start + inserted.length;
        }
      } else if (autoIndent == MonacoAutoIndent.full) {
        final IndentationRules? rules = config?.indentationRules;
        if (rules != null &&
            _matchesPattern(
              rules.increaseIndentPattern,
              before,
              rules.increaseIndentFlags,
            )) {
          nextIndent = currentIndent + indentUnit;
        } else if (rules != null &&
            after.trim().isNotEmpty &&
            _matchesPattern(
              rules.decreaseIndentPattern,
              after,
              rules.decreaseIndentFlags,
            )) {
          nextIndent = currentIndent;
        } else if (rules != null &&
            _matchesPattern(
              rules.increaseIndentPattern,
              lineContent,
              rules.increaseIndentFlags,
            )) {
          nextIndent = currentIndent + indentUnit;
        }
        inserted = eol + nextIndent;
        caretBase = offsets.start + inserted.length;
      } else {
        inserted = eol + nextIndent;
        caretBase = offsets.start + inserted.length;
      }
      plans.add(
        _EditPlan(
          start: offsets.start,
          end: offsets.end,
          text: inserted,
          caretBase: caretBase,
        ),
      );
    }
    return plans;
  }

  void _insertNewline() {
    final List<_EditPlan> plans = _enterEditPlans(<({int start, int end})>[
      for (final Selection selection in _cursors.selections)
        _selectionOffsets(selection),
    ]);
    if (plans.isNotEmpty) {
      final bool applied = _applyUserEditPlans(
        plans,
        // `EnterOperation.getEdits` returns
        // `shouldPushStackElementBefore: true, shouldPushStackElementAfter:
        // false` (`cursorTypeEditOperations.ts:582-583`): every Enter closes
        // whatever element is open before it (`cursor.ts:361`) and leaves its
        // own element open for the next edit (`cursor.ts:389`). The `After`
        // half already matched the port's
        // `_shouldPushUndoStopAfter('editor.action.insertNewline') == false`;
        // the `Before` half replaces the conditional `_prepareEditGroup`, so
        // consecutive Enters are separate undo steps like upstream.
        editOperationResult: const EditOperationResult(
          shouldPushStackElementBefore: true,
        ),
      );
      // `cursor.ts:386` for the action route: the port's
      // `editor.action.insertNewline` is upstream's `type('\n')`
      // (EnterOperation), whose result is `EditOperationResult(TypingOther,
      // …)` (`cursorTypeEditOperations.ts:579-585`).
      if (applied) _prevEditOperationType = EditOperationType.typingOther;
    }
  }

  @override
  SelectionRangeService get selectionRangeService => _selectionRangeService;

  @override
  void attachSelectionRangeService(SelectionRangeService? service) {
    _selectionRangeService = service ?? _defaultSelectionRangeService;
  }

  @override
  Future<void> smartSelect({required bool expand}) async {
    final List<Selection> selections = List<Selection>.of(_cursors.selections);
    if (_smartSelectState == null) {
      // Upstream `SmartSelectController.run`: the providers are only asked
      // while there is no state. The query is async, so both the result and
      // the editor state that produced it are validated afterwards.
      final List<List<Range>> ranges = await _selectionRangeService
          .provideSelectionRanges(
            controller: this,
            positions: <Position>[
              for (final Selection selection in selections)
                selection.getPosition(),
            ],
            options: _smartSelectOptions,
          );
      if (_disposed) return;
      if (ranges.isEmpty || ranges.length != selections.length) {
        // invalid result
        return;
      }
      if (!Selection.selectionsArrEqual(_cursors.selections, selections)) {
        // invalid editor state
        return;
      }
      final List<_SmartSelectRanges> chains = <_SmartSelectRanges>[];
      for (int i = 0; i < ranges.length; i++) {
        final Selection selection = selections[i];
        chains.add(
          _SmartSelectRanges(0, <IRange>[
            // prepend current selection
            selection,
            // filter ranges inside the selection
            for (final Range range in ranges[i])
              if (Range.containsPosition(range, selection.getStartPosition()) &&
                  Range.containsPosition(range, selection.getEndPosition()))
                range,
          ]),
        );
      }
      _smartSelectState = chains;
    }
    final List<_SmartSelectRanges>? state = _smartSelectState;
    if (state == null) {
      // no state
      return;
    }
    final List<_SmartSelectRanges> moved = <_SmartSelectRanges>[
      for (final _SmartSelectRanges selectionRanges in state)
        selectionRanges.mov(expand),
    ];
    _smartSelectState = moved;
    final List<Selection> newSelections = <Selection>[
      for (final _SmartSelectRanges selectionRanges in moved)
        _selectionFromRange(selectionRanges.ranges[selectionRanges.index]),
    ];
    if (Selection.selectionsArrEqual(newSelections, _cursors.selections)) {
      // Either end of the chain or a duplicated range; nothing to do.
      return;
    }
    _smartSelectIgnoreSelection = true;
    try {
      _setCursorStates(newSelections);
    } finally {
      _smartSelectIgnoreSelection = false;
    }
    _rememberSmartSelectPositions();
    _emit(selection: true, userInitiated: true);
  }

  @override
  Future<List<List<Range>>> executeSelectionRangeProvider(
    List<Position> positions,
  ) {
    // Upstream `_executeSelectionRangeProvider` calls
    // `provideSelectionRanges(registry, model, positions,
    // {selectLeadingAndTrailingWhitespace: true, selectSubwords: true},
    // CancellationToken.None)`; those flags are exactly the
    // `SelectionRangesOptions` defaults.
    if (_disposed) {
      return Future<List<List<Range>>>.value(<List<Range>>[
        for (final Position _ in positions) <Range>[],
      ]);
    }
    return _selectionRangeService.provideSelectionRanges(
      controller: this,
      positions: positions,
      options: const SelectionRangesOptions(),
    );
  }

  /// Upstream `_executeSelectionRangeProvider`'s `assertType` argument check
  /// (`isArrayOf(positions, p => Position.isIPosition(p))`).
  ///
  /// Returns null for any other argument; the command handler then ignores the
  /// invocation instead of throwing, like the controller's other command
  /// handlers do for arguments they cannot consume.
  static List<Position>? _selectionRangeCommandPositions(Object? argument) {
    if (argument is! List<Object?>) return null;
    final List<Position> positions = <Position>[];
    for (final Object? value in argument) {
      if (value is! Position) return null;
      positions.add(value);
    }
    return positions;
  }

  // --- Structural diff (`contrib/structuralDiff`) --------------------------

  StructuralDiffCommand? _structuralDiffCommand;

  @override
  StructuralDiffCommand get structuralDiffCommand =>
      _structuralDiffCommand ??= _createStructuralDiffCommand();

  @override
  set structuralDiffCommand(StructuralDiffCommand value) {
    _structuralDiffCommand = value;
  }

  /// The controller-owned `_executeStructuralDiffProvider` command (the
  /// default named by [structuralDiffCommand]): an empty provider registry
  /// (upstream also starts with no structural-diff providers registered), the
  /// controller's own document as the only resolvable resource, the port's
  /// `DocumentDiffProvider` text-diff computer and the
  /// `diffEditor.maxComputationTime` option value.
  StructuralDiffCommand _createStructuralDiffCommand() =>
      StructuralDiffCommand(
        service: StructuralDiffService(),
        resolveModel: _resolveOwnStructuralDiffModel,
        maxComputationTimeSetting: () => _options.optionValue(
          'diffEditor.maxComputationTime',
        ),
      );

  /// The port's `ITextModelService.createModelReference` fallback: without a
  /// host or a `MonacoLanguageRuntime` seam (which installs its own
  /// [structuralDiffCommand]) the only resource this controller can resolve is
  /// its own document — matched by [documentUri], or by [documentPath] for a
  /// controller created from `text`/`documentName` alone.
  StructuralDiffModelReference? _resolveOwnStructuralDiffModel(Uri resource) {
    final String uri = resource.toString();
    final String? own = documentUri ?? documentPath;
    if (own == null || uri != own) return null;
    return StructuralDiffModelReference(
      StructuralDiffModel(id: uri, document: model, languageId: languageId),
    );
  }

  @override
  Future<StructuralDiffResult?> executeStructuralDiffProvider(
    Uri originalResource,
    Uri modifiedResource,
  ) => structuralDiffCommand.run(originalResource, modifiedResource);

  /// The `smartSelect` editor option, read through
  /// `MonacoEditorOptions.optionValue('smartSelect')`.
  SelectionRangesOptions get _smartSelectOptions =>
      SelectionRangesOptions.fromOptionValue(
        _options.optionValue('smartSelect'),
      );

  /// Upstream `Selection.fromPositions(range.getStartPosition(),
  /// range.getEndPosition())`.
  ///
  /// The chain's index 0 is the selection the stack was built from, so
  /// shrinking all the way back restores its direction; later entries are
  /// provider ranges and have no direction.
  Selection _selectionFromRange(IRange range) {
    if (range is Selection) {
      return Selection.fromPositions(
        range.getStartPosition(),
        range.getEndPosition(),
      );
    }
    return Selection.fromPositions(
      Position(range.startLineNumber, range.startColumn),
      Position(range.endLineNumber, range.endColumn),
    );
  }

  void _rememberSmartSelectPositions() {
    _smartSelectPositions = <Position>[
      for (final Selection selection in _cursors.selections)
        selection.getPosition(),
    ];
  }

  /// Upstream `onDidChangeCursorPosition`: a cursor move forgets the stack.
  ///
  /// Selection mutations always go through [_emit], so the check lives here
  /// instead of on a listener.
  void _forgetSmartSelectStateIfCursorMoved() {
    if (_smartSelectIgnoreSelection || _smartSelectState == null) return;
    final List<Position>? previous = _smartSelectPositions;
    final List<Selection> current = _cursors.selections;
    bool moved = previous == null || previous.length != current.length;
    if (!moved) {
      for (int i = 0; i < current.length; i++) {
        if (!previous[i].equalsPosition(current[i].getPosition())) {
          moved = true;
          break;
        }
      }
    }
    if (!moved) return;
    _smartSelectState = null;
    _smartSelectPositions = null;
  }

  void _insertCursorAtLineEnds() {
    final ({int startLine, int endLine}) range = _primaryLineRange();
    final List<Selection> selections = <Selection>[
      for (int line = range.startLine; line <= range.endLine; line++)
        Selection.collapsed(Position(line, _document.getLineMaxColumn(line))),
    ];
    if (selections.isEmpty) return;
    _setCursorStates(selections);
    _emit(selection: true, userInitiated: true);
  }

  _CursorHistoryEntry _captureCursorHistoryEntry(List<Selection> selections) {
    return _CursorHistoryEntry(
      selections,
      _cursorHistoryReadScrollTop?.call() ?? 0,
      _cursorHistoryReadScrollLeft?.call() ?? 0,
    );
  }

  /// `CursorUndoRedoController` onDidChangeCursorSelection: pushes the previous
  /// cursor state unless it equals the top of the undo stack.
  void _pushCursorHistory(List<Selection> before) {
    if (_cursorUndoStack.isNotEmpty &&
        Selection.selectionsArrEqual(
          _cursorUndoStack.last.selections,
          before,
        )) {
      return;
    }
    _cursorUndoStack.add(_captureCursorHistoryEntry(before));
    if (_cursorUndoStack.length > 50) _cursorUndoStack.removeAt(0);
    _cursorRedoStack.clear();
  }

  void _applyCursorHistoryEntry(_CursorHistoryEntry entry) {
    _replayingCursorHistory = true;
    try {
      _setCursorStates(entry.selections);
      _emit(selection: true, userInitiated: true);
      // Restore after the listeners ran so the view's caret reveal cannot
      // override the saved position (upstream calls setScrollPosition after
      // setSelections as well).
      _cursorHistoryRestoreScroll?.call(entry.scrollTop, entry.scrollLeft);
    } finally {
      _replayingCursorHistory = false;
    }
  }

  void _cursorUndo() {
    if (_cursorUndoStack.isEmpty) return;
    _cursorRedoStack.add(_captureCursorHistoryEntry(_cursors.selections));
    _applyCursorHistoryEntry(_cursorUndoStack.removeLast());
  }

  void _cursorRedo() {
    if (_cursorRedoStack.isEmpty) return;
    _cursorUndoStack.add(_captureCursorHistoryEntry(_cursors.selections));
    if (_cursorUndoStack.length > 50) _cursorUndoStack.removeAt(0);
    _applyCursorHistoryEntry(_cursorRedoStack.removeLast());
  }

  /// `contrib/multicursor/browser/multicursor.ts:32-40`
  /// `announceCursorChange(previousCursorState, cursorState)`:
  ///
  /// ```ts
  /// const cursorDiff = cursorState.filter(cs => !previousCursorState.find(pcs => pcs.equals(cs)));
  /// if (cursorDiff.length >= 1) {
  ///   const cursorPositions = cursorDiff.map(cs => `line ${...lineNumber} column ${...column}`).join(', ');
  ///   const msg = cursorDiff.length === 1
  ///     ? nls.localize('cursorAdded', "Cursor added: {0}", cursorPositions)
  ///     : nls.localize('cursorsAdded', "Cursors added: {0}", cursorPositions);
  ///   status(msg);   // `aria.status` -> screen reader live region
  /// }
  /// ```
  ///
  /// Compared with the port run before it. The message is announced through
  /// [announceStatus], the port's equivalent of `aria.status`.
  void _announceCursorChange(List<Selection> before, List<Selection> after) {
    final List<Selection> added = <Selection>[
      for (final Selection selection in after)
        if (!before.any(
          (Selection previous) => previous.equalsSelection(selection),
        ))
          selection,
    ];
    if (added.isEmpty) return;
    final String positions = added
        .map(
          (Selection selection) =>
              'line ${selection.positionLineNumber} '
              'column ${selection.positionColumn}',
        )
        .join(', ');
    final String message = added.length == 1
        ? 'Cursor added: $positions'
        : 'Cursors added: $positions';
    announceStatus(message);
  }

  void _addCursor({required bool up, int steps = 1}) {
    final List<Selection> before = _cursors.selections;
    final List<Position> targets = <Position>[];
    final int lineCount = _document.getLineCount();
    for (final Selection selection in before) {
      final Position position = selection.getPosition();
      final int line = position.lineNumber + (up ? -steps : steps);
      if (line < 1 || line > lineCount) continue;
      final int column = position.column.clamp(
        1,
        _document.getLineMaxColumn(line),
      );
      targets.add(Position(line, column));
    }
    if (targets.isEmpty) return;
    // `InsertCursorAbove`/`InsertCursorBelow` build the WHOLE new state array
    // (`cursorMoveCommands.ts:18-46`: each existing state followed by its
    // `translateUp` twin) and hand it to `viewModel.setCursorStates`
    // (`multicursor.ts:80-86`), so `Cursor.setStates` slices the combined
    // array down to its first `multiCursorLimit` entries
    // (`cursor.ts:122-128`). The port appends one cursor per target instead,
    // so the equivalent head truncation keeps `limit - before.length` of the
    // new targets: when the collection is already at the limit every target is
    // dropped, which is upstream's "slice back to `before`, no state change,
    // no event" while the reveal/announce below still run, as upstream does.
    final int room = _multiCursorLimit - before.length;
    final int kept = room < 0 ? 0 : room;
    for (final Position target in targets.take(kept)) {
      _cursors.addCursor(target);
    }
    // The targets that did not fit are what upstream's whole-array slice
    // (`cursor.ts:124-127`) would have cut, so they report under the same
    // state-change gate (`cursor.ts:411-433`).
    if (targets.length > kept) _reportReachedMaxCursorCount(before);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: true);
    }
    // `InsertCursorAbove` → `revealTopMostCursor`, `InsertCursorBelow` →
    // `revealBottomMostCursor` (`multicursor.ts:93,147`): reveal the extreme
    // cursor the action created — the top-most line after adding above, the
    // bottom-most after adding below (upstream reveals among ALL cursors).
    Position? extreme;
    if (up) {
      for (final Selection selection in _cursors.selections) {
        if (extreme == null || selection.startLineNumber < extreme.lineNumber) {
          extreme = selection.getPosition();
        }
      }
    } else {
      for (final Selection selection in _cursors.selections) {
        if (extreme == null || selection.startLineNumber > extreme.lineNumber) {
          extreme = selection.getPosition();
        }
      }
    }
    if (extreme != null) _onRevealCursor?.call(extreme);
    _announceCursorChange(before, _cursors.selections);
  }

  void _columnSelect({
    required _ColumnSelectDirection direction,
    int steps = 1,
  }) {
    final List<Selection> current = _cursors.selections;
    final List<Selection>? last = _columnSelectLastSelections;
    // 1:1: `Cursor.getCursorColumnSelectData()` when no real column-select
    // data is stored (`common/cursor/cursor.ts:289-302`) — `setStates` clears
    // the stored data on every cursor change, so an external selection change
    // starts a new rectangle from the primary cursor's anchor/active ends.
    //
    // `ColumnSelection` works in visible columns (`cursorColumnSelection.ts`)
    // via `CursorColumns.columnFromVisibleColumn`/`visibleColumnFromColumn`.
    final ColumnSelectModel model = DocumentColumnSelectModel(_document);
    final int tabSize = this.tabSize;
    final ColumnSelectData prev =
        last != null &&
            Selection.selectionsArrEqual(current, last) &&
            _columnSelectData != null
        ? _columnSelectData!
        : columnSelectDataFromSelection(
            model: model,
            primarySelection: _cursors.primarySelection,
            tabSize: tabSize,
          );
    final int pageSize = steps < 1 ? 1 : steps;
    final ColumnSelectResult result;
    switch (direction) {
      case _ColumnSelectDirection.up:
        result = columnSelectUp(
          model: model,
          prevColumnSelectData: prev,
          pageSize: pageSize,
          tabSize: tabSize,
          isPaged: true,
        );
        break;
      case _ColumnSelectDirection.down:
        result = columnSelectDown(
          model: model,
          prevColumnSelectData: prev,
          pageSize: pageSize,
          tabSize: tabSize,
          isPaged: true,
        );
        break;
      case _ColumnSelectDirection.left:
        result = columnSelectLeft(
          model: model,
          prevColumnSelectData: prev,
          tabSize: tabSize,
        );
        break;
      case _ColumnSelectDirection.right:
        result = columnSelectRight(
          model: model,
          prevColumnSelectData: prev,
          tabSize: tabSize,
        );
        break;
    }
    // Upstream keeps `result.viewStates` in from→to order (the anchor line is
    // the primary cursor) and then normalizes only for overlapping merges.
    // The port's `CursorCollection` is ordered ascending (`cursors[0]` is the
    // primary), which is the order its existing column-select tests assert, so
    // sort the per-line selections by line to preserve that contract.
    final List<Selection> selections = columnSelectSelectionsByLine(result);
    if (selections.isEmpty) return;
    _setCursorStates(selections);
    _columnSelectLastSelections = _cursors.selections;
    _columnSelectData = ColumnSelectData(
      isReal: true,
      fromViewLineNumber: result.fromLineNumber,
      fromViewVisualColumn: result.fromVisualColumn,
      toViewLineNumber: result.toLineNumber,
      toViewVisualColumn: result.toVisualColumn,
    );
    // `Cursor.setStates` clears the stored data on every cursor change
    // (`common/cursor/cursor.ts:134`), then the column-select command stores
    // the fresh data right after setting the states (`coreCommands.ts:428`).
    // Keep `_emit` from clearing the data we just stored while still clearing
    // it for every other selection change.
    _preserveColumnSelectData = true;
    try {
      _emit(selection: true, userInitiated: true);
    } finally {
      _preserveColumnSelectData = false;
    }
  }

  /// `getSelectionSearchOptions` (`contrib/multicursor/browser/multicursor.ts`
  /// :283-291): `selectedTextMatchMode: 'findOptions'` uses the Find widget's
  /// matchCase/wholeWord, while `'caseSensitive'`/`'caseInsensitive'` match
  /// independently of the Find widget (whole word off).
  ({bool matchCase, bool wholeWord}) _selectionSearchOptions() {
    switch (_options.selectedTextMatchMode) {
      case MonacoSelectedTextMatchMode.findOptions:
        // `findState.matchCase` / `findState.wholeWord`: the view mirrors its
        // find widget/`FindOptionsWidget` toggles into
        // [setFindSelectionMatchOptions], which is where the pre-existing
        // initial state (`false`/`false`, upstream `FindReplaceState`'s
        // defaults) comes from.
        return (
          matchCase: _findSelectionMatchCase,
          wholeWord: _findSelectionWholeWord,
        );
      case MonacoSelectedTextMatchMode.caseSensitive:
        return (matchCase: true, wholeWord: false);
      case MonacoSelectedTextMatchMode.caseInsensitive:
        return (matchCase: false, wholeWord: false);
    }
  }

  List<FindMatch> _findOccurrences(String text) {
    if (text.isEmpty) return const <FindMatch>[];
    // `MultiCursorSession._getNextMatch`/`_getPreviousMatch` call
    // `_highlightFindOptions()` before searching (:394, :445, :462), i.e. only
    // when the session is driven by the Find widget's options.
    if (_options.selectedTextMatchMode ==
        MonacoSelectedTextMatchMode.findOptions) {
      _onHighlightFindOptions?.call();
    }
    final ({bool matchCase, bool wholeWord}) options =
        _selectionSearchOptions();
    final SearchParams params = SearchParams(
      text,
      false,
      options.matchCase,
      options.wholeWord ? _options.wordSeparators : null,
    );
    final int lastLine = _document.getLineCount();
    return TextModelSearch.findMatches(
      _document,
      params,
      Range(1, 1, lastLine, _document.getLineMaxColumn(lastLine)),
      false,
      10000,
    );
  }

  /// Ensures a non-empty selection: with an empty caret selection, selects the
  /// word under the caret and returns its text; otherwise returns the selected
  /// text. Mutates the primary selection when it selects the word.
  String? _selectionOrWordText({required bool selectWord}) {
    final Selection primary = _cursors.primarySelection;
    final ({int start, int end}) offsets = _selectionOffsets(primary);
    if (offsets.start != offsets.end) {
      return _document.getValue().substring(offsets.start, offsets.end);
    }
    // 1:1: `editor.getConfiguredWordAtPosition(s.getStartPosition())`
    // (`multicursor.ts:331`, `MultiCursorSession.create`): the Regular word
    // containing the caret under the `wordSeparators` option.
    final WordAtPosition? word = getConfiguredWordAtPosition(
      primary.getPosition(),
    );
    if (word == null) return null;
    final Selection wordSelection = Selection(
      primary.startLineNumber,
      word.startColumn,
      primary.startLineNumber,
      word.endColumn,
    );
    if (selectWord) {
      _setCursorStates(<Selection>[wordSelection]);
      _emit(selection: true, userInitiated: true);
    }
    return _document.getValueInRange(wordSelection.getRange());
  }

  void _addOccurrence({required bool forward}) {
    final List<Selection> before = _cursors.selections;
    final Selection primary = _cursors.primarySelection;
    final ({int start, int end}) primaryOffsets = _selectionOffsets(primary);
    final String? text;
    if (primaryOffsets.start == primaryOffsets.end) {
      // First invocation with a bare caret selects the word under it; the next
      // invocation adds occurrences.
      _selectionOrWordText(selectWord: true);
      return;
    }
    text = _document.getValue().substring(
      primaryOffsets.start,
      primaryOffsets.end,
    );
    int referenceStart = primaryOffsets.start;
    int referenceEnd = primaryOffsets.end;
    for (final Selection selection in before) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start < referenceStart) referenceStart = offsets.start;
      if (offsets.end > referenceEnd) referenceEnd = offsets.end;
    }
    final List<FindMatch> matches = _findOccurrences(text);
    Selection? candidate;
    if (forward) {
      for (final FindMatch match in matches) {
        final int start = _document.getOffsetAt(
          match.range.startLineNumber,
          match.range.startColumn,
        );
        if (start < referenceEnd) continue;
        final Selection selection = Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        );
        if (_cursors.selections.contains(selection)) continue;
        candidate = selection;
        break;
      }
    } else {
      for (final FindMatch match in matches.reversed) {
        final int end = _document.getOffsetAt(
          match.range.endLineNumber,
          match.range.endColumn,
        );
        if (end > referenceStart) continue;
        final Selection selection = Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        );
        if (_cursors.selections.contains(selection)) continue;
        candidate = selection;
        break;
      }
    }
    if (candidate == null) return;
    _setCursorStates(<Selection>[...before, candidate]);
    _emit(selection: true, userInitiated: true);
    // `MultiCursorSelectionControllerAction.run` (`multicursor.ts:719`).
    _announceCursorChange(before, _cursors.selections);
  }

  void _selectAllOccurrences() {
    final String? text = _selectionOrWordText(selectWord: true);
    if (text == null) return;
    final List<FindMatch> matches = _findOccurrences(text);
    if (matches.isEmpty) return;
    final List<Selection> selections = <Selection>[
      for (final FindMatch match in matches)
        Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        ),
    ];
    final List<Selection> before = _cursors.selections;
    _setCursorStates(selections);
    _emit(selection: true, userInitiated: true);
    // `MultiCursorSelectionControllerAction.run` announces the cursors the
    // action added (`multicursor.ts:719`).
    _announceCursorChange(before, _cursors.selections);
  }

  /// `editor.action.moveSelectionToNextFindMatch` and
  /// `editor.action.moveSelectionToPreviousFindMatch` (`contrib/multicursor`
  /// `MoveSelectionTo*FindMatchAction` → `MultiCursorSession`).
  ///
  /// Where "Add Selection to Next/Previous Find Match" appends the match, the
  /// move variant *replaces the last added selection* with it
  /// (`allSelections.slice(0, allSelections.length - 1).concat(match)`).
  /// The search text comes from the primary selection (or the word under an
  /// empty primary caret, which also selects the word on the first invocation
  /// via the session's `currentMatch`), and the search starts at the last
  /// selection's end (next) or start (previous), exactly like upstream.
  void _moveSelectionToFindMatch({required bool forward}) {
    final List<Selection> before = _cursors.selections;
    if (before.isEmpty) return;
    final Selection primary = _cursors.primarySelection;
    final ({int start, int end}) primaryOffsets = _selectionOffsets(primary);

    Selection? candidate;
    if (primaryOffsets.start == primaryOffsets.end) {
      // `MultiCursorSession.create` for an empty primary selection: whole-word
      // and case-sensitive matching, and `currentMatch` is the word under the
      // caret, so the first move selects that word.
      final WordAtPosition? word = getConfiguredWordAtPosition(
        primary.getPosition(),
      );
      if (word == null) return;
      candidate = Selection(
        primary.startLineNumber,
        word.startColumn,
        primary.startLineNumber,
        word.endColumn,
      );
    } else {
      final String searchText = _document
          .getValueInRange(primary.getRange())
          .replaceAll('\r\n', '\n');
      // Upstream `MultiCursorSession.create` -> `getSelectionSearchOptions`:
      // `'findOptions'` (default) uses the Find widget's matchCase/wholeWord
      // (both off in their initial state), `'caseSensitive'` matches case
      // independently of the Find widget, `'caseInsensitive'` ignores case.
      final ({bool matchCase, bool wholeWord}) options =
          _selectionSearchOptions();
      final SearchParams params = SearchParams(
        searchText,
        false,
        options.matchCase,
        options.wholeWord ? _options.wordSeparators : null,
      );
      final Selection lastSelection = before.last;
      final Position searchStart = forward
          ? lastSelection.getEndPosition()
          : lastSelection.getStartPosition();
      final FindMatch? match = forward
          ? TextModelSearch.findNextMatch(_document, params, searchStart, false)
          : TextModelSearch.findPreviousMatch(
              _document,
              params,
              searchStart,
              false,
            );
      if (match == null) return;
      candidate = Selection(
        match.range.startLineNumber,
        match.range.startColumn,
        match.range.endLineNumber,
        match.range.endColumn,
      );
    }

    final List<Selection> next = <Selection>[
      ...before.sublist(0, before.length - 1),
      candidate,
    ];
    _setCursorStates(next);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
    _announceCursorChange(before, _cursors.selections);
  }

  /// `editor.action.addCursorsToTop` / `editor.action.addCursorsToBottom`
  /// (`InsertCursorAtTopOfLineSelected` / `InsertCursorAtEndOfLineSelected`).
  ///
  /// Every line from the primary selection's start line to the top/bottom of
  /// the document gets a cursor spanning the primary selection's columns; the
  /// primary cursor stays first (so the cursor on its own line stays primary).
  void _addCursorsToLineEdge({required bool toTop}) {
    final List<Selection> before = _cursors.selections;
    if (before.isEmpty) return;
    final Selection primary = before.first;
    final int startLine = primary.startLineNumber;
    final int startColumn = primary.startColumn;
    final int endColumn = primary.endColumn;
    final int lineCount = _document.getLineCount();
    final List<Selection> next = <Selection>[];
    if (toTop) {
      for (int line = startLine; line >= 1; line--) {
        next.add(Selection(line, startColumn, line, endColumn));
      }
    } else {
      for (int line = startLine; line <= lineCount; line++) {
        next.add(Selection(line, startColumn, line, endColumn));
      }
    }
    _setCursorStates(next);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
    _announceCursorChange(before, _cursors.selections);
  }

  /// `editor.action.focusNextCursor` / `editor.action.focusPreviousCursor`
  /// (`FocusNextCursor` / `FocusPreviousCursor`).
  ///
  /// The cursor-state array is rotated: `focusNextCursor` moves the primary
  /// cursor to the end (so the previous second cursor becomes primary),
  /// `focusPreviousCursor` moves the last cursor to the front. Upstream also
  /// closes the current undo group (`model.pushStackElement()`).
  void _focusCursor({required bool next}) {
    if (_cursors.length <= 1) return;
    _document.pushStackElement();
    _editGroupType = null;
    final List<CursorState> states = List<CursorState>.of(_cursors.states);
    final CursorState moved = next ? states.removeAt(0) : states.removeLast();
    if (next) {
      states.add(moved);
    } else {
      states.insert(0, moved);
    }
    final List<Selection> before = _cursors.selections;
    _setCursorStates(<Selection>[
      for (final CursorState state in states) state.selection,
    ]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _duplicateSelection() {
    // `DuplicateSelectionAction`: every empty selection runs
    // `CopyLinesCommand(selection, true)` (copy the line down); every non-empty
    // selection inserts a copy at its end and selects that copy
    // (`ReplaceCommandThatSelectsText`).
    final String value = _document.getValue();
    final String eol = _document.getEOL();
    final List<Selection> selections = _cursors.selections;
    final List<({int start, String text, bool empty})> inserts =
        <({int start, String text, bool empty})>[];
    for (final Selection selection in selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start == offsets.end) {
        final int lineNumber = selection.startLineNumber;
        inserts.add((
          start: _document.getOffsetAt(lineNumber, 1),
          text: '${_document.getLineContent(lineNumber)}$eol',
          empty: true,
        ));
      } else {
        inserts.add((
          start: offsets.end,
          text: value.substring(offsets.start, offsets.end),
          empty: false,
        ));
      }
    }
    // Command order is the original selection order; same-offset insertions
    // keep that order because `executeCommands` runs commands sequentially.
    final List<int> order = List<int>.generate(inserts.length, (int i) => i)
      ..sort((int a, int b) {
        final int cmp = inserts[a].start.compareTo(inserts[b].start);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    final List<({int anchor, int extent})> resultingOffsets =
        List<({int anchor, int extent})>.filled(selections.length, (
          anchor: 0,
          extent: 0,
        ));
    final List<_EditPlan> plans = <_EditPlan>[];
    int delta = 0;
    for (int oi = 0; oi < order.length; oi++) {
      final int index = order[oi];
      final ({int start, String text, bool empty}) insert = inserts[index];
      final Selection selection = selections[index];
      plans.add(
        _EditPlan(
          start: insert.start,
          end: insert.start,
          text: insert.text,
          caretBase: insert.start,
        ),
      );
      if (insert.empty) {
        final ({int start, int end}) offsets = _selectionOffsets(selection);
        int mapped = offsets.start;
        for (final int other in order) {
          if (inserts[other].start > offsets.start) continue;
          mapped += inserts[other].text.length;
        }
        resultingOffsets[index] = (anchor: mapped, extent: mapped);
      } else {
        final int anchor = insert.start + delta;
        resultingOffsets[index] = (
          anchor: anchor,
          extent: anchor + insert.text.length,
        );
      }
      delta += insert.text.length;
    }
    if (plans.isNotEmpty) {
      _applyUserEditPlans(
        plans,
        resultingOffsets: resultingOffsets,
        groupType: 'editor.action.duplicateSelection',
      );
    }
  }

  void _transpose() {
    final String value = _document.getValue();
    final int lineCount = _document.getLineCount();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      if (offsets.start != offsets.end) continue;
      final Position caret = selection.getPosition();
      final int maxColumn = _document.getLineMaxColumn(caret.lineNumber);
      if (caret.column >= maxColumn) {
        if (caret.lineNumber >= lineCount) continue;
        final int startOffset = _document.getOffsetAt(
          caret.lineNumber,
          caret.column - 1 < 1 ? 1 : caret.column - 1,
        );
        final int endOffset = _document.getOffsetAt(caret.lineNumber + 1, 1);
        final String swapped = value
            .substring(startOffset, endOffset)
            .split('')
            .reversed
            .join();
        plans.add(
          _EditPlan(
            start: startOffset,
            end: endOffset,
            text: swapped,
            caretBase: startOffset + swapped.length,
          ),
        );
      } else {
        final int startOffset = _document.getOffsetAt(
          caret.lineNumber,
          caret.column - 1 < 1 ? 1 : caret.column - 1,
        );
        final int endOffset = _document.getOffsetAt(
          caret.lineNumber,
          caret.column + 1,
        );
        final String swapped = value
            .substring(startOffset, endOffset)
            .split('')
            .reversed
            .join();
        plans.add(
          _EditPlan(
            start: startOffset,
            end: endOffset,
            text: swapped,
            caretBase: endOffset,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  // ---------------------------------------------------------------------------
  // contrib/caretOperations, contrib/lineSelection, contrib/wordPartOperations
  // ---------------------------------------------------------------------------

  /// `editor.action.moveCarretLeftAction` / `...RightAction`
  /// (`contrib/caretOperations/browser/moveCaretCommand.ts`).
  ///
  /// Each single-line, non-empty selection moves one character left/right by
  /// swapping the selected text with the adjacent character. Multi-line,
  /// empty and boundary selections produce no operations and keep their
  /// selection. The action wraps the command batch in undo stops.
  void _moveCaret({required bool left}) {
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final _CursorEditCommand command = _CursorEditCommand(i);
      commands.add(command);

      if (selection.startLineNumber != selection.endLineNumber ||
          selection.getRange().isEmptyRange()) {
        continue;
      }
      final int lineNumber = selection.startLineNumber;
      final int startColumn = selection.startColumn;
      final int endColumn = selection.endColumn;
      final int lastColumn = _document.getLineMaxColumn(lineNumber);
      if (left && startColumn == 1) continue;
      if (!left && endColumn == lastColumn) continue;

      final int startOffset = _document.getOffsetAt(lineNumber, startColumn);
      final int endOffset = _document.getOffsetAt(lineNumber, endColumn);
      if (left) {
        final String charBefore = _document.getValueInRange(
          Range(lineNumber, startColumn - 1, lineNumber, startColumn),
        );
        command.operations.add(_CursorEditOp(startOffset - 1, startOffset, ''));
        command.operations.add(_CursorEditOp(endOffset, endOffset, charBefore));
        command.fixedCursorState = Selection(
          lineNumber,
          startColumn - 1,
          selection.endLineNumber,
          endColumn - 1,
        );
      } else {
        final String charAfter = _document.getValueInRange(
          Range(lineNumber, endColumn, lineNumber, endColumn + 1),
        );
        command.operations.add(_CursorEditOp(endOffset, endOffset + 1, ''));
        command.operations.add(
          _CursorEditOp(startOffset, startOffset, charAfter),
        );
        command.fixedCursorState = Selection(
          lineNumber,
          startColumn + 1,
          selection.endLineNumber,
          endColumn + 1,
        );
      }
    }
    _executePerCursorEdits(
      commands,
      groupType: left
          ? 'editor.action.moveCarretLeftAction'
          : 'editor.action.moveCarretRightAction',
    );
  }

  /// `editor.action.transposeLetters` (`contrib/caretOperations/browser/
  /// transpose.ts`).
  ///
  /// For every empty selection: at the end of a line the two characters before
  /// the cursor are swapped; elsewhere the characters on either side of the
  /// cursor are swapped. A cursor at the very beginning of the file is left
  /// alone, as is a cursor at the end of a single-character first line. The
  /// cursor lands at the end of the replaced text.
  void _transposeLetters() {
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final TransposeLettersEdit? edit = transposeLettersEdit(
        _document,
        selection,
      );
      if (edit == null) continue;
      final _CursorEditCommand command = _CursorEditCommand(i);
      final int startOffset = _document.getOffsetAt(
        edit.start.lineNumber,
        edit.start.column,
      );
      final int endOffset = _document.getOffsetAt(
        edit.end.lineNumber,
        edit.end.column,
      );
      command.operations.add(
        _CursorEditOp(startOffset, endOffset, edit.replacement),
      );
      command.fixedCursorState = Selection.collapsed(edit.cursor);
      commands.add(command);
    }
    // Upstream only pushes undo stops when at least one command was produced.
    if (commands.isEmpty) return;
    _executePerCursorEdits(
      commands,
      groupType: 'editor.action.transposeLetters',
    );
  }

  /// `cursorWordPartLeft` / `cursorWordPartRight` and their `...Select`
  /// variants (`contrib/wordPartOperations`).
  ///
  /// Unlike the plain word moves these keep the existing anchor when
  /// extending and start from the active end of the selection. They only move
  /// cursors, so they are allowed on a read-only model.
  void _moveWordPart({required bool left, required bool extend}) {
    _document.pushStackElement();
    _editGroupType = null;
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final bool hasMulticursor = _cursors.length > 1;
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[];
    for (final Selection selection in before) {
      final Position inPosition = Position(
        selection.positionLineNumber,
        selection.positionColumn,
      );
      final Position outPosition = left
          ? moveWordPartLeft(
              wordSeparators,
              _document,
              inPosition,
              hasMulticursor: hasMulticursor,
            )
          : moveWordPartRight(wordSeparators, _document, inPosition);
      next.add(
        extend
            ? Selection(
                selection.selectionStartLineNumber,
                selection.selectionStartColumn,
                outPosition.lineNumber,
                outPosition.column,
              )
            : Selection.collapsed(outPosition),
      );
    }
    _setCursorStates(next);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  /// The `MoveWordCommand` family (`contrib/wordOperations`): word-start,
  /// word-end and accessibility stops for left and right moves.
  ///
  /// `inSelectionMode` keeps the original anchor and only moves the active
  /// end; plain moves collapse onto the stop. Like upstream every invocation
  /// closes the current undo group (`model.pushStackElement()`), and the
  /// commands stay available on read-only models (they only move cursors).
  void _moveWordNavigation({
    required bool left,
    required WordNavigationType navigation,
    required bool extend,
    bool useDefaultWordSeparators = false,
  }) {
    _document.pushStackElement();
    _editGroupType = null;
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
      useDefaultWordSeparators ? usualWordSeparators : _options.wordSeparators,
    );
    final bool hasMulticursor = _cursors.length > 1;
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[];
    for (final Selection selection in before) {
      final Position inPosition = Position(
        selection.positionLineNumber,
        selection.positionColumn,
      );
      final Position outPosition = left
          ? moveWordLeft(
              wordSeparators,
              _document,
              inPosition,
              navigation,
              hasMulticursor: hasMulticursor,
            )
          : moveWordRight(wordSeparators, _document, inPosition, navigation);
      next.add(
        extend
            ? Selection(
                selection.selectionStartLineNumber,
                selection.selectionStartColumn,
                outPosition.lineNumber,
                outPosition.column,
              )
            : Selection.collapsed(outPosition),
      );
    }
    _setCursorStates(next);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  /// `DeleteWordStartLeft` / `DeleteWordEndLeft` / `DeleteWordStartRight` /
  /// `DeleteWordEndRight` (`contrib/wordOperations`).
  ///
  /// Every cursor deletes the range `WordOperations.deleteWordLeft/Right`
  /// returns (the selection itself when non-empty) with no whitespace
  /// heuristic. Upstream substitutes an empty range at the start/end of the
  /// file when the operation returns null, which is a no-op edit here.
  void _deleteWordNavigation({
    required bool left,
    required WordNavigationType navigation,
  }) {
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final bool autoClosingPairDelete =
          selection.getRange().isEmptyRange() &&
          canDeleteAutoClosingPair(
            _document.getOffsetAt(
              selection.positionLineNumber,
              selection.positionColumn,
            ),
          );
      final DeleteWordContext ctx = DeleteWordContext(
        wordSeparators: wordSeparators,
        model: _document,
        selection: selection,
        whitespaceHeuristics: false,
        autoClosingPairDelete: autoClosingPairDelete,
      );
      final Range? range = left
          ? deleteWordLeft(ctx, navigation)
          : deleteWordRight(ctx, navigation);
      final int start;
      final int end;
      if (range != null) {
        start = _document.getOffsetAt(range.startLineNumber, range.startColumn);
        end = _document.getOffsetAt(range.endLineNumber, range.endColumn);
      } else {
        // Upstream `DeleteWordLeftCommand` returns `Range(1,1,1,1)` at the
        // beginning of the file and `DeleteWordRightCommand` the end-of-file
        // position: an empty replacement.
        final int lineCount = _document.getLineCount();
        final Position position = left
            ? const Position(1, 1)
            : Position(lineCount, _document.getLineMaxColumn(lineCount));
        start = _document.getOffsetAt(position.lineNumber, position.column);
        end = start;
      }
      final _CursorEditCommand command = _CursorEditCommand(i);
      command.operations.add(_CursorEditOp(start, end, ''));
      command.collapseAtPreEditOffset = start;
      commands.add(command);
    }
    _executePerCursorEdits(
      commands,
      groupType: _activeCommandId ?? 'deleteWord',
    );
  }

  /// `deleteInsideWord` (`contrib/wordOperations` `DeleteInsideWord`).
  void _deleteInsideWord({required bool onlyWord}) {
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Range range = deleteInsideWord(
        wordSeparators,
        _document,
        selections[i],
        onlyWord: onlyWord,
      );
      final int start = _document.getOffsetAt(
        range.startLineNumber,
        range.startColumn,
      );
      final int end = _document.getOffsetAt(
        range.endLineNumber,
        range.endColumn,
      );
      final _CursorEditCommand command = _CursorEditCommand(i);
      command.operations.add(_CursorEditOp(start, end, ''));
      command.collapseAtPreEditOffset = start;
      commands.add(command);
    }
    _executePerCursorEdits(commands, groupType: 'deleteInsideWord');
  }

  /// `deleteInsideWord`'s `{ onlyWord?: boolean }` argument.
  bool _deleteInsideWordOnlyWordArgument(Object? argument) {
    if (argument is bool) return argument;
    if (argument is Map) {
      final Object? onlyWord = argument['onlyWord'];
      return onlyWord == true;
    }
    return false;
  }

  /// `deleteWordPartLeft` / `deleteWordPartRight` (`contrib/
  /// wordPartOperations`).
  ///
  /// For each empty selection the delete range is the largest-end (left) or
  /// smallest-start (right) candidate among the whole-word delete and the
  /// part-boundary delete; non-empty selections are deleted outright. The
  /// action wraps the batch in undo stops, and each empty cursor keeps the
  /// auto-closing-pair delete behaviour of `deleteWordLeft/Right`.
  void _deleteWordPart({required bool left}) {
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
      _options.wordSeparators,
    );
    final List<_CursorEditCommand> commands = <_CursorEditCommand>[];
    final List<Selection> selections = _cursors.selections;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final bool autoClosingPairDelete =
          selection.getRange().isEmptyRange() &&
          canDeleteAutoClosingPair(
            _document.getOffsetAt(
              selection.positionLineNumber,
              selection.positionColumn,
            ),
          );
      final DeleteWordContext ctx = DeleteWordContext(
        wordSeparators: wordSeparators,
        model: _document,
        selection: selection,
        whitespaceHeuristics: true,
        autoClosingPairDelete: autoClosingPairDelete,
      );
      final Range range = left
          ? deleteWordPartLeft(ctx)
          : deleteWordPartRight(ctx);
      final int start = _document.getOffsetAt(
        range.startLineNumber,
        range.startColumn,
      );
      final int end = _document.getOffsetAt(
        range.endLineNumber,
        range.endColumn,
      );
      final _CursorEditCommand command = _CursorEditCommand(i);
      command.operations.add(_CursorEditOp(start, end, ''));
      command.collapseAtPreEditOffset = start;
      commands.add(command);
    }
    _executePerCursorEdits(
      commands,
      groupType: left ? 'deleteWordPartLeft' : 'deleteWordPartRight',
    );
  }

  /// `expandLineSelection` (`contrib/lineSelection/browser/lineSelection.ts`).
  ///
  /// Extends every cursor's selection down by one line, resetting its anchor
  /// to column 1 of the line where the selection started. Selection-only, so
  /// it works on a read-only model; `pushStackElement` closes the current
  /// undo group like upstream `model.pushStackElement()`.
  void _expandLineSelection() {
    _document.pushStackElement();
    _editGroupType = null;
    final List<Selection> before = _cursors.selections;
    final List<Selection> next = <Selection>[
      for (final Selection selection in before)
        line_selection.expandLineSelection(_document, selection),
    ];
    _setCursorStates(next);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _joinSelectedLines() {
    final int lineCount = _document.getLineCount();
    final List<Selection> selections = List<Selection>.of(_cursors.selections)
      ..sort(_compareSelectionStarts);
    if (selections.isEmpty) return;
    Selection primaryCursor = _cursors.primarySelection;
    final List<Selection> reducedSelections = <Selection>[];
    Selection lastSelection = selections.first;
    for (int i = 1; i < selections.length; i++) {
      final Selection current = selections[i];
      final bool lastEmpty =
          lastSelection.startLineNumber == lastSelection.endLineNumber &&
          lastSelection.startColumn == lastSelection.endColumn;
      if (lastEmpty) {
        if (lastSelection.endLineNumber == current.startLineNumber) {
          if (primaryCursor.equalsSelection(lastSelection)) {
            primaryCursor = current;
          }
          lastSelection = current;
        } else if (current.startLineNumber > lastSelection.endLineNumber + 1) {
          reducedSelections.add(lastSelection);
          lastSelection = current;
        } else {
          lastSelection = Selection(
            lastSelection.startLineNumber,
            lastSelection.startColumn,
            current.endLineNumber,
            current.endColumn,
          );
        }
      } else {
        if (current.startLineNumber > lastSelection.endLineNumber) {
          reducedSelections.add(lastSelection);
          lastSelection = current;
        } else {
          lastSelection = Selection(
            lastSelection.startLineNumber,
            lastSelection.startColumn,
            current.endLineNumber,
            current.endColumn,
          );
        }
      }
    }
    reducedSelections.add(lastSelection);

    final List<_EditPlan> plans = <_EditPlan>[];
    final List<Selection> otherResults = <Selection>[];
    Selection? primaryResult;
    int lineOffset = 0;
    for (final Selection selection in reducedSelections) {
      final int startLineNumber = selection.startLineNumber;
      final bool selectionEmpty =
          selection.startLineNumber == selection.endLineNumber &&
          selection.startColumn == selection.endColumn;
      int endLineNumber;
      int endColumn;
      final int selectionEndPositionOffset =
          _document.getLineLength(selection.endLineNumber) -
          selection.endColumn;
      if (selectionEmpty ||
          selection.startLineNumber == selection.endLineNumber) {
        final Position position = selection.getStartPosition();
        if (position.lineNumber < lineCount) {
          endLineNumber = startLineNumber + 1;
          endColumn = _document.getLineMaxColumn(endLineNumber);
        } else {
          endLineNumber = position.lineNumber;
          endColumn = _document.getLineMaxColumn(position.lineNumber);
        }
      } else {
        endLineNumber = selection.endLineNumber;
        endColumn = _document.getLineMaxColumn(endLineNumber);
      }

      String trimmedLinesContent = _document.getLineContent(startLineNumber);
      int columnDeltaOffset = 0;
      for (int i = startLineNumber + 1; i <= endLineNumber; i++) {
        final String lineText = _document.getLineContent(i);
        final int firstNonWhitespaceIdx = _document
            .getLineFirstNonWhitespaceColumn(i);
        if (firstNonWhitespaceIdx >= 1) {
          bool insertSpace = true;
          if (trimmedLinesContent.isEmpty) insertSpace = false;
          if (insertSpace &&
              (trimmedLinesContent.endsWith(' ') ||
                  trimmedLinesContent.endsWith('\t'))) {
            insertSpace = false;
            trimmedLinesContent = trimmedLinesContent.replaceAll(
              RegExp(r'[\s\uFEFF\xA0]+$'),
              ' ',
            );
          }
          final String lineTextWithoutIndent = lineText.substring(
            firstNonWhitespaceIdx - 1,
          );
          trimmedLinesContent +=
              (insertSpace ? ' ' : '') + lineTextWithoutIndent;
          columnDeltaOffset =
              lineTextWithoutIndent.length + (insertSpace ? 1 : 0);
        } else {
          columnDeltaOffset = 0;
        }
      }

      final bool deleteSelectionEmpty =
          startLineNumber == endLineNumber && endColumn == 1;
      late final Selection resultSelection;
      if (!deleteSelectionEmpty) {
        plans.add(
          _EditPlan(
            start: _document.getOffsetAt(startLineNumber, 1),
            end: _document.getOffsetAt(endLineNumber, endColumn),
            text: trimmedLinesContent,
            caretBase: _document.getOffsetAt(startLineNumber, 1),
          ),
        );
        if (selectionEmpty) {
          final int column = trimmedLinesContent.length - columnDeltaOffset + 1;
          resultSelection = Selection(
            startLineNumber - lineOffset,
            column,
            startLineNumber - lineOffset,
            column,
          );
        } else if (selection.startLineNumber == selection.endLineNumber) {
          resultSelection = Selection(
            selection.startLineNumber - lineOffset,
            selection.startColumn,
            selection.endLineNumber - lineOffset,
            selection.endColumn,
          );
        } else {
          resultSelection = Selection(
            selection.startLineNumber - lineOffset,
            selection.startColumn,
            selection.startLineNumber - lineOffset,
            trimmedLinesContent.length - selectionEndPositionOffset,
          );
        }
      } else {
        final int column = trimmedLinesContent.length - columnDeltaOffset + 1;
        resultSelection = Selection(
          startLineNumber - lineOffset,
          column,
          startLineNumber - lineOffset,
          column,
        );
      }

      final Range deleteRange = Range(
        startLineNumber,
        1,
        endLineNumber,
        endColumn,
      );
      if (_rangeIntersectsSelection(deleteRange, primaryCursor)) {
        primaryResult = resultSelection;
      } else {
        otherResults.add(resultSelection);
      }
      lineOffset += endLineNumber - startLineNumber;
    }
    if (plans.isEmpty) return;
    final List<_EditPlan> sortedPlans = List<_EditPlan>.of(plans)
      ..sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    final List<Selection> resulting = <Selection>[
      primaryResult ?? primaryCursor,
      ...otherResults,
    ];
    _applyUserEditPlans(
      sortedPlans,
      resultingSelections: resulting,
      groupType: 'editor.action.joinLines',
    );
  }

  void _sortSelectedLines({required bool ascending}) {
    final int lineCount = _document.getLineCount();
    final String eol = _document.getEOL();
    final List<Selection> original = _cursors.selections;
    List<Selection> selections = original;
    if (original.length == 1 &&
        original.first.startLineNumber == original.first.endLineNumber) {
      selections = <Selection>[
        Selection(1, 1, lineCount, _document.getLineMaxColumn(lineCount)),
      ];
    }

    // Upstream `SortLinesCommand` uses `safeIntl.Collator()`: `new
    // Intl.Collator(undefined, undefined)` — the host locale, `variant`
    // sensitivity, non-numeric, punctuation significant
    // (`sortLinesCommand.ts:16`, `base/common/date.ts:306-314`). See
    // `lib/src/monaco/language/collation.dart` for the supported repertoires.
    final MonacoCollator collator = MonacoCollator.forOptions(
      MonacoCollationOptions(
        locale: MonacoCollationOptions.localeFromTag(_sortLinesLocale),
      ),
    );

    // `AbstractSortLinesAction.run` checks `SortLinesCommand.canRun` for every
    // selection first: if any selection is not sortable, or its lines are
    // already in the requested order, the whole action is a no-op.
    final List<
      ({Selection selection, int startLine, int endLine, List<String> after})
    >
    data =
        <
          ({
            Selection selection,
            int startLine,
            int endLine,
            List<String> after,
          })
        >[];
    for (final Selection selection in selections) {
      int endLine = selection.endLineNumber;
      if (selection.endColumn == 1) endLine--;
      if (selection.startLineNumber >= endLine) return;
      final List<String> before = _lineContents(
        selection.startLineNumber,
        endLine,
      );
      final List<String> sorted = _stableSortLines(before, collator.compare);
      final List<String> after = ascending ? sorted : sorted.reversed.toList();
      bool differs = false;
      for (int i = 0; i < before.length; i++) {
        if (before[i] != after[i]) {
          differs = true;
          break;
        }
      }
      if (!differs) return;
      data.add((
        selection: selection,
        startLine: selection.startLineNumber,
        endLine: endLine,
        after: after,
      ));
    }

    // One replace operation per command, exactly like `SortLinesCommand`.
    final List<_EditPlan> plans = <_EditPlan>[];
    final List<LinesOperationOp> logicalOps = <LinesOperationOp>[];
    for (int i = 0; i < data.length; i++) {
      final ({
        Selection selection,
        int startLine,
        int endLine,
        List<String> after,
      })
      entry = data[i];
      final int start = _document.getOffsetAt(entry.startLine, 1);
      final int end = _document.getOffsetAt(
        entry.endLine,
        _document.getLineMaxColumn(entry.endLine),
      );
      plans.add(
        _EditPlan(
          start: start,
          end: end,
          text: entry.after.join(eol),
          caretBase: start,
        ),
      );
      logicalOps.add(LinesOperationOp(i, start, end));
    }
    final Set<int> losers = computeLoserCursors(logicalOps);
    // Upstream `CommandExecutor` ignores every command when cursor 0 loses.
    if (losers.contains(0)) return;

    final List<({_EditPlan plan, int index})> orderedEdits =
        <({_EditPlan plan, int index})>[
          for (int i = 0; i < plans.length; i++)
            if (!losers.contains(i)) (plan: plans[i], index: i),
        ];
    orderedEdits.sort((
      ({_EditPlan plan, int index}) a,
      ({_EditPlan plan, int index}) b,
    ) {
      final int byStart = a.plan.start.compareTo(b.plan.start);
      if (byStart != 0) return byStart;
      return a.index.compareTo(b.index);
    });
    final List<_EditPlan> sortedPlans = <_EditPlan>[
      for (final ({_EditPlan plan, int index}) entry in orderedEdits)
        entry.plan,
    ];

    // Track every surviving selection through the combined edits, using the
    // same stickiness as `CommandExecutor._getEditOperationsFromCommand`'s
    // `trackSelection`.
    final List<Selection> survivingSelections = <Selection>[];
    final List<TrackedRange> tracked = <TrackedRange>[];
    for (int i = 0; i < data.length; i++) {
      if (losers.contains(i)) continue;
      final Selection selection = data[i].selection;
      survivingSelections.add(selection);
      tracked.add(
        TrackedRange.forSelection(
          start: _document.getOffsetAt(
            selection.startLineNumber,
            selection.startColumn,
          ),
          end: _document.getOffsetAt(
            selection.endLineNumber,
            selection.endColumn,
          ),
          empty:
              selection.startLineNumber == selection.endLineNumber &&
              selection.startColumn == selection.endColumn,
          atLineMaxColumn:
              selection.startColumn ==
              _document.getLineMaxColumn(selection.startLineNumber),
        ),
      );
    }
    int delta = 0;
    for (final _EditPlan plan in sortedPlans) {
      final int editStart = plan.start + delta;
      final int editEnd = plan.end + delta;
      final int textLength = plan.text.length;
      for (final TrackedRange range in tracked) {
        range.acceptEdit(
          editStart: editStart,
          editEnd: editEnd,
          textLength: textLength,
        );
      }
      delta += textLength - (plan.end - plan.start);
    }
    final List<({int anchor, int extent})> offsets =
        <({int anchor, int extent})>[];
    for (int i = 0; i < tracked.length; i++) {
      final TrackedRange range = tracked[i];
      offsets.add(
        survivingSelections[i].isReversed()
            ? (anchor: range.end, extent: range.start)
            : (anchor: range.start, extent: range.end),
      );
    }

    _applyUserEditPlans(
      sortedPlans,
      resultingOffsets: offsets,
      groupType: ascending
          ? 'editor.action.sortLinesAscending'
          : 'editor.action.sortLinesDescending',
    );
  }

  /// Stable sort matching `Array.prototype.sort` in modern JS engines: equal
  /// comparator results keep their original relative order. This is observable
  /// for canonically equivalent lines (`"é"` vs `"e\u0301"`) where the
  /// collator returns 0.
  static List<String> _stableSortLines(
    List<String> lines,
    int Function(String, String) compare,
  ) {
    final List<({int index, String value})> indexed =
        <({int index, String value})>[
          for (int i = 0; i < lines.length; i++) (index: i, value: lines[i]),
        ];
    indexed.sort((
      ({int index, String value}) a,
      ({int index, String value}) b,
    ) {
      final int result = compare(a.value, b.value);
      if (result != 0) return result;
      return a.index.compareTo(b.index);
    });
    return <String>[
      for (final ({int index, String value}) entry in indexed) entry.value,
    ];
  }

  void _removeDuplicateLines() {
    final int lineCount = _document.getLineCount();
    if (lineCount == 1 && _document.getLineMaxColumn(1) == 1) return;
    final String eol = _document.getEOL();
    List<Selection> selections = _cursors.selections;
    bool updateSelection = true;
    if (selections.length == 1 &&
        selections.first.startLineNumber == selections.first.endLineNumber) {
      selections = <Selection>[
        Selection(1, 1, lineCount, _document.getLineMaxColumn(lineCount)),
      ];
      updateSelection = false;
    }
    final List<_EditPlan> plans = <_EditPlan>[];
    final List<Selection> endCursorState = <Selection>[];
    int linesDeleted = 0;
    for (final Selection selection in selections) {
      final List<String> uniqueLines = <String>[];
      final Set<String> uniqueLineSet = <String>{};
      for (
        int i = selection.startLineNumber;
        i <= selection.endLineNumber;
        i++
      ) {
        final String line = _document.getLineContent(i);
        if (uniqueLineSet.add(line)) uniqueLines.add(line);
      }
      final String lastLine = uniqueLines.last;
      final int adjustedStart = selection.startLineNumber - linesDeleted;
      endCursorState.add(
        Selection(
          adjustedStart,
          1,
          adjustedStart + uniqueLines.length - 1,
          lastLine.length + 1,
        ),
      );
      plans.add(
        _EditPlan(
          start: _document.getOffsetAt(selection.startLineNumber, 1),
          end: _document.getOffsetAt(
            selection.endLineNumber,
            _document.getLineMaxColumn(selection.endLineNumber),
          ),
          text: uniqueLines.join(eol),
          caretBase: _document.getOffsetAt(selection.startLineNumber, 1),
        ),
      );
      linesDeleted +=
          (selection.endLineNumber - selection.startLineNumber + 1) -
          uniqueLines.length;
    }
    final List<_EditPlan> sortedPlans = List<_EditPlan>.of(plans)
      ..sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    if (updateSelection) {
      _applyUserEditPlans(
        sortedPlans,
        resultingSelections: endCursorState,
        groupType: 'editor.action.removeDuplicateLines',
      );
    } else {
      final List<({int anchor, int extent})> offsets =
          _mapTrackedOffsetsThroughPlans(sortedPlans);
      _applyUserEditPlans(
        sortedPlans,
        resultingOffsets: offsets,
        groupType: 'editor.action.removeDuplicateLines',
      );
    }
  }

  void _reverseLines() {
    final int lineCount = _document.getLineCount();
    final String eol = _document.getEOL();
    final List<Selection> originalSelections = _cursors.selections;
    List<Selection> selections = originalSelections;
    if (selections.length == 1 &&
        selections.first.startLineNumber == selections.first.endLineNumber) {
      selections = <Selection>[
        Selection(1, 1, lineCount, _document.getLineMaxColumn(lineCount)),
      ];
    }
    final List<_EditPlan> plans = <_EditPlan>[];
    final List<Selection> resulting = <Selection>[];
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final Selection originalSelection = originalSelections[i];
      int endLineNumber = selection.endLineNumber;
      if (selection.startLineNumber < selection.endLineNumber &&
          selection.endColumn == 1) {
        endLineNumber--;
      }
      if (endLineNumber == lineCount &&
          _document.getLineContent(endLineNumber).isEmpty) {
        endLineNumber--;
      }
      if (endLineNumber < selection.startLineNumber) {
        resulting.add(originalSelection);
        continue;
      }
      final List<String> lines = <String>[
        for (
          int line = endLineNumber;
          line >= selection.startLineNumber;
          line--
        )
          _document.getLineContent(line),
      ];
      plans.add(
        _EditPlan(
          start: _document.getOffsetAt(selection.startLineNumber, 1),
          end: _document.getOffsetAt(
            endLineNumber,
            _document.getLineMaxColumn(endLineNumber),
          ),
          text: lines.join(eol),
          caretBase: _document.getOffsetAt(selection.startLineNumber, 1),
        ),
      );
      int updateLineNumber(int lineNumber) => lineNumber <= endLineNumber
          ? endLineNumber - lineNumber + selection.startLineNumber
          : lineNumber;
      final bool empty =
          originalSelection.startLineNumber ==
              originalSelection.endLineNumber &&
          originalSelection.startColumn == originalSelection.endColumn;
      if (empty) {
        final Position position = originalSelection.getPosition();
        resulting.add(
          Selection.collapsed(
            Position(updateLineNumber(position.lineNumber), position.column),
          ),
        );
      } else {
        resulting.add(
          Selection(
            updateLineNumber(originalSelection.selectionStartLineNumber),
            originalSelection.selectionStartColumn,
            updateLineNumber(originalSelection.positionLineNumber),
            originalSelection.positionColumn,
          ),
        );
      }
    }
    if (plans.isEmpty) return;
    final List<_EditPlan> sortedPlans = List<_EditPlan>.of(plans)
      ..sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    _applyUserEditPlans(
      sortedPlans,
      resultingSelections: resulting,
      groupType: 'editor.action.reverseLines',
    );
  }

  void _transformSelection(String Function(String) transform) {
    final String value = _document.getValue();
    final List<_EditPlan> plans = <_EditPlan>[];
    for (final Selection selection in _cursors.selections) {
      final ({int start, int end}) offsets = _selectionOffsets(selection);
      int start = offsets.start;
      int end = offsets.end;
      final bool wasEmpty = start == end;
      if (wasEmpty) {
        // 1:1: `editor.getConfiguredWordAtPosition(cursor)`
        // (`linesOperations.ts:1133`, `AbstractCaseAction.run`).
        final WordAtPosition? word = getConfiguredWordAtPosition(
          selection.getPosition(),
        );
        if (word == null) {
          plans.add(
            _EditPlan(
              start: offsets.start,
              end: offsets.start,
              text: '',
              caretBase: offsets.start,
            ),
          );
          continue;
        }
        start = _document.getOffsetAt(
          selection.startLineNumber,
          word.startColumn,
        );
        end = _document.getOffsetAt(selection.startLineNumber, word.endColumn);
      }
      final String selected = value.substring(start, end);
      final String transformed = transform(selected);
      if (transformed == selected) {
        plans.add(
          _EditPlan(
            start: offsets.start,
            end: offsets.start,
            text: '',
            caretBase: offsets.start,
            caretExtentBase: offsets.end,
          ),
        );
        continue;
      }
      if (wasEmpty) {
        final int relative = (offsets.start - start).clamp(
          0,
          transformed.length,
        );
        plans.add(
          _EditPlan(
            start: start,
            end: end,
            text: transformed,
            caretBase: start + relative,
          ),
        );
      } else {
        plans.add(
          _EditPlan(
            start: start,
            end: end,
            text: transformed,
            caretBase: start,
            caretExtentBase: start + transformed.length,
          ),
        );
      }
    }
    if (plans.isNotEmpty) _applyUserEditPlans(plans);
  }

  // Case transforms are 1:1 ports of `contrib/linesOperations`' regex based
  // implementations. Dart's ECMAScript regex engine supports the Unicode
  // property escapes (`\p{L}`, `\p{Ll}`, ...) that Upstream relies on.
  static final RegExp _titleBoundary = RegExp(
    r"(^|[^\p{L}\p{N}']|((^|\P{L})'))\p{L}",
    unicode: true,
    multiLine: true,
  );
  static final RegExp _snakeCaseBoundary = RegExp(
    r'(\p{Ll})(\p{Lu})',
    unicode: true,
  );
  static final RegExp _snakeSingleLetters = RegExp(
    r'(\p{Lu}|\p{N})(\p{Lu})(\p{Ll})',
    unicode: true,
  );
  static final RegExp _kebabSingleLetters = RegExp(
    r'(\p{Lu}|\p{N})(\p{Lu}\p{Ll})',
    unicode: true,
  );
  static final RegExp _kebabUnderscoreBoundary = RegExp(r'(\S)(_)(\S)');
  static final RegExp _camelSingleLineWordBoundary = RegExp(r'[_\s-]+');
  static final RegExp _camelMultiLineWordBoundary = RegExp(r'[_-]+');
  static final RegExp _camelValidWordStart = RegExp(
    r'^(\p{Lu}[^\p{Lu}])',
    unicode: true,
  );
  static final RegExp _pascalWordBoundary = RegExp(r'[_ \t-]');
  static final RegExp _pascalWordBoundaryToMaintain = RegExp(r'(?<=\.)');
  static final RegExp _pascalUpperCaseWordMatcher = RegExp(
    r'^\p{Lu}+$',
    unicode: true,
    multiLine: true,
  );

  /// `transformToTitlecase`: lower-case everything, then upper-case every
  /// letter at the upstream `TitleCaseAction.titleBoundary`.
  static String _titleCase(String input) {
    return input.toLowerCase().replaceAllMapped(
      _titleBoundary,
      (Match match) => match[0]!.toUpperCase(),
    );
  }

  /// `transformToSnakecase`: camel boundaries (`aB` -> `a_B`), acronym
  /// boundaries (`ABc` -> `A_Bc`, `1Ab` -> `1_Ab`), then lower-case.
  static String _snakeCase(String input) {
    return input
        .replaceAllMapped(
          _snakeCaseBoundary,
          (Match match) => '${match[1]}_${match[2]}',
        )
        .replaceAllMapped(
          _snakeSingleLetters,
          (Match match) => '${match[1]}_${match[2]}${match[3]}',
        )
        .toLowerCase();
  }

  /// `transformToKebabcase`: underscore boundaries first, then camel and
  /// acronym boundaries, then lower-case.
  static String _kebabCase(String input) {
    return input
        .replaceAllMapped(
          _kebabUnderscoreBoundary,
          (Match match) => '${match[1]}-${match[3]}',
        )
        .replaceAllMapped(
          _snakeCaseBoundary,
          (Match match) => '${match[1]}-${match[2]}',
        )
        .replaceAllMapped(
          _kebabSingleLetters,
          (Match match) => '${match[1]}-${match[2]}',
        )
        .toLowerCase();
  }

  /// `transformToCamelcase`: split on `[_\s-]+` (or `[_-]+` when the text
  /// contains a line break), lower-case the first word's leading capital, and
  /// upper-case the first character of every following word.
  static String _camelCase(String input) {
    final RegExp wordBoundary = RegExp(r'\r\n|\r|\n').hasMatch(input)
        ? _camelMultiLineWordBoundary
        : _camelSingleLineWordBoundary;
    final List<String> words = input.split(wordBoundary);
    final String firstWord = words
        .removeAt(0)
        .replaceAllMapped(
          _camelValidWordStart,
          (Match match) => match[0]!.toLowerCase(),
        );
    return firstWord +
        words
            .map(
              (String word) => word.isEmpty
                  ? word
                  : word[0].toUpperCase() + word.substring(1),
            )
            .join();
  }

  /// `transformToPascalcase`: split on `[_ \t-]` while keeping dot boundaries,
  /// upper-case each word's first character and lower-case the tail of
  /// all-caps words (longer than one character).
  static String _pascalCase(String input) {
    final List<String> chunks = input.split(_pascalWordBoundaryToMaintain);
    final List<String> words = <String>[
      for (final String chunk in chunks) ...chunk.split(_pascalWordBoundary),
    ];
    return words.map((String word) {
      if (word.isEmpty) return word;
      final String normalizedWord = word[0].toUpperCase() + word.substring(1);
      final bool isAllCaps =
          normalizedWord.length > 1 &&
          _pascalUpperCaseWordMatcher.hasMatch(normalizedWord);
      if (isAllCaps) {
        return normalizedWord[0] + normalizedWord.substring(1).toLowerCase();
      }
      return normalizedWord;
    }).join();
  }

  ({int startLine, int endLine}) _primaryLineRange() {
    final Selection selection = _cursors.primarySelection;
    int startLine = selection.startLineNumber;
    int endLine = selection.endLineNumber;
    if (endLine > startLine && selection.endColumn == 1) endLine--;
    return (startLine: startLine, endLine: endLine);
  }

  List<String> _lineContents(int startLine, int endLine) => <String>[
    for (int line = startLine; line <= endLine; line++)
      _document.getLineContent(line),
  ];

  void _deleteSelectedLines() {
    final int lineCount = _document.getLineCount();
    if (lineCount == 1 && _document.getLineMaxColumn(1) == 1) return;
    final List<({int startLine, int endLine, int positionColumn})> operations =
        <({int startLine, int endLine, int positionColumn})>[];
    for (final Selection selection in _cursors.selections) {
      int endLine = selection.endLineNumber;
      if (selection.startLineNumber < endLine && selection.endColumn == 1) {
        endLine--;
      }
      operations.add((
        startLine: selection.startLineNumber,
        endLine: endLine,
        positionColumn: selection.getPosition().column,
      ));
    }
    operations.sort(
      (
        ({int startLine, int endLine, int positionColumn}) a,
        ({int startLine, int endLine, int positionColumn}) b,
      ) => a.startLine == b.startLine
          ? a.endLine.compareTo(b.endLine)
          : a.startLine.compareTo(b.startLine),
    );
    final List<({int startLine, int endLine, int positionColumn})> merged =
        <({int startLine, int endLine, int positionColumn})>[];
    for (final ({int startLine, int endLine, int positionColumn}) op
        in operations) {
      if (merged.isNotEmpty && merged.last.endLine + 1 >= op.startLine) {
        if (op.endLine > merged.last.endLine) {
          merged[merged.length - 1] = (
            startLine: merged.last.startLine,
            endLine: op.endLine,
            positionColumn: merged.last.positionColumn,
          );
        }
      } else {
        merged.add(op);
      }
    }

    if (merged.length == 1) {
      final ({int startLine, int endLine, int positionColumn}) op =
          merged.first;
      final bool deletesToEnd = op.endLine == lineCount;
      int startOffset;
      int endOffset;
      int caretBase;
      if (deletesToEnd && op.startLine == 1) {
        startOffset = 0;
        endOffset = _document.getValue().length;
        caretBase = 0;
      } else if (deletesToEnd) {
        // Removing the last line(s) also removes the line break before them.
        startOffset = _document.getOffsetAt(
          op.startLine - 1,
          _document.getLineMaxColumn(op.startLine - 1),
        );
        endOffset = _document.getValue().length;
        final int targetMax = _document.getLineMaxColumn(op.startLine - 1);
        caretBase = _document.getOffsetAt(
          op.startLine - 1,
          op.positionColumn.clamp(1, targetMax),
        );
      } else {
        startOffset = _document.getOffsetAt(op.startLine, 1);
        endOffset = _document.getOffsetAt(op.endLine + 1, 1);
        final int targetMax = _document.getLineMaxColumn(op.endLine + 1);
        caretBase = startOffset + op.positionColumn.clamp(1, targetMax) - 1;
      }
      _applyUserEditPlans(<_EditPlan>[
        _EditPlan(
          start: startOffset,
          end: endOffset,
          text: '',
          caretBase: caretBase,
        ),
      ]);
      return;
    }

    final List<_EditPlan> plans = <_EditPlan>[];
    for (final ({int startLine, int endLine, int positionColumn}) op
        in merged) {
      int startOffset = _document.getOffsetAt(op.startLine, 1);
      final int endOffset = op.endLine < lineCount
          ? _document.getOffsetAt(op.endLine + 1, 1)
          : _document.getValue().length;
      if (op.endLine == lineCount && op.startLine > 1) {
        startOffset = _document.getOffsetAt(
          op.startLine - 1,
          _document.getLineMaxColumn(op.startLine - 1),
        );
      }
      plans.add(
        _EditPlan(
          start: startOffset,
          end: endOffset,
          text: '',
          caretBase: startOffset,
        ),
      );
    }
    _applyUserEditPlans(plans);
  }

  void _copySelectedLines({required bool up}) {
    final String eol = _document.getEOL();
    final List<Selection> selections = _cursors.selections;
    final List<({int index, Selection selection})> sorted =
        <({int index, Selection selection})>[
          for (int i = 0; i < selections.length; i++)
            (index: i, selection: selections[i]),
        ]..sort(
          (
            ({int index, Selection selection}) a,
            ({int index, Selection selection}) b,
          ) => _compareSelectionStarts(a.selection, b.selection),
        );
    // `AbstractCopyLinesAction`: remove selections that would copy the same
    // line. The first selection (or the lower index) wins; `prev` is only
    // replaced when the current selection wins, matching upstream.
    final List<bool> ignore = List<bool>.filled(selections.length, false);
    if (sorted.length > 1) {
      var prev = sorted.first;
      for (int i = 1; i < sorted.length; i++) {
        final ({int index, Selection selection}) curr = sorted[i];
        if (prev.selection.endLineNumber == curr.selection.startLineNumber) {
          if (prev.index < curr.index) {
            ignore[curr.index] = true;
          } else {
            ignore[prev.index] = true;
            prev = curr;
          }
        }
      }
    }

    final List<
      ({
        int index,
        int insertOffset,
        int sourceLineCount,
        bool sourceEmpty,
        String text,
      })
    >
    inserts =
        <
          ({
            int index,
            int insertOffset,
            int sourceLineCount,
            bool sourceEmpty,
            String text,
          })
        >[];
    for (final ({int index, Selection selection}) entry in sorted) {
      if (ignore[entry.index]) continue;
      final Selection selection = entry.selection;
      int endLine = selection.endLineNumber;
      if (selection.startLineNumber < endLine && selection.endColumn == 1) {
        endLine--;
      }
      final List<String> sourceLines = _lineContents(
        selection.startLineNumber,
        endLine,
      );
      final String sourceText = sourceLines.join(eol);
      final int insertAt = up
          ? _document.getOffsetAt(endLine, _document.getLineMaxColumn(endLine))
          : _document.getOffsetAt(selection.startLineNumber, 1);
      inserts.add((
        index: entry.index,
        insertOffset: insertAt,
        sourceLineCount: sourceLines.length,
        sourceEmpty: sourceText.isEmpty,
        text: up ? '$eol$sourceText' : '$sourceText$eol',
      ));
    }
    if (inserts.isEmpty) return;
    inserts.sort(
      (
        ({
          int index,
          int insertOffset,
          int sourceLineCount,
          bool sourceEmpty,
          String text,
        })
        a,
        ({
          int index,
          int insertOffset,
          int sourceLineCount,
          bool sourceEmpty,
          String text,
        })
        b,
      ) => a.insertOffset.compareTo(b.insertOffset),
    );

    // Line delta for a line of the original document after all copy edits.
    int shiftForLine(int lineNumber) {
      final int lineStart = _document.getOffsetAt(lineNumber, 1);
      int delta = 0;
      for (final ins in inserts) {
        if (up) {
          if (ins.insertOffset < lineStart) delta += ins.sourceLineCount;
        } else {
          if (ins.insertOffset <= lineStart) delta += ins.sourceLineCount;
        }
      }
      return delta;
    }

    final List<Selection> resulting = <Selection>[];
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final int startLine = selection.startLineNumber;
      final int endLine = selection.endLineNumber;
      final bool reversed = selection.isReversed();
      final bool adjusted = startLine < endLine && selection.endColumn == 1;
      final bool ownEmpty = inserts.any(
        (ins) => ins.index == i && ins.sourceEmpty,
      );
      if (adjusted) {
        final int baseEndLine = endLine - 1;
        final int mappedStartLine = startLine + shiftForLine(startLine);
        final int mappedBaseEndLine = baseEndLine + shiftForLine(baseEndLine);
        if (up) {
          // CopyLinesCommand sets `_endLineNumberDelta = 1`, so the tracked
          // end is expanded one line down to column 1.
          final int expandedEndLine = mappedBaseEndLine + 1;
          if (reversed) {
            resulting.add(
              Selection(
                expandedEndLine,
                1,
                mappedStartLine,
                selection.selectionStartColumn,
              ),
            );
          } else {
            resulting.add(
              Selection(
                mappedStartLine,
                selection.selectionStartColumn,
                expandedEndLine,
                1,
              ),
            );
          }
        } else {
          final int endColumn = ownEmpty
              ? 1
              : _document.getLineMaxColumn(baseEndLine);
          if (reversed) {
            resulting.add(
              Selection(
                mappedBaseEndLine,
                endColumn,
                mappedStartLine,
                ownEmpty ? 1 : selection.selectionStartColumn,
              ),
            );
          } else {
            resulting.add(
              Selection(
                mappedStartLine,
                ownEmpty ? 1 : selection.selectionStartColumn,
                mappedBaseEndLine,
                endColumn,
              ),
            );
          }
        }
      } else {
        final int mappedAnchorLine =
            selection.selectionStartLineNumber +
            shiftForLine(selection.selectionStartLineNumber);
        final int mappedActiveLine =
            selection.positionLineNumber +
            shiftForLine(selection.positionLineNumber);
        final int anchorColumn = (!up && ownEmpty)
            ? 1
            : selection.selectionStartColumn;
        final int activeColumn = (!up && ownEmpty)
            ? 1
            : selection.positionColumn;
        resulting.add(
          Selection(
            mappedAnchorLine,
            anchorColumn,
            mappedActiveLine,
            activeColumn,
          ),
        );
      }
    }

    final List<_EditPlan> plans = <_EditPlan>[
      for (final ins in inserts)
        _EditPlan(
          start: ins.insertOffset,
          end: ins.insertOffset,
          text: ins.text,
          caretBase: ins.insertOffset,
        ),
    ];
    _applyUserEditPlans(
      plans,
      resultingSelections: resulting,
      groupType: up
          ? 'editor.action.copyLinesUpAction'
          : 'editor.action.copyLinesDownAction',
    );
  }

  void _moveSelectedLines({required bool up}) {
    final int lineCount = _document.getLineCount();
    final String eol = _document.getEOL();
    final List<Selection> selections = _cursors.selections;
    final MoveLinesIndentSupport indentSupport = MoveLinesIndentSupport(
      configuration: languageConfiguration,
      autoIndent: cursorConfiguration.autoIndent,
      tabSize: tabSize,
      insertSpaces: insertSpaces,
      lineCount: lineCount,
      lineContent: _document.getLineContent,
      // Upstream `MoveLinesCommand` wraps the model so `getEnterAction`
      // tokenizes (`moveLinesCommand.ts:49-50`); the port passes the same
      // provider the paste path uses.
      lineTokens: _reindentLineTokensProvider(),
    );

    int lineStart(int lineNumber) => _document.getOffsetAt(lineNumber, 1);
    int lineEnd(int lineNumber) =>
        lineStart(lineNumber) + _document.getLineContent(lineNumber).length;

    final List<_MoveLinesCursorPlan> cursorPlans = <_MoveLinesCursorPlan>[];
    final List<LinesOperationOp> logicalOps = <LinesOperationOp>[];
    bool hasAnyOperation = false;

    for (int major = 0; major < selections.length; major++) {
      final Selection original = selections[major];
      final _MoveLinesCursorPlan plan = _MoveLinesCursorPlan(
        originalSelection: original,
      );
      cursorPlans.add(plan);

      // `MoveLinesCommand.getEditOperations`: moving past a document edge
      // tracks the selection and produces no edits.
      if ((up && original.startLineNumber == 1) ||
          (!up && original.endLineNumber == lineCount)) {
        plan.skipped = true;
        plan.reversed = original.isReversed();
        plan.empty =
            original.startLineNumber == original.endLineNumber &&
            original.startColumn == original.endColumn;
        plan.atLineMaxColumn =
            original.startColumn ==
            _document.getLineMaxColumn(original.startLineNumber);
        plan.trackedStartOffset = _document.getOffsetAt(
          original.startLineNumber,
          original.startColumn,
        );
        plan.trackedEndOffset = _document.getOffsetAt(
          original.endLineNumber,
          original.endColumn,
        );
        continue;
      }

      // Normalize an "invisible" multi-line selection that ends at column 1.
      Selection s = original;
      if (s.startLineNumber < s.endLineNumber && s.endColumn == 1) {
        plan.moveEndPositionDown = true;
        s = _setSelectionEndPosition(
          s,
          s.endLineNumber - 1,
          _document.getLineMaxColumn(s.endLineNumber - 1),
        );
      }

      // Upstream empty-line special case: move the neighbouring line's content
      // onto the empty line instead of swapping lines, and skip auto-indent.
      if (s.startLineNumber == s.endLineNumber &&
          _document.getLineMaxColumn(s.startLineNumber) == 1) {
        final int lineNumber = s.startLineNumber;
        final int otherLineNumber = up ? lineNumber - 1 : lineNumber + 1;
        final String otherLineText = _document.getLineContent(otherLineNumber);
        if (otherLineText.isEmpty) {
          // Both lines are empty: upstream adds a no-op edit at (1, 1) and
          // tracks the selection at the other line. Keep the no-op edit so the
          // cursor-state computer still runs and the selection moves.
          plan.edits.add(
            const _EditPlan(start: 0, end: 0, text: '', caretBase: 0),
          );
          logicalOps.add(LinesOperationOp(major, 0, 0));
          hasAnyOperation = true;
        } else {
          final int insertOffset = lineStart(lineNumber);
          final int deleteStart = lineStart(otherLineNumber);
          final int deleteEnd = deleteStart + otherLineText.length;
          plan.edits.add(
            _EditPlan(
              start: insertOffset,
              end: insertOffset,
              text: otherLineText,
              caretBase: insertOffset,
            ),
          );
          plan.edits.add(
            _EditPlan(
              start: deleteStart,
              end: deleteEnd,
              text: '',
              caretBase: deleteStart,
            ),
          );
          logicalOps.add(LinesOperationOp(major, insertOffset, insertOffset));
          logicalOps.add(LinesOperationOp(major, deleteStart, deleteEnd));
          hasAnyOperation = true;
        }
        s = Selection(otherLineNumber, 1, otherLineNumber, 1);
        plan.reversed = s.isReversed();
        plan.empty =
            s.startLineNumber == s.endLineNumber &&
            s.startColumn == s.endColumn;
        plan.atLineMaxColumn =
            s.startColumn == _document.getLineMaxColumn(s.startLineNumber);
        plan.trackedStartOffset = _document.getOffsetAt(
          s.startLineNumber,
          s.startColumn,
        );
        plan.trackedEndOffset = _document.getOffsetAt(
          s.endLineNumber,
          s.endColumn,
        );
        plan.normalizedStartLine = s.startLineNumber;
        plan.normalizedEndLine = s.endLineNumber;
        plan.normalizedEndColumn = s.endColumn;
        continue;
      }

      // Normal move: mirror the upstream edit operations (delete moving line,
      // insert it on the other side, then re-indent the moved block).
      String insertingText;
      if (up) {
        final int movingLine = s.startLineNumber - 1;
        final String movingLineText = _document.getLineContent(movingLine);
        int blockOffset = 0;
        if (indentSupport.enabled) {
          blockOffset = indentSupport.moveUpBlockOffset(
            startLine: s.startLineNumber,
            endLine: s.endLineNumber,
          );
        }
        final ({List<String> lines, bool shrink}) adjusted = indentSupport
            .adjustBlock(
              startLine: s.startLineNumber,
              endLine: s.endLineNumber,
              endColumn: s.endColumn,
              offset: blockOffset,
            );
        plan.shrink = adjusted.shrink;

        // Delete the line above the selection.
        final int deleteStart = lineStart(movingLine);
        final int deleteEnd = lineStart(movingLine + 1);
        plan.edits.add(
          _EditPlan(
            start: deleteStart,
            end: deleteEnd,
            text: '',
            caretBase: deleteStart,
          ),
        );
        logicalOps.add(LinesOperationOp(major, deleteStart, deleteEnd));
        // Insert it after the block.
        final int insertOffset = lineEnd(s.endLineNumber);
        insertingText = eol + movingLineText;
        plan.edits.add(
          _EditPlan(
            start: insertOffset,
            end: insertOffset,
            text: insertingText,
            caretBase: insertOffset,
          ),
        );
        logicalOps.add(LinesOperationOp(major, insertOffset, insertOffset));
        _addMoveBlockIndentEdits(
          plan,
          logicalOps,
          major,
          s.startLineNumber,
          adjusted.lines,
        );
      } else {
        final int movingLine = s.endLineNumber + 1;
        final String movingLineText = _document.getLineContent(movingLine);
        insertingText = movingLineText;
        int blockOffset = 0;
        if (indentSupport.enabled) {
          final ({String insertingText, int blockOffset}) adjustedMoving =
              indentSupport.moveDown(
                startLine: s.startLineNumber,
                endLine: s.endLineNumber,
                movingLineText: movingLineText,
              );
          insertingText = adjustedMoving.insertingText;
          blockOffset = adjustedMoving.blockOffset;
        }
        final ({List<String> lines, bool shrink}) adjusted = indentSupport
            .adjustBlock(
              startLine: s.startLineNumber,
              endLine: s.endLineNumber,
              endColumn: s.endColumn,
              offset: blockOffset,
            );
        plan.shrink = adjusted.shrink;

        // Delete the newline between the block and the moving line plus the
        // moving line's content.
        final int deleteStart = lineEnd(movingLine - 1);
        final int deleteEnd = lineEnd(movingLine);
        plan.edits.add(
          _EditPlan(
            start: deleteStart,
            end: deleteEnd,
            text: '',
            caretBase: deleteStart,
          ),
        );
        logicalOps.add(LinesOperationOp(major, deleteStart, deleteEnd));
        // Insert the (possibly re-indented) moving line before the block.
        final int insertOffset = lineStart(s.startLineNumber);
        plan.edits.add(
          _EditPlan(
            start: insertOffset,
            end: insertOffset,
            text: '$insertingText$eol',
            caretBase: insertOffset,
          ),
        );
        logicalOps.add(LinesOperationOp(major, insertOffset, insertOffset));
        _addMoveBlockIndentEdits(
          plan,
          logicalOps,
          major,
          s.startLineNumber,
          adjusted.lines,
        );
      }
      hasAnyOperation = true;
      plan.reversed = s.isReversed();
      plan.empty =
          s.startLineNumber == s.endLineNumber && s.startColumn == s.endColumn;
      plan.atLineMaxColumn =
          s.startColumn == _document.getLineMaxColumn(s.startLineNumber);
      plan.trackedStartOffset = _document.getOffsetAt(
        s.startLineNumber,
        s.startColumn,
      );
      plan.trackedEndOffset = _document.getOffsetAt(
        s.endLineNumber,
        s.endColumn,
      );
      plan.normalizedStartLine = s.startLineNumber;
      plan.normalizedEndLine = s.endLineNumber;
      plan.normalizedEndColumn = s.endColumn;
    }

    if (!hasAnyOperation) return;
    // `CommandExecutor._getLoserCursorMap`: overlapping cursor edits drop the
    // higher-index cursor; if cursor 0 itself loses, upstream ignores all
    // commands.
    final Set<int> losers = computeLoserCursors(logicalOps);
    if (losers.contains(0)) return;

    final List<({_EditPlan plan, int sequence})> orderedEdits =
        <({_EditPlan plan, int sequence})>[];
    int sequence = 0;
    for (int major = 0; major < cursorPlans.length; major++) {
      if (losers.contains(major)) continue;
      for (final _EditPlan edit in cursorPlans[major].edits) {
        orderedEdits.add((plan: edit, sequence: sequence++));
      }
    }
    orderedEdits.sort((
      ({_EditPlan plan, int sequence}) a,
      ({_EditPlan plan, int sequence}) b,
    ) {
      final int byStart = a.plan.start.compareTo(b.plan.start);
      if (byStart != 0) return byStart;
      return a.sequence.compareTo(b.sequence);
    });
    final List<_EditPlan> plans = <_EditPlan>[
      for (final ({_EditPlan plan, int sequence}) entry in orderedEdits)
        entry.plan,
    ];

    // Track every surviving cursor that produced edit operations through the
    // combined edits, like upstream `trackSelection`. Cursors with no
    // operations (moving past a document edge) are NOT tracked: upstream
    // `CommandExecutor` returns `selectionsBefore[i]` for a command with no
    // inverse edits, so an edge cursor keeps its original selection even when
    // other cursors edit the document.
    final List<_MoveLinesCursorPlan> surviving = <_MoveLinesCursorPlan>[];
    final List<TrackedRange?> tracked = <TrackedRange?>[];
    for (int major = 0; major < cursorPlans.length; major++) {
      if (losers.contains(major)) continue;
      final _MoveLinesCursorPlan plan = cursorPlans[major];
      surviving.add(plan);
      tracked.add(
        plan.skipped
            ? null
            : TrackedRange.forSelection(
                start: plan.trackedStartOffset,
                end: plan.trackedEndOffset,
                empty: plan.empty,
                atLineMaxColumn: plan.atLineMaxColumn,
              ),
      );
    }
    int delta = 0;
    for (final _EditPlan edit in plans) {
      final int editStart = edit.start + delta;
      final int editEnd = edit.end + delta;
      final int textLength = edit.text.length;
      for (final TrackedRange? range in tracked) {
        range?.acceptEdit(
          editStart: editStart,
          editEnd: editEnd,
          textLength: textLength,
        );
      }
      delta += textLength - (edit.end - edit.start);
    }
    final List<({int anchor, int extent})> resultingOffsets =
        <({int anchor, int extent})>[];
    for (int i = 0; i < surviving.length; i++) {
      final TrackedRange? range = tracked[i];
      if (range == null) {
        resultingOffsets.add((anchor: 0, extent: 0));
        continue;
      }
      resultingOffsets.add(
        surviving[i].reversed
            ? (anchor: range.end, extent: range.start)
            : (anchor: range.start, extent: range.end),
      );
    }

    _applyUserEditPlans(
      plans,
      resultingOffsets: resultingOffsets,
      adjustSelections: (List<Selection> mapped) {
        final List<Selection> adjusted = <Selection>[];
        for (int i = 0; i < mapped.length; i++) {
          Selection selection = mapped[i];
          final _MoveLinesCursorPlan plan = surviving[i];
          if (plan.skipped) {
            adjusted.add(plan.originalSelection);
            continue;
          }
          if (plan.moveEndPositionDown) {
            selection = _setSelectionEndPosition(
              selection,
              selection.endLineNumber + 1,
              1,
            );
          }
          if (plan.shrink &&
              selection.startLineNumber < selection.endLineNumber) {
            selection = _setSelectionEndPosition(
              selection,
              selection.endLineNumber,
              2,
            );
          }
          adjusted.add(selection);
        }
        return adjusted;
      },
      groupType: up
          ? 'editor.action.moveLinesUpAction'
          : 'editor.action.moveLinesDownAction',
    );
  }

  /// Applies the auto-indent edits of [MoveLinesCommand.getIndentEditsOfMovingBlock]
  /// for the lines of a moved block. [adjustedLines] are the block's new line
  /// contents, in order, already shifted by the indentation delta.
  void _addMoveBlockIndentEdits(
    _MoveLinesCursorPlan plan,
    List<LinesOperationOp> logicalOps,
    int major,
    int startLine,
    List<String> adjustedLines,
  ) {
    for (int i = 0; i < adjustedLines.length; i++) {
      final int lineNumber = startLine + i;
      final String originalContent = _document.getLineContent(lineNumber);
      final String originalIndent = _leadingWhitespace(originalContent);
      final String adjustedLine = adjustedLines[i];
      final String suffix = originalContent.substring(originalIndent.length);
      final String newIndent = adjustedLine.substring(
        0,
        adjustedLine.length - suffix.length,
      );
      if (newIndent == originalIndent) continue;
      final int start = _document.getOffsetAt(lineNumber, 1);
      final int end = start + originalIndent.length;
      plan.edits.add(
        _EditPlan(start: start, end: end, text: newIndent, caretBase: start),
      );
      logicalOps.add(LinesOperationOp(major, start, end));
    }
  }

  /// Upstream `Selection.setEndPosition`: keeps the selection direction while
  /// replacing its normalised end position. Note that upstream anchors the
  /// reversed result at the *normalised* start (`this.startLineNumber`), not at
  /// the original anchor; for an RTL selection the normalised start is the
  /// active end (`positionLineNumber`).
  static Selection _setSelectionEndPosition(
    Selection selection,
    int endLineNumber,
    int endColumn,
  ) {
    if (!selection.isReversed()) {
      return Selection(
        selection.startLineNumber,
        selection.startColumn,
        endLineNumber,
        endColumn,
      );
    }
    return Selection(
      endLineNumber,
      endColumn,
      selection.startLineNumber,
      selection.startColumn,
    );
  }
  // ---------------------------------------------------------------------------
  // contrib/comment (`editor.action.commentLine`, `addCommentLine`,
  // `removeCommentLine`, `blockComment`)
  //
  // Upstream sources:
  //  * contrib/comment/browser/comment.ts
  //  * contrib/comment/browser/lineCommentCommand.ts
  //  * contrib/comment/browser/blockCommentCommand.ts
  //  * contrib/comment/test/browser/{line,block}CommentCommand.test.ts
  // ---------------------------------------------------------------------------

  /// `EditorOption.comments` (`{insertSpace, ignoreEmptyLines}`). Both default
  /// to `true`; `MonacoEditorOptions.extraOptions['comments']` overrides them.
  ({bool insertSpace, bool ignoreEmptyLines}) _commentOptions() {
    bool insertSpace = true;
    bool ignoreEmptyLines = true;
    final Object? raw = _options.optionValue('comments');
    if (raw is Map) {
      final Object? i = raw['insertSpace'];
      if (i is bool) insertSpace = i;
      final Object? e = raw['ignoreEmptyLines'];
      if (e is bool) ignoreEmptyLines = e;
    }
    return (insertSpace: insertSpace, ignoreEmptyLines: ignoreEmptyLines);
  }

  CommentRule? _commentRule() =>
      languageConfiguration?.comments;

  /// 1:1 `BlockCommentCommand._haystackHasNeedleAtOffset`: case-insensitive
  /// ASCII comparison used by the line-comment analysis.
  static bool _haystackHasNeedleAtOffset(
    String haystack,
    String needle,
    int offset,
  ) {
    if (offset < 0) return false;
    if (offset + needle.length > haystack.length) return false;
    for (int i = 0; i < needle.length; i++) {
      final int codeA = haystack.codeUnitAt(offset + i);
      final int codeB = needle.codeUnitAt(i);
      if (codeA == codeB) continue;
      if (codeA >= 0x41 && codeA <= 0x5A && codeA + 32 == codeB) continue;
      if (codeB >= 0x41 && codeB <= 0x5A && codeB + 32 == codeA) continue;
      return false;
    }
    return true;
  }

  static int _firstNonWhitespaceIndex(String content) {
    for (int i = 0; i < content.length; i++) {
      final int c = content.codeUnitAt(i);
      if (c != 0x20 && c != 0x09) return i;
    }
    return -1;
  }

  /// `model.getLineFirstNonWhitespaceColumn` (1-based, 0 for whitespace-only).
  int _lineFirstNonWhitespaceColumn(int lineNumber) {
    final int index = _firstNonWhitespaceIndex(
      _document.getLineContent(lineNumber),
    );
    return index == -1 ? 0 : index + 1;
  }

  /// JS `String.prototype.substring` (clamps and swaps reversed bounds).
  static String _jsSubstring(String value, int start, int end) {
    int a = start < 0 ? 0 : (start > value.length ? value.length : start);
    int b = end < 0 ? 0 : (end > value.length ? value.length : end);
    if (a > b) {
      final int t = a;
      a = b;
      b = t;
    }
    return value.substring(a, b);
  }

  /// JS `String.prototype.lastIndexOf(pattern, position)`.
  static int _jsLastIndexOf(String value, String pattern, int position) {
    int from = position < 0 ? 0 : position;
    if (from > value.length) from = value.length;
    if (pattern.isEmpty) return from;
    return value.lastIndexOf(pattern, from);
  }

  /// JS `String.prototype.indexOf(pattern, position)`.
  static int _jsIndexOf(String value, String pattern, int position) {
    int from = position < 0 ? 0 : position;
    if (from > value.length) return pattern.isEmpty ? value.length : -1;
    if (pattern.isEmpty) return from;
    return value.indexOf(pattern, from);
  }

  static int _compareSelectionsByStart(Selection a, Selection b) {
    final int byStartLine = a.startLineNumber.compareTo(b.startLineNumber);
    if (byStartLine != 0) return byStartLine;
    final int byStartColumn = a.startColumn.compareTo(b.startColumn);
    if (byStartColumn != 0) return byStartColumn;
    final int byEndLine = a.endLineNumber.compareTo(b.endLineNumber);
    if (byEndLine != 0) return byEndLine;
    return a.endColumn.compareTo(b.endColumn);
  }

  /// 1:1 `BlockCommentCommand._createRemoveBlockCommentOperations`.
  List<_CursorEditOp> _createRemoveBlockCommentOperations(
    int startLineNumber,
    int startColumn,
    int endLineNumber,
    int endColumn,
    String startToken,
    String endToken,
  ) {
    final int rangeStart = _document.getOffsetAt(startLineNumber, startColumn);
    final int rangeEnd = _document.getOffsetAt(endLineNumber, endColumn);
    final List<_CursorEditOp> result = <_CursorEditOp>[];
    if (rangeStart != rangeEnd) {
      result.add(_CursorEditOp(rangeStart - startToken.length, rangeStart, ''));
      result.add(_CursorEditOp(rangeEnd, rangeEnd + endToken.length, ''));
    } else {
      result.add(
        _CursorEditOp(
          rangeStart - startToken.length,
          rangeEnd + endToken.length,
          '',
        ),
      );
    }
    return result;
  }

  /// 1:1 `BlockCommentCommand._createAddBlockCommentOperations`.
  List<_CursorEditOp> _createAddBlockCommentOperations(
    int rangeStart,
    int rangeEnd,
    String startToken,
    String endToken,
    bool insertSpace,
  ) {
    final List<_CursorEditOp> result = <_CursorEditOp>[];
    if (rangeStart != rangeEnd) {
      result.add(
        _CursorEditOp(
          rangeStart,
          rangeStart,
          startToken + (insertSpace ? ' ' : ''),
        ),
      );
      result.add(
        _CursorEditOp(rangeEnd, rangeEnd, (insertSpace ? ' ' : '') + endToken),
      );
    } else {
      result.add(_CursorEditOp(rangeStart, rangeEnd, '$startToken  $endToken'));
    }
    return result;
  }

  /// `BlockCommentCommand._createOperationsForBlockComment`: look for the
  /// block tokens around the selection (fuzzy removal) and otherwise wrap the
  /// selection. Returns `null` when the selection is not wrapped.
  List<_CursorEditOp>? _directRemoveBlockCommentOperations(
    Selection selection,
    String startToken,
    String endToken,
    bool insertSpace,
  ) {
    final int startLineNumber = selection.startLineNumber;
    final int startColumn = selection.startColumn;
    final int endLineNumber = selection.endLineNumber;
    final int endColumn = selection.endColumn;
    final String startLineText = _document.getLineContent(startLineNumber);
    final String endLineText = _document.getLineContent(endLineNumber);

    int startTokenIndex = _jsLastIndexOf(
      startLineText,
      startToken,
      startColumn - 1 + startToken.length,
    );
    int endTokenIndex = _jsIndexOf(
      endLineText,
      endToken,
      endColumn - 1 - endToken.length,
    );

    if (startTokenIndex != -1 && endTokenIndex != -1) {
      if (startLineNumber == endLineNumber) {
        final String lineBetweenTokens = _jsSubstring(
          startLineText,
          startTokenIndex + startToken.length,
          endTokenIndex,
        );
        if (lineBetweenTokens.contains(endToken)) {
          // force to add a block comment
          startTokenIndex = -1;
          endTokenIndex = -1;
        }
      } else {
        final String startLineAfterStartToken = startLineText.substring(
          startTokenIndex + startToken.length,
        );
        final String endLineBeforeEndToken = endLineText.substring(
          0,
          endTokenIndex,
        );
        if (startLineAfterStartToken.contains(endToken) ||
            endLineBeforeEndToken.contains(endToken)) {
          // force to add a block comment
          startTokenIndex = -1;
          endTokenIndex = -1;
        }
      }
    }

    if (startTokenIndex != -1 && endTokenIndex != -1) {
      String start = startToken;
      String end = endToken;
      int endIndex = endTokenIndex;
      if (insertSpace &&
          startTokenIndex + start.length < startLineText.length &&
          startLineText.codeUnitAt(startTokenIndex + start.length) == 0x20) {
        start = '$start ';
      }
      if (insertSpace &&
          endIndex > 0 &&
          endLineText.codeUnitAt(endIndex - 1) == 0x20) {
        end = ' $end';
        endIndex -= 1;
      }
      return _createRemoveBlockCommentOperations(
        startLineNumber,
        startTokenIndex + start.length + 1,
        endLineNumber,
        endIndex + 1,
        start,
        end,
      );
    }
    return null;
  }

  /// `LineCommentCommand._attemptRemoveBlockComment`: the slightly different
  /// fuzzy removal used when a language has no line comment token and the
  /// command falls back to block comments.
  List<_CursorEditOp>? _attemptRemoveBlockCommentOperations(
    Selection selection,
    String startToken,
    String endToken,
  ) {
    int startLineNumber = selection.startLineNumber;
    int endLineNumber = selection.endLineNumber;

    final int firstNonWhitespace = _lineFirstNonWhitespaceColumn(
      selection.startLineNumber,
    );
    final int startTokenAllowedBeforeColumn =
        endToken.length +
        (firstNonWhitespace > selection.startColumn
            ? firstNonWhitespace
            : selection.startColumn);

    int startTokenIndex = _jsLastIndexOf(
      _document.getLineContent(startLineNumber),
      startToken,
      startTokenAllowedBeforeColumn - 1,
    );
    int endTokenIndex = _jsIndexOf(
      _document.getLineContent(endLineNumber),
      endToken,
      selection.endColumn - 1 - startToken.length,
    );

    if (startTokenIndex != -1 && endTokenIndex == -1) {
      endTokenIndex = _jsIndexOf(
        _document.getLineContent(startLineNumber),
        endToken,
        startTokenIndex + startToken.length,
      );
      endLineNumber = startLineNumber;
    }

    if (startTokenIndex == -1 && endTokenIndex != -1) {
      startTokenIndex = _jsLastIndexOf(
        _document.getLineContent(endLineNumber),
        startToken,
        endTokenIndex,
      );
      startLineNumber = endLineNumber;
    }

    if (selection.getRange().isEmptyRange() &&
        (startTokenIndex == -1 || endTokenIndex == -1)) {
      startTokenIndex = _jsIndexOf(
        _document.getLineContent(startLineNumber),
        startToken,
        0,
      );
      if (startTokenIndex != -1) {
        endTokenIndex = _jsIndexOf(
          _document.getLineContent(startLineNumber),
          endToken,
          startTokenIndex + startToken.length,
        );
      }
    }

    String start = startToken;
    String end = endToken;
    int endIndex = endTokenIndex;

    // Upstream treats surrounding spaces as part of the tokens here,
    // independently of `comments.insertSpace`.
    final String startLineText = _document.getLineContent(startLineNumber);
    if (startTokenIndex != -1 &&
        startTokenIndex + start.length < startLineText.length &&
        startLineText.codeUnitAt(startTokenIndex + start.length) == 0x20) {
      start = '$start ';
    }
    final String endLineText = _document.getLineContent(endLineNumber);
    if (endIndex != -1 &&
        endIndex > 0 &&
        endLineText.codeUnitAt(endIndex - 1) == 0x20) {
      end = ' $end';
      endIndex -= 1;
    }

    if (startTokenIndex != -1 && endIndex != -1) {
      return _createRemoveBlockCommentOperations(
        startLineNumber,
        startTokenIndex + start.length + 1,
        endLineNumber,
        endIndex + 1,
        start,
        end,
      );
    }
    return null;
  }

  /// Builds the block-comment operations for one cursor. When [lineFallback]
  /// is true the line-comment command fell back to block comments (cursor
  /// state is then computed by tracking the selection, like
  /// `LineCommentCommand`); otherwise the `BlockCommentCommand` inverse-edit
  /// cursor state is used.
  void _buildBlockCommentPlan(
    _CommentCursorPlan plan,
    BlockCommentConfig? block, {
    required bool insertSpace,
    required bool lineFallback,
  }) {
    if (block == null || block.start.isEmpty || block.end.isEmpty) return;
    final Selection s = lineFallback
        ? (plan.trackSelection ?? plan.selection)
        : plan.selection;
    final String startToken = block.start;
    final String endToken = block.end;

    final List<_CursorEditOp>? removeOps = lineFallback
        ? _attemptRemoveBlockCommentOperations(s, startToken, endToken)
        : _directRemoveBlockCommentOperations(
            s,
            startToken,
            endToken,
            insertSpace,
          );
    if (removeOps != null) {
      plan.operations.addAll(removeOps);
      return;
    }

    if (lineFallback) {
      final List<_CursorEditOp> addOps;
      if (s.getRange().isEmptyRange()) {
        final String lineContent = _document.getLineContent(s.startLineNumber);
        int firstNonWhitespace = _firstNonWhitespaceIndex(lineContent);
        if (firstNonWhitespace == -1) {
          firstNonWhitespace = lineContent.length;
        }
        final int rangeStart = _document.getOffsetAt(
          s.startLineNumber,
          firstNonWhitespace + 1,
        );
        final int rangeEnd = _document.getOffsetAt(
          s.startLineNumber,
          lineContent.length + 1,
        );
        addOps = _createAddBlockCommentOperations(
          rangeStart,
          rangeEnd,
          startToken,
          endToken,
          insertSpace,
        );
      } else {
        final int firstColumn = _lineFirstNonWhitespaceColumn(
          s.startLineNumber,
        );
        final int rangeStart = _document.getOffsetAt(
          s.startLineNumber,
          firstColumn < 1 ? 1 : firstColumn,
        );
        final int rangeEnd = _document.getOffsetAt(
          s.endLineNumber,
          _document.getLineMaxColumn(s.endLineNumber),
        );
        addOps = _createAddBlockCommentOperations(
          rangeStart,
          rangeEnd,
          startToken,
          endToken,
          insertSpace,
        );
      }
      // `LineCommentCommand._executeBlockComment`: leave the cursor after the
      // start token and its space for a single-operation insertion.
      if (addOps.length == 1) {
        plan.deltaColumn = startToken.length + 1;
      }
      plan.operations.addAll(addOps);
      return;
    }

    final int rangeStart = _document.getOffsetAt(
      s.startLineNumber,
      s.startColumn,
    );
    final int rangeEnd = _document.getOffsetAt(s.endLineNumber, s.endColumn);
    final List<_CursorEditOp> addOps = _createAddBlockCommentOperations(
      rangeStart,
      rangeEnd,
      startToken,
      endToken,
      insertSpace,
    );
    if (addOps.length == 1) {
      plan.usedEndToken = endToken;
    }
    plan.operations.addAll(addOps);
  }

  void _blockComment() {
    final List<Selection> before = _cursors.selections;
    if (before.isEmpty) return;
    final BlockCommentConfig? block = _commentRule()?.blockComment;
    if (block == null || block.start.isEmpty || block.end.isEmpty) return;
    final ({bool insertSpace, bool ignoreEmptyLines}) options =
        _commentOptions();
    final List<_CommentCursorPlan> plans = <_CommentCursorPlan>[
      for (int i = 0; i < before.length; i++)
        _CommentCursorPlan(
          index: i,
          selection: before[i],
          useBlockCursorState: true,
        ),
    ];
    for (final _CommentCursorPlan plan in plans) {
      _buildBlockCommentPlan(
        plan,
        block,
        insertSpace: options.insertSpace,
        lineFallback: false,
      );
    }
    _applyCommentPlans(
      plans,
      before: before,
      groupType: _activeCommandId ?? 'editor.action.blockComment',
    );
  }

  List<int> _selectedLineNumbers() {
    final Set<int> lines = <int>{};
    for (final Selection selection in _cursors.selections) {
      int startLine = selection.startLineNumber;
      int endLine = selection.endLineNumber;
      if (endLine > startLine && selection.endColumn == 1) endLine--;
      for (int line = startLine; line <= endLine; line++) {
        lines.add(line);
      }
    }
    return lines.toList()..sort();
  }

  void _changeLineIndent({required bool indent, List<int>? lines}) {
    final SnippetSession? snippet = _snippetSession;
    if (snippet != null && !snippet.modeState.inSnippetMode) {
      // Same cancel-on-mode-end as in `_insertTab` (upstream
      // `SnippetController2._updateState`, `snippetController2.ts:230-261`).
      _cancelSnippetSession(snippet);
    }
    if (!indent &&
        lines == null &&
        snippet != null &&
        snippet.modeState.inSnippetMode &&
        snippet.modeState.hasPrevTabstop) {
      // Upstream `jumpToPrevSnippetPlaceholder` (`snippetController2.ts:359-368`)
      // requires `InSnippetMode && HasPrevTabstop`; Shift+Tab at the first
      // placeholder therefore falls through to outdent.
      snippet.previous();
      if (identical(_snippetSession, snippet) &&
          !snippet.modeState.inSnippetMode) {
        _cancelSnippetSession(snippet);
      } else {
        // Upstream `SnippetController2.prev` ends with `_updateState()`
        // (`snippetController2.ts:313-316`) -> `_handleChoice` (`:261-296`).
        _handleChoice();
      }
      return;
    }
    final bool insertSpaces = this.insertSpaces;
    final int tabSize = this.tabSize;
    final String indentUnit = insertSpaces ? ' ' * tabSize : '\t';
    final List<_EditPlan> plans = <_EditPlan>[];
    final Set<int> editedLines = <int>{};
    // `ShiftCommand` compares the selection start against the first
    // non-whitespace column of the original line when deciding whether the
    // start column should stay put (see `_mapShiftCommandSelection`).
    final Map<int, int> indentationEndByLine = <int, int>{};
    for (final int line in lines ?? _selectedLineNumbers()) {
      final String content = _document.getLineContent(line);
      final int lineStart = _document.getOffsetAt(line, 1);
      if (indent) {
        editedLines.add(line);
        indentationEndByLine[line] = _leadingWhitespace(content).length;
        plans.add(
          _EditPlan(
            start: lineStart,
            end: lineStart,
            text: indentUnit,
            caretBase: lineStart,
          ),
        );
      } else {
        int remove = 0;
        if (content.startsWith('\t')) {
          remove = 1;
        } else {
          while (remove < tabSize &&
              remove < content.length &&
              content.codeUnitAt(remove) == 0x20) {
            remove++;
          }
        }
        if (remove == 0) continue;
        editedLines.add(line);
        indentationEndByLine[line] = _leadingWhitespace(content).length;
        plans.add(
          _EditPlan(
            start: lineStart,
            end: lineStart + remove,
            text: '',
            caretBase: lineStart,
          ),
        );
      }
    }
    if (plans.isNotEmpty) {
      _applyUserEditPlansMappingSelections(
        plans,
        shiftEditedLines: editedLines,
        indentationEndByLine: indentationEndByLine,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // `editor.action.reindentlines` / `editor.action.reindentselectedlines`
  // (`contrib/indentation/browser/indentation.ts`)
  // ---------------------------------------------------------------------------

  /// `ReindentLinesAction`: reindent every line of the document.
  ///
  /// `getReindentEditOperations(model, service, 1, model.getLineCount())` never
  /// rewrites line 1 (its indentation is the base for the walk); with an empty
  /// edit list nothing happens and no undo stop is pushed.
  void _reindentLines() {
    final List<ReindentEdit> edits = _reindentEditsFor(
      1,
      _document.getLineCount(),
    );
    if (edits.isEmpty) return;
    _applyReindentEdits(edits);
  }

  /// `ReindentSelectedLinesAction`: reindent the lines each selection covers,
  /// starting one line above so the walk has a base indentation. A selection
  /// that starts on line 1 (and covers more than that line) starts at line 1.
  void _reindentSelectedLines() {
    final List<ReindentEdit> edits = <ReindentEdit>[];
    for (final Selection selection in _cursors.selections) {
      int startLineNumber = selection.startLineNumber;
      int endLineNumber = selection.endLineNumber;

      if (startLineNumber != endLineNumber && selection.endColumn == 1) {
        endLineNumber--;
      }

      if (startLineNumber == 1) {
        if (startLineNumber == endLineNumber) continue;
      } else {
        startLineNumber--;
      }

      edits.addAll(_reindentEditsFor(startLineNumber, endLineNumber));
    }
    if (edits.isEmpty) return;
    _applyReindentEdits(edits);
  }

  /// `getReindentEditOperations(model, languageConfigurationService, start, end)`
  /// for the current language.
  List<ReindentEdit> _reindentEditsFor(int startLineNumber, int endLineNumber) {
    final LanguageConfiguration? configuration = languageConfiguration;
    final IndentationRules? indentationRules = configuration?.indentationRules;
    if (indentationRules == null) return const <ReindentEdit>[];
    return getReindentEditOperations(
      _document,
      indentationRules: indentationRules,
      tabSize: tabSize,
      insertSpaces: insertSpaces,
      brackets: bracketsOf(configuration),
      lineTokens: _reindentLineTokensProvider(),
      startLineNumber: startLineNumber,
      endLineNumber: endLineNumber,
    );
  }

  /// `ITextModel.tokenization` for the indentation consumers (reindent and
  /// `AutoIndentOnPaste`): per-line standard token types from the attached
  /// [tokenizationRegistry] (`ProcessedIndentRulesSupport`,
  /// `doesLineStartWithString` and `getStandardTokenTypeAtPosition`). Null when
  /// the language has no tokenizer, which behaves like upstream's
  /// `nullTokenize` fallback (everything `Other`).
  ///
  /// Upstream reads `model.tokenization.getLineTokens(lineNumber)` (a model
  /// token store read). Two paths reproduce that without tokenizing the rest
  /// of the document:
  ///  * Bound model (`_viewModel?.model.tokenization` with a real support):
  ///    `forceTokenization(lineNumber)` extends the model's cached valid
  ///    prefix only through the requested line (the port has no background
  ///    tokenizer, so it catches up like `AutoClosingTokenTypeGate`), then
  ///    `getLineTokensWithoutTokenizing` is the pure store read. Repeated
  ///    reads are cache hits.
  ///  * Headless registry fallback: lazily tokenizes lines `1..lineNumber`
  ///    once (carrying the tokenizer state) via `safeTokenizeLine`
  ///    (upstream's `safeTokenizeLine` catch-on-throw behaviour, line limit
  ///    and `nullTokenize` fallback). A throwing tokenizer falls back to
  ///    `nullTokenize` per line instead of escaping into the command, and
  ///    lines past the largest requested line are never tokenized.
  ///
  /// The factory itself returns null when the language is unregistered; every
  /// registered language yields a provider (also when the bound model has no
  /// support).
  ReindentLineTokensProvider? _reindentLineTokensProvider() {
    final LanguageTokenizationRegistry? registry = tokenizationRegistry;
    if (registry == null || !registry.isRegistered(_languageId)) return null;
    final int lineCount = _document.getLineCount();
    // Bound `ITextModel.tokenization`: force/read only the requested line.
    final TextModelTokenization? model = _viewModel?.model.tokenization;
    if (model != null && model.tokenizationSupport != null) {
      return (int lineNumber) {
        if (lineNumber < 1 || lineNumber > lineCount) return null;
        try {
          model.forceTokenization(lineNumber);
          final ModelLineTokens lineTokens = model
              .getLineTokensWithoutTokenizing(lineNumber);
          return <ReindentLineToken>[
            for (final TokenizedToken token in lineTokens.tokens)
              ReindentLineToken(token.startIndex, _reindentTokenType(token)),
          ];
        } catch (_) {
          // A throwing `initialState`/tokenizer: upstream's safe tokenization
          // falls back to one whole-line `Other` token; an empty token list is
          // `Other` everywhere (see [tokenTypeAt]).
          return const <ReindentLineToken>[];
        }
      };
    }
    // Headless fallback: incremental, memoized prefix walk over the registry.
    final TokenizationSupport? support = registry.supportFor(_languageId);
    TokenizerState state = const NullTokenizeState();
    bool useSupport = support != null;
    if (support != null) {
      try {
        state = support.initialState;
      } catch (_) {
        // Upstream treats a throwing `getInitialState()` as no tokenizer.
        useSupport = false;
      }
    }
    final List<List<ReindentLineToken>> tokenizedLines =
        <List<ReindentLineToken>>[];
    return (int lineNumber) {
      if (lineNumber < 1 || lineNumber > lineCount) return null;
      while (tokenizedLines.length < lineNumber) {
        final int currentLine = tokenizedLines.length + 1;
        final String lineText = _document.getLineContent(currentLine);
        final TokenizationLineResult result = useSupport
            ? registry.safeTokenizeLine(
                lineText,
                languageId: _languageId,
                state: state,
              )
            : nullTokenize(_languageId, state, lineText.length);
        tokenizedLines.add(<ReindentLineToken>[
          for (final TokenizedToken token in result.tokens)
            ReindentLineToken(token.startIndex, _reindentTokenType(token)),
        ]);
        state = result.endState;
      }
      return tokenizedLines[lineNumber - 1];
    };
  }

  /// `StandardTokenType` for a Dart token, derived from its scope like the
  /// token inspector does (`inspectTokenTypeForScope`).
  int _reindentTokenType(TokenizedToken token) {
    switch (inspectTokenTypeForScope(token.type, token.scope)) {
      case InspectTokenTypes.comment:
        return ReindentTokenType.comment;
      case InspectTokenTypes.string:
        return ReindentTokenType.string;
      case InspectTokenTypes.regex:
        return ReindentTokenType.regex;
    }
    return ReindentTokenType.other;
  }

  /// `editor.pushUndoStop(); editor.executeEdits(this.id, edits);
  /// editor.pushUndoStop();` — the edits keep the cursors mapped through them.
  void _applyReindentEdits(List<ReindentEdit> edits) {
    final List<Selection> before = _cursors.selections;
    final String oldValue = _document.getValue();
    final List<ValidAnnotatedEditOperation> operations =
        <ValidAnnotatedEditOperation>[];
    final List<DocumentContentChange> changes = <DocumentContentChange>[];
    for (final ReindentEdit edit in edits) {
      final Range range = Range(
        edit.lineNumber,
        edit.startColumn,
        edit.lineNumber,
        edit.endColumn,
      );
      final int startOffset = _document.getOffsetAt(
        edit.lineNumber,
        edit.startColumn,
      );
      final int endOffset = _document.getOffsetAt(
        edit.lineNumber,
        edit.endColumn,
      );
      operations.add(
        ValidAnnotatedEditOperation(
          null,
          range,
          edit.text.isEmpty ? null : edit.text,
          false,
          false,
          false,
        ),
      );
      changes.add(
        DocumentContentChange(
          range: range,
          rangeOffset: startOffset,
          rangeLength: endOffset - startOffset,
          text: edit.text,
        ),
      );
    }
    final bool previousUserCommandActive = _userCommandActive;
    _userCommandActive = true;
    _document.pushStackElement();
    _editGroupType = null;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, operations, (
        List<IValidEditOperation> inverse,
      ) {
        _setCursorStates(
          _mapSelectionsThroughChanges(before, oldValue, changes),
        );
        return _cursors.selections;
      });
      _document.pushStackElement();
      _editGroupType = null;
    } finally {
      _suspendModelSync = false;
      _userCommandActive = previousUserCommandActive;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      _cursors.selections,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
  }

  // ---------------------------------------------------------------------------
  // Indentation conversions / detection (`IndentationToSpacesAction`,
  // `IndentationToTabsAction`, `DetectIndentation`)
  // ---------------------------------------------------------------------------

  /// `IndentationToSpacesCommand` / `IndentationToTabsCommand`
  /// (`contrib/indentation/browser/indentation.ts`).
  ///
  /// `getIndentationEditOperations` replaces each line's leading whitespace
  /// (from column 1 to the first non-whitespace column, or the line end for a
  /// whitespace-only line) and then the action calls
  /// `model.updateOptions({ insertSpaces })`.
  void _convertIndentation({required bool tabsToSpaces}) {
    final String spaces = ' ' * tabSize;
    final List<ReindentEdit> edits = <ReindentEdit>[];
    // Model is empty: `getIndentationEditOperations` returns early, but the
    // action still updates the `insertSpaces` model option.
    if (_document.getLineCount() != 1 || _document.getLineMaxColumn(1) != 1) {
      for (
        int lineNumber = 1;
        lineNumber <= _document.getLineCount();
        lineNumber++
      ) {
        int lastIndentationColumn = _document.getLineFirstNonWhitespaceColumn(
          lineNumber,
        );
        if (lastIndentationColumn == 0) {
          lastIndentationColumn = _document.getLineMaxColumn(lineNumber);
        }
        if (lastIndentationColumn == 1) continue;
        final String originalIndentation = _document.getValueInRange(
          Range(lineNumber, 1, lineNumber, lastIndentationColumn),
        );
        final String newIndentation = tabsToSpaces
            ? originalIndentation.replaceAll('\t', spaces)
            : originalIndentation.replaceAll(spaces, '\t');
        edits.add(
          ReindentEdit(
            lineNumber: lineNumber,
            startColumn: 1,
            endColumn: lastIndentationColumn,
            text: newIndentation,
          ),
        );
      }
    }
    if (edits.isNotEmpty) _applyReindentEdits(edits);
    _setModelInsertSpaces(tabsToSpaces);
  }

  /// `model.updateOptions({ insertSpaces })` from the indentation actions.
  ///
  /// The port keeps the model's `tabSize` / `insertSpaces` on the
  /// detected-indentation overrides (the effective values of the [tabSize] and
  /// [insertSpaces] getters), so pinning them reproduces the model update,
  /// including overriding a value derived from `detectIndentation` until the
  /// options change again.
  void _setModelInsertSpaces(bool insertSpaces) {
    _detectedTabSize = tabSize;
    _detectedInsertSpaces = insertSpaces;
    // The model's `onDidChangeOptions` recreates the cursor configuration
    // (`viewModelImpl.ts:557-558`).
    _cursorConfiguration?.update(
      tabSize: tabSize,
      insertSpaces: insertSpaces,
    );
    _emit(options: true);
  }

  /// `DetectIndentation` action: `model.detectIndentation(insertSpaces,
  /// tabSize)` from the creation options.
  ///
  /// Unlike [MonacoEditorOptions.detectIndentation], this action re-runs
  /// `guessIndentation` regardless of the option and then updates the model
  /// options.
  void _detectIndentationFromContent() {
    final ({int tabSize, bool insertSpaces}) guessed = _guessIndentation(
      _document,
      _options.tabSize,
      _options.insertSpaces,
    );
    _detectedTabSize = guessed.tabSize;
    _detectedInsertSpaces = guessed.insertSpaces;
    _cursorConfiguration?.update(
      tabSize: tabSize,
      insertSpaces: insertSpaces,
    );
    _emit(options: true);
  }

  // ---------------------------------------------------------------------------
  // `AutoIndentOnPaste` (`contrib/indentation/browser/indentation.ts`)
  // ---------------------------------------------------------------------------

  /// Post-paste hook for the `AutoIndentOnPaste` contribution.
  ///
  /// Upstream listens to `editor.onDidPaste(({ range }) => this.trigger(range))`
  /// and returns early unless the editor has a single selection. The headless
  /// controller has no paste event; [MonacoEditorController] calls this from
  /// `_paste` with the edits it just applied, from which the pasted range is
  /// recovered (a single plan's pre-edit start offset is still valid after its
  /// own edit).
  void _autoIndentOnPasteAfterPaste(List<_EditPlan> plans, String pastedText) {
    if (_cursors.selections.length != 1) return;
    if (plans.length != 1) return;
    final _EditPlan plan = plans.first;
    final Position start = _document.getPositionAt(plan.start);
    final Position end = _document.getPositionAt(
      plan.start + pastedText.length,
    );
    _autoIndentOnPaste(
      Range(start.lineNumber, start.column, end.lineNumber, end.column),
    );
  }

  /// `AutoIndentOnPaste.trigger(range)`.
  ///
  /// Recomputes the indentation of the pasted first line (when only whitespace
  /// precedes the pasted text on it) and shifts every following pasted line by
  /// the same delta, using `getGoodIndentForLine` over the language's
  /// `indentationRules` (the full upstream per-line reindent walk is not
  /// applied — upstream also only adjusts by the second line's delta).
  void _autoIndentOnPaste(Range range) {
    // `AutoIndentOnPaste.update`: disabled when the option is off or
    // `autoIndent` is not `Full`.
    if (_options.optionValue('autoIndentOnPaste') != true) return;
    // `AutoIndentOnPaste.update` / `trigger` read the editor option through
    // the cursor configuration (`indentation.ts:391,415`).
    final MonacoAutoIndent autoIndent = cursorConfiguration.autoIndent;
    if (autoIndent.index < MonacoAutoIndent.full.index) return;
    final LanguageConfiguration? configuration = languageConfiguration;
    final IndentationRules? indentationRules = configuration?.indentationRules;
    if (indentationRules == null) return;
    if (_rangeContainsOnlyWhitespaceCharacters(range)) return;
    // One provider per trigger: the `isStartOrEndInString` probe and the
    // indentation walk share the memoized line tokens of this paste.
    final ReindentLineTokensProvider? lineTokens = _reindentLineTokensProvider();
    // `if (!autoIndentOnPasteWithinString && isStartOrEndInString(model,
    // range)) return;`
    if (_options.optionValue('autoIndentOnPasteWithinString') != true &&
        _isStartOrEndInString(range, lineTokens)) {
      return;
    }
    // Upstream also checks `model.tokenization.isCheapToTokenize`; the port
    // has no background tokenizer and its provider only forces the requested
    // line prefix, so that check has no counterpart.
    final _PasteIndentContext context = _PasteIndentContext(
      model: _document,
      configuration: configuration,
      rules: indentationRules,
      autoIndent: autoIndent,
      tabSize: tabSize,
      insertSpaces: insertSpaces,
      lineTokens: lineTokens,
      firstLineNumber: range.startLineNumber,
      firstLineText: _document.getLineContent(range.startLineNumber),
    );
    final List<ReindentEdit> edits = <ReindentEdit>[];
    int startLineNumber = range.startLineNumber;
    String firstLineText = context.firstLineText;

    // If only whitespace precedes the pasted text on its first line, the
    // pasted content decides that line's indentation.
    if (!_hasNonWhitespace(firstLineText.substring(0, range.startColumn - 1))) {
      final String? indentOfFirstLine = context.goodIndentForLine(
        startLineNumber,
      );
      if (indentOfFirstLine != null) {
        final String oldIndentation = _leadingWhitespace(firstLineText);
        final int newSpaceCnt = context.spaceCnt(indentOfFirstLine);
        final int oldSpaceCnt = context.spaceCnt(oldIndentation);
        if (newSpaceCnt != oldSpaceCnt) {
          final String newIndent = context.generateIndent(newSpaceCnt);
          edits.add(
            ReindentEdit(
              lineNumber: startLineNumber,
              startColumn: 1,
              endColumn: oldIndentation.length + 1,
              text: newIndent,
            ),
          );
          firstLineText =
              newIndent + firstLineText.substring(oldIndentation.length);
          context.firstLineText = firstLineText;
        } else {
          final int indentMetadata = context.indentMetadataOf(startLineNumber);
          if (indentMetadata == 0 ||
              indentMetadata == IndentConsts.unindentMask) {
            // The first line's indentation is already correct and it does not
            // match any indentation rule, so nothing below changes either.
            return;
          }
        }
      }
    }

    // Ignore empty or ignored lines between the first and the last pasted line.
    while (startLineNumber < range.endLineNumber) {
      if (!_hasNonWhitespace(_document.getLineContent(startLineNumber + 1))) {
        startLineNumber++;
        continue;
      }
      break;
    }

    if (startLineNumber != range.endLineNumber) {
      final String? indentOfSecondLine = context.goodIndentForLine(
        startLineNumber + 1,
      );
      if (indentOfSecondLine != null) {
        final int newSpaceCntOfSecondLine = context.spaceCnt(
          indentOfSecondLine,
        );
        final int oldSpaceCntOfSecondLine = context.spaceCnt(
          _leadingWhitespace(_document.getLineContent(startLineNumber + 1)),
        );
        if (newSpaceCntOfSecondLine != oldSpaceCntOfSecondLine) {
          final int spaceCntOffset =
              newSpaceCntOfSecondLine - oldSpaceCntOfSecondLine;
          for (int i = startLineNumber + 1; i <= range.endLineNumber; i++) {
            final String lineContent = _document.getLineContent(i);
            final String originalIndent = _leadingWhitespace(lineContent);
            final String newIndent = context.generateIndent(
              context.spaceCnt(originalIndent) + spaceCntOffset,
            );
            if (newIndent != originalIndent) {
              edits.add(
                ReindentEdit(
                  lineNumber: i,
                  startColumn: 1,
                  endColumn: originalIndent.length + 1,
                  text: newIndent,
                ),
              );
            }
          }
        }
      }
    }

    if (edits.isNotEmpty) _applyReindentEdits(edits);
  }

  /// `/\S/.test(text)`.
  bool _hasNonWhitespace(String text) => RegExp(r'\S').hasMatch(text);

  /// `rangeContainsOnlyWhitespaceCharacters(model, range)`.
  bool _rangeContainsOnlyWhitespaceCharacters(Range range) {
    final String startLine = _document.getLineContent(range.startLineNumber);
    if (range.startLineNumber == range.endLineNumber) {
      final int start = math.min(range.startColumn - 1, startLine.length);
      final int end = math.min(range.endColumn - 1, startLine.length);
      return !_hasNonWhitespace(startLine.substring(start, end));
    }
    for (int i = range.startLineNumber; i <= range.endLineNumber; i++) {
      final String lineContent = _document.getLineContent(i);
      if (i == range.startLineNumber) {
        final int start = math.min(range.startColumn - 1, lineContent.length);
        if (_hasNonWhitespace(lineContent.substring(start))) return false;
      } else if (i == range.endLineNumber) {
        final int end = math.min(range.endColumn - 1, lineContent.length);
        if (_hasNonWhitespace(lineContent.substring(0, end))) return false;
      } else if (_document.getLineFirstNonWhitespaceColumn(i) != 0) {
        return false;
      }
    }
    return true;
  }

  /// `isStartOrEndInString(model, range)`:
  /// `getStandardTokenTypeAtPosition(...) === StandardTokenType.String` at
  /// either end of the pasted range.
  bool _isStartOrEndInString(
    Range range,
    ReindentLineTokensProvider? provider,
  ) {
    if (provider == null) return false;
    bool positionInString(Position position) {
      final List<ReindentLineToken>? tokens = provider(position.lineNumber);
      if (tokens == null) return false;
      return tokenTypeAt(tokens, position.column - 1) ==
          ReindentTokenType.string;
    }

    return positionInString(
          Position(range.startLineNumber, range.startColumn),
        ) ||
        positionInString(Position(range.endLineNumber, range.endColumn));
  }

  bool _applyUserEditPlansMappingSelections(
    List<_EditPlan> plans, {
    Set<int>? shiftEditedLines,
    Map<int, int>? indentationEndByLine,
  }) {
    if (plans.isEmpty) return false;
    final List<_EditPlan> sorted = List<_EditPlan>.of(plans)
      ..sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    final List<Selection> before = _cursors.selections;
    final List<ValidAnnotatedEditOperation> operations =
        <ValidAnnotatedEditOperation>[];
    final List<({int anchor, int extent})> mapped =
        <({int anchor, int extent})>[];
    final Set<int>? shiftLines = shiftEditedLines;
    final Map<int, int>? indentEnds = indentationEndByLine;
    for (final Selection selection in before) {
      if (shiftLines != null && indentEnds != null) {
        mapped.add(
          _mapShiftCommandSelection(selection, sorted, shiftLines, indentEnds),
        );
        continue;
      }
      // Map the non-normalised anchor and active ends so selection direction
      // survives the edit.
      final int anchorOffset = _document.getOffsetAt(
        selection.getStartPosition().lineNumber,
        selection.getStartPosition().column,
      );
      final int extentOffset = _document.getOffsetAt(
        selection.getPosition().lineNumber,
        selection.getPosition().column,
      );
      mapped.add((
        anchor: _mapOffsetThroughPlans(anchorOffset, sorted),
        extent: _mapOffsetThroughPlans(extentOffset, sorted),
      ));
    }
    for (final _EditPlan plan in plans) {
      final Position start = _document.getPositionAt(plan.start);
      final Position end = _document.getPositionAt(plan.end);
      operations.add(
        ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          plan.text.isEmpty ? null : plan.text,
          false,
          false,
          false,
        ),
      );
    }

    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, operations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> selections = <Selection>[
          for (final ({int anchor, int extent}) result in mapped)
            _selectionFromOffsets(result.anchor, result.extent),
        ];
        _setCursorStates(selections);
        after = _cursors.selections;
        return after;
      });
      _document.pushStackElement();
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      after ?? _cursors.selections,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  /// Maps one selection through line-indent edits like upstream `ShiftCommand`.
  ///
  /// Upstream tracks a non-empty selection with `NeverGrowsWhenTypingAtEdges`
  /// and, when the selection starts inside (or right after) the start line's
  /// indentation, forces the start column to stay put because the indentation
  /// edit is inserted after it (`_selectionStartColumnStaysPut`).
  ({int anchor, int extent}) _mapShiftCommandSelection(
    Selection selection,
    List<_EditPlan> sorted,
    Set<int> editedLines,
    Map<int, int> indentationEndByLine,
  ) {
    if (selection.startLineNumber == selection.endLineNumber &&
        selection.startColumn == selection.endColumn) {
      final int offset = _document.getOffsetAt(
        selection.startLineNumber,
        selection.startColumn,
      );
      final int mapped = _mapOffsetThroughPlans(offset, sorted);
      return (anchor: mapped, extent: mapped);
    }
    final int startOffset = _document.getOffsetAt(
      selection.startLineNumber,
      selection.startColumn,
    );
    final int endOffset = _document.getOffsetAt(
      selection.endLineNumber,
      selection.endColumn,
    );
    int mappedStart = _mapTrackedOffsetThroughPlans(
      startOffset,
      sorted,
      isStart: true,
    );
    final int mappedEnd = _mapTrackedOffsetThroughPlans(
      endOffset,
      sorted,
      isStart: false,
    );
    final int? indentationEnd = indentationEndByLine[selection.startLineNumber];
    if (editedLines.contains(selection.startLineNumber) &&
        indentationEnd != null &&
        selection.startColumn <= indentationEnd + 1) {
      // The indent edit starts before the selection start; leave the start
      // column where it was instead of moving it after the inserted indent.
      // The edits never add or remove line breaks, so the start stays on the
      // same line; only earlier lines shift its post-edit line start.
      final int originalLineStart = _document.getOffsetAt(
        selection.startLineNumber,
        1,
      );
      int lineShift = 0;
      for (final _EditPlan plan in sorted) {
        if (plan.start >= originalLineStart) break;
        lineShift += plan.text.length - (plan.end - plan.start);
      }
      final int lineStartAfterEdits = originalLineStart + lineShift;
      final int mappedStartColumn = mappedStart - lineStartAfterEdits + 1;
      if (mappedStartColumn > selection.startColumn) {
        mappedStart = lineStartAfterEdits + selection.startColumn - 1;
      }
    }
    if (selection.isReversed()) {
      return (anchor: mappedEnd, extent: mappedStart);
    }
    return (anchor: mappedStart, extent: mappedEnd);
  }

  /// Maps an offset through [sorted] like a non-empty tracked selection with
  /// `TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges`: the start marker
  /// does not stick to the previous character, the end marker does.
  int _mapTrackedOffsetThroughPlans(
    int offset,
    List<_EditPlan> sorted, {
    required bool isStart,
  }) {
    int mapped = offset;
    int shift = 0;
    for (final _EditPlan plan in sorted) {
      final int start = plan.start + shift;
      final int end = plan.end + shift;
      final int inserted = plan.text.length;
      final int deleted = end - start;
      if (mapped < start) break;
      if (mapped > end) {
        mapped += inserted - deleted;
        shift += inserted - deleted;
        continue;
      }
      if (mapped == start) {
        if (deleted > 0) {
          // Replacement/deletion: markers at the edit start stay put.
          return start;
        }
        if (!isStart) {
          // Insertion: the end marker sticks to the previous character.
          return start;
        }
        mapped = start + inserted;
        shift += inserted;
        continue;
      }
      // `start < mapped <= end`: the marker is inside the edited range.
      final int common = deleted < inserted ? deleted : inserted;
      if (common > 0) {
        final int commonEnd = start + common;
        if (mapped < commonEnd) return mapped;
        // When the replacement shrinks, a marker at the new end stays there.
        // When it grows (or is equal), the end marker falls through to
        // `mapped == end` and sticks to the end of the inserted text.
        if (mapped == commonEnd && deleted > inserted) {
          return mapped;
        }
      }
      if (mapped < end) {
        mapped = start + inserted;
        shift += inserted - deleted;
        continue;
      }
      // `mapped == end`.
      if (!isStart) {
        // The end marker sticks to the inserted text (or start of a deletion).
        return start + inserted;
      }
      mapped += inserted - deleted;
      shift += inserted - deleted;
    }
    return mapped;
  }

  int _mapOffsetThroughPlans(int offset, List<_EditPlan> sorted) {
    int delta = 0;
    for (final _EditPlan plan in sorted) {
      if (plan.start == plan.end) {
        if (offset >= plan.start) delta += plan.text.length;
        continue;
      }
      if (offset <= plan.start) break;
      if (offset >= plan.end) {
        delta += plan.text.length - (plan.end - plan.start);
        continue;
      }
      return plan.start + delta;
    }
    return offset + delta;
  }

  /// Maps every current selection through [plans] with the tracked-range
  /// semantics used by `TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges`
  /// (the start marker stays at the edit start, the end marker sticks to
  /// inserted text). Returns post-edit offsets, preserving selection direction.
  List<({int anchor, int extent})> _mapTrackedOffsetsThroughPlans(
    List<_EditPlan> plans,
  ) {
    final List<_EditPlan> sorted = List<_EditPlan>.of(plans)
      ..sort((_EditPlan a, _EditPlan b) => a.start.compareTo(b.start));
    final List<({int anchor, int extent})> result =
        <({int anchor, int extent})>[];
    for (final Selection selection in _cursors.selections) {
      final int startOffset = _document.getOffsetAt(
        selection.startLineNumber,
        selection.startColumn,
      );
      final int endOffset = _document.getOffsetAt(
        selection.endLineNumber,
        selection.endColumn,
      );
      final int mappedStart = _mapTrackedOffsetThroughPlans(
        startOffset,
        sorted,
        isStart: true,
      );
      final int mappedEnd = _mapTrackedOffsetThroughPlans(
        endOffset,
        sorted,
        isStart: false,
      );
      result.add(
        selection.isReversed()
            ? (anchor: mappedEnd, extent: mappedStart)
            : (anchor: mappedStart, extent: mappedEnd),
      );
    }
    return result;
  }

  static int _compareSelectionStarts(Selection a, Selection b) {
    int line = a.startLineNumber.compareTo(b.startLineNumber);
    if (line != 0) return line;
    int column = a.startColumn.compareTo(b.startColumn);
    if (column != 0) return column;
    line = a.endLineNumber.compareTo(b.endLineNumber);
    if (line != 0) return line;
    return a.endColumn.compareTo(b.endColumn);
  }

  /// Upstream `Range.intersectRanges(range, selection) !== null`. An empty
  /// selection at either boundary of the range intersects it.
  static bool _rangeIntersectsSelection(Range range, Selection selection) {
    bool greater(int l1, int c1, int l2, int c2) =>
        l1 > l2 || (l1 == l2 && c1 > c2);
    if (greater(
          range.startLineNumber,
          range.startColumn,
          selection.endLineNumber,
          selection.endColumn,
        ) ||
        greater(
          selection.startLineNumber,
          selection.startColumn,
          range.endLineNumber,
          range.endColumn,
        )) {
      return false;
    }
    return true;
  }

  /// `LineCommentCommand._normalizeInsertionPoint`: align the line comments of
  /// one selection so they share the smallest visible indentation (rounded
  /// down to a tab stop).
  void _normalizeLineCommentInsertionPoints(
    List<_LineCommentLineData> lines,
    int startLineNumber,
    int indentSize,
  ) {
    final int tabSize = indentSize < 1 ? 1 : indentSize;
    int minVisibleColumn = 1 << 30;
    for (int i = 0; i < lines.length; i++) {
      final _LineCommentLineData lineData = lines[i];
      if (lineData.ignore) continue;
      final String lineContent = _document.getLineContent(startLineNumber + i);
      int currentVisibleColumn = 0;
      int j = 0;
      final int lenJ = lineData.commentStrOffset;
      while (currentVisibleColumn < minVisibleColumn && j < lenJ) {
        currentVisibleColumn = _nextVisibleColumn(
          currentVisibleColumn,
          tabSize,
          lineContent.codeUnitAt(j) == 0x09,
        );
        j++;
      }
      if (currentVisibleColumn < minVisibleColumn) {
        minVisibleColumn = currentVisibleColumn;
      }
    }
    minVisibleColumn = (minVisibleColumn ~/ tabSize) * tabSize;
    for (int i = 0; i < lines.length; i++) {
      final _LineCommentLineData lineData = lines[i];
      if (lineData.ignore) continue;
      final String lineContent = _document.getLineContent(startLineNumber + i);
      int currentVisibleColumn = 0;
      int j = 0;
      final int lenJ = lineData.commentStrOffset;
      while (currentVisibleColumn < minVisibleColumn && j < lenJ) {
        currentVisibleColumn = _nextVisibleColumn(
          currentVisibleColumn,
          tabSize,
          lineContent.codeUnitAt(j) == 0x09,
        );
        j++;
      }
      lineData.commentStrOffset = currentVisibleColumn > minVisibleColumn
          ? j - 1
          : j;
    }
  }

  static int _nextVisibleColumn(
    int currentVisibleColumn,
    int indentSize,
    bool isTab,
  ) {
    if (isTab) {
      return currentVisibleColumn +
          (indentSize - (currentVisibleColumn % indentSize));
    }
    return currentVisibleColumn + 1;
  }

  /// Prepares the tracked selection used by the line-comment command:
  /// a multi-line selection ending at column 1 does not include the last
  /// line (`_moveEndPositionDown` is applied to the result afterwards).
  void _prepareLineCommentTracking(_CommentCursorPlan plan) {
    Selection s = plan.selection;
    if (s.startLineNumber < s.endLineNumber && s.endColumn == 1) {
      final int endLine = s.endLineNumber;
      s = _setSelectionEndPosition(
        s,
        endLine - 1,
        _document.getLineMaxColumn(endLine - 1),
      );
      plan.moveEndPositionDown = true;
    }
    plan.trackSelection = s;
    // Selection offsets and stickiness have to be captured while the document
    // still has its pre-command content: the cursor state is computed after
    // the buffer has already changed.
    final bool empty =
        s.selectionStartLineNumber == s.positionLineNumber &&
        s.selectionStartColumn == s.positionColumn;
    if (empty) {
      final int maxColumn = _document.getLineMaxColumn(
        s.selectionStartLineNumber,
      );
      final bool atEndOfLine = s.selectionStartColumn == maxColumn;
      plan.trackStartStick = atEndOfLine; // GrowsOnlyWhenTypingBefore
      plan.trackEndStick = atEndOfLine;
    } else {
      plan.trackStartStick = false; // NeverGrowsWhenTypingAtEdges
      plan.trackEndStick = true;
    }
    plan.trackReversed = s.isReversed();
    final int anchorOffset = _document.getOffsetAt(
      s.selectionStartLineNumber,
      s.selectionStartColumn,
    );
    final int extentOffset = _document.getOffsetAt(
      s.positionLineNumber,
      s.positionColumn,
    );
    plan.trackStartOffset = plan.trackReversed! ? extentOffset : anchorOffset;
    plan.trackEndOffset = plan.trackReversed! ? anchorOffset : extentOffset;
  }

  /// 1:1 `LineCommentCommand.getEditOperations` (line-comment branch).
  void _buildLineCommentPlanOperations(
    _CommentCursorPlan plan,
    String token, {
    required _CommentLineType type,
    required bool insertSpace,
    required bool ignoreEmptyLines,
    bool noIndent = false,
  }) {
    final Selection s = plan.trackSelection!;
    final int startLineNumber = s.startLineNumber;
    final int endLineNumber = s.endLineNumber;
    final List<_LineCommentLineData> lines = <_LineCommentLineData>[
      for (int i = 0; i <= endLineNumber - startLineNumber; i++)
        _LineCommentLineData(commentStrLength: token.length),
    ];

    bool onlyWhitespaceLines = true;
    bool shouldRemoveComments = type != _CommentLineType.forceAdd;

    // `LineCommentCommand._analyzeLines`
    // (`contrib/comment/browser/lineCommentCommand.ts:115-190`): the
    // `lineCommentNoIndent` flag (`:119`, `config?.lineCommentNoIndent ?? false`)
    // puts whitespace-only lines' offset at 0 (`:146`) and normal lines' token
    // offset at 0 instead of the first non-whitespace index (`:151`). Note
    // upstream keeps using `lineContentStartOffset` (not the offset) for the
    // token haystack test (`:155`) and for the following-space removal
    // (`:166-171`), so `insertSpace` leaves the original indentation untouched.
    for (int i = 0; i < lines.length; i++) {
      final _LineCommentLineData lineData = lines[i];
      final int lineNumber = startLineNumber + i;
      if (lineNumber == startLineNumber && plan.ignoreFirstLine) {
        lineData.ignore = true;
        continue;
      }
      final String lineContent = _document.getLineContent(lineNumber);
      final int lineContentStartOffset = _firstNonWhitespaceIndex(lineContent);
      if (lineContentStartOffset == -1) {
        lineData.ignore = ignoreEmptyLines;
        lineData.commentStrOffset = noIndent ? 0 : lineContent.length;
        continue;
      }
      onlyWhitespaceLines = false;
      lineData.ignore = false;
      lineData.commentStrOffset = noIndent ? 0 : lineContentStartOffset;
      if (shouldRemoveComments &&
          !_haystackHasNeedleAtOffset(
            lineContent,
            token,
            lineContentStartOffset,
          )) {
        if (type == _CommentLineType.toggle) {
          // Every line so far has been a line comment, but this one is not.
          shouldRemoveComments = false;
        } else if (type == _CommentLineType.forceRemove) {
          lineData.ignore = true;
        }
      }
      // Upstream `lineCommentCommand.ts:166-171`: the following-space check
      // runs whenever `shouldRemoveComments && insertSpace` (not only for
      // lines that had the token at `lineContentStartOffset`), and its offset
      // is `lineContentStartOffset + commentStrLength`, not the token offset.
      // It only lengthens the removal range, which the remove loop clamps to
      // the line end.
      if (shouldRemoveComments && insertSpace) {
        final int commentStrEndOffset =
            lineContentStartOffset + lineData.commentStrLength;
        if (commentStrEndOffset < lineContent.length &&
            lineContent.codeUnitAt(commentStrEndOffset) == 0x20) {
          lineData.commentStrLength += 1;
        }
      }
    }

    // `_analyzeLines` normalizes the token offsets so inserts line up at the
    // smallest visible indentation (`lineCommentCommand.ts:438-480`);
    // with `lineCommentNoIndent` every non-ignored offset is already 0.

    if (type == _CommentLineType.toggle && onlyWhitespaceLines) {
      // For only whitespace lines, insert comments instead of removing.
      shouldRemoveComments = false;
      for (final _LineCommentLineData lineData in lines) {
        lineData.ignore = false;
      }
    }

    if (shouldRemoveComments) {
      for (int i = 0; i < lines.length; i++) {
        final _LineCommentLineData lineData = lines[i];
        if (lineData.ignore) continue;
        final int lineNumber = startLineNumber + i;
        final int lineStart = _document.getOffsetAt(lineNumber, 1);
        final int start = lineStart + lineData.commentStrOffset;
        // Upstream edit ranges are validated and clamped to the line's max
        // column: a removal at the end of a whitespace-only line (with
        // `ignoreEmptyLines: false`) is a no-op instead of eating the newline.
        final int lineEnd = _document.getOffsetAt(
          lineNumber,
          _document.getLineMaxColumn(lineNumber),
        );
        final int end = start + lineData.commentStrLength > lineEnd
            ? lineEnd
            : start + lineData.commentStrLength;
        if (end <= start) continue;
        plan.operations.add(_CursorEditOp(start, end, ''));
      }
      return;
    }

    _normalizeLineCommentInsertionPoints(lines, startLineNumber, tabSize);
    final String afterComment = insertSpace ? ' ' : '';
    final Position cursor = s.getPosition();
    for (int i = 0; i < lines.length; i++) {
      final _LineCommentLineData lineData = lines[i];
      if (lineData.ignore) continue;
      final int lineNumber = startLineNumber + i;
      final int lineStart = _document.getOffsetAt(lineNumber, 1);
      final int insertAt = lineStart + lineData.commentStrOffset;
      final String text = token + afterComment;
      plan.operations.add(_CursorEditOp(insertAt, insertAt, text));
      // `_executeLineComments`: when the insertion lands on the active cursor
      // at the end of its line, the cursor moves after the inserted token.
      if (cursor.lineNumber == lineNumber &&
          lineData.commentStrOffset + 1 == cursor.column &&
          _document.getLineContent(lineNumber).length + 1 == cursor.column) {
        plan.deltaColumn = text.length;
      }
    }
  }

  void _commentSelection({
    bool toggle = false,
    bool addOnly = false,
    bool removeOnly = false,
  }) {
    final List<Selection> before = _cursors.selections;
    if (before.isEmpty) return;
    final _CommentLineType type = toggle
        ? _CommentLineType.toggle
        : (addOnly ? _CommentLineType.forceAdd : _CommentLineType.forceRemove);
    final ({bool insertSpace, bool ignoreEmptyLines}) options =
        _commentOptions();
    final CommentRule? rule = _commentRule();
    final String? token = rule?.lineComment;
    // `ICommentsConfiguration.lineCommentNoIndent` (`lineCommentCommand.ts:119`,
    // `config?.lineCommentNoIndent ?? false`): the object-form
    // `{comment, noIndent}` flag carried as `CommentRule.lineCommentNoIndent`.
    final bool noIndent = rule?.lineCommentNoIndent ?? false;
    final BlockCommentConfig? block = rule?.blockComment;

    final List<_CommentCursorPlan> plans = <_CommentCursorPlan>[
      for (int i = 0; i < before.length; i++)
        _CommentCursorPlan(index: i, selection: before[i]),
    ];

    // `comment.ts`: sort the selections by start and mark the first line of a
    // selection that would re-comment a line already handled by the previous
    // selection (`ignoreFirstLine`).
    final List<_CommentCursorPlan> sorted = List<_CommentCursorPlan>.of(plans)
      ..sort(
        (_CommentCursorPlan a, _CommentCursorPlan b) =>
            _compareSelectionsByStart(a.selection, b.selection),
      );
    _CommentCursorPlan? previous = sorted.isEmpty ? null : sorted.first;
    for (int i = 1; i < sorted.length; i++) {
      final _CommentCursorPlan current = sorted[i];
      if (previous != null &&
          previous.selection.endLineNumber ==
              current.selection.startLineNumber) {
        if (previous.index < current.index) {
          // prev wins
          current.ignoreFirstLine = true;
        } else {
          // curr wins
          previous.ignoreFirstLine = true;
          previous = current;
        }
      }
    }

    for (final _CommentCursorPlan plan in plans) {
      if (plan.ignoreFirstLine &&
          plan.selection.startLineNumber == plan.selection.endLineNumber) {
        // Upstream inserts a newline in place of the newline (a no-op); the
        // selection stays where it was.
        continue;
      }
      _prepareLineCommentTracking(plan);
      if (token == null || token.isEmpty) {
        // `LineCommentCommand` falls back to the block comment command when
        // the language has no line comment token.
        _buildBlockCommentPlan(
          plan,
          block,
          insertSpace: options.insertSpace,
          lineFallback: true,
        );
      } else {
        _buildLineCommentPlanOperations(
          plan,
          token,
          type: type,
          insertSpace: options.insertSpace,
          ignoreEmptyLines: options.ignoreEmptyLines,
          noIndent: noIndent,
        );
      }
    }

    _applyCommentPlans(
      plans,
      before: before,
      groupType:
          _activeCommandId ??
          (toggle
              ? 'editor.action.commentLine'
              : (addOnly
                    ? 'editor.action.addCommentLine'
                    : 'editor.action.removeCommentLine')),
    );
  }

  /// Applies the comment command's operations as one undo step and computes
  /// each cursor's resulting selection the way `CommandExecutor` does.
  bool _applyCommentPlans(
    List<_CommentCursorPlan> plans, {
    required List<Selection> before,
    required String groupType,
  }) {
    final List<_IndexedEditOp> all = <_IndexedEditOp>[];
    for (final _CommentCursorPlan plan in plans) {
      for (final _CursorEditOp op in plan.operations) {
        if (op.start == op.end && op.text.isEmpty) continue;
        all.add(_IndexedEditOp(plan.index, op.start, op.end, op.text));
      }
    }
    if (all.isEmpty) return false;

    final ({List<_IndexedEditOp> remaining, Set<int> losers}) resolved =
        _resolveOperationOverlaps(all);
    if (resolved.losers.contains(0)) return false;
    final List<_IndexedEditOp> operations =
        List<_IndexedEditOp>.of(resolved.remaining)
          ..sort((_IndexedEditOp a, _IndexedEditOp b) {
            final int byStart = a.start.compareTo(b.start);
            return byStart != 0 ? byStart : a.end.compareTo(b.end);
          });

    _prepareEditGroup(groupType);
    final List<ValidAnnotatedEditOperation> editOperations =
        <ValidAnnotatedEditOperation>[];
    for (final _IndexedEditOp op in operations) {
      final Position start = _document.getPositionAt(op.start);
      final Position end = _document.getPositionAt(op.end);
      editOperations.add(
        ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          op.text.isEmpty ? null : op.text,
          false,
          false,
          false,
        ),
      );
    }

    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, editOperations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> next = _computeCommentSelections(
          plans,
          operations,
          before,
          resolved.losers,
        );
        _setCursorStates(next);
        after = _cursors.selections;
        return after!;
      });
      if (_shouldPushUndoStopAfter(groupType)) {
        _document.pushStackElement();
        _editGroupType = null;
      }
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      after ?? _cursors.selections,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  List<Selection> _computeCommentSelections(
    List<_CommentCursorPlan> plans,
    List<_IndexedEditOp> operations,
    List<Selection> before,
    Set<int> losers,
  ) {
    final Map<int, _CommentCursorPlan> byIndex = <int, _CommentCursorPlan>{
      for (final _CommentCursorPlan plan in plans) plan.index: plan,
    };
    final List<Selection> result = <Selection>[];
    for (int index = 0; index < before.length; index++) {
      final _CommentCursorPlan? plan = byIndex[index];
      if (plan == null) {
        result.add(before[index]);
        continue;
      }
      if (losers.contains(index)) continue;
      if (plan.operations.isEmpty) {
        result.add(before[index]);
        continue;
      }
      if (plan.useBlockCursorState) {
        result.add(_blockCommentCursorState(plan, operations, before[index]));
      } else {
        result.add(_lineCommentCursorState(plan, operations, before[index]));
      }
    }
    return result;
  }

  /// Maps a range marker through the batch's edits, replicating
  /// `nodeAcceptEdit` in `common/model/intervalTree.ts` for the subset of
  /// stickiness rules used by commands. [stick] is `startStick` for a range's
  /// start and `endStick` for its end.
  int _mapTrackedMarkerThroughOperations(
    int marker,
    List<_IndexedEditOp> operations, {
    required bool stick,
  }) {
    int delta = 0;
    for (final _IndexedEditOp op in operations) {
      final int start = op.start;
      final int end = op.end;
      if (marker < start) break;
      if (marker > end) {
        delta += op.text.length - (end - start);
        continue;
      }
      final int inserted = op.text.length;
      final int deleted = end - start;
      final int common = deleted < inserted ? deleted : inserted;
      bool adjust(int m, int check, int semantics) {
        if (m < check) return true;
        if (m > check) return false;
        if (semantics == 2) return false; // ForceMove
        if (semantics == 1) return true; // ForceStay
        return stick;
      }

      bool done = false;
      int mapped = marker;
      final int semStart = deleted > 0 ? 1 : 0;
      if (adjust(marker, start, semStart)) {
        mapped = marker;
        done = true;
      }
      if (!done && common > 0) {
        final int semCommon = deleted > inserted ? 1 : 0;
        if (adjust(marker, start + common, semCommon)) {
          mapped = marker;
          done = true;
        }
      }
      if (!done) {
        if (adjust(marker, end, 0)) {
          mapped = start + inserted;
          done = true;
        }
      }
      if (!done) {
        mapped = marker + (inserted - deleted);
        if (mapped < 0) mapped = 0;
      }
      return mapped + delta;
    }
    return marker + delta;
  }

  /// `LineCommentCommand.computeCursorState`: track the selection through the
  /// batch, move the end down when the selection ended at column 1, and apply
  /// the EOL insertion delta.
  Selection _lineCommentCursorState(
    _CommentCursorPlan plan,
    List<_IndexedEditOp> operations,
    Selection original,
  ) {
    final bool reversed = plan.trackReversed ?? original.isReversed();
    final bool startStick = plan.trackStartStick ?? false;
    final bool endStick = plan.trackEndStick ?? true;
    final int rangeStartOffset =
        plan.trackStartOffset ??
        _document.getOffsetAt(
          (plan.trackSelection ?? original).positionLineNumber,
          (plan.trackSelection ?? original).positionColumn,
        );
    final int rangeEndOffset =
        plan.trackEndOffset ??
        _document.getOffsetAt(
          (plan.trackSelection ?? original).selectionStartLineNumber,
          (plan.trackSelection ?? original).selectionStartColumn,
        );
    int mappedStart = _mapTrackedMarkerThroughOperations(
      rangeStartOffset,
      operations,
      stick: startStick,
    );
    int mappedEnd = _mapTrackedMarkerThroughOperations(
      rangeEndOffset,
      operations,
      stick: endStick,
    );
    if (mappedStart > mappedEnd) mappedEnd = mappedStart;
    final Position startPos = _document.getPositionAt(mappedStart);
    final Position endPos = _document.getPositionAt(mappedEnd);
    Selection result = reversed
        ? Selection(
            endPos.lineNumber,
            endPos.column,
            startPos.lineNumber,
            startPos.column,
          )
        : Selection(
            startPos.lineNumber,
            startPos.column,
            endPos.lineNumber,
            endPos.column,
          );
    if (plan.moveEndPositionDown) {
      result = _setSelectionEndPosition(result, result.endLineNumber + 1, 1);
    }
    if (plan.deltaColumn != 0) {
      result = Selection(
        result.selectionStartLineNumber,
        result.selectionStartColumn + plan.deltaColumn,
        result.positionLineNumber,
        result.positionColumn + plan.deltaColumn,
      );
    }
    return result;
  }

  /// `BlockCommentCommand.computeCursorState`: uses the inverse edit
  /// operations of this cursor's edits.
  Selection _blockCommentCursorState(
    _CommentCursorPlan plan,
    List<_IndexedEditOp> operations,
    Selection original,
  ) {
    final List<_IndexedEditOp> pool = List<_IndexedEditOp>.of(operations);
    final List<_IndexedEditOp> mine = <_IndexedEditOp>[];
    for (final _CursorEditOp op in plan.operations) {
      if (op.start == op.end && op.text.isEmpty) continue;
      final int index = pool.indexWhere(
        (_IndexedEditOp candidate) =>
            candidate.major == plan.index &&
            candidate.start == op.start &&
            candidate.end == op.end &&
            candidate.text == op.text,
      );
      if (index >= 0) mine.add(pool.removeAt(index));
    }
    if (mine.isEmpty) return original;
    final List<({int start, int end})> inverseRanges =
        <({int start, int end})>[];
    for (final _IndexedEditOp target in mine) {
      int delta = 0;
      int postStart = target.start;
      for (final _IndexedEditOp op in operations) {
        if (identical(op, target)) {
          postStart = target.start + delta;
          break;
        }
        delta += op.text.length - (op.end - op.start);
      }
      inverseRanges.add((
        start: postStart,
        end: postStart + target.text.length,
      ));
    }
    if (inverseRanges.length == 2) {
      final Position anchor = _document.getPositionAt(inverseRanges[0].end);
      final Position extent = _document.getPositionAt(inverseRanges[1].start);
      return Selection(
        anchor.lineNumber,
        anchor.column,
        extent.lineNumber,
        extent.column,
      );
    }
    final String? usedEndToken = plan.usedEndToken;
    final int deltaColumn = usedEndToken != null ? -usedEndToken.length - 1 : 0;
    final int documentLength = _document.getValue().length;
    int offset = inverseRanges.first.end + deltaColumn;
    if (offset < 0) offset = 0;
    if (offset > documentLength) offset = documentLength;
    return Selection.collapsed(_document.getPositionAt(offset));
  }

  /// Executes one batch of per-cursor edit commands with upstream
  /// `CommandExecutor.executeCommands` semantics:
  ///
  ///  * operations are grouped by the cursor that produced them;
  ///  * when two cursors' operations overlap, the cursor with the larger index
  ///    loses and all of its operations are dropped (if the primary cursor
  ///    loses, the whole batch is ignored);
  ///  * cursors whose commands produced no operation keep their pre-command
  ///    selection;
  ///  * the resulting selection list follows the original cursor order, so
  ///    the primary cursor stays first before normalization.
  ///
  /// The batch is wrapped in explicit undo stops, matching the
  /// `pushUndoStop()` before/after each upstream action.
  bool _executePerCursorEdits(
    List<_CursorEditCommand> commands, {
    required String groupType,
  }) {
    if (commands.isEmpty) return false;
    // pushUndoStop() before the command batch: close any open typing group.
    _document.pushStackElement();
    _editGroupType = null;

    final List<_IndexedEditOp> all = <_IndexedEditOp>[];
    for (final _CursorEditCommand command in commands) {
      for (final _CursorEditOp op in command.operations) {
        if (op.start == op.end && op.text.isEmpty) {
          // Upstream `addEditOperation` drops an empty-range, empty-text edit.
          continue;
        }
        all.add(_IndexedEditOp(command.cursorIndex, op.start, op.end, op.text));
      }
    }
    if (all.isEmpty) return false;

    final ({List<_IndexedEditOp> remaining, Set<int> losers}) resolved =
        _resolveOperationOverlaps(all);
    final List<_IndexedEditOp> remaining = resolved.remaining;
    final Set<int> losers = resolved.losers;
    if (losers.contains(0)) {
      // "These commands are very messed up": upstream ignores the batch.
      return false;
    }

    final List<_IndexedEditOp> operations = List<_IndexedEditOp>.of(remaining)
      ..sort((_IndexedEditOp a, _IndexedEditOp b) {
        final int byStart = a.start.compareTo(b.start);
        return byStart != 0 ? byStart : a.end.compareTo(b.end);
      });

    final List<Selection> before = _cursors.selections;
    // Selections are installed inside the cursor-state callback, after the
    // buffer mutation, because a collapse offset has to be resolved against
    // the post-edit document.
    final List<Selection?> fixedStates = List<Selection?>.filled(
      before.length,
      null,
    );
    final List<int?> collapseOffsets = List<int?>.filled(before.length, null);
    for (int index = 0; index < before.length; index++) {
      _CursorEditCommand? command;
      for (final _CursorEditCommand candidate in commands) {
        if (candidate.cursorIndex == index) {
          command = candidate;
          break;
        }
      }
      if (command == null) {
        // Upstream leaves the pre-command selection in place.
        continue;
      }
      final bool hasOperations =
          !losers.contains(index) &&
          command.operations.any(
            (_CursorEditOp op) => !(op.start == op.end && op.text.isEmpty),
          );
      if (!hasOperations) {
        continue;
      }
      if (command.fixedCursorState != null) {
        fixedStates[index] = command.fixedCursorState;
      } else if (command.collapseAtPreEditOffset != null) {
        collapseOffsets[index] = _mapOffsetThroughIndexedOps(
          command.collapseAtPreEditOffset!,
          operations,
        );
      }
    }

    final List<ValidAnnotatedEditOperation> documentOperations =
        <ValidAnnotatedEditOperation>[];
    for (final _IndexedEditOp op in operations) {
      final Position start = _document.getPositionAt(op.start);
      final Position end = _document.getPositionAt(op.end);
      documentOperations.add(
        ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          op.text.isEmpty ? null : op.text,
          false,
          false,
          false,
        ),
      );
    }

    _prepareEditGroup(groupType);
    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, documentOperations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> afterSelections = <Selection>[];
        for (int index = 0; index < before.length; index++) {
          final Selection? fixed = fixedStates[index];
          final int? collapseOffset = collapseOffsets[index];
          if (fixed != null) {
            afterSelections.add(fixed);
          } else if (collapseOffset != null) {
            afterSelections.add(
              Selection.collapsed(_document.getPositionAt(collapseOffset)),
            );
          } else {
            afterSelections.add(before[index]);
          }
        }
        _setCursorStates(afterSelections);
        after = _cursors.selections;
        return after;
      });
      if (_shouldPushUndoStopAfter(groupType)) {
        _document.pushStackElement();
        _editGroupType = null;
      }
    } finally {
      _suspendModelSync = false;
    }
    final List<Selection> resulting = after ?? _cursors.selections;
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      resulting,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  /// Replicates `CommandExecutor._getLoserCursorMap` (cursor.ts): sort the
  /// operations by range end descending, then repeatedly resolve the first
  /// overlap by dropping every operation of the higher-indexed cursor
  /// involved. Returns the surviving operations and the losing cursor set.
  ({List<_IndexedEditOp> remaining, Set<int> losers}) _resolveOperationOverlaps(
    List<_IndexedEditOp> all,
  ) {
    final List<_IndexedEditOp> remaining = List<_IndexedEditOp>.of(all)
      ..sort((_IndexedEditOp a, _IndexedEditOp b) {
        final int byEnd = b.end.compareTo(a.end);
        return byEnd != 0 ? byEnd : b.start.compareTo(a.start);
      });
    final Set<int> losers = <int>{};
    int i = 1;
    while (i < remaining.length) {
      final _IndexedEditOp previous = remaining[i - 1];
      final _IndexedEditOp current = remaining[i];
      // Range.getStartPosition(previous).isBefore(Range.getEndPosition(current))
      if (previous.start < current.end) {
        final int loserMajor = previous.major > current.major
            ? previous.major
            : current.major;
        losers.add(loserMajor);
        for (int j = 0; j < remaining.length; j++) {
          if (remaining[j].major == loserMajor) {
            remaining.removeAt(j);
            if (j < i) i--;
            j--;
          }
        }
        // Mirrors the for-loop's `if (i > 0) i--;` followed by `i++`: net
        // unchanged for i > 0, and i becomes 1 when it had reached 0.
        if (i > 0) i--;
        i++;
        continue;
      }
      i++;
    }
    return (remaining: remaining, losers: losers);
  }

  /// Maps a pre-edit offset through a sorted, non-overlapping operation list.
  /// Used to collapse a delete command's cursor onto the post-edit start of
  /// its deleted range.
  int _mapOffsetThroughIndexedOps(int offset, List<_IndexedEditOp> operations) {
    int delta = 0;
    for (final _IndexedEditOp op in operations) {
      if (op.start == op.end) {
        if (offset >= op.start) delta += op.text.length;
        continue;
      }
      if (offset <= op.start) break;
      if (offset >= op.end) {
        delta += op.text.length - (op.end - op.start);
        continue;
      }
      return op.start + delta;
    }
    return offset + delta;
  }

  /// Applies the mirror edits of a linked-editing sync pass as one model edit.
  ///
  /// Mirrors upstream's `executeEdits('linkedEditing', edits)`:
  ///  * it does not push an undo stop, so the mirror edits join the open undo
  ///    group of the edit that triggered them (typing, delete, ...);
  ///  * the cursor/selection is mapped through the mirror edits instead of
  ///    being moved to an edit position;
  ///  * the resulting content change is reported as user-initiated so hosts
  ///    observe the final text after synchronization.
  Future<void> _applyLinkedEditingMirrorEdits(
    List<LinkedEditingMirrorEdit> edits,
  ) async {
    if (edits.isEmpty) return;
    final List<Selection> before = _cursors.selections;
    final String oldValue = _document.getValue();
    final List<ValidAnnotatedEditOperation> operations =
        <ValidAnnotatedEditOperation>[];
    final List<DocumentContentChange> changes = <DocumentContentChange>[];
    for (final LinkedEditingMirrorEdit edit in edits) {
      final int startOffset = _document.getOffsetAt(
        edit.range.startLineNumber,
        edit.range.startColumn,
      );
      final int endOffset = _document.getOffsetAt(
        edit.range.endLineNumber,
        edit.range.endColumn,
      );
      operations.add(
        ValidAnnotatedEditOperation(
          null,
          edit.range,
          edit.text.isEmpty ? null : edit.text,
          false,
          false,
          false,
        ),
      );
      changes.add(
        DocumentContentChange(
          range: edit.range,
          rangeOffset: startOffset,
          rangeLength: endOffset - startOffset,
          text: edit.text,
        ),
      );
    }
    final bool previousUserCommandActive = _userCommandActive;
    _userCommandActive = true;
    // `linkedEditing.ts:244-249` — the contribution saves
    // `getPrevEditOperationType()` around its
    // `editor.executeEdits('linkedEditing', edits)` and restores it right
    // after. `Cursor.executeEdits` (`cursor.ts:475-515`) never writes the
    // field itself; without the save/restore the `cursor.ts:255` content
    // reset (the port's `_handleDocumentChanged` below, reached because this
    // batch is not wrapped in `_suspendModelSync`) would record `Other` for
    // a mirror sync and make the next keystroke consult a stale type.
    final EditOperationType prevEditOperationType = _prevEditOperationType;
    try {
      _document.pushEditOperations(before, operations, (
        List<IValidEditOperation> inverse,
      ) {
        final List<Selection> mapped = _mapSelectionsThroughChanges(
          before,
          oldValue,
          changes,
        );
        _setCursorStates(mapped);
        return _cursors.selections;
      });
      _prevEditOperationType = prevEditOperationType;
    } finally {
      _userCommandActive = previousUserCommandActive;
    }
  }

  /// Applies several non-overlapping user edits as one undo element and
  /// collapses every cursor onto [ _EditPlan.caretBase ] plus the delta of
  /// earlier edits. Used by delete/cut/paste; multi-cursor editing (M5) will
  /// reuse the same engine.
  bool _applyUserEditPlans(
    List<_EditPlan> plans, {
    String? groupType,
    List<Selection>? resultingSelections,
    List<({int anchor, int extent})>? resultingOffsets,
    List<Selection> Function(List<Selection> selections)? adjustSelections,
    bool pushUndoStopBefore = false,
    EditOperationResult? editOperationResult,
  }) {
    // Upstream `_executeEditOperation` pushes before
    // `CommandExecutor.executeCommands` (`cursor.ts:361`) no matter what the
    // commands turn out to do, so a supplied result is honoured even when the
    // batch carries no plan at all. With no result nothing here runs and the
    // group-type heuristic below decides, exactly as before.
    if (editOperationResult?.shouldPushStackElementBefore ?? false) {
      _document.pushStackElement();
      _editGroupType = null;
    }
    if (plans.isEmpty) return false;
    final String resolvedGroupType = groupType ?? _activeCommandId ?? 'command';
    if (pushUndoStopBefore) {
      // Upstream `FormattingEdit.execute(..., addUndoStops: true)` calls
      // `pushUndoStop()` before the edit batch, closing any open typing group.
      _document.pushStackElement();
      _editGroupType = null;
    } else if (editOperationResult == null) {
      _prepareEditGroup(resolvedGroupType);
    }
    final List<Selection> before = _cursors.selections;
    final List<ValidAnnotatedEditOperation> operations =
        <ValidAnnotatedEditOperation>[];
    for (final _EditPlan plan in plans) {
      final Position start = _document.getPositionAt(plan.start);
      final Position end = _document.getPositionAt(plan.end);
      operations.add(
        ValidAnnotatedEditOperation(
          null,
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          plan.text.isEmpty ? null : plan.text,
          false,
          false,
          false,
        ),
      );
    }
    // Compute each plan's final caret offset: its own base plus the delta of
    // edits that start before it.
    final List<int> order = List<int>.generate(plans.length, (int i) => i)
      ..sort((int a, int b) => plans[a].start.compareTo(plans[b].start));
    final List<int> resultingAnchors = List<int>.filled(plans.length, 0);
    final List<int> resultingExtents = List<int>.filled(plans.length, 0);
    int earlierDelta = 0;
    for (final int index in order) {
      resultingAnchors[index] = plans[index].caretBase + earlierDelta;
      resultingExtents[index] =
          (plans[index].caretExtentBase ?? plans[index].caretBase) +
          earlierDelta;
      earlierDelta +=
          plans[index].text.length - (plans[index].end - plans[index].start);
    }

    List<Selection>? after;
    _suspendModelSync = true;
    try {
      _document.pushEditOperations(before, operations, (
        List<IValidEditOperation> inverse,
      ) {
        List<Selection> selections =
            resultingSelections ??
            <Selection>[
              if (resultingOffsets != null)
                for (final ({int anchor, int extent}) offsets
                    in resultingOffsets)
                  _selectionFromOffsets(offsets.anchor, offsets.extent)
              else
                for (int i = 0; i < resultingAnchors.length; i++)
                  _selectionFromOffsets(
                    resultingAnchors[i],
                    resultingExtents[i],
                  ),
            ];
        if (adjustSelections != null) {
          selections = adjustSelections(selections);
        }
        _setCursorStates(selections);
        after = _cursors.selections;
        return after;
      });
      // `cursor.ts:386` — the batch's `if (result)`: record the operation
      // type after the commands ran and before `cursor.ts:389`'s trailing
      // push. This function only reaches here with at least one plan (the
      // `plans.isEmpty` return above is upstream's `null` result for a batch
      // that produced no operation, `cursor.ts:789-796`), so the port's
      // `result` is always truthy here — exactly upstream's gate.
      //
      // No supplied [editOperationResult] means this batch is the port's
      // `Cursor.executeCommand` / `Cursor.executeCommands` seam: upstream
      // wraps both in `new EditOperationResult(EditOperationType.Other, …)`
      // (`cursor.ts:630-633`, `:641-644`) and `Cursor.cut` in
      // `DeleteOperations.cut`'s `EditOperationType.Other`
      // (`cursorDeleteOperations.ts:291-293`), so `Other` is what such a
      // batch records — the paste producers too
      // (`cursorTypeEditOperations.ts:729`, `:770`, `:797`). A caller that
      // *does* supply a result models a producer carrying its own
      // `EditOperationResult.type`; those record the field themselves right
      // after this call, the way `coreCommands.ts:2068`/`:2092` set
      // `DeletingLeft`/`DeletingRight` *after* `editor.executeCommands`.
      if (editOperationResult == null) {
        _prevEditOperationType = EditOperationType.other;
      }
      // Upstream editing commands (paste/cut/comment/lines operations/...)
      // call `pushUndoStop` both before and after the edit so consecutive
      // identical commands are separate undo steps. Typing and deletion
      // commands stay in their open group.
      // `cursor.ts:389` — the `After` flag owns the trailing push when a
      // result is supplied; otherwise the port's per-group-type table keeps
      // deciding it.
      if (editOperationResult != null
          ? editOperationResult.shouldPushStackElementAfter
          : _shouldPushUndoStopAfter(resolvedGroupType)) {
        _document.pushStackElement();
        _editGroupType = null;
      }
    } finally {
      _suspendModelSync = false;
    }
    final bool selectionChanged = !Selection.selectionsArrEqual(
      before,
      after ?? _cursors.selections,
    );
    _emit(content: true, selection: selectionChanged, userInitiated: true);
    return true;
  }

  bool _shouldPushUndoStopAfter(String groupType) {
    switch (groupType) {
      case 'typing':
      case 'deleteLeft':
      case 'deleteRight':
      case 'deleteWordLeft':
      case 'deleteWordRight':
      case 'tab':
      case 'editor.action.insertNewline':
        return false;
      default:
        return true;
    }
  }

  void _selectAll() {
    final List<Selection> before = _cursors.selections;
    final int lastLine = _document.getLineCount();
    _setCursorStates(<Selection>[
      Selection(1, 1, lastLine, _document.getLineMaxColumn(lastLine)),
    ]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _cancelSelection() {
    if (_cursors.selections.isEmpty) return;
    _document.pushStackElement();
    final Position active = _cursors.primarySelection.getPosition();
    final List<Selection> before = _cursors.selections;
    _setCursorStates(<Selection>[Selection.collapsed(active)]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  void _removeSecondaryCursors() {
    if (_cursors.length <= 1) return;
    _document.pushStackElement();
    final List<Selection> before = _cursors.selections;
    _setCursorStates(<Selection>[_cursors.primarySelection]);
    if (!Selection.selectionsArrEqual(before, _cursors.selections)) {
      _emit(selection: true, userInitiated: _userCommandActive);
    }
  }

  @override
  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
    MonacoCommandMetadata? metadata,
  }) {
    if (metadata != null && metadata.id != id) {
      throw ArgumentError.value(
        metadata.id,
        'metadata',
        'MonacoCommandMetadata.id must match the registered command id '
            '($id).',
      );
    }
    _register(id, handler, allowReadOnly: allowReadOnly);
    if (metadata != null) {
      _customMetadata[id] = metadata;
    }
  }

  @override
  bool unregisterCommand(String id) {
    if (_disposed) return false;
    final bool removed = _commands.remove(id) != null;
    _customMetadata.remove(id);
    return removed;
  }

  void _register(
    String id,
    MonacoEditorCommandHandler handler, {
    required bool allowReadOnly,
  }) {
    _commands[id] = _CommandEntry(handler, allowReadOnly: allowReadOnly);
  }

  @override
  bool executeCommand(String id, [Object? argument]) {
    _checkNotDisposed();
    final _CommandEntry? entry = _commands[id];
    if (entry == null) return false;
    if (readOnly && !entry.allowReadOnly) {
      // Upstream editing actions carry the `writable` precondition, which
      // suppresses them; editing attempts that do reach the cursor layer fire
      // `onDidAttemptReadOnlyEdit`. Firing here covers the command path on a
      // read-only model so the readOnlyMessage overlay appears.
      _notifyAttemptReadOnlyEdit();
      return false;
    }
    _userCommandActive = true;
    final String? previousCommand = _activeCommandId;
    _activeCommandId = id;
    try {
      entry.handler(argument);
    } finally {
      _userCommandActive = false;
      _activeCommandId = previousCommand;
    }
    return true;
  }

  /// Starts/closes undo groups by operation type, mirroring Monaco's
  /// `shouldPushStackElementBetween`: typing and a following delete are two
  /// undo steps, while consecutive operations of the same type merge.
  void _prepareEditGroup(String type) {
    if (_editGroupType != null && _editGroupType != type) {
      _document.pushStackElement();
    }
    _editGroupType = type;
  }

  /// 1:1: `getTypingOperation`
  /// (`cursorTypeEditOperations.ts:1015-1020`) — the
  /// [EditOperationType] a typing edit of [typedText] records, given the
  /// previous operation type.
  EditOperationType _getTypingOperation(
    String typedText,
    EditOperationType previousTypingOperation,
  ) {
    if (typedText == ' ') {
      return previousTypingOperation ==
                  EditOperationType.typingFirstSpace ||
              previousTypingOperation ==
                  EditOperationType.typingConsecutiveSpace
          ? EditOperationType.typingConsecutiveSpace
          : EditOperationType.typingFirstSpace;
    }
    return EditOperationType.typingOther;
  }

  /// 1:1: `isTypingOperation` (`cursorTypeEditOperations.ts:1042-1046`).
  static bool _isTypingOperation(EditOperationType type) =>
      type == EditOperationType.typingOther ||
      type == EditOperationType.typingFirstSpace ||
      type == EditOperationType.typingConsecutiveSpace;

  /// 1:1: `normalizeOperationType`
  /// (`cursorTypeEditOperations.ts:1036-1040`).
  static Object _normalizeOperationType(EditOperationType type) =>
      (type == EditOperationType.typingConsecutiveSpace ||
              type == EditOperationType.typingFirstSpace)
          ? 'space'
          : type;

  /// 1:1: `shouldPushStackElementBetween`
  /// (`cursorTypeEditOperations.ts:1022-1034`) — the undo stop between two
  /// operation types.
  ///
  /// The port's `_editGroupType` approximates this while it holds the open
  /// group, but every `pushStackElement` clears it while upstream's
  /// `prevEditOperationType` survives (`cursor.ts:386` is the only write on
  /// the edit path). Right after such a push the typing dispatch therefore
  /// consults this rule with [_prevEditOperationType] instead of the tag —
  /// the G7 state machine — and it also consults it while the tag holds the
  /// open `'typing'` group, because the group-type merge cannot express the
  /// `TypingFirstSpace` splits (`cursorTypeEditOperations.ts:1027`,
  /// `:1031-1033`).
  bool _shouldPushStackElementBetween(
    EditOperationType previousTypingOperation,
    EditOperationType typingOperation,
  ) {
    if (_isTypingOperation(previousTypingOperation) &&
        !_isTypingOperation(typingOperation)) {
      // Always set an undo stop before non-type operations
      return true;
    }
    if (previousTypingOperation == EditOperationType.typingFirstSpace) {
      // `abc |d`: No undo stop; `abc  |d`: Undo stop
      return false;
    }
    // Insert undo stop between different operation types
    return _normalizeOperationType(previousTypingOperation) !=
        _normalizeOperationType(typingOperation);
  }

  // ---------------------------------------------------------------------------
  // Listeners / dispose
  // ---------------------------------------------------------------------------

  @override
  void addListener(MonacoEditorListener listener) {
    _checkNotDisposed();
    _listeners.add(listener);
  }

  @override
  void removeListener(MonacoEditorListener listener) {
    _listeners.remove(listener);
  }

  void _emit({
    bool content = false,
    bool selection = false,
    bool options = false,
    bool language = false,
    bool decorations = false,
    bool markers = false,
    bool inspectTokens = false,
    bool model = false,
    bool userInitiated = false,
  }) {
    // `MessageController` closes on cursor position change and model change.
    if (_messageController.isVisible &&
        (content || selection || options || language || model)) {
      _messageController.closeMessage();
    }
    if (!content &&
        !selection &&
        !options &&
        !language &&
        !decorations &&
        !markers &&
        !inspectTokens &&
        !model) {
      return;
    }
    if (content) {
      // Content edits clear cursor history (`cursorUndo` only spans pure
      // selection navigation, matching upstream `cursorUndo.ts`).
      _cursorUndoStack.clear();
      _cursorRedoStack.clear();
      _lastCursorSelection = _cursors.selections;
      _columnSelectData = null;
      _columnSelectLastSelections = null;
      _pruneAutoClosedPairs();
    } else if (selection) {
      _pruneAutoClosedPairs();
      final List<Selection> current = _cursors.selections;
      if (!_replayingCursorHistory &&
          !Selection.selectionsArrEqual(_lastCursorSelection, current)) {
        _pushCursorHistory(_lastCursorSelection);
      }
      _lastCursorSelection = current;
      if (!_preserveColumnSelectData) {
        _columnSelectData = null;
        _columnSelectLastSelections = null;
      }
    }
    // Smart select forgets its range stack when a cursor moves
    // (`SmartSelectController._selectionListener`).
    if (content || selection) _forgetSmartSelectStateIfCursorMoved();
    // `contrib/gotoError`: the cursor listener resets the marker index once
    // the cursor leaves the selected marker, so the next navigation re-anchors
    // at the new cursor position. Runs before listeners are notified.
    if (selection) _markerNavigation.handleCursorChanged();
    final MonacoEditorChange change = MonacoEditorChange(
      content: content,
      selection: selection,
      options: options,
      language: language,
      decorations: decorations,
      markers: markers,
      inspectTokens: inspectTokens,
      model: model,
      userInitiated: userInitiated,
    );
    // Word highlighting reacts to content/selection/option changes. It may
    // synchronously clear or start a query; any synchronous decoration change
    // re-enters `_emit(decorations: true)` and reaches listeners before this
    // event, while async results arrive later through the same callback.
    _wordHighlighter.handleChange(change);
    // Linked editing handles option/language/selection changes here; content
    // changes were already delivered through `_handleDocumentChanged`.
    _linkedEditing.handleChange(change);
    // `SnippetController2` listens to `onDidChangeCursorSelection` (selection
    // changes, `snippetController2.ts:227`), `onDidChangeModel` (`:226`) and
    // the flush content change (`:225`): every one of those re-runs
    // `_updateState` (`:230-261`).
    _updateSnippetStateOnChange(change);
    // Copy: a listener may add/remove listeners while handling the event.
    for (final MonacoEditorListener listener in List<MonacoEditorListener>.of(
      _listeners,
    )) {
      listener(change);
    }
  }

  /// `SnippetController2._doInsert`'s listeners (`snippetController2.ts:225-227`):
  /// `onDidChangeModelContent(e => e.isFlush && this.cancel())`,
  /// `onDidChangeModel(() => this.cancel())` and
  /// `onDidChangeCursorSelection(() => this._updateState())`. The port has no
  /// content listener installed by the session, so the session's own
  /// `_cancelSnippetSession` on the other paths is not repeated here; a plain
  /// content edit (typing into a placeholder) keeps the session, a content
  /// change that also moves the selection and the model switch re-run
  /// `_updateState` (the undo back-to-before comparison lives there).
  ///
  /// Like upstream `_doInsert` clearing `_snippetListener` while the insertion
  /// is in flight (`snippetController2.ts:140-142`), no state update runs
  /// while a snippet insertion is applying its edits or moving the selection
  /// (`_snippetStateUpdatesSuspended > 0`).
  void _updateSnippetStateOnChange(MonacoEditorChange change) {
    final SnippetSession? session = _snippetSession;
    if (session == null) return;
    if (_snippetStateUpdatesSuspended > 0) return;
    // The session's own `next()`/`previous()`/`merge()`/`chooseOption()`
    // selection moves are not external selection changes: the port keeps
    // `next()`'s contract that arriving at the final group leaves it active
    // (the controller's Tab handler cancels that session itself, see
    // `_insertTab`/`_changeLineIndent`).
    if (session.isSelectingPlaceholder) {
      // Upstream's `onDidChangeCursorSelection` listener still runs
      // `_updateState` while the session moves the selection itself
      // (`snippetController2.ts:227,319-322`), so its `_handleChoice` tail
      // (`:261-296`) fires for every tab-stop move. The port only skips the
      // cancel evaluation here (see [isSelectingPlaceholder]); the choice
      // state must still be re-evaluated, or tabbing into a choice would
      // never open the picker.
      _handleChoice();
      return;
    }
    if (!change.model && !change.selection && !change.content) return;
    _updateSnippetState();
  }

  /// Port of upstream `SnippetController2._updateState` (`snippetController2.ts:230-261`)
  /// for the controller-owned session (`_snippetSession`). Upstream cancels
  /// when:
  ///
  ///  * there is no session or the editor has no model (`:231-234`) — the port
  ///    controller always wraps a [Document], so the `hasModel` guard is the
  ///    null-document check `_snippetSession == null`;
  ///  * the model's alternative version id equals the id recorded when the
  ///    session started (`:236-240`, `_modelVersionId`) — undo back to the
  ///    "before" state cancels snippet mode;
  ///  * the session has no placeholder (`:242-246`) — plain-text snippets
  ///    never stay in snippet mode;
  ///  * the final tab-stop group is active or the selections are no longer
  ///    within the placeholder groups (`:248-251`); upstream also calls
  ///    `pushStackElement()` (`:249`) so the next undo cannot merge into the
  ///    snippet edit group.
  ///
  /// Otherwise the session is in snippet mode; the context keys are derived
  /// from [SnippetSession.modeState] and the choice state from
  /// [SnippetSession.activeChoices] (the `_handleChoice` flag), and nothing
  /// changes.
  void _updateSnippetState() {
    final SnippetSession? session = _snippetSession;
    if (session == null) return;
    // `:236-240`: undo back to the "before" state cancels snippet mode.
    if (_snippetModelVersionId >= 0 &&
        _snippetModelVersionId == _document.getAlternativeVersionId()) {
      _cancelSnippetSession(session);
      return;
    }
    // `:242-246`: plain-text snippets never stay in snippet mode.
    if (!session.hasPlaceholder) {
      _cancelSnippetSession(session);
      return;
    }
    // `:248-251`: the final tab-stop group is active or the selections left
    // the placeholder groups; push the stack element before cancelling.
    if (session.isAtLastPlaceholder ||
        !session.isSelectionWithinPlaceholders()) {
      _document.pushStackElement();
      _cancelSnippetSession(session);
      return;
    }
    // `:253-258`: still in snippet mode; the port's `modeState` derives the
    // same context keys and `activeChoices` is the `_handleChoice` flag.
    _handleChoice();
  }

  /// Port of upstream `SnippetController2.cancel` (`snippetController2.ts:296-315`)
  /// for the controller-owned session: dispose the session, clear the holder
  /// and reset `_modelVersionId` (`:306-308`).
  void _cancelSnippetSession(SnippetSession session) {
    if (!identical(_snippetSession, session)) return;
    _snippetSession = null;
    _snippetModelVersionId = -1;
    _clearChoiceCompletions();
    session.dispose();
  }

  /// Port of upstream `SnippetController2._handleChoice`
  /// (`snippetController2.ts:261-296`), which `_updateState` runs after its
  /// cancel checks (`:258`) and `next()` / `prev()` run after their move
  /// (`:319-322`).
  ///
  ///  * no session, no `snippetChoiceCompletions` holder or no active choice
  ///    (`:266-274`) -> unregister the provider and forget the last choice;
  ///    the port derives `inSnippetChoice` live from `SnippetSession.modeState`
  ///    instead of resetting a context key;
  ///  * a choice is active (`:275-280`) -> make sure the provider is
  ///    registered (`enable()`, `:281`) and, only when the choice *instance*
  ///    changed (`_currentChoice !== activeChoice.choice`, `:277`), queue
  ///    `showSimpleSuggestions` through
  ///    [onShowSnippetChoiceSuggestions] (upstream `queueMicrotask`, `:282-287`).
  void _handleChoice() {
    final SnippetChoiceCompletions? choiceCompletions = _choiceCompletions;
    final SnippetSession? session = _snippetSession;
    if (session == null ||
        choiceCompletions == null ||
        !session.modeState.inSnippetMode) {
      choiceCompletions?.disable();
      _currentChoice = null;
      return;
    }
    final SnippetChoice? activeChoice = choiceCompletions.activeChoice;
    if (activeChoice == null || activeChoice.options.isEmpty) {
      choiceCompletions.disable();
      _currentChoice = null;
      return;
    }
    if (identical(_currentChoice, activeChoice.options)) return;
    _currentChoice = activeChoice.options;
    choiceCompletions.enable();
    final void Function()? onShow = _onShowSnippetChoiceSuggestions;
    if (onShow == null) return;
    // `queueMicrotask(() => showSimpleSuggestions(...))` (`:282-287`): the
    // suggest request must not run while the snippet is still moving the
    // selection. Upstream fires it unconditionally once queued, so a session
    // cancelled in between still asks for suggestions (which then resolve to
    // an empty list); the port does the same.
    Future<void>.microtask(onShow);
  }

  /// Upstream `cancel()`'s snippet-choice cleanup
  /// (`snippetController2.ts:301-303`): `_currentChoice = undefined` plus the
  /// registration dispose that `_snippetListener.clear()` performs for the
  /// registration `enable()` pushed into it (`:211`). The holder itself is
  /// dropped too, because upstream rebuilds it on every `_doInsert`
  /// (`:165-220`) and a stale `isRegistered` would block a later `enable()`.
  void _clearChoiceCompletions() {
    _choiceCompletions?.disable();
    _choiceCompletions = null;
    _currentChoice = null;
  }

  /// Upstream `snippetController2.ts:165-220`: build the
  /// `snippetChoiceCompletions` holder once the current session (fresh or
  /// merged) is installed and has a choice placeholder. The holder reads the
  /// session through `_snippetSession`, so it always serves the live one.
  void _syncChoiceCompletions() {
    final SnippetSession? session = _snippetSession;
    if (session == null || !session.hasChoice) return;
    _choiceCompletions ??= SnippetChoiceCompletions(
      controller: this,
      session: () => _snippetSession,
    );
  }

  void _checkNotDisposed() {
    if (_disposed) {
      throw StateError('MonacoEditorController has been disposed.');
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    MonacoTabFocus.instance.removeListener(_handleGlobalTabFocusChanged);
    _pendingUnusualLineTerminatorsPrompt = null;
    _document.removeDecorationListener(_handleModelDecorationsChanged);
    _wordHighlighter.dispose();
    _linkedEditing.dispose();
    _markerNavigation.dispose();
    _inPlaceReplaceHighlightTimer?.cancel();
    _inPlaceReplaceHighlightTimer = null;
    _inPlaceReplaceHighlight = null;
    _inspectTokensVisible = false;
    final void Function(TokenizationSupportChangedEvent)? tokenizationListener =
        _tokenizationChangeListener;
    if (tokenizationListener != null) {
      _tokenizationRegistry?.removeChangeListener(tokenizationListener);
    }
    _tokenizationChangeListener = null;
    final String? anchorId = _selectionAnchorDecorationId;
    _selectionAnchorDecorationId = null;
    if (anchorId != null) {
      // Remove the tracked range from an externally owned model too.
      _document.deltaDecorations(<String>[anchorId], const <DecorationSpec>[]);
    }
    _snippetSession?.dispose();
    _snippetSession = null;
    _snippetModelVersionId = -1;
    _clearChoiceCompletions();
    _smartSelectState = null;
    _smartSelectPositions = null;
    _cursorConfiguration?.dispose();
    _cursorConfiguration = null;
    _languageConfigurationSubscription?.call();
    _languageConfigurationSubscription = null;
    if (_ownsLanguageConfigurationService) {
      _languageConfigurationService.dispose();
    }
    _languageConfigurationListeners.clear();
    _viewModel?.model.tokenization.unbindLanguageConfigurationRegistry();
    _viewModel = null;
    _disposed = true;
    _listeners.clear();
    _commands.clear();
    _customMetadata.clear();
    _attemptReadOnlyEditListeners.clear();
    _announcementListeners.clear();
    _reachedMaxCursorCountListeners.clear();
    _messageController.dispose();
    _document.removeContentListener(_documentListener);
    if (_ownsDocument) _document.dispose();
  }
}

enum _ColumnSelectDirection { up, down, left, right }

/// Per-cursor state for one `moveLinesUp/Down` command batch. Mirrors the
/// bookkeeping `MoveLinesCommand` keeps between `getEditOperations` and
/// `computeCursorState`.
class _MoveLinesCursorPlan {
  _MoveLinesCursorPlan({required this.originalSelection});

  final Selection originalSelection;

  /// Moving past a document edge: no edits, selection tracked through any
  /// other cursors' edits.
  bool skipped = false;

  /// Original selection ended at column 1 on a later line, so upstream tracks
  /// the normalised selection and expands the end down one line afterwards.
  bool moveEndPositionDown = false;

  /// `_moveEndLineSelectionShrink`.
  bool shrink = false;

  bool reversed = false;
  bool empty = false;
  bool atLineMaxColumn = false;
  int trackedStartOffset = 0;
  int trackedEndOffset = 0;
  int normalizedStartLine = 1;
  int normalizedEndLine = 1;
  int normalizedEndColumn = 1;

  final List<_EditPlan> edits = <_EditPlan>[];
}

/// Indentation context for `AutoIndentOnPaste`
/// (`contrib/indentation/browser/indentation.ts`).
///
/// Ports the two helpers the contribution calls — `getInheritIndentForLine`
/// and `getGoodIndentForLine` (`common/languages/autoIndent.ts`) — over the
/// paste contribution's *virtual model*: the first line of the pasted range is
/// the line whose indentation the contribution may already have changed,
/// everything below is the real document.
///
/// Deviations (recorded, not hidden):
///  * `getPrecedingValidLine` collapses the embedded-language boundary check
///    (the port has no embedded languages) and reads blankness from the raw
///    line like upstream.
///  * line tokens come from the controller's [tokenizationRegistry] through
///    the safe tokenization API; without a tokenizer every line is `Other`,
///    which is upstream's `nullTokenize` fallback.
class _PasteIndentContext {
  _PasteIndentContext({
    required this.model,
    required this.configuration,
    required IndentationRules rules,
    required this.autoIndent,
    required this.tabSize,
    required this.insertSpaces,
    required this.lineTokens,
    required this.firstLineNumber,
    required this.firstLineText,
  }) : _rules = IndentRulesSupport(rules),
       _brackets = bracketsOf(configuration);

  final Document model;
  final LanguageConfiguration? configuration;
  final IndentRulesSupport _rules;
  final List<String> _brackets;
  final MonacoAutoIndent autoIndent;
  final int tabSize;
  final bool insertSpaces;
  final ReindentLineTokensProvider? lineTokens;
  final int firstLineNumber;
  String firstLineText;

  /// `OnEnterSupport` for the inherited line (`getGoodIndentForLine` applies
  /// the inherited line's enter action). The support object itself only reads
  /// the language configuration and the line content map.
  late final MoveLinesIndentSupport _enter = MoveLinesIndentSupport(
    configuration: configuration,
    autoIndent: autoIndent,
    tabSize: tabSize,
    insertSpaces: insertSpaces,
    lineCount: model.getLineCount(),
    lineContent: line,
  );

  /// `virtualModel.getLineContent(lineNumber)`.
  String line(int lineNumber) => lineNumber == firstLineNumber
      ? firstLineText
      : model.getLineContent(lineNumber);

  String _leading(String text) {
    int end = 0;
    while (end < text.length &&
        (text.codeUnitAt(end) == 0x20 || text.codeUnitAt(end) == 0x09)) {
      end++;
    }
    return text.substring(0, end);
  }

  /// `ProcessedIndentRulesSupport.getProcessedLine(lineNumber)`: the line with
  /// the configured brackets removed from string/regex/comment tokens
  /// (`supports/indentationLineProcessor.ts`).
  ///
  /// For the virtual first line the real line's tokens are shifted by the
  /// indentation delta (leading whitespace is always `Other`, so the token
  /// types after it are unchanged).
  String processedLine(int lineNumber) {
    final String text = line(lineNumber);
    List<ReindentLineToken>? tokens = lineTokens?.call(lineNumber);
    if (tokens == null || tokens.isEmpty) return text;
    if (lineNumber == firstLineNumber) {
      final String original = model.getLineContent(lineNumber);
      final int oldLeading = _leading(original).length;
      final int newLeading = _leading(text).length;
      if (text.substring(newLeading) == original.substring(oldLeading)) {
        final int delta = newLeading - oldLeading;
        tokens = <ReindentLineToken>[
          for (final ReindentLineToken token in tokens)
            ReindentLineToken(
              token.startIndex < oldLeading
                  ? token.startIndex
                  : token.startIndex + delta,
              token.tokenType,
            ),
        ];
      }
    }
    final StringBuffer result = StringBuffer();
    int index = 0;
    while (index < text.length) {
      final int tokenType = tokenTypeAt(tokens, index);
      int end = index + 1;
      while (end < text.length && tokenTypeAt(tokens, end) == tokenType) {
        end++;
      }
      final String tokenText = text.substring(index, end);
      result.write(
        tokenType == ReindentTokenType.string ||
                tokenType == ReindentTokenType.regex ||
                tokenType == ReindentTokenType.comment
            ? stripBrackets(tokenText, _brackets)
            : tokenText,
      );
      index = end;
    }
    return result.toString();
  }

  bool shouldIncrease(int lineNumber) =>
      _rules.shouldIncrease(processedLine(lineNumber));

  bool shouldDecrease(int lineNumber) =>
      _rules.shouldDecrease(processedLine(lineNumber));

  bool shouldIndentNextLine(int lineNumber) =>
      _rules.shouldIndentNextLine(processedLine(lineNumber));

  bool shouldIgnore(int lineNumber) =>
      _rules.shouldIgnore(processedLine(lineNumber));

  /// Upstream `getIndentMetadata(model, lineNumber, ...)` reads the *raw* line
  /// content of the **real** model (not the virtual, possibly re-indented
  /// first line and not the processed one).
  int indentMetadataOf(int lineNumber) =>
      _rules.getIndentMetadata(model.getLineContent(lineNumber));

  /// `getPrecedingValidLine(model, lineNumber, processedIndentRulesSupport)`.
  int precedingValidLine(int lineNumber) {
    for (
      int lastLineNumber = lineNumber - 1;
      lastLineNumber >= 1;
      lastLineNumber--
    ) {
      final String text = line(lastLineNumber);
      if (shouldIgnore(lastLineNumber) ||
          RegExp(r'^\s+$').hasMatch(text) ||
          text.isEmpty) {
        continue;
      }
      return lastLineNumber;
    }
    return -1;
  }

  /// `getInheritIndentForLine(autoIndent, model, lineNumber, undefined, ...)`.
  ({String indentation, bool indentAction, int? line})? inheritIndentForLine(
    int lineNumber,
  ) {
    if (autoIndent.index < MonacoAutoIndent.full.index) return null;
    if (lineNumber <= 1) {
      return (indentation: '', indentAction: false, line: null);
    }
    // Use no indent if this is the first non-blank line.
    for (
      int priorLineNumber = lineNumber - 1;
      priorLineNumber > 0;
      priorLineNumber--
    ) {
      if (line(priorLineNumber).isNotEmpty) break;
      if (priorLineNumber == 1) {
        return (indentation: '', indentAction: false, line: null);
      }
    }
    final int precedingUnIgnoredLine = precedingValidLine(lineNumber);
    if (precedingUnIgnoredLine < 0) return null;
    if (precedingUnIgnoredLine < 1) {
      return (indentation: '', indentAction: false, line: null);
    }
    final String precedingIndent = _leading(line(precedingUnIgnoredLine));
    if (shouldIncrease(precedingUnIgnoredLine) ||
        shouldIndentNextLine(precedingUnIgnoredLine)) {
      return (
        indentation: precedingIndent,
        indentAction: true,
        line: precedingUnIgnoredLine,
      );
    }
    if (shouldDecrease(precedingUnIgnoredLine)) {
      return (
        indentation: precedingIndent,
        indentAction: false,
        line: precedingUnIgnoredLine,
      );
    }
    if (precedingUnIgnoredLine == 1) {
      return (
        indentation: precedingIndent,
        indentAction: false,
        line: precedingUnIgnoredLine,
      );
    }
    final int previousLine = precedingUnIgnoredLine - 1;
    final int previousLineIndentMetadata = _rules.getIndentMetadata(
      line(previousLine),
    );
    if ((previousLineIndentMetadata &
                (IndentConsts.increaseMask | IndentConsts.decreaseMask)) ==
            0 &&
        (previousLineIndentMetadata & IndentConsts.indentNextLineMask) != 0) {
      int stopLine = 0;
      for (int i = previousLine - 1; i > 0; i--) {
        if (shouldIndentNextLine(i)) continue;
        stopLine = i;
        break;
      }
      return (
        indentation: _leading(line(stopLine + 1)),
        indentAction: false,
        line: stopLine + 1,
      );
    }
    return (
      indentation: precedingIndent,
      indentAction: false,
      line: precedingUnIgnoredLine,
    );
  }

  /// `getGoodIndentForLine(autoIndent, virtualModel, languageId, lineNumber,
  /// indentConverter, ...)`.
  String? goodIndentForLine(int lineNumber) {
    if (autoIndent.index < MonacoAutoIndent.full.index) return null;
    final ({String indentation, bool indentAction, int? line})? indent =
        inheritIndentForLine(lineNumber);
    if (indent == null) return null;
    final int? inheritLine = indent.line;
    if (inheritLine != null) {
      // Apply the enter action as long as there are only whitespace lines
      // between the inherited line and this line.
      bool shouldApplyEnterRules = true;
      for (
        int inBetweenLine = inheritLine;
        inBetweenLine < lineNumber - 1;
        inBetweenLine++
      ) {
        if (!RegExp(r'^\s*$').hasMatch(line(inBetweenLine))) {
          shouldApplyEnterRules = false;
          break;
        }
      }
      if (shouldApplyEnterRules) {
        final ({OnEnterAction action, String? appendText, int? removeText})?
        enterResult = _enter.resolvedOnEnter(
          previousLineText: '',
          beforeEnterText: line(inheritLine),
          afterEnterText: '',
        );
        if (enterResult != null) {
          String indentation = _leading(line(inheritLine));
          final int removeText = enterResult.removeText ?? 0;
          if (removeText > 0) {
            final int end = indentation.length - removeText;
            indentation = end <= 0 ? '' : indentation.substring(0, end);
          }
          if (enterResult.action == OnEnterAction.indent ||
              enterResult.action == OnEnterAction.indentOutdent) {
            indentation = _shiftIndent(indentation);
          } else if (enterResult.action == OnEnterAction.outdent) {
            indentation = _unshiftIndent(indentation);
          }
          if (shouldDecrease(lineNumber)) {
            indentation = _unshiftIndent(indentation);
          }
          final String appendText = enterResult.appendText ?? '';
          if (appendText.isNotEmpty) indentation += appendText;
          return _leading(indentation);
        }
      }
    }
    if (shouldDecrease(lineNumber)) {
      return indent.indentAction
          ? indent.indentation
          : _unshiftIndent(indent.indentation);
    }
    return indent.indentAction
        ? _shiftIndent(indent.indentation)
        : indent.indentation;
  }

  /// `contrib/indentation/common/indentUtils.ts` `getSpaceCnt(str, tabSize)`.
  int spaceCnt(String value) {
    int spacesCnt = 0;
    for (int i = 0; i < value.length; i++) {
      spacesCnt += value.codeUnitAt(i) == 0x09 ? tabSize : 1;
    }
    return spacesCnt;
  }

  /// `indentUtils.generateIndent(spacesCnt, tabSize, insertSpaces)`.
  String generateIndent(int spacesCnt) {
    int count = spacesCnt < 0 ? 0 : spacesCnt;
    final StringBuffer result = StringBuffer();
    if (!insertSpaces) {
      final int tabsCnt = count ~/ tabSize;
      count = count % tabSize;
      for (int i = 0; i < tabsCnt; i++) {
        result.write('\t');
      }
    }
    for (int i = 0; i < count; i++) {
      result.write(' ');
    }
    return result.toString();
  }

  /// `indentConverter.shiftIndent(indentation)`:
  /// `ShiftCommand.shiftIndent(indentation, indentation.length + 1, ...)`.
  String _shiftIndent(String indentation) => shiftIndent(
    indentation,
    tabSize: tabSize,
    indentSize: tabSize,
    insertSpaces: insertSpaces,
  );

  /// `indentConverter.unshiftIndent(indentation)`.
  String _unshiftIndent(String indentation) => unshiftIndent(
    indentation,
    tabSize: tabSize,
    indentSize: tabSize,
    insertSpaces: insertSpaces,
  );
}

/// `ITextModel.tokenization` reads for the electric-character interceptor:
/// `isCheapToTokenize` / `forceTokenization` / `getLineTokens`
/// (`cursorTypeEditOperations.ts:501-517`, `cursorCommon.ts:190-196`), with
/// the port's per-search line cache.
///
/// Bound-model path: the store read after forcing the requested line — the
/// port has no background tokenizer, so a short line that is not cheap only
/// because its invalid prefix was not computed yet is caught up through the
/// requested line (the same deviation `AutoClosingTokenTypeGate` records in
/// `auto_closing_token_type.dart`); a line at/above
/// `CHEAP_TOKENIZATION_LENGTH_LIMIT` is refused without forcing. Headless
/// path: the controller's `LanguageTokenizationRegistry` walk through the
/// requested line carrying tokenizer state — the upward search requests
/// lines from the caret line down to line 1, so a single walk covers it.
class _ElectricLineTokensReader {
  _ElectricLineTokensReader({
    required this.document,
    required this.languageId,
    required this.modelTokenization,
    required this.registry,
    required this.languageIdOfToken,
  });

  final Document document;
  final String languageId;
  final TextModelTokenization? modelTokenization;
  final LanguageTokenizationRegistry? registry;

  /// Maps a token's language postfix back to its language id — the same
  /// mapping `_findMatchingBracketUp` uses — so the empty-line rule below
  /// can tell a top-level token from an embedded one
  /// (`ContiguousTokensStore._massageTokens`' `hasDifferentLanguageId`).
  final String Function(TokenizedToken token) languageIdOfToken;

  final Map<int, List<TokenizedToken>?> _cache = <int, List<TokenizedToken>?>{};
  int _walkedTo = 0;
  TokenizerState? _state;

  /// `isCheapToTokenize` + `forceTokenization` + `getLineTokens` for the
  /// caret line. `notCheap` is upstream's "Do not force tokenization"
  /// refusal, which the interceptor turns into "no electric action".
  ({bool notCheap, List<TokenizedToken>? tokens}) caretLineTokens(
    int lineNumber,
  ) {
    final TextModelTokenization? model = modelTokenization;
    if (model != null && model.tokenizationSupport != null) {
      try {
        if (!model.isCheapToTokenize(lineNumber) &&
            document.getLineContent(lineNumber).length >=
                kCheapTokenizationLengthLimit) {
          return (notCheap: true, tokens: null);
        }
        model.forceTokenization(lineNumber);
        final List<TokenizedToken> tokens = _boundLineTokens(
          model,
          lineNumber,
        );
        _cache[lineNumber] = tokens;
        return (notCheap: false, tokens: tokens);
      } catch (_) {
        // A tokenizer whose `getInitialState()` throws is treated as no
        // tokenizer upstream (`initializeTokenization`): `Other` everywhere.
        return (notCheap: false, tokens: null);
      }
    }
    // Headless: the registry has no store to ask, so the cheap test is the
    // same length limit applied to the requested line (see the class doc).
    if (document.getLineContent(lineNumber).length >=
        kCheapTokenizationLengthLimit) {
      return (notCheap: true, tokens: null);
    }
    return (notCheap: false, tokens: lineTokens(lineNumber));
  }

  /// `model.tokenization.getLineTokens(lineNumber)` for the upward search
  /// (no cheap gate — upstream reads every line the scan visits). Null means
  /// "no tokenizer": the search then treats the whole line as searchable,
  /// matching upstream's `nullTokenize` `Other` token.
  List<TokenizedToken>? lineTokens(int lineNumber) {
    if (_cache.containsKey(lineNumber)) return _cache[lineNumber];
    final TextModelTokenization? model = modelTokenization;
    if (model != null && model.tokenizationSupport != null) {
      try {
        model.forceTokenization(lineNumber);
        final List<TokenizedToken> tokens = _boundLineTokens(
          model,
          lineNumber,
        );
        _cache[lineNumber] = tokens;
        return tokens;
      } catch (_) {
        _cache[lineNumber] = null;
        return null;
      }
    }
    final LanguageTokenizationRegistry? registry = this.registry;
    final TokenizationSupport? support = registry?.supportFor(languageId);
    if (registry == null || support == null) {
      _cache[lineNumber] = null;
      return null;
    }
    try {
      while (_walkedTo < lineNumber) {
        _walkedTo++;
        final TokenizerState state = _walkedTo == 1
            ? support.initialState
            : _state!;
        final TokenizationLineResult result = registry.safeTokenizeLine(
          document.getLineContent(_walkedTo),
          languageId: languageId,
          state: state,
        );
        _state = result.endState;
        _cache[_walkedTo] = _emptyLineTokens(_walkedTo, result.tokens);
      }
    } catch (_) {
      // Upstream `safeTokenize`'s failure path yields the null tokenization.
      _cache[lineNumber] = null;
      return null;
    }
    return _cache[lineNumber];
  }

  /// The bound-model read of [lineNumber] (`model.tokenization.getLineTokens`
  /// upstream, `cursorTypeEditOperations.ts:513-517`):
  ///
  ///  * when the model's ENCODED store holds the tokens — an encoded-only
  ///    provider fills only that store (`forceTokenization` ->
  ///    `_ensureEncodedValidThrough`), while upstream's single store IS the
  ///    encoded one — the read comes from its decoded stream
  ///    (`getLineTokensFromEncodedStoreWithoutTokenizing`, wave182); that
  ///    decode already applies upstream's `_massageTokens` empty-line /
  ///    empty-stream folds with the exact 8-bit language-slot comparison, so
  ///    [_emptyLineTokens] must not run over it again;
  ///  * otherwise the typed store read, normalized for an empty line by
  ///    [_emptyLineTokens] (wave181; idempotent with the store's own fold
  ///    since wave182).
  List<TokenizedToken> _boundLineTokens(
    TextModelTokenization model,
    int lineNumber,
  ) {
    final ModelLineTokens? fromEncoded = model
        .getLineTokensFromEncodedStoreWithoutTokenizing(lineNumber);
    if (fromEncoded != null) return fromEncoded.tokens;
    return _emptyLineTokens(
      lineNumber,
      model.getLineTokensWithoutTokenizing(lineNumber).tokens,
    );
  }

  /// Upstream `ContiguousTokensStore`'s read of a ZERO-LENGTH line
  /// (`contiguousTokensStore.ts`):
  ///
  ///  * `_massageTokens` (`:57-84`) collapses a line whose text length is 0
  ///    to `EMPTY_LINE_TOKENS` unless its first token carries a *different*
  ///    language id (an embedded region) — `hasDifferentLanguageId`;
  ///  * `getTokens` (`:39-56`) reads that marker (and any line missing from
  ///    the store) back as ONE token
  ///    `[lineLength, getDefaultMetadata(topLevelLanguageId)]`, whose
  ///    standard token type is `StandardTokenType.Other`
  ///    (`:247-257`, "If there is no grammar, we just take a guess and try
  ///    to match brackets").
  ///
  /// So upstream's `ignoreBracketsInToken` gate (`supports.ts:98-100`) sees
  /// `Other` on an empty line *even when the carried tokenizer state says
  /// the line sits inside a block comment/string*: a Monarch tokenizer emits
  /// no token for `''` at all (`monarchLexer.ts:863-866`, `pos0 <
  /// lineWithoutLFLength`), and a grammar that does emit one is collapsed
  /// away by the store. The electric re-indent therefore fires there — the
  /// wave180 residual's "upstream rejects it" reading was inverted.
  ///
  /// This normalizes the reader's own stream to that same read:
  ///   * a tokenizer that emitted nothing for the empty line (the port's
  ///     `TokenLineBuilder.build()` guard, `tokenization_types.dart:361-362`)
  ///     becomes the one default `Other` token instead of `[]` — the same
  ///     value `standardTokenTypeAtOffset` already derived from `[]`, so the
  ///     gate and the upward bracket search are unchanged;
  ///   * a provider that DID emit a token for `''` (TextMate-shaped) is
  ///     collapsed unless its language differs from the model's, exactly
  ///     like `hasDifferentLanguageId`.
  ///
  /// `null` ("no tokenizer") is left untouched: that is the port's
  /// documented convention for upstream's `nullTokenize`, whose single
  /// `Other` token every consumer here already treats as `Other`.
  List<TokenizedToken> _emptyLineTokens(
    int lineNumber,
    List<TokenizedToken> tokens,
  ) {
    if (document.getLineContent(lineNumber).isNotEmpty) return tokens;
    if (tokens.isNotEmpty && languageIdOfToken(tokens.first) != languageId) {
      return tokens;
    }
    return <TokenizedToken>[nullTokenizeToken(0)];
  }
}

class _EditPlan {
  const _EditPlan({
    required this.start,
    required this.end,
    required this.text,
    required this.caretBase,
    this.caretExtentBase,
  });

  final int start;
  final int end;
  final String text;

  /// Offset of the resulting anchor/extent relative to the affected region
  /// after this plan's own edit. Existing commands collapse onto [caretBase];
  /// block comment wrapping uses `caretExtentBase` to keep a selection.
  final int caretBase;
  final int? caretExtentBase;
}

/// One edit operation produced for a cursor by a `contrib` command, in
/// pre-edit UTF-16 offsets.
class _CursorEditOp {
  const _CursorEditOp(this.start, this.end, this.text);

  final int start;
  final int end;
  final String text;
}

/// All edits + the resulting cursor state for one cursor of a command batch.
class _CursorEditCommand {
  _CursorEditCommand(this.cursorIndex);

  final int cursorIndex;
  final List<_CursorEditOp> operations = <_CursorEditOp>[];

  /// Post-edit selection for this cursor (commands that are length-neutral per
  /// cursor, like move-caret and transpose). When null and no collapse offset
  /// is set, the pre-command selection is kept.
  Selection? fixedCursorState;

  /// Pre-edit offset that the cursor collapses onto after the batch, mapped
  /// through the surviving operations (word deletes).
  int? collapseAtPreEditOffset;
}

/// An operation with the index of the cursor that owns it, used to reproduce
/// `CommandExecutor`'s overlap/loser handling.
class _IndexedEditOp {
  const _IndexedEditOp(this.major, this.start, this.end, this.text);

  final int major;
  final int start;
  final int end;
  final String text;
}

/// A closing character inserted by auto-closing. Offsets are UTF-16 offsets
/// into the current document and are transformed on every content change.
class _AutoClosedPair {
  _AutoClosedPair({
    required this.openStart,
    required this.openLength,
    required this.closeStart,
  });

  int openStart;
  int openLength;
  int closeStart;
}

/// The three line-comment command variants (`lineCommentCommand.ts` `Type`).
enum _CommentLineType { toggle, forceAdd, forceRemove }

/// One element of the cursor undo/redo history: the cursor state plus the
/// viewport scroll offset captured at the time, like upstream
/// `CursorUndoRedoController`'s `StackElement`.
class _CursorHistoryEntry {
  const _CursorHistoryEntry(this.selections, this.scrollTop, this.scrollLeft);

  final List<Selection> selections;
  final double scrollTop;
  final double scrollLeft;
}

/// Mutable state for one cursor of a comment command batch.
class _CommentCursorPlan {
  _CommentCursorPlan({
    required this.index,
    required this.selection,
    this.useBlockCursorState = false,
  });

  /// Index of the cursor in the original `_cursors.selections` order.
  final int index;

  /// The selection as it was before the command.
  final Selection selection;

  /// `editor.action.blockComment` uses `BlockCommentCommand`'s inverse-edit
  /// cursor state; the line-comment commands (including the block fallback)
  /// track the selection instead.
  final bool useBlockCursorState;

  /// Set by `comment.ts` when this cursor's first line was already claimed by
  /// another cursor.
  bool ignoreFirstLine = false;

  /// Selection tracked by the line-comment command (end adjusted when the
  /// selection ended at column 1).
  Selection? trackSelection;

  /// `_moveEndPositionDown` for multi-line selections ending at column 1.
  bool moveEndPositionDown = false;

  /// Pre-command offsets and stickiness of the tracked range markers.
  int? trackStartOffset;
  int? trackEndOffset;
  bool? trackReversed;
  bool? trackStartStick;
  bool? trackEndStick;

  /// `_deltaColumn` for line comments (`_executeLineComments` / fallback).
  int deltaColumn = 0;

  /// `_usedEndToken` for the direct block comment command.
  String? usedEndToken;

  final List<_CursorEditOp> operations = <_CursorEditOp>[];
}

/// One line analyzed by `LineCommentCommand._analyzeLines`.
class _LineCommentLineData {
  _LineCommentLineData({required this.commentStrLength});

  bool ignore = false;
  int commentStrOffset = 0;
  int commentStrLength;
}

/// Upstream `SelectionRanges` (`smartSelect.ts`): one cursor's position inside
/// its range chain, with `mov` stepping to the next/previous distinct range.
class _SmartSelectRanges {
  _SmartSelectRanges(this.index, this.ranges);

  /// Index into [ranges]; 0 is the selection the chain was built from.
  final int index;

  /// Innermost first: the selection, then every provider range that contains
  /// it, each one nested inside the next.
  final List<IRange> ranges;

  _SmartSelectRanges mov(bool forward) {
    final int index = this.index + (forward ? 1 : -1);
    if (index < 0 || index >= ranges.length) {
      return this;
    }
    final _SmartSelectRanges res = _SmartSelectRanges(index, ranges);
    if (Range.equalsRange(res.ranges[index], ranges[this.index])) {
      // next range equals this range, retry with next-next
      return res.mov(forward);
    }
    return res;
  }
}
