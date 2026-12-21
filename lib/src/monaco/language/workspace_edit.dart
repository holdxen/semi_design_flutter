// Workspace edit value types: the shape rename (and other providers) return.
//
// Port of VS Code `src/vs/editor/common/languages.ts` (commit bfbf12b35b9):
// `WorkspaceEdit`, `IWorkspaceTextEdit`, `IWorkspaceFileEdit`, `ICustomEdit`,
// `WorkspaceFileEditOptions` and `WorkspaceEditMetadata`, plus the rename
// rejection shape (`Rejection`).
//
// Upstream's `WorkspaceEdit.edits` is a union of three edit kinds:
//  * `IWorkspaceTextEdit` — one text edit in one resource;
//  * `IWorkspaceFileEdit` — a resource operation (create/rename/delete),
//    expressed through the optional `oldResource`/`newResource` pair — this is
//    what LSP calls `CreateFile` / `RenameFile` / `DeleteFile`;
//  * `ICustomEdit` — custom `undo`/`redo` callbacks.
//
// Dart differences (documented per member):
//  * URIs are plain strings, as everywhere else in the port.
//  * The TS intersection `WorkspaceEdit & Rejection` is a value class
//    (`RenameWorkspaceResult` in `rename.dart`) rather than an intersection.
//  * An `ICustomEdit` here carries `undo`/`redo` callbacks to be run by the
//    host's edit applier; the port never runs them itself.
import 'formatting.dart' show MonacoTextEdit;
import 'snippet.dart' show SnippetParser;
import '../textbuffer/document.dart';
import '../textbuffer/model_types.dart' show ValidAnnotatedEditOperation;
import '../textbuffer/range.dart';

/// Upstream `WorkspaceEditMetadata`.
class WorkspaceEditMetadata {
  const WorkspaceEditMetadata({
    required this.needsConfirmation,
    required this.label,
    this.description,
  });

  final bool needsConfirmation;
  final String label;
  final String? description;
}

/// Upstream `WorkspaceFileEditOptions`.
class WorkspaceFileEditOptions {
  const WorkspaceFileEditOptions({
    this.overwrite,
    this.ignoreIfNotExists,
    this.ignoreIfExists,
    this.recursive,
    this.copy,
    this.folder,
    this.skipTrashBin,
    this.maxSize,
  });

  final bool? overwrite;
  final bool? ignoreIfNotExists;
  final bool? ignoreIfExists;
  final bool? recursive;
  final bool? copy;
  final bool? folder;
  final bool? skipTrashBin;
  final int? maxSize;
}

/// One of the edit shapes a [WorkspaceEdit] can hold.
sealed class WorkspaceEditOperation {
  const WorkspaceEditOperation();
}

/// Upstream `IWorkspaceTextEdit`: a text edit plus the resource it targets.
class WorkspaceTextEdit extends WorkspaceEditOperation {
  const WorkspaceTextEdit({
    required this.resource,
    required this.textEdit,
    this.versionId,
    this.metadata,
    this.insertAsSnippet,
    this.keepWhitespace,
  });

  /// The document the edit targets.
  final String resource;

  /// The edit itself (`textEdit` upstream).
  final MonacoTextEdit textEdit;

  /// The model version the edit was computed against (upstream `versionId`).
  final int? versionId;

  /// Upstream `IWorkspaceTextEdit.textEdit.insertAsSnippet`
  /// (`vs/editor/common/languages.ts:2177`): [textEdit]'s text is a snippet
  /// template, not literal text.
  ///
  /// `BulkTextEdits.EditorEditTask.apply` (`bulkTextEdits.ts:148-167`) sends
  /// every edit of the editor's resource through `SnippetController2.apply`
  /// when at least one of them has this flag: snippet edits use their text as
  /// the `ISnippetEdit.template`, all other edits are escaped with
  /// `SnippetParser.escape` first. `ModelEditTask.apply` (`:110-121`) has no
  /// snippet mode and instead inserts `SnippetParser.asInsertText(text)`.
  ///
  /// (Lives on [WorkspaceTextEdit] rather than on [MonacoTextEdit] because the
  /// port's document-only text-edit shape is shared with the formatting /
  /// rename paths and stays two fields.)
  final bool? insertAsSnippet;

