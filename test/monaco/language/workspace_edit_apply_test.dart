// Upstream-derived tests for resource operations and workspace edit application
// (MON-F-50: file rename event + workspace edit apply).
//
// Reference: VS Code `src/vs/editor/common/languages.ts`
// (`WorkspaceEdit`, `IWorkspaceTextEdit`, `IWorkspaceFileEdit`,
// `WorkspaceFileEditOptions`, commit bfbf12b35b9),
// `src/vs/editor/browser/services/bulkEditService.ts` (`IBulkEditResult`,
// `ResourceEdit`/`ResourceTextEdit`/`ResourceFileEdit`) and the workbench
// `src/vs/workbench/contrib/bulkEdit/browser/{bulkEditService,bulkTextEdits,bulkFileEdits}.ts`
// (`BulkEdit.perform` grouping, `BulkEdit.ariaMessage`, `BulkTextEdits`
// per-resource grouping/version validation/no-op filtering/sorting,
// `BulkFileEdits.apply` operation classification).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MonacoTextEdit edit(int sl, int sc, int el, int ec, String text) =>
    MonacoTextEdit(range: Range(sl, sc, el, ec), newText: text);

WorkspaceTextEdit textEdit(
  String resource,
  int sl,
  int sc,
  int el,
  int ec,
  String text, {
  int? versionId,
}) => WorkspaceTextEdit(
  resource: resource,
  textEdit: edit(sl, sc, el, ec, text),
  versionId: versionId,
);

/// Records the rename hook order (`onWillRenameFile` -> `renameFile` ->
/// `onDidRenameFile`) a workspace edit applier drives.
class _RecordingFileHost extends WorkspaceFileOperationHost {
  _RecordingFileHost({this.veto = false, this.perform = true});

  final bool veto;
  final bool perform;
  final List<String> events = <String>[];

  @override
  Future<bool> onWillRenameFile(String oldResource, String newResource) async {
    events.add('will:$oldResource->$newResource');
    return !veto;
  }

  @override
  Future<bool> renameFile(String oldResource, String newResource) async {
    events.add('run:$oldResource->$newResource');
    return perform;
  }

  @override
  void onDidRenameFile(String oldResource, String newResource) {
    events.add('did:$oldResource->$newResource');
  }

  @override
  Future<bool> createFile(String resource) async {
    events.add('run:create:$resource');
    return perform;
  }

  @override
  void onDidCreateFile(String resource) {
    events.add('did:create:$resource');
  }

  @override
  Future<bool> onWillCreateFile(String resource) async {
    events.add('will:create:$resource');
    return !veto;
  }

  @override
  Future<bool> deleteFile(String resource) async {
    events.add('run:delete:$resource');
    return perform;
  }

  @override
  void onDidDeleteFile(String resource) {
    events.add('did:delete:$resource');
  }

  @override
  Future<bool> onWillDeleteFile(String resource) async {
    events.add('will:delete:$resource');
    return !veto;
  }
}

