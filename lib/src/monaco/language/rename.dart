// Rename provider + feature service.
//
// Port of VS Code `src/vs/editor/contrib/rename/browser/rename.ts`
// (commit bfbf12b35b9): [RenameSkeleton] is upstream's `RenameSkeleton`
// (provider ranking, `resolveRenameLocation` and the recursive
// `provideRenameEdits` with accumulated rejections), and [RenameService]
// exposes the module-level helpers `hasProvider`, `prepareRename`,
// `rawRename` and `rename`.
//
// The provider contract is upstream's
// `provideRenameEdits(model, position, newName, token): WorkspaceEdit & Rejection`
// with `resolveRenameLocation?` as the optional capability. The port keeps the
// existing document-only [RenameProvider] (a `List<MonacoTextEdit>`) for
// compatibility and expresses the optional capability as the separate
// [RenamePrepareProvider] interface (equivalent to upstream's optional method)
// and the workspace shape as the optional [RenameWorkspaceProvider] interface.
// A [RenameProvider] that does not implement [RenameWorkspaceProvider] is
// treated as returning a text-edit-only workspace edit without a rejection
// reason, exactly like an upstream provider that returns `{ edits }`.
//
// Dart differences (documented per member):
//  * `undefined`/`null` results and rejections use Dart nullable values; an
//    empty `rejects` list maps to a `null` `rejectReason` (upstream's
//    `rejects.join('\n')` is the falsy empty string).
//  * Provider exceptions are isolated (the port's service convention: one
//    failing provider must not hide the rest) instead of rejecting the rename.
//  * `model.getWordAtPosition` is the port's `getWordAtPosition`
//    (`language/document_highlight.dart`).
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'document_highlight.dart' show WordAtPosition, getWordAtPosition;
import 'formatting.dart' show MonacoTextEdit;
import 'language_features.dart';
import 'workspace_edit.dart';

/// Upstream `nls.localize('no result', "No result.")`, accumulated when a
/// rename provider returns nothing.
const String renameNoResultMessage = 'No result.';

/// Upstream `CONTEXT_RENAME_INPUT_VISIBLE`
/// (`contrib/rename/browser/renameWidget.ts`): the rename input widget is
/// visible. The `acceptRenameInput` / `acceptRenameInputWithPreview` /
/// `cancelRenameInput` / `focusNextRenameSuggestion` /
/// `focusPreviousRenameSuggestion` commands and their keybindings are gated on
/// it.
const String renameInputVisibleContextKey = 'renameInputVisible';

/// Upstream `CONTEXT_RENAME_INPUT_FOCUSED`
/// (`contrib/rename/browser/renameWidget.ts`): the rename input widget has
/// focus.
const String renameInputFocusedContextKey = 'renameInputFocused';

abstract interface class RenameProvider {
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  );
}

/// Result of `prepareRename`: the range/placeholder to edit and an optional
/// reason the rename is not allowed.
class RenamePrepareResult {
  const RenamePrepareResult({this.range, this.placeholder, this.rejectReason});

  final Range? range;
  final String? placeholder;
  final String? rejectReason;
}

/// Upstream `RenameLocation & Rejection`: the range to edit, the current text
/// (used as the input's initial value) and an optional rejection reason.
class RenameLocationResult {
  const RenameLocationResult({
    required this.range,
    required this.text,
    this.rejectReason,
  });

  final Range range;
  final String text;
  final String? rejectReason;

  bool get isRejected => rejectReason != null;
}

/// Optional capability allowing a provider to reject a rename and supply the
/// range/placeholder before the input is shown.
abstract interface class RenamePrepareProvider {
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
    CancellationToken token,
  );
}

/// Optional capability mirroring upstream's
/// `provideRenameEdits(): WorkspaceEdit & Rejection` result shape: a
/// workspace-level edit (multiple resources and/or resource operations) that
/// may also reject the rename.
abstract interface class RenameWorkspaceProvider {
  Future<RenameWorkspaceResult?> provideRenameWorkspaceEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  );
}

/// Upstream `WorkspaceEdit & Rejection`.
class RenameWorkspaceResult {
  const RenameWorkspaceResult({required this.edit, this.rejectReason});

  final WorkspaceEdit edit;
  final String? rejectReason;

  bool get isRejected => rejectReason != null;

  /// Upstream `{ edits: [] }`.
  static const RenameWorkspaceResult empty = RenameWorkspaceResult(
    edit: WorkspaceEdit(),
  );
}

/// Upstream `RenameSkeleton`: the ranked provider list for one model/position
/// plus the two phases of a rename (resolve location, provide edits).
class RenameSkeleton {
  RenameSkeleton({
    required LanguageFeatureRegistry<RenameProvider> registry,
    required this.languageId,
    required this.model,
    required this.position,
    LanguageFeatureCandidate? candidate,
  }) : providers = candidate == null
           ? registry.providersFor(languageId)
           : registry.providersForCandidate(candidate);