  /// Upstream `IWorkspaceTextEdit.textEdit.keepWhitespace`: when the edit is
  /// applied through the snippet session, disables
  /// `SnippetSession.adjustWhitespace`'s indentation adjustment for this edit
  /// only (`bulkTextEdits.ts:156-157`, `snippetSession.ts:639`:
  /// `keepWhitespace !== undefined ? !keepWhitespace : adjustWhitespace`).
  final bool? keepWhitespace;

  final WorkspaceEditMetadata? metadata;

  @override
  String toString() =>
      'WorkspaceTextEdit($resource, ${textEdit.range}, '
      '"${textEdit.newText}")';
}

/// Upstream `ISnippetEdit` (`contrib/snippet/browser/snippetSession.ts:419-423`):
/// one edit applied in snippet mode, the input of `SnippetController2.apply`
/// (`bulkTextEdits.ts:151-164`).
///
/// It is declared here (next to [WorkspaceTextEdit], whose flags it carries)
/// so [WorkspaceEditApplier]'s snippet callback does not depend on the
/// snippet session / controller libraries. Re-exported by
/// `snippet_session.dart`.
class SnippetEdit {
  const SnippetEdit({
    required this.range,
    required this.template,
    this.keepWhitespace,
  });

  /// The document range replaced by this edit.
  final Range range;

  /// The snippet template (`ISnippetEdit.template`). Non-snippet workspace
  /// edits are escaped with `SnippetParser.escape` before they become a
  /// template (`bulkTextEdits.ts:156`).
  final String template;

  /// Upstream `ISnippetEdit.keepWhitespace`: `true` disables the indentation
  /// adjustment, `false` forces it on, `null` uses the session default.
  final bool? keepWhitespace;

  @override
  String toString() => 'SnippetEdit($range, "$template")';
}

/// Upstream `IWorkspaceFileEdit`: a resource operation.
///
/// A rename sets both [oldResource] and [newResource]; a create only
/// [newResource]; a delete only [oldResource].
class WorkspaceFileEdit extends WorkspaceEditOperation {
  const WorkspaceFileEdit({
    this.oldResource,
    this.newResource,
    this.options,
    this.metadata,
  });

  final String? oldResource;
  final String? newResource;
  final WorkspaceFileEditOptions? options;
  final WorkspaceEditMetadata? metadata;

  @override
  String toString() =>
      'WorkspaceFileEdit(${oldResource ?? '-'} -> ${newResource ?? '-'})';
}

/// Upstream `ICustomEdit`: custom undo/redo hooks for a resource.
class WorkspaceCustomEdit extends WorkspaceEditOperation {
  const WorkspaceCustomEdit({
    required this.resource,
    required this.undo,
    required this.redo,
    this.metadata,
  });

  final String resource;
  final Future<void> Function() undo;
  final Future<void> Function() redo;
  final WorkspaceEditMetadata? metadata;

  @override
  String toString() => 'WorkspaceCustomEdit($resource)';
}

/// Upstream `WorkspaceEdit`: an ordered list of edits across resources.
class WorkspaceEdit {
  const WorkspaceEdit({this.edits = const <WorkspaceEditOperation>[]});

  final List<WorkspaceEditOperation> edits;

  bool get isEmpty => edits.isEmpty;

  /// All text edits, in list order.
  List<WorkspaceTextEdit> get textEdits => <WorkspaceTextEdit>[
    for (final WorkspaceEditOperation edit in edits)
      if (edit is WorkspaceTextEdit) edit,
  ];

  /// All resource operations, in list order.
  List<WorkspaceFileEdit> get fileEdits => <WorkspaceFileEdit>[
    for (final WorkspaceEditOperation edit in edits)
      if (edit is WorkspaceFileEdit) edit,
  ];

  /// Text edits targeting [resource] (exact spelling, like the port's
  /// resource handling elsewhere).
  List<WorkspaceTextEdit> textEditsFor(String resource) => <WorkspaceTextEdit>[
    for (final WorkspaceTextEdit edit in textEdits)
      if (edit.resource == resource) edit,
  ];

