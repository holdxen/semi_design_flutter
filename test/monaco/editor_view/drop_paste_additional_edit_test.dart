// Upstream-derived tests for `DocumentDropEdit.additionalEdit` /
// `DocumentPasteEdit.additionalEdit` application (MON-F-17).
//
// Reference: VS Code `src/vs/editor/contrib/dropOrPasteInto/browser`:
//
//   * `edit.ts:17-34` `createCombinedWorkspaceEdit(uri, ranges, edit)`:
//       - an empty insert text (`''` or `{ snippet: '' }`) skips the per-range
//         inserts and returns `{ edits: edit.additionalEdit?.edits ?? [] }`
//         (`:18-22`);
//       - otherwise the workspace edit is the per-range insert edits in range
//         order followed by `edit.additionalEdit?.edits` verbatim
//         (`:24-32`).
//   * `postEditWidget.ts:233` (`_bulkEditService.apply(combinedWorkspaceEdit,
//     { editor: this._editor, token })`) and `copyPasteController.ts:511-512`
//     (`showPasteAsPick`'s `createCombinedWorkspaceEdit(model.uri, selections,
//     pickedEdit)` -> `_bulkEditService.apply(..., { editor })`): the inserts
//     and the additional edit are applied as one workspace edit.
//   * `copyPasteController.ts:384-387`: the automatic paste resolver replaces
//     `edit.insertText` and `edit.additionalEdit` with the resolved edit's
//     values (`edit.additionalEdit = resolved.additionalEdit`), so a resolved
//     edit without `additionalEdit` drops a proposed one.
//   * `workbench/contrib/bulkEdit/browser/bulkTextEdits.ts` `EditorEditTask`:
//     text edits for the active editor go through `editor.executeEdits`; other
//     resources through `ModelEditTask` (`model.pushEditOperations`);
//     `BulkFileEdits` drives the working-copy file operations.
//
// The port applies the same combined edit through [WorkspaceEditApplier]:
// editor-document text edits through `editor.action.applyTextEdits`, other
// resources through [DropIntoEditorController.modelForResource], and file
// edits through [DropIntoEditorController.fileOperationHost].
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/language/workspace_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _otherResource = 'file:///other.dart';

MonacoEditorController _controller(String text) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  // Put the caret after the first character so applied text reads 'a...bc'
  // unless a test installs its own selection.
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  return controller;
}

Document _document(String text) {
  final Document document = Document.create(text);
  addTearDown(document.dispose);
  return document;
}

WorkspaceTextEdit _textEdit(String resource, Range range, String newText) =>
    WorkspaceTextEdit(
      resource: resource,
      textEdit: MonacoTextEdit(range: range, newText: newText),
    );

Document? Function(String resource) _otherDocument(Document other) =>
    (String resource) => resource == _otherResource ? other : null;

class _StaticDropProvider implements DocumentDropEditProvider {
  _StaticDropProvider(this.edit);

  final DocumentDropEdit edit;

  @override
  String get id => 'additional-drop';

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedDropEditKinds => <HierarchicalKind>[
    if (edit.kind != null) edit.kind!,
  ];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async => DocumentDropEditsSession(<DocumentDropEdit>[edit]);
}

class _StaticPasteProvider implements DocumentPasteEditProvider {
  _StaticPasteProvider(this.edit);

  final DocumentPasteEdit edit;

  @override
  String get id => 'additional-paste';

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => <HierarchicalKind>[
    if (edit.kind != null) edit.kind!,
  ];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async => DocumentPasteEditsSession(<DocumentPasteEdit>[edit]);
}

/// Provider with the optional upstream `resolveDocumentPasteEdit?` hook
/// (`vs/editor/common/languages.ts:1256`). The resolver result's
/// `additionalEdit` (or its absence) must replace the proposed one.
class _ResolvingPasteProvider
    implements DocumentPasteEditProvider, DocumentPasteEditResolver {
  _ResolvingPasteProvider({
    required this.kind,
    required this.proposed,
    required this.resolved,
  });

  final HierarchicalKind kind;
  final DocumentPasteEdit proposed;
  final DocumentPasteEdit resolved;

  int resolveCalls = 0;

  @override
  String get id => 'resolving-additional';

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => <HierarchicalKind>[kind];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async => DocumentPasteEditsSession(<DocumentPasteEdit>[proposed]);

  @override
  Future<DocumentPasteEdit> resolveDocumentPasteEdit(
    DocumentPasteEdit edit,
    CancellationToken token,
  ) async {
    resolveCalls++;
    return resolved;
  }
}