  final String languageId;
  final Document model;
  final Position position;

  /// Ranked providers (`registry.ordered(model)` upstream, `rename.ts:52-54`).
  ///
  /// Built from the candidate-aware selection when the caller passes a
  /// [LanguageFeatureCandidate] (the production path via
  /// [RenameService.skeletonFor]): the selector is then scored against the
  /// document URI / synchronization state exactly like upstream's
  /// `_updateScores(model, ...)` (`languageFeatureRegistry.ts:171-203`).
  /// Without a candidate the legacy language-id-only [LanguageFeatureRegistry
  /// .providersFor] keeps the pre-scoring behaviour for direct callers.
  final List<RenameProvider> providers;

  /// Upstream `_providerRenameIdx`: the provider that prepared the location.
  /// `provideRenameEdits` starts here unless the location fell back to the
  /// word under the cursor (then it is `0`).
  int providerRenameIdx = 0;

  bool get hasProvider => providers.isNotEmpty;

  /// Upstream `RenameSkeleton.resolveRenameLocation`.
  ///
  /// Providers with the optional `resolveRenameLocation` capability are asked
  /// in order; the first one that returns a usable location wins and its index
  /// becomes the start provider for the edit phase. A rejecting provider
  /// contributes its rejection reason while the next provider is asked. The
  /// loop stops at the first provider without the capability. When no provider
  /// prepared a location, the word under the cursor is used (an empty range and
  /// text when there is no word) and accumulated rejection reasons are
  /// reported.
  Future<RenameLocationResult> resolveRenameLocation({
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<String> rejects = <String>[];

    for (
      providerRenameIdx = 0;
      providerRenameIdx < providers.length;
      providerRenameIdx++
    ) {
      final RenameProvider provider = providers[providerRenameIdx];
      if (provider is! RenamePrepareProvider) {
        break;
      }
      RenamePrepareResult? res;
      try {
        res = await (provider as RenamePrepareProvider).prepareRename(
          model,
          position,
          effectiveToken,
        );
      } catch (_) {
        // Port isolation: a failing prepare provider is treated as no result.
        res = null;
      }
      if (res == null) continue;
      final String? reason = res.rejectReason;
      if (reason != null) {
        rejects.add(reason);
        continue;
      }
      final Range? range = res.range;
      if (range == null) {
        // The port's LSP adapter represents "no prepared location" as a result
        // without a range; upstream's adapter returns undefined in that case.
        continue;
      }
      final String text = res.placeholder ?? model.getValueInRange(range);
      return RenameLocationResult(range: range, text: text);
    }

    // No provider prepared a location: rely on the word under the cursor and
    // start with the first provider.
    providerRenameIdx = 0;
    final String? rejectReason = rejects.isEmpty ? null : rejects.join('\n');
    final WordAtPosition? word = getWordAtPosition(model, position);
    if (word == null) {
      return RenameLocationResult(
        range: Range.fromPositions(position),
        text: '',
        rejectReason: rejectReason,
      );
    }
    return RenameLocationResult(
      range: Range(
        position.lineNumber,
        word.startColumn,
        position.lineNumber,
        word.endColumn,
      ),
      text: word.word,
      rejectReason: rejectReason,
    );
  }

  /// Upstream `RenameSkeleton.provideRenameEdits`.
  Future<RenameWorkspaceResult> provideRenameEdits(
    String newName, {
    CancellationToken? token,
  }) {
    return _provideRenameEdits(
      newName,
      providerRenameIdx,
      <String>[],
      token ?? (CancellationTokenSource()..token).token,
    );
  }

  /// Upstream `_provideRenameEdits`: ask provider `i`, and on a null result or a
  /// rejection reason move on to the next provider with the accumulated
  /// reasons; when no provider is left the accumulated reasons are returned
  /// with an empty edit.
  Future<RenameWorkspaceResult> _provideRenameEdits(
    String newName,
    int i,
    List<String> rejects,
    CancellationToken token,
  ) async {
    if (i >= providers.length) {
      return RenameWorkspaceResult(
        edit: const WorkspaceEdit(),
        rejectReason: rejects.isEmpty ? null : rejects.join('\n'),
      );
    }
    final RenameProvider provider = providers[i];
    RenameWorkspaceResult? result;
    try {
      result = await _provide(provider, newName, token);
    } catch (_) {
      result = null;
    }
    if (result == null) {
      return _provideRenameEdits(
        newName,
        i + 1,
        rejects..add(renameNoResultMessage),
        token,
      );
    }
    final String? rejectReason = result.rejectReason;
    if (rejectReason != null) {
      return _provideRenameEdits(
        newName,
        i + 1,
        rejects..add(rejectReason),
        token,
      );
    }
    return result;
  }

  Future<RenameWorkspaceResult?> _provide(
    RenameProvider provider,
    String newName,
    CancellationToken token,
  ) async {
    if (provider is RenameWorkspaceProvider) {
      final RenameWorkspaceResult? workspace =
          await (provider as RenameWorkspaceProvider)
              .provideRenameWorkspaceEdits(model, position, newName, token);
      if (workspace == null) return null;
      return workspace;
    }
    final List<MonacoTextEdit>? edits = await provider.provideRenameEdits(
      model,
      position,
      newName,
      token,
    );
    if (edits == null) return null;
    return RenameWorkspaceResult(edit: WorkspaceEdit.fromTextEdits(edits));
  }
}

class RenameService {
  RenameService([
    LanguageFeatureRegistry<RenameProvider>? registry,
    this.fileOperationHost,
    this.modelForResource,
  ]) : registry = registry ?? LanguageFeatureRegistry<RenameProvider>();