  /// Resources touched by the edit, in first-seen order (text edit resources,
  /// then file-edit target resources).
  List<String> get resources {
    final List<String> result = <String>[];
    final Set<String> seen = <String>{};
    for (final WorkspaceTextEdit edit in textEdits) {
      if (seen.add(edit.resource)) result.add(edit.resource);
    }
    for (final WorkspaceFileEdit edit in fileEdits) {
      final String? oldResource = edit.oldResource;
      if (oldResource != null && seen.add(oldResource)) result.add(oldResource);
      final String? newResource = edit.newResource;
      if (newResource != null && seen.add(newResource)) result.add(newResource);
    }
    for (final WorkspaceEditOperation edit in edits) {
      if (edit is WorkspaceCustomEdit && seen.add(edit.resource)) {
        result.add(edit.resource);
      }
    }
    return result;
  }

  /// Builds a text-edit-only workspace edit for one document. Used to wrap the
  /// port's document-only `RenameProvider` results.
  static WorkspaceEdit fromTextEdits(
    List<MonacoTextEdit> edits, {
    String? resource,
    int? versionId,
  }) => WorkspaceEdit(
    edits: <WorkspaceEditOperation>[
      for (final MonacoTextEdit edit in edits)
        WorkspaceTextEdit(
          resource: resource ?? '',
          textEdit: edit,
          versionId: versionId,
        ),
    ],
  );

  /// Projects this edit to the document-only [MonacoTextEdit] shape used by the
  /// port's existing rename path. Edits for other resources are dropped when
  /// [resource] is given (matching the port's single-document rename UI).
  List<MonacoTextEdit> toTextEdits({String? resource}) => <MonacoTextEdit>[
    for (final WorkspaceTextEdit edit in textEdits)
      if (resource == null || edit.resource == resource) edit.textEdit,
  ];
}

// ---------------------------------------------------------------------------
// `ResourceOperation` (LSP `ResourceOperation`, upstream `BulkFileEdits`)
// ---------------------------------------------------------------------------

/// The resource-operation kind one [WorkspaceFileEdit] expresses.
///
/// Upstream `src/vs/editor/common/languages.ts` has no `ResourceOperation`
/// type: `IWorkspaceFileEdit` encodes the operation through the optional
/// `oldResource`/`newResource` pair plus `WorkspaceFileEditOptions.copy`, and
/// the workbench classifies it in
/// `BulkFileEdits.apply()` (`src/vs/workbench/contrib/bulkEdit/browser/bulkFileEdits.ts`):
///
/// ```ts
/// if (edit.newResource && edit.oldResource && !edit.options?.copy) -> RenameEdit
/// else if (edit.newResource && edit.oldResource && edit.options?.copy) -> CopyEdit
/// else if (!edit.newResource && edit.oldResource) -> DeleteEdit
/// else if (edit.newResource && !edit.oldResource) -> CreateEdit
/// ```
///
/// The port names that classification after the LSP `ResourceOperation` union
/// (`vscode-languageserver-types`: `CreateFile` / `RenameFile` / `DeleteFile`)
/// so an LSP `WorkspaceEdit` can be converted without introducing a second
/// edit model. `copy` has no LSP counterpart and only exists upstream through
/// `options.copy`.
enum ResourceOperationKind { create, rename, delete, copy }

/// LSP `ResourceOperation`: one file operation from a workspace edit.
class ResourceOperation {
  const ResourceOperation({
    required this.kind,
    this.oldResource,
    this.newResource,
    this.options,
  });

  /// Classifies [edit] exactly like upstream `BulkFileEdits.apply()`.
  ///
  /// Throws a [StateError] when the edit carries neither resource: upstream
  /// silently drops such an edit, so callers that want to replicate that use
  /// [tryFromFileEdit].
  factory ResourceOperation.fromFileEdit(WorkspaceFileEdit edit) {
    final ResourceOperation? operation = ResourceOperation.tryFromFileEdit(
      edit,
    );
    if (operation == null) {
      throw StateError('file edit carries neither an old nor a new resource');
    }
    return operation;
  }