/// The shared `SimplePasteAndDropProvider` wrapper builds the paste edit from
/// its drop edit; `additionalEdit` must be carried over.
class _SimpleTextProvider extends SimplePasteAndDropProvider {
  _SimpleTextProvider(this.edit)
    : super(const HierarchicalKind('custom.simple'));

  final DocumentDropEdit edit;

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  Future<DocumentDropEdit?> getEdit(
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async => edit;
}

class _RecordingFileHost extends WorkspaceFileOperationHost {
  _RecordingFileHost({this.veto = false});

  final bool veto;
  final List<String> events = <String>[];
  void Function()? onRename;

  @override
  Future<bool> onWillRenameFile(String oldResource, String newResource) async {
    events.add('will:$oldResource->$newResource');
    return !veto;
  }

  @override
  Future<bool> renameFile(String oldResource, String newResource) async {
    onRename?.call();
    events.add('run:$oldResource->$newResource');
    return true;
  }

  @override
  void onDidRenameFile(String oldResource, String newResource) {
    events.add('did:$oldResource->$newResource');
  }
}

void main() {
  group('combined edit application (edit.ts createCombinedWorkspaceEdit)', () {
    test('drop applies per-range inserts plus an additionalEdit on another resource', () async {
      final MonacoEditorController controller = _controller('abc');
      final Document other = _document('one two');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        modelForResource: _otherDocument(other),
      );
      addTearDown(drop.dispose);

      final WorkspaceEdit additionalEdit = WorkspaceEdit(
        edits: <WorkspaceEditOperation>[
          _textEdit(_otherResource, Range(1, 1, 1, 4), 'ONE'),
        ],
      );
      drop.registerDropProvider(
        _StaticDropProvider(
          DocumentDropEdit(
            insertText: 'X',
            title: 'Insert with additional edit',
            kind: const HierarchicalKind('custom.additional'),
            additionalEdit: additionalEdit,
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(result.reason, isNull);
      // `_collectDropEdits` re-wraps the edit with the provider id; the
      // `additionalEdit` reference survives that copy.
      expect(result.edit?.additionalEdit, same(additionalEdit));
      expect(controller.value, 'aXbc');
      expect(other.getValue(), 'ONE two');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
      );
    });

    test('additionalEdit text edits on the editor document join the same undo step', () async {
      final MonacoEditorController controller = _controller('abc def');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(
          DocumentDropEdit(
            insertText: 'X',
            title: 'Insert with editor additional edit',
            kind: const HierarchicalKind('custom.additional'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit('', Range(1, 5, 1, 8), 'Z'),
              ],
            ),
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // One combined bulk edit: insert 'X' at 1,2 and replace `def` with `Z`
      // (`EditorEditTask.apply` -> one `editor.executeEdits` call).
      expect(result.applied, isTrue);
      expect(controller.value, 'aXbc Z');
      // The caret still lands at the end of the inserted text, shifted
      // through the additional edit (none of it precedes the insert).
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
      );
      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'abc def');
      expect(controller.executeCommand('redo'), isTrue);
      expect(controller.value, 'aXbc Z');
    });

    test('a preceding additionalEdit shifts the caret computed for the inserted text', () async {
      final MonacoEditorController controller = _controller('abc def');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(
          DocumentDropEdit(
            insertText: 'X',
            title: 'Insert with a prior additional edit',
            kind: const HierarchicalKind('custom.additional'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                // Replace old `a` (offset 0..1) with `ZZZ` (length 3): the
                // insert at old offset 1 moves right by 2.
                _textEdit('', Range(1, 1, 1, 2), 'ZZZ'),
              ],
            ),
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // `ZZZ` + inserted `X` + `bc def`; the caret must land after `X`
      // (offset 4 -> column 5), not at the unmapped old offset 2.
      expect(result.applied, isTrue);
      expect(controller.value, 'ZZZXbc def');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 5)),
      );
    });

    test(
      'empty insertText applies only additionalEdit (edit.ts:18-22)',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final Document other = _document('one two');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
          modelForResource: _otherDocument(other),
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(
            DocumentDropEdit(
              insertText: '',
              title: 'Only additional edit',
              kind: const HierarchicalKind('custom.additionalOnly'),
              additionalEdit: WorkspaceEdit(
                edits: <WorkspaceEditOperation>[
                  _textEdit(_otherResource, Range(1, 1, 1, 4), 'ONE'),
                ],
              ),
            ),
          ),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        // `createCombinedWorkspaceEdit` returns `{ edits:
        // additionalEdit.edits }` when the insert text is empty, so the drop
        // applies and reports the edit, while the editor document is untouched.
        expect(result.applied, isTrue);
        expect(result.reason, isNull);
        expect(result.edit?.insertText, '');
        expect(controller.value, 'abc');
        expect(other.getValue(), 'ONE two');
      },
    );