  final LanguageFeatureRegistry<RenameProvider> registry;

  /// Host bridge performing the resource operations of a rename result
  /// (upstream workbench `IWorkingCopyFileService`; see
  /// [WorkspaceFileOperationHost]). A rename whose workspace edit contains
  /// file edits needs it; text-only results do not.
  WorkspaceFileOperationHost? fileOperationHost;

  /// Resolves the document a text-edit resource targets (upstream
  /// `IModelService`). The editor's own document is passed explicitly to
  /// [applyRenameEdits], so this is only needed for multi-resource edits.
  Document? Function(String resource)? modelForResource;

  /// Upstream `hasProvider(registry, model)` (`rename.ts:117-120`:
  /// `registry.ordered(model).length > 0`, i.e. `has(model)` /
  /// `all(model).length > 0`, `languageFeatureRegistry.ts:92-94`), scored
  /// against the controller's candidate so a `scheme` / `pattern` /
  /// synchronization constraint applies.
  bool hasProvider(MonacoEditorController controller) =>
      registry.hasProvidersForCandidate(controller.languageFeatureCandidate);

  /// The ranked provider list for this controller/position
  /// (`new RenameSkeleton(model, position, registry)` upstream).
  RenameSkeleton skeletonFor({
    required MonacoEditorController controller,
    required Position position,
  }) => RenameSkeleton(
    registry: registry,
    languageId: controller.languageId,
    model: controller.model,
    position: position,
    candidate: controller.languageFeatureCandidate,
  );