  /// [fromFileEdit] but returns `null` for an edit upstream drops.
  static ResourceOperation? tryFromFileEdit(WorkspaceFileEdit edit) {
    final String? oldResource = edit.oldResource;
    final String? newResource = edit.newResource;
    final WorkspaceFileEditOptions? options = edit.options;
    if (newResource != null && oldResource != null) {
      final bool copy = options?.copy ?? false;
      return ResourceOperation(
        kind: copy ? ResourceOperationKind.copy : ResourceOperationKind.rename,
        oldResource: oldResource,
        newResource: newResource,
        options: options,
      );
    }
    if (oldResource != null) {
      return ResourceOperation(
        kind: ResourceOperationKind.delete,
        oldResource: oldResource,
        options: options,
      );
    }
    if (newResource != null) {
      return ResourceOperation(
        kind: ResourceOperationKind.create,
        newResource: newResource,
        options: options,
      );
    }
    return null;
  }

  final ResourceOperationKind kind;
  final String? oldResource;
  final String? newResource;
  final WorkspaceFileEditOptions? options;

  /// Upstream `BulkFileEdits.apply()`'s operation name (`rename`, `copy`,
  /// `delete`, `create`).
  String get operationName => switch (kind) {
    ResourceOperationKind.create => 'create',
    ResourceOperationKind.rename => 'rename',
    ResourceOperationKind.delete => 'delete',
    ResourceOperationKind.copy => 'copy',
  };

  /// Projects back to the upstream edit shape.
  WorkspaceFileEdit toFileEdit({WorkspaceEditMetadata? metadata}) =>
      WorkspaceFileEdit(
        oldResource: oldResource,
        newResource: newResource,
        options: options,
        metadata: metadata,
      );

  @override
  String toString() =>
      'ResourceOperation($operationName, ${oldResource ?? '-'} -> '
      '${newResource ?? '-'})';
}

// ---------------------------------------------------------------------------
// `IBulkEditService.apply`
// (`editor/browser/services/bulkEditService.ts`,
// `workbench/contrib/bulkEdit/browser/bulkEditService.ts`)
// ---------------------------------------------------------------------------

/// Upstream `nls.localize('nothing', "Made no edits")`.
const String bulkEditMadeNoEdits = 'Made no edits';

/// Upstream `IBulkEditResult`.
class BulkEditResult {
  const BulkEditResult({required this.ariaSummary, required this.isApplied});

  final String ariaSummary;
  final bool isApplied;

  @override
  String toString() => 'BulkEditResult(isApplied: $isApplied, "$ariaSummary")';
}

/// Upstream `BulkEdit.ariaMessage()` (`bulkEditService.ts`): the human-readable
/// summary `rename.ts` announces through `alert(...)` when it is non-empty.
String bulkEditAriaSummary(List<WorkspaceEditOperation> edits) {
  final Set<String> otherResources = <String>{};
  final Set<String> textEditResources = <String>{};
  int textEditCount = 0;
  for (final WorkspaceEditOperation edit in edits) {
    if (edit is WorkspaceTextEdit) {
      textEditCount += 1;
      textEditResources.add(edit.resource);
    } else if (edit is WorkspaceFileEdit) {
      // Upstream `edit.oldResource ?? edit.newResource!`; an edit with neither
      // resource is dropped by `BulkFileEdits.apply()`, so it contributes
      // nothing here either.
      final String? resource = edit.oldResource ?? edit.newResource;
      if (resource != null) otherResources.add(resource);
    }
  }
  if (edits.isEmpty) {
    return bulkEditMadeNoEdits;
  } else if (otherResources.isEmpty) {
    if (textEditCount > 1 && textEditResources.length > 1) {
      return 'Made $textEditCount text edits in '
          '${textEditResources.length} files';
    }
    return 'Made $textEditCount text edits in one file';
  }
  return 'Made $textEditCount text edits in ${textEditResources.length} files, '
      'also created or deleted ${otherResources.length} files';
}