    test(
      'empty insertText without additionalEdit stays a no-op (empty-edit)',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(
            DocumentDropEdit(
              insertText: '',
              title: 'Nothing to do',
              kind: const HierarchicalKind('custom.empty'),
              additionalEdit: const WorkspaceEdit(),
            ),
          ),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'empty-edit');
        expect(controller.value, 'abc');
      },
    );

    test(
      'additionalEdit WorkspaceCustomEdit runs its redo hook (ICustomEdit)',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final List<String> events = <String>[];
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(
            DocumentDropEdit(
              insertText: 'X',
              title: 'Custom additional edit',
              kind: const HierarchicalKind('custom.custom'),
              additionalEdit: WorkspaceEdit(
                edits: <WorkspaceEditOperation>[
                  WorkspaceCustomEdit(
                    resource: 'file:///chat.json',
                    undo: () async => events.add('undo'),
                    redo: () async => events.add('redo'),
                  ),
                ],
              ),
            ),
          ),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(controller.value, 'aXbc');
        // `WorkspaceEditApplier` runs a custom edit's `redo` when the workspace
        // edit is applied (upstream's chat paste providers put their attachment
        // work in `ICustomEdit.redo`).
        expect(events, <String>['redo']);
      },
    );

    test('additionalEdit file edits go through fileOperationHost after the text edits', () async {
      final MonacoEditorController controller = _controller('abc');
      final _RecordingFileHost host = _RecordingFileHost();
      String? valueWhenRenamed;
      host.onRename = () => valueWhenRenamed = controller.value;
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        fileOperationHost: host,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(
          DocumentDropEdit(
            insertText: 'X',
            title: 'Insert and rename',
            kind: const HierarchicalKind('custom.additional'),
            additionalEdit: const WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                WorkspaceFileEdit(
                  oldResource: 'file:///a.dart',
                  newResource: 'file:///b.dart',
                ),
              ],
            ),
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'aXbc');
      // `BulkEdit.perform` groups consecutive edits by kind: the text group
      // applies first, then `BulkFileEdits.apply` drives the host callbacks
      // (`onWillRunWorkingCopyFileOperation` -> rename ->
      // `onDidRunWorkingCopyFileOperation`).
      expect(valueWhenRenamed, 'aXbc');
      expect(host.events, <String>[
        'will:file:///a.dart->file:///b.dart',
        'run:file:///a.dart->file:///b.dart',
        'did:file:///a.dart->file:///b.dart',
      ]);
    });

    test(
      'a vetoed additionalEdit file operation reports not-applied',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final _RecordingFileHost host = _RecordingFileHost(veto: true);
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
          fileOperationHost: host,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(
            DocumentDropEdit(
              insertText: 'X',
              title: 'Insert and rename',
              kind: const HierarchicalKind('custom.additional'),
              additionalEdit: const WorkspaceEdit(
                edits: <WorkspaceEditOperation>[
                  WorkspaceFileEdit(
                    oldResource: 'file:///a.dart',
                    newResource: 'file:///b.dart',
                  ),
                ],
              ),
            ),
          ),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        // `PostEditWidgetManager.handleError`: a rejected bulk edit reports
        // `false`/`not-applied` (never throws). The text group ran before the
        // vetoed file group, so the insert remains (like upstream's grouped
        // `BulkEdit.perform`).
        expect(result.applied, isFalse);
        expect(result.reason, 'not-applied');
        expect(host.events, <String>['will:file:///a.dart->file:///b.dart']);
        expect(controller.value, 'aXbc');
      },
    );

    test('a stale additionalEdit version rejects the combined edit before applying', () async {
      final MonacoEditorController controller = _controller('abc');
      final Document other = _document('one two');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        modelForResource: _otherDocument(other),
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(
          DocumentDropEdit(
            insertText: 'X',
            title: 'Stale additional edit',
            kind: const HierarchicalKind('custom.additional'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                WorkspaceTextEdit(
                  resource: _otherResource,
                  textEdit: MonacoTextEdit(
                    range: Range(1, 1, 1, 4),
                    newText: 'ONE',
                  ),
                  versionId: other.getVersionId() + 1,
                ),
              ],
            ),
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // `_validateBeforePrepare` / `ModelEditTask.validate`: the workspace
      // edit is rejected before any text edit (including the insert) runs.
      expect(result.applied, isFalse);
      expect(result.reason, 'not-applied');
      expect(controller.value, 'abc');
      expect(other.getValue(), 'one two');
    });

    test('an additionalEdit text edit for an unknown resource fails without throwing', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(
          DocumentDropEdit(
            insertText: 'X',
            title: 'Unknown resource',
            kind: const HierarchicalKind('custom.additional'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit('file:///missing.dart', Range(1, 1, 1, 1), 'M'),
              ],
            ),
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // `WorkspaceEditApplier` throws `StateError` for an unresolvable
      // resource; the drop path converts it into `not-applied`.
      expect(result.applied, isFalse);
      expect(result.reason, 'not-applied');
    });

    test('editorResource identifies the editor document for URI-addressed additional edits', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        editorResource: 'file:///main.dart',
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(
          DocumentDropEdit(
            insertText: 'X',
            title: 'Insert and replace',
            kind: const HierarchicalKind('custom.additional'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit('file:///main.dart', Range(1, 1, 1, 2), 'Z'),
              ],
            ),
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // edit 1: replace old `a` (offset 0..1) with `Z`; edit 2: insert `X`
      // at old offset 1 -> `ZXbc`, caret after `X` (1,3).
      expect(result.applied, isTrue);
      expect(controller.value, 'ZXbc');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
      );
    });

    test('multi-cursor paste applies the insert at every range and additionalEdit once', () async {
      final MonacoEditorController controller = _controller('abcd');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(1, 3)),
      ]);
      final Document other = _document('other');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        modelForResource: _otherDocument(other),
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(
          DocumentPasteEdit(
            insertText: 'X',
            title: 'Multi-cursor with additional edit',
            kind: const HierarchicalKind('custom.multi'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit(_otherResource, Range(1, 1, 1, 6), 'OTHER'),
              ],
            ),
          ),
        ),
      );

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // Paste targets every selection; `additionalEdit.edits` are appended
      // once to the combined edit, not per range.
      expect(result.applied, isTrue);
      expect(controller.value, 'XabXcd');
      expect(other.getValue(), 'OTHER');
      expect(controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(1, 5)),
      ]);
    });
  });

  group('paste paths carrying additionalEdit', () {
    test('automatic paste uses the resolver insertText and additionalEdit (copyPasteController.ts:384-387)', () async {
      final MonacoEditorController controller = _controller('abc');
      final Document other = _document('fresh cheese');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        modelForResource: _otherDocument(other),
      );
      addTearDown(drop.dispose);
      const HierarchicalKind kind = HierarchicalKind('custom.resolve');
      final WorkspaceEdit resolvedAdditionalEdit = WorkspaceEdit(
        edits: <WorkspaceEditOperation>[
          _textEdit(_otherResource, Range(1, 1, 1, 6), 'FRESH'),
        ],
      );
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: kind,
        proposed: DocumentPasteEdit(
          insertText: 'PLACEHOLDER',
          title: 'Proposal',
          kind: kind,
          additionalEdit: WorkspaceEdit(
            edits: <WorkspaceEditOperation>[
              _textEdit(_otherResource, Range(1, 1, 1, 6), 'STALE'),
            ],
          ),
        ),
        resolved: DocumentPasteEdit(
          insertText: '',
          title: 'Resolver Title',
          kind: const HierarchicalKind('resolver.kind'),
          additionalEdit: resolvedAdditionalEdit,
        ),
      );
      drop.registerPasteProvider(provider);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // The proposal's `additionalEdit` (replace `fresh` with `STALE`) is
      // replaced by the resolver's (replace `fresh` with `FRESH`); the
      // resolved empty insertText skips the per-range inserts but the
      // resolved additionalEdit still applies (edit.ts:18-22).
      expect(provider.resolveCalls, 1);
      expect(result.applied, isTrue);
      expect(result.reason, isNull);
      expect(result.edit?.title, 'Proposal');
      expect(result.edit?.insertText, '');
      expect(result.edit?.additionalEdit, same(resolvedAdditionalEdit));
      expect(controller.value, 'abc');
      expect(other.getValue(), 'FRESH cheese');
    });

    test('a resolver result without additionalEdit drops the proposed additionalEdit', () async {
      final MonacoEditorController controller = _controller('abc');
      final Document other = _document('fresh cheese');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        modelForResource: _otherDocument(other),
      );
      addTearDown(drop.dispose);
      const HierarchicalKind kind = HierarchicalKind('custom.resolve');
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: kind,
        proposed: DocumentPasteEdit(
          insertText: 'PLACEHOLDER',
          title: 'Proposal',
          kind: kind,
          additionalEdit: WorkspaceEdit(
            edits: <WorkspaceEditOperation>[
              _textEdit(_otherResource, Range(1, 1, 1, 6), 'STALE'),
            ],
          ),
        ),
        resolved: const DocumentPasteEdit(
          insertText: 'R',
          title: 'Resolver Title',
          kind: HierarchicalKind('resolver.kind'),
        ),
      );
      drop.registerPasteProvider(provider);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // Upstream line 386 is an assignment: `edit.additionalEdit =
      // resolved.additionalEdit`, so a resolver that returns no
      // additionalEdit clears the proposed one.
      expect(result.applied, isTrue);
      expect(controller.value, 'aRbc');
      expect(other.getValue(), 'fresh cheese');
      expect(result.edit?.additionalEdit, isNull);
    });

    test('explicit pasteAs applies the picked edit additionalEdit without resolving', () async {
      final MonacoEditorController controller = _controller('abc');
      final Document other = _document('one two');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        modelForResource: _otherDocument(other),
      );
      addTearDown(drop.dispose);
      const HierarchicalKind kind = HierarchicalKind('custom.pick');
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: kind,
        proposed: DocumentPasteEdit(
          insertText: 'P',
          title: 'Pick',
          kind: kind,
          additionalEdit: WorkspaceEdit(
            edits: <WorkspaceEditOperation>[
              _textEdit(_otherResource, Range(1, 1, 1, 4), 'ONE'),
            ],
          ),
        ),
        resolved: const DocumentPasteEdit(
          insertText: 'NOPE',
          title: 'Resolver Title',
          kind: HierarchicalKind('resolver.kind'),
        ),
      );
      drop.registerPasteProvider(provider);

      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
        preference: const PastePreference.only('custom.pick'),
      );

      // `showPasteAsPick` goes straight to `createCombinedWorkspaceEdit` with
      // the picked edit; `resolveDocumentPasteEdit` is never called.
      expect(provider.resolveCalls, 0);
      expect(result.applied, isTrue);
      expect(controller.value, 'aPbc');
      expect(other.getValue(), 'ONE two');
    });

    test(
      'SimplePasteAndDropProvider copies additionalEdit into the paste edit',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final Document other = _document('one two');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
          modelForResource: _otherDocument(other),
        );
        addTearDown(drop.dispose);
        final WorkspaceEdit additionalEdit = WorkspaceEdit(
          edits: <WorkspaceEditOperation>[
            _textEdit(_otherResource, Range(1, 1, 1, 4), 'ONE'),
          ],
        );
        drop.registerPasteProvider(
          _SimpleTextProvider(
            DocumentDropEdit(
              insertText: 'X',
              title: 'Simple',
              kind: const HierarchicalKind('custom.simple'),
              additionalEdit: additionalEdit,
            ),
          ),
        );

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(result.edit, isA<DocumentPasteEdit>());
        expect(result.edit?.additionalEdit, same(additionalEdit));
        expect(controller.value, 'aXbc');
        expect(other.getValue(), 'ONE two');
      },
    );

    test(
      'post-edit selector re-pick applies the picked edit additionalEdit',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final Document other = _document('one two');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
          modelForResource: _otherDocument(other),
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(
            const DocumentDropEdit(
              insertText: 'ONE',
              title: 'First',
              kind: HierarchicalKind('custom.first'),
            ),
          ),
        );
        drop.registerDropProvider(
          _StaticDropProvider(
            DocumentDropEdit(
              insertText: 'TWO',
              title: 'Second',
              kind: const HierarchicalKind('custom.second'),
              additionalEdit: WorkspaceEdit(
                edits: <WorkspaceEditOperation>[
                  _textEdit(_otherResource, Range(1, 1, 1, 4), 'ONE'),
                ],
              ),
            ),
          ),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(result.selectorShown, isTrue);
        expect(drop.selector!.length, 2);
        expect(controller.value, 'ONEabc');
        expect(other.getValue(), 'one two');

        // Upstream `onDidSelectEdit`: undo the applied edit, then apply the
        // picked one (whose `additionalEdit` now runs too).
        final bool picked = await drop.selectSelectorItem(1);
        expect(picked, isTrue);
        expect(controller.value, 'TWOabc');
        expect(other.getValue(), 'ONE two');
        expect(drop.hasSelector, isTrue);
        expect(drop.selector!.activeEditIndex, 1);
      },
    );
  });
}