void main() {
  group('ResourceOperation (upstream BulkFileEdits.apply classification)', () {
    test('classifies rename, copy, delete and create', () {
      // `BulkFileEdits.apply()`:
      //  * new + old without options.copy -> rename;
      //  * new + old with options.copy -> copy;
      //  * old only -> delete;
      //  * new only -> create.
      expect(
        ResourceOperation.fromFileEdit(
          const WorkspaceFileEdit(
            oldResource: 'file:///a.dart',
            newResource: 'file:///b.dart',
          ),
        ).kind,
        ResourceOperationKind.rename,
      );
      expect(
        ResourceOperation.fromFileEdit(
          const WorkspaceFileEdit(
            oldResource: 'file:///a.dart',
            newResource: 'file:///b.dart',
            options: WorkspaceFileEditOptions(copy: true),
          ),
        ).kind,
        ResourceOperationKind.copy,
      );
      expect(
        ResourceOperation.fromFileEdit(
          const WorkspaceFileEdit(oldResource: 'file:///a.dart'),
        ).kind,
        ResourceOperationKind.delete,
      );
      expect(
        ResourceOperation.fromFileEdit(
          const WorkspaceFileEdit(newResource: 'file:///b.dart'),
        ).kind,
        ResourceOperationKind.create,
      );
      // An edit with neither resource produces no operation upstream (it is
      // silently skipped in `BulkFileEdits.apply()`).
      expect(
        ResourceOperation.tryFromFileEdit(const WorkspaceFileEdit()),
        isNull,
      );
      expect(
        ResourceOperation.fromFileEdit(
          const WorkspaceFileEdit(
            oldResource: 'file:///a.dart',
            newResource: 'file:///b.dart',
          ),
        ).operationName,
        'rename',
      );
    });
  });

  group('WorkspaceEditApplier (upstream IBulkEditService.apply)', () {
    test(
      'text edits apply per resource, sorted, with no-op edits dropped',
      () async {
        final Document a = Document.create('foo bar');
        final Document b = Document.create('one two three');
        final WorkspaceEditApplier applier = WorkspaceEditApplier(
          modelForResource: (String resource) {
            if (resource == 'file:///a.dart') return a;
            if (resource == 'file:///b.dart') return b;
            return null;
          },
        );
        final WorkspaceEdit edit = WorkspaceEdit(
          edits: <WorkspaceEditOperation>[
            // Same resource twice, given out of order: `BulkTextEdits` groups
            // by resource and `ModelEditTask.apply` sorts by range start.
            textEdit('file:///b.dart', 1, 5, 1, 8, 'TWO'),
            textEdit('file:///b.dart', 1, 1, 1, 4, 'ONE'),
            // A no-op edit (`ModelEditTask.addEdit`): empty range + empty text.
            textEdit('file:///b.dart', 1, 1, 1, 1, ''),
            textEdit('file:///a.dart', 1, 1, 1, 4, 'FOO'),
          ],
        );
        final BulkEditResult result = await applier.apply(edit);
        expect(result.isApplied, isTrue);
        // Two resources touched -> "Made {n} text edits in {m} files".
        expect(result.ariaSummary, 'Made 4 text edits in 2 files');
        expect(a.getValue(), 'FOO bar');
        expect(b.getValue(), 'ONE TWO three');
      },
    );

    test('an active-editor resource is applied through applyToEditor', () async {
      final Document editorDocument = Document.create('foo bar');
      final List<List<MonacoTextEdit>> applied =
          <List<MonacoTextEdit>>[];
      final WorkspaceEditApplier applier = WorkspaceEditApplier();
      // Upstream `EditorEditTask`: the editor owns the model, so the edits go
      // through `editor.executeEdits` (here: the host's apply callback).
      final BulkEditResult result = await applier.apply(
        const WorkspaceEdit(
          edits: <WorkspaceEditOperation>[
            WorkspaceTextEdit(
              resource: '',
              textEdit: MonacoTextEdit(
                range: Range(1, 1, 1, 4),
                newText: 'FOO',
              ),
            ),
          ],
        ),
        editorModel: editorDocument,
        applyToEditor: applied.add,
      );
      expect(result.isApplied, isTrue);
      expect(applied, hasLength(1));
      expect(applied.single.single.newText, 'FOO');
      // `editor.executeEdits` is the host's responsibility; the document is
      // untouched by the applier in this path.
      expect(editorDocument.getValue(), 'foo bar');
    });

    test('a file rename is routed through the host will/run/did hooks', () async {
      final _RecordingFileHost host = _RecordingFileHost();
      final WorkspaceEditApplier applier = WorkspaceEditApplier(
        fileOperationHost: host,
      );
      final BulkEditResult result = await applier.apply(
        const WorkspaceEdit(
          edits: <WorkspaceEditOperation>[
            WorkspaceFileEdit(
              oldResource: 'file:///old.dart',
              newResource: 'file:///new.dart',
            ),
          ],
        ),
      );
      // `onWillRunWorkingCopyFileOperation` -> perform -> `onDidRun...`.
      expect(host.events, <String>[
        'will:file:///old.dart->file:///new.dart',
        'run:file:///old.dart->file:///new.dart',
        'did:file:///old.dart->file:///new.dart',
      ]);
      expect(result.isApplied, isTrue);
      // `BulkEdit.ariaMessage` for a file-only edit.
      expect(
        result.ariaSummary,
        'Made 0 text edits in 0 files, also created or deleted 1 files',
      );
    });

    test('a mixed edit applies text and file groups in list order', () async {
      final Document document = Document.create('before');
      final List<List<MonacoTextEdit>> applied = <List<MonacoTextEdit>>[];
      final _RecordingFileHost host = _RecordingFileHost();
      final WorkspaceEditApplier applier = WorkspaceEditApplier(
        modelForResource: (String resource) =>
            resource == 'file:///a.dart' ? document : null,
        fileOperationHost: host,
      );
      final BulkEditResult result = await applier.apply(
        WorkspaceEdit(
          edits: <WorkspaceEditOperation>[
            textEdit('file:///a.dart', 1, 1, 1, 7, 'AFTER'),
            const WorkspaceFileEdit(
              oldResource: 'file:///a.dart',
              newResource: 'file:///a_renamed.dart',
            ),
          ],
        ),
      );
      expect(document.getValue(), 'AFTER');
      expect(host.events, <String>[
        'will:file:///a.dart->file:///a_renamed.dart',
        'run:file:///a.dart->file:///a_renamed.dart',
        'did:file:///a.dart->file:///a_renamed.dart',
      ]);
      expect(result.isApplied, isTrue);
      // `BulkEdit.ariaMessage`: "Made {n} text edits in {m} files, also
      // created or deleted {o} files".
      expect(
        result.ariaSummary,
        'Made 1 text edits in 1 files, also created or deleted 1 files',
      );
    });

    test('a stale version and a missing host reject the edit', () async {
      final Document document = Document.create('foo');
      final WorkspaceEditApplier applier = WorkspaceEditApplier(
        modelForResource: (String resource) =>
            resource == 'file:///a.dart' ? document : null,
      );
      // `_validateBeforePrepare` / `ModelEditTask.validate`: the model changed
      // since the edit was computed -> the apply rejects like upstream's
      // rejected promise.
      await expectLater(
        applier.apply(
          WorkspaceEdit(
            edits: <WorkspaceEditOperation>[
              textEdit(
                'file:///a.dart',
                1,
                1,
                1,
                4,
                'bar',
                versionId: 7,
              ),
            ],
          ),
        ),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'file:///a.dart has changed in the meantime',
          ),
        ),
      );
      // A resource operation without a file operation host cannot be applied.
      await expectLater(
        applier.apply(
          const WorkspaceEdit(
            edits: <WorkspaceEditOperation>[
              WorkspaceFileEdit(
                oldResource: 'file:///old.dart',
                newResource: 'file:///new.dart',
              ),
            ],
          ),
        ),
        throwsA(isA<StateError>()),
      );
      // An empty edit reports upstream's "Made no edits" and is not applied.
      final BulkEditResult empty = await applier.apply(const WorkspaceEdit());
      expect(empty.isApplied, isFalse);
      expect(empty.ariaSummary, bulkEditMadeNoEdits);
    });
  });
}