/// Port bridge for the workbench services upstream performs resource
/// operations through (`IWorkingCopyFileService`, which fires
/// `onWillRunWorkingCopyFileOperation` / `onDidRunWorkingCopyFileOperation`).
///
/// The port has no file system, so a host registers the actual operation. The
/// split mirrors upstream: `onWillX` is the veto point (upstream
/// `fireAsync` on `onWillRunWorkingCopyFileOperation`, a throwing listener
/// rejects the operation), `runX` performs it, `onDidX` observes completion.
///
/// Deviation: upstream identifies the operation through one event with an
/// `operation` enum and resources; the port names the four operations
/// explicitly so a host can override only the ones it supports.
abstract class WorkspaceFileOperationHost {
  const WorkspaceFileOperationHost();

  /// Upstream `onWillRunWorkingCopyFileOperation` for a rename. Return `false`
  /// to veto, which rejects the whole workspace edit.
  Future<bool> onWillRenameFile(String oldResource, String newResource) async =>
      true;

  /// Upstream `onDidRunWorkingCopyFileOperation` for a rename.
  void onDidRenameFile(String oldResource, String newResource) {}

  /// Performs the rename (upstream `IWorkingCopyFileService.rename`). Return
  /// `false` when the host could not perform it.
  Future<bool> renameFile(String oldResource, String newResource) async =>
      throw UnimplementedError('host does not implement renameFile');

  Future<bool> onWillCreateFile(String resource) async => true;

  void onDidCreateFile(String resource) {}

  Future<bool> createFile(String resource) async =>
      throw UnimplementedError('host does not implement createFile');

  Future<bool> onWillDeleteFile(String resource) async => true;

  void onDidDeleteFile(String resource) {}

  Future<bool> deleteFile(String resource) async =>
      throw UnimplementedError('host does not implement deleteFile');

  Future<bool> onWillCopyFile(String oldResource, String newResource) async =>
      true;

  void onDidCopyFile(String oldResource, String newResource) {}

  Future<bool> copyFile(String oldResource, String newResource) async =>
      throw UnimplementedError('host does not implement copyFile');
}

/// Applies a [WorkspaceEdit] the way upstream's bulk edit service does.
///
/// Upstream `IBulkEditService.apply` (`editor/browser/services/bulkEditService.ts`)
/// delegates to the workbench `BulkEditService.apply`, which builds a
/// `BulkEdit` and performs it in `BulkEdit.perform()`
/// (`workbench/contrib/bulkEdit/browser/bulkEditService.ts`):
///
///  * consecutive edits of the same kind form one group (`Object.getPrototypeOf`
///    comparison in `perform`);
///  * text groups go through `BulkTextEdits`: per-resource grouping
///    (`ResourceMap` insertion order), version validation against
///    `ResourceTextEdit.versionId` (`_validateBeforePrepare` /
///    `ModelEditTask.validate`), no-op edits (`empty range + empty text`)
///    dropped, edits sorted by `Range.compareRangesUsingStarts`, then applied
///    as one edit operation set per model;
///  * an editor-resource text group with at least one `insertAsSnippet` edit
///    goes through the exported snippet controller path
///    (`EditorEditTask.apply`, `bulkTextEdits.ts:148-167`):
///    [applySnippetEditsToEditor] receives one `ISnippetEdit` per edit
///    (snippet templates verbatim, other edits escaped); every other text
///    group (`ModelEditTask.apply`, and the editor group when no snippet
///    callback is given) transforms snippet templates to their insertable text
///    with `SnippetParser.asInsertText` (`bulkTextEdits.ts:110-121`);
///  * file groups go through `BulkFileEdits.apply()`, which classifies each
///    edit ([ResourceOperation.tryFromFileEdit]) and performs the operation;
///  * the result is `IBulkEditResult { ariaSummary, isApplied }`, where
///    `ariaSummary` comes from `BulkEdit.ariaMessage()`.
///
/// Deviations (the port has no model service, editor service or file system):
///  * resources are resolved through [modelForResource], and the editor's own
///    document is passed explicitly ([apply]'s `editorModel`), standing in for
///    upstream's `IModelService.getModel` / `ITextModelService`;
///  * active-editor edits are applied through [apply]'s `applyToEditor` (upstream
///    `EditorEditTask` -> `editor.executeEdits`, keeping the editor undo stack)
///    and all other resources through `Document.applyEdits` (upstream
///    `ModelEditTask` -> `model.pushEditOperations`);
///  * a read-only editor is not used for applying: upstream drops the editor
///    association and still applies to the model (`#68549`,
///    `BulkEditService.apply`); callers that need upstream's `writable`
///    precondition (`RenameAction`) gate before calling;
///  * `WorkspaceCustomEdit` runs `redo` (upstream's workbench bulk edit service
///    has no `ICustomEdit` branch and rejects unknown edits in `liftEdits`).
class WorkspaceEditApplier {
  const WorkspaceEditApplier({this.modelForResource, this.fileOperationHost});

