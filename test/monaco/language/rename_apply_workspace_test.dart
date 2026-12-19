// Upstream-derived tests for applying a rename's workspace edit
// (MON-F-50: file rename event + UI handler, applying a workspace edit with
// `ResourceOperation`s).
//
// Reference: VS Code `src/vs/editor/contrib/rename/browser/rename.ts`
// (commit bfbf12b35b9) — `RenameController.run()` hands the whole
// `WorkspaceEdit & Rejection` to `IBulkEditService.apply(...)` and then
// `alert(nls.localize('aria', "Successfully renamed '{0}' to '{1}'. Summary: {2}"))`,
// reports a rejection through `INotificationService.info` and an apply failure
// through `INotificationService.error(nls.localize('rename.failedApply',
// "Rename failed to apply edits"))`; `RenameAction`'s precondition is
// `EditorContextKeys.writable && EditorContextKeys.hasRenameProvider`. The
// file operation itself goes through the workbench
// `BulkFileEdits`/`IWorkingCopyFileService` (`onWillRunWorkingCopyFileOperation`
// / `onDidRunWorkingCopyFileOperation`), not through any file-rename bar in
// `rename.ts`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MonacoTextEdit edit(int sl, int sc, int el, int ec, String text) =>
    MonacoTextEdit(range: Range(sl, sc, el, ec), newText: text);

MonacoEditorController _controller({
  String text = 'foo bar',
  bool readOnly = false,
}) => MonacoEditorController(
  text: text,
  languageId: 'dart',
  options: MonacoEditorOptions(readOnly: readOnly),
);

/// Records the `onWillRenameFile` -> `renameFile` -> `onDidRenameFile` order
/// and can fail the operation (upstream: a rejected working copy operation).
class _RenameHost extends WorkspaceFileOperationHost {
  _RenameHost({this.succeeds = true});

  final bool succeeds;
  final List<String> events = <String>[];

  @override
  Future<bool> onWillRenameFile(String oldResource, String newResource) async {
    events.add('will:$oldResource->$newResource');
    return true;
  }

  @override
  Future<bool> renameFile(String oldResource, String newResource) async {
    events.add('run:$oldResource->$newResource');
    return succeeds;
  }

  @override
  void onDidRenameFile(String oldResource, String newResource) {
    events.add('did:$oldResource->$newResource');
  }
}

void main() {
  group('RenameService.applyRenameEdits (upstream rename.ts apply)', () {
    test(
      'a file rename calls the host hooks and the success aria text is '
      'announced',
      () async {
        final MonacoEditorController controller = _controller(text: 'foo bar');
        addTearDown(controller.dispose);
        final List<String> announced = <String>[];
        controller.addAnnouncementListener(announced.add);
        final _RenameHost host = _RenameHost();
        final RenameService service = RenameService(
          null,
          host,
        );
        final RenameWorkspaceResult result = RenameWorkspaceResult(
          edit: WorkspaceEdit(
            edits: <WorkspaceEditOperation>[
              WorkspaceTextEdit(
                resource: '',
                textEdit: edit(1, 1, 1, 4, 'baz'),
              ),
              // A rename result that renames the file itself; the port routes
              // it through the host (upstream `BulkFileEdits`).
              const WorkspaceFileEdit(
                oldResource: 'file:///foo.dart',
                newResource: 'file:///bar.dart',
              ),
            ],
          ),
        );
        final BulkEditResult applied = await service.applyRenameEdits(
          controller: controller,
          result: result,
          oldName: 'foo',
          newName: 'baz',
        );
        expect(applied.isApplied, isTrue);
        expect(controller.value, 'baz bar');
        expect(host.events, <String>[
          'will:file:///foo.dart->file:///bar.dart',
          'run:file:///foo.dart->file:///bar.dart',
          'did:file:///foo.dart->file:///bar.dart',
        ]);
        expect(
          announced,
          <String>[
            "Successfully renamed 'foo' to 'baz'. Summary: Made 1 text edits "
                'in 1 files, also created or deleted 1 files',
          ],
        );
      },
    );

    test(
      'a read-only editor rejects the apply (upstream writable precondition)',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'foo bar',
          readOnly: true,
        );
        addTearDown(controller.dispose);
        final List<String> announced = <String>[];
        controller.addAnnouncementListener(announced.add);
        final RenameService service = RenameService();
        final RenameWorkspaceResult result = RenameWorkspaceResult(
          edit: WorkspaceEdit(
            edits: <WorkspaceEditOperation>[
              WorkspaceTextEdit(
                resource: '',
                textEdit: edit(1, 1, 1, 4, 'baz'),
              ),
            ],
          ),
        );
        final BulkEditResult applied = await service.applyRenameEdits(
          controller: controller,
          result: result,
          oldName: 'foo',
          newName: 'baz',
        );
        // `RenameAction` is gated on `EditorContextKeys.writable`; the rename
        // never applies and nothing is announced.
        expect(applied.isApplied, isFalse);
        expect(controller.value, 'foo bar');
        expect(announced, isEmpty);
      },
    );

    test('a rejected rename announces its reason verbatim', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<String> announced = <String>[];
      controller.addAnnouncementListener(announced.add);
      final RenameService service = RenameService();
      final BulkEditResult applied = await service.applyRenameEdits(
        controller: controller,
        result: const RenameWorkspaceResult(
          edit: WorkspaceEdit(),
          rejectReason: 'cannot rename',
        ),
      );
      // Upstream `this._notificationService.info(renameResult.rejectReason)`.
      expect(applied.isApplied, isFalse);
      expect(announced, <String>['cannot rename']);
      expect(controller.value, 'foo bar');
    });

    test(
      'a failing file operation announces upstream\'s apply failure text',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final List<String> announced = <String>[];
        controller.addAnnouncementListener(announced.add);
        final _RenameHost host = _RenameHost(succeeds: false);
        final RenameService service = RenameService(null, host);
        final BulkEditResult applied = await service.applyRenameEdits(
          controller: controller,
          result: const RenameWorkspaceResult(
            edit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                WorkspaceFileEdit(
                  oldResource: 'file:///foo.dart',
                  newResource: 'file:///bar.dart',
                ),
              ],
            ),
          ),
        );
        // Upstream `rename.ts`'s catch branch:
        // `notificationService.error(nls.localize('rename.failedApply',
        // "Rename failed to apply edits"))`.
        expect(applied.isApplied, isFalse);
        expect(announced, <String>['Rename failed to apply edits']);
      },
    );
  });
}