  /// Upstream `prepareRename(registry, model, position)`.
  Future<RenameLocationResult> resolveRenameLocation({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) => skeletonFor(
    controller: controller,
    position: position,
  ).resolveRenameLocation(token: token);

  /// Upstream `rawRename(registry, model, position, newName)`.
  Future<RenameWorkspaceResult> rawRename({
    required MonacoEditorController controller,
    required Position position,
    required String newName,
    CancellationToken? token,
  }) => skeletonFor(
    controller: controller,
    position: position,
  ).provideRenameEdits(newName, token: token);

  /// Upstream `rename(registry, model, position, newName)`: resolve the rename
  /// location first, return its rejection without asking for edits, otherwise
  /// start with the provider that prepared the location.
  Future<RenameWorkspaceResult> rename({
    required MonacoEditorController controller,
    required Position position,
    required String newName,
    CancellationToken? token,
  }) async {
    final RenameSkeleton skeleton = skeletonFor(
      controller: controller,
      position: position,
    );
    final RenameLocationResult location = await skeleton.resolveRenameLocation(
      token: token,
    );
    final String? rejectReason = location.rejectReason;
    if (rejectReason != null) {
      return RenameWorkspaceResult(
        edit: const WorkspaceEdit(),
        rejectReason: rejectReason,
      );
    }
    return skeleton.provideRenameEdits(newName, token: token);
  }

  /// The port's document-only rename path: [rawRename] projected to
  /// [MonacoTextEdit] (the shape the editor UI applies). Returns `null` when
  /// the rename is rejected or produces no edits.
  ///
  /// Unlike upstream `rename()`, this path does not resolve the rename location
  /// first: it keeps the port's previous single-phase behaviour (the rename UI
  /// calls [prepareRename] separately). Callers that need upstream's two-phase
  /// `rename()` use [rename] / [resolveRenameLocation].
  Future<List<MonacoTextEdit>?> provideRename({
    required MonacoEditorController controller,
    required Position position,
    required String newName,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    if (effectiveToken.isCancelled) return null;
    final RenameWorkspaceResult result = await rawRename(
      controller: controller,
      position: position,
      newName: newName,
      token: effectiveToken,
    );
    if (result.isRejected || effectiveToken.isCancelled) return null;
    final List<MonacoTextEdit> edits = result.edit.toTextEdits();
    return edits.isEmpty ? null : edits;
  }

  /// Upstream `prepareRename` projected to the port's [RenamePrepareResult].
  ///
  /// The fallback word range/text becomes `range`/`placeholder`, and any
  /// accumulated provider rejection becomes `rejectReason`.
  Future<RenamePrepareResult?> prepareRename({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final RenameLocationResult result = await resolveRenameLocation(
      controller: controller,
      position: position,
      token: token,
    );
    final Range range = result.range;
    return RenamePrepareResult(
      range: range,
      placeholder: result.text.isEmpty ? null : result.text,
      rejectReason: result.rejectReason,
    );
  }

  /// Upstream `rename.ts`'s tail after `provideRenameEdits` succeeded:
  ///
  /// ```ts
  /// this._bulkEditService.apply(renameResult, { editor, label, ... })
  ///   .then(result => {
  ///     if (result.ariaSummary) {
  ///       alert(nls.localize('aria', "Successfully renamed '{0}' to '{1}'.
  ///         Summary: {2}", loc.text, inputFieldResult.newName, result.ariaSummary));
  ///     }
  ///   }, err => {
  ///     this._notificationService.error(nls.localize('rename.failedApply',
  ///       "Rename failed to apply edits"));
  ///   });
  /// ```
  ///
  /// The whole `WorkspaceEdit` is handed to [WorkspaceEditApplier]: text edits
  /// for the editor's document go through
  /// `editor.action.applyTextEdits` (upstream `EditorEditTask`), text edits for
  /// other resources through their `Document` (upstream `ModelEditTask`), and
  /// file edits through [fileOperationHost] (upstream `BulkFileEdits` ->
  /// working copy file service, whose `onWillRunWorkingCopyFileOperation` /
  /// `onDidRunWorkingCopyFileOperation` are the port's
  /// `onWillRenameFile`/`onDidRenameFile` pair).
  ///
  /// Upstream has no file-rename bar in `rename.ts`: a rename result that
  /// renames files reaches the file system exclusively through the bulk edit
  /// service. The port keeps that structure and exposes the hooks on the host.
  ///
  /// Deviations:
  ///  * upstream's `RenameAction` carries the `writable && hasRenameProvider`
  ///    precondition (`EditorContextKeys`), so a read-only editor never reaches
  ///    the apply step; the port repeats that check here so a direct call
  ///    cannot bypass it (the rename is reported as not applied);
  ///  * upstream reports a rejected rename through
  ///    `INotificationService.info(rejectReason)` and an apply failure through
  ///    `INotificationService.error(...)`; the port has no notification service
  ///    and routes both through [MonacoEditorController.announceStatus]
  ///    (upstream's `alert(...)` equivalent), announcing the rejection reason
  ///    verbatim.
  Future<BulkEditResult> applyRenameEdits({
    required MonacoEditorController controller,
    required RenameWorkspaceResult result,
    String? oldName,
    String? newName,
  }) async {
    final String? rejectReason = result.rejectReason;
    if (rejectReason != null) {
      // Upstream `this._notificationService.info(renameResult.rejectReason)`.
      controller.announceStatus(rejectReason);
      return const BulkEditResult(
        ariaSummary: bulkEditMadeNoEdits,
        isApplied: false,
      );
    }
    // Upstream `RenameAction`: `writable && hasRenameProvider`.
    if (controller.readOnly) {
      return const BulkEditResult(
        ariaSummary: bulkEditMadeNoEdits,
        isApplied: false,
      );
    }
    final WorkspaceEditApplier applier = WorkspaceEditApplier(
      modelForResource: modelForResource,
      fileOperationHost: fileOperationHost,
    );
    final BulkEditResult applied;
    try {
      applied = await applier.apply(
        result.edit,
        editorModel: controller.model,
        applyToEditor: (List<MonacoTextEdit> edits) {
          controller.executeCommand('editor.action.applyTextEdits', edits);
        },
      );
    } catch (_) {
      // Upstream `this._notificationService.error(nls.localize(
      // 'rename.failedApply', "Rename failed to apply edits"))`.
      controller.announceStatus('Rename failed to apply edits');
      return const BulkEditResult(
        ariaSummary: bulkEditMadeNoEdits,
        isApplied: false,
      );
    }
    // Upstream: `if (result.ariaSummary) { alert(...) }`. The port always has a
    // summary (an empty edit yields "Made no edits"), so only a real application
    // announces the completion.
    if (applied.isApplied) {
      controller.announceStatus(
        "Successfully renamed '${oldName ?? ''}' to '${newName ?? ''}'. "
        'Summary: ${applied.ariaSummary}',
      );
    }
    return applied;
  }
}