  /// Resolves the document a resource targets (upstream `IModelService`).
  final Document? Function(String resource)? modelForResource;

  /// Host that performs resource operations (upstream working copy file
  /// service).
  final WorkspaceFileOperationHost? fileOperationHost;

  /// Applies [edit]; see the class documentation for the order.
  ///
  /// `editorModel`/`editorResource` identify the active editor's document: a
  /// text edit with an empty resource (the port's document-only provider
  /// wrapper) or with `editorResource` targets it. When [applyToEditor] is
  /// given those edits go through it instead of `Document.applyEdits`.
  ///
  /// [applySnippetEditsToEditor] stands in for upstream's
  /// `SnippetController2.get(editor)`: when it is given and any editor-document
  /// text edit carries `insertAsSnippet` (and the editor path is enabled by
  /// [applyToEditor]), the whole editor text group is applied through it as
  /// `ISnippetEdit`s instead of [applyToEditor] (`EditorEditTask.apply`,
  /// `bulkTextEdits.ts:148-167`). Without it (or without any
  /// `insertAsSnippet` edit) those edits fall back to plain text with snippet
  /// templates expanded by `SnippetParser.asInsertText`, the same fallback
  /// upstream uses for models and for editors without a snippet controller.
  ///
  /// Throws (like upstream's rejected `apply` promise) when a resource cannot
  /// be resolved, a model version changed in the meantime, a file operation is
  /// vetoed or fails, or a file operation is requested without a
  /// [fileOperationHost].
  Future<BulkEditResult> apply(
    WorkspaceEdit edit, {
    Document? editorModel,
    String editorResource = '',
    void Function(List<MonacoTextEdit> edits)? applyToEditor,
    void Function(List<SnippetEdit> edits)? applySnippetEditsToEditor,
  }) async {
    if (edit.isEmpty) {
      return const BulkEditResult(
        ariaSummary: bulkEditMadeNoEdits,
        isApplied: false,
      );
    }

    // `_validateBeforePrepare`: loaded models must not have changed since the
    // edit was computed.
    for (final WorkspaceEditOperation operation in edit.edits) {
      if (operation is! WorkspaceTextEdit) continue;
      final int? versionId = operation.versionId;
      if (versionId == null) continue;
      final Document? model = _documentFor(
        operation.resource,
        editorModel,
        editorResource,
      );
      if (model != null && model.getVersionId() != versionId) {
        throw StateError('${operation.resource} has changed in the meantime');
      }
    }

    // `BulkEdit.perform`: consecutive edits of the same kind form a group.
    for (final List<WorkspaceEditOperation> group in _consecutiveGroups(
      edit.edits,
    )) {
      final WorkspaceEditOperation first = group.first;
      if (first is WorkspaceTextEdit) {
        _performTextEdits(
          group.cast<WorkspaceTextEdit>(),
          editorModel: editorModel,
          editorResource: editorResource,
          applyToEditor: applyToEditor,
          applySnippetEditsToEditor: applySnippetEditsToEditor,
        );
      } else if (first is WorkspaceFileEdit) {
        await _performFileEdits(group.cast<WorkspaceFileEdit>());
      } else if (first is WorkspaceCustomEdit) {
        for (final WorkspaceCustomEdit custom
            in group.cast<WorkspaceCustomEdit>()) {
          await custom.redo();
        }
      }
    }

    return BulkEditResult(
      ariaSummary: bulkEditAriaSummary(edit.edits),
      isApplied: true,
    );
  }

  Document? _documentFor(
    String resource,
    Document? editorModel,
    String editorResource,
  ) {
    if (editorModel != null &&
        (resource.isEmpty || resource == editorResource)) {
      return editorModel;
    }
    return modelForResource?.call(resource);
  }

