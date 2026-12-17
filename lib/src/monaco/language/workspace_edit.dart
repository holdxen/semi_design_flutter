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
  });

  /// The document the edit targets.
  final String resource;

  /// The edit itself (`textEdit` upstream, with optional `insertAsSnippet` /
  /// `keepWhitespace` flags that the port's [MonacoTextEdit] does not carry).
  final MonacoTextEdit textEdit;

  /// The model version the edit was computed against (upstream `versionId`).
  final int? versionId;

  final WorkspaceEditMetadata? metadata;

  @override
  String toString() =>
      'WorkspaceTextEdit($resource, ${textEdit.range}, '
      '"${textEdit.newText}")';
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