  void _performTextEdits(
    List<WorkspaceTextEdit> edits, {
    Document? editorModel,
    required String editorResource,
    void Function(List<MonacoTextEdit> edits)? applyToEditor,
    void Function(List<SnippetEdit> edits)? applySnippetEditsToEditor,
  }) {
    // `BulkTextEdits` constructor: one edit task per resource, in first-seen
    // order (`ResourceMap` insertion order).
    final Map<String, List<_TextEditOperation>> perResource =
        <String, List<_TextEditOperation>>{};
    for (final WorkspaceTextEdit edit in edits) {
      final MonacoTextEdit textEdit = edit.textEdit;
      // `ModelEditTask.addEdit`: a no-op edit (empty range + empty text) is
      // dropped.
      if (textEdit.range.isEmptyRange() && textEdit.newText.isEmpty) continue;
      perResource
          .putIfAbsent(edit.resource, () => <_TextEditOperation>[])
          .add(
            _TextEditOperation(
              textEdit: textEdit,
              insertAsSnippet: edit.insertAsSnippet ?? false,
              keepWhitespace: edit.keepWhitespace,
            ),
          );
    }

    for (final MapEntry<String, List<_TextEditOperation>> entry
        in perResource.entries) {
      final String resource = entry.key;
      final Document? model = _documentFor(
        resource,
        editorModel,
        editorResource,
      );
      if (model == null) {
        throw StateError('no document for workspace edit resource "$resource"');
      }
      final bool isEditorResource =
          editorModel != null &&
          identical(model, editorModel) &&
          (resource.isEmpty || resource == editorResource);
      final void Function(List<MonacoTextEdit>)? editorApply = isEditorResource
          ? applyToEditor
          : null;
      final void Function(List<SnippetEdit>)? snippetApply = isEditorResource
          ? applySnippetEditsToEditor
          : null;
      final bool hasSnippetEdit = entry.value.any(
        (_TextEditOperation operation) => operation.insertAsSnippet,
      );
      if (editorApply != null && snippetApply != null && hasSnippetEdit) {
        // `EditorEditTask.apply` (`bulkTextEdits.ts:148-164`): some edit is a
        // snippet edit -> the editor's snippet controller applies every edit
        // of this resource as `ISnippetEdit`s. Snippet templates are passed
        // verbatim; non-snippet edits are escaped so `$`, `}` and `\` stay
        // literal in snippet syntax. Order is the group's edit order, like
        // upstream (`createEditsAndSnippetsFromEdits` sorts by range).
        snippetApply(<SnippetEdit>[
          for (final _TextEditOperation operation in entry.value)
            SnippetEdit(
              range: operation.textEdit.range,
              template: operation.insertAsSnippet
                  ? operation.textEdit.newText
                  : SnippetParser.escape(operation.textEdit.newText),
              keepWhitespace: operation.keepWhitespace,
            ),
        ]);
        continue;
      }
      // `ModelEditTask.apply` (`bulkTextEdits.ts:110-121`) and the non-snippet
      // `EditorEditTask.apply` branch: a snippet template is replaced by its
      // insertable text first, then the edits are sorted by range start.
      final List<MonacoTextEdit> sorted =
          <MonacoTextEdit>[
            for (final _TextEditOperation operation in entry.value)
              operation.insertAsSnippet && operation.textEdit.newText.isNotEmpty
                  ? MonacoTextEdit(
                      range: operation.textEdit.range,
                      newText: SnippetParser.asInsertText(
                        operation.textEdit.newText,
                      ),
                    )
                  : operation.textEdit,
          ]..sort(
            (MonacoTextEdit a, MonacoTextEdit b) =>
                Range.compareRangesUsingStarts(a.range, b.range),
          );
      if (editorApply != null) {
        // `EditorEditTask.apply` -> `editor.executeEdits`.
        editorApply(sorted);
      } else {
        // `ModelEditTask.apply` -> `model.pushEditOperations(null, edits, ...)`.
        model.applyEdits(<ValidAnnotatedEditOperation>[
          for (final MonacoTextEdit textEdit in sorted)
            ValidAnnotatedEditOperation(
              null,
              model.validateRangeRelaxed(textEdit.range),
              textEdit.newText,
              false,
              false,
              false,
            ),
        ]);
      }
    }
  }

  Future<void> _performFileEdits(List<WorkspaceFileEdit> edits) async {
    final WorkspaceFileOperationHost? host = fileOperationHost;
    if (host == null) {
      throw StateError(
        'a workspace edit with resource operations needs a file operation '
        'host',
      );
    }
    for (final WorkspaceFileEdit edit in edits) {
      // `BulkFileEdits.apply`: an edit with neither resource produces no
      // operation and is silently skipped.
      final ResourceOperation? operation = ResourceOperation.tryFromFileEdit(
        edit,
      );
      if (operation == null) continue;
      // `onWillRunWorkingCopyFileOperation`: a veto rejects the operation (a
      // throwing listener in upstream's `fireAsync`).
      final bool willRun = await _willRun(host, operation);
      if (!willRun) {
        throw StateError('file operation vetoed: $operation');
      }
      final bool applied = await _run(host, operation);
      if (!applied) {
        throw StateError('file operation failed: $operation');
      }
      _didRun(host, operation);
    }
  }

  static Future<bool> _willRun(
    WorkspaceFileOperationHost host,
    ResourceOperation operation,
  ) {
    final String? oldResource = operation.oldResource;
    final String? newResource = operation.newResource;
    switch (operation.kind) {
      case ResourceOperationKind.rename:
        return host.onWillRenameFile(oldResource!, newResource!);
      case ResourceOperationKind.copy:
        return host.onWillCopyFile(oldResource!, newResource!);
      case ResourceOperationKind.delete:
        return host.onWillDeleteFile(oldResource!);
      case ResourceOperationKind.create:
        return host.onWillCreateFile(newResource!);
    }
  }

  static Future<bool> _run(
    WorkspaceFileOperationHost host,
    ResourceOperation operation,
  ) {
    final String? oldResource = operation.oldResource;
    final String? newResource = operation.newResource;
    switch (operation.kind) {
      case ResourceOperationKind.rename:
        return host.renameFile(oldResource!, newResource!);
      case ResourceOperationKind.copy:
        return host.copyFile(oldResource!, newResource!);
      case ResourceOperationKind.delete:
        return host.deleteFile(oldResource!);
      case ResourceOperationKind.create:
        return host.createFile(newResource!);
    }
  }

  static void _didRun(
    WorkspaceFileOperationHost host,
    ResourceOperation operation,
  ) {
    final String? oldResource = operation.oldResource;
    final String? newResource = operation.newResource;
    switch (operation.kind) {
      case ResourceOperationKind.rename:
        host.onDidRenameFile(oldResource!, newResource!);
      case ResourceOperationKind.copy:
        host.onDidCopyFile(oldResource!, newResource!);
      case ResourceOperationKind.delete:
        host.onDidDeleteFile(oldResource!);
      case ResourceOperationKind.create:
        host.onDidCreateFile(newResource!);
    }
  }

  /// `BulkEdit.perform`'s grouping: consecutive edits whose runtime type
  /// matches (upstream compares `Object.getPrototypeOf`).
  static List<List<WorkspaceEditOperation>> _consecutiveGroups(
    List<WorkspaceEditOperation> edits,
  ) {
    final List<List<WorkspaceEditOperation>> groups =
        <List<WorkspaceEditOperation>>[];
    for (final WorkspaceEditOperation edit in edits) {
      final List<WorkspaceEditOperation>? last = groups.isEmpty
          ? null
          : groups.last;
      if (last != null && last.first.runtimeType == edit.runtimeType) {
        last.add(edit);
      } else {
        groups.add(<WorkspaceEditOperation>[edit]);
      }
    }
    return groups;
  }
}

/// One editor/model text edit with the upstream `TextEdit` snippet flags
/// (`ISingleSnippetEditOperation` in `bulkTextEdits.ts:29`).
class _TextEditOperation {
  const _TextEditOperation({
    required this.textEdit,
    required this.insertAsSnippet,
    required this.keepWhitespace,
  });

  final MonacoTextEdit textEdit;
  final bool insertAsSnippet;
  final bool? keepWhitespace;
}
