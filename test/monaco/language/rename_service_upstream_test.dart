// Upstream-derived tests for the rename service layer (MON-F-50).
//
// Reference: VS Code `src/vs/editor/contrib/rename/browser/rename.ts`
// (commit bfbf12b35b9) — `RenameSkeleton`, `hasProvider`, `prepareRename`,
// `rawRename`, `rename` — and the provider contract in
// `src/vs/editor/common/languages.ts` (`RenameProvider`,
// `resolveRenameLocation?`, `RenameLocation & Rejection`,
// `WorkspaceEdit & Rejection`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// A plain provider: returns the given edits (or null) and records calls.
class _PlainRename implements RenameProvider {
  _PlainRename({this.edits, this.throws = false});

  final List<MonacoTextEdit>? edits;
  final bool throws;
  int calls = 0;
  String? lastNewName;
  Position? lastPosition;

  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async {
    calls++;
    lastPosition = position;
    lastNewName = newName;
    if (throws) throw StateError('rename failed');
    return edits;
  }
}

/// A provider with the optional `resolveRenameLocation` capability (upstream's
/// optional `RenameProvider.resolveRenameLocation`).
class _PrepareRename extends _PlainRename implements RenamePrepareProvider {
  _PrepareRename({
    super.edits,
    this.prepareRange,
    this.placeholder,
    this.rejectReason,
  });

  final Range? prepareRange;
  final String? placeholder;
  final String? rejectReason;
  int prepareCalls = 0;

  @override
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    prepareCalls++;
    return RenamePrepareResult(
      range: prepareRange,
      placeholder: placeholder,
      rejectReason: rejectReason,
    );
  }
}

/// A provider returning upstream's `WorkspaceEdit & Rejection`.
class _WorkspaceRename extends _PlainRename implements RenameWorkspaceProvider {
  _WorkspaceRename({required this.result});

  final RenameWorkspaceResult? result;
  int workspaceCalls = 0;

  @override
  Future<RenameWorkspaceResult?> provideRenameWorkspaceEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async {
    workspaceCalls++;
    return result;
  }
}

MonacoEditorController _controller({
  String text = 'foo bar',
  bool readOnly = false,
}) => MonacoEditorController(
  text: text,
  languageId: 'dart',
  options: MonacoEditorOptions(readOnly: readOnly),
);

RenameService _service({
  List<RenameProvider> providers = const <RenameProvider>[],
  List<int> priorities = const <int>[],
}) {
  final RenameService service = RenameService();
  for (int i = 0; i < providers.length; i++) {
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: providers[i],
      priority: i < priorities.length ? priorities[i] : providers.length - i,
    );
  }
  return service;
}

MonacoTextEdit edit(int sl, int sc, int el, int ec, String text) =>
    MonacoTextEdit(range: Range(sl, sc, el, ec), newText: text);

void main() {
  group('hasProvider (upstream hasProvider)', () {
    test('is false without a provider and true with one', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      expect(_service().hasProvider(controller), isFalse);
      expect(
        _service(providers: <RenameProvider>[_PlainRename()])
            .hasProvider(controller),
        isTrue,
      );
    });

    test('only counts providers matching the language', () {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final RenameService service = RenameService();
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _PlainRename(),
      );
      expect(service.hasProvider(controller), isFalse);
    });
  });

  group(
    'resolveRenameLocation (upstream RenameSkeleton.resolveRenameLocation)',
    () {
      test('falls back to the word under the cursor', () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final RenameService service = _service(
          providers: <RenameProvider>[_PlainRename()],
        );
        final RenameLocationResult resolved = await service
            .resolveRenameLocation(
              controller: controller,
              position: const Position(1, 2),
            );
        expect(resolved.range, Range(1, 1, 1, 4));
        expect(resolved.text, 'foo');
        expect(resolved.rejectReason, isNull);
      });

      test('uses an empty collapsed range when there is no word', () async {
        final MonacoEditorController controller = _controller(text: 'foo;');
        addTearDown(controller.dispose);
        final RenameService service = _service(
          providers: <RenameProvider>[_PlainRename()],
        );
        // `;` is a word separator, so no word touches the end-of-line column 5;
        // upstream falls back to `Range.fromPositions(position)` with an empty
        // text.
        final RenameLocationResult resolved = await service
            .resolveRenameLocation(
              controller: controller,
              position: const Position(1, 5),
            );
        expect(resolved.text, '');
        expect(resolved.range, Range(1, 5, 1, 5));
      });

      test('prefers a provider-prepared range and placeholder', () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _PrepareRename prepared = _PrepareRename(
          prepareRange: Range(1, 5, 1, 8),
          placeholder: 'baz',
        );
        final RenameService service = _service(
          providers: <RenameProvider>[prepared],
        );
        final RenameLocationResult resolved = await service
            .resolveRenameLocation(
              controller: controller,
              position: const Position(1, 6),
            );
        expect(resolved.range, Range(1, 5, 1, 8));
        expect(resolved.text, 'baz');
        expect(resolved.rejectReason, isNull);
      });

      test('without a placeholder the prepared range text is used', () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _PrepareRename prepared = _PrepareRename(
          prepareRange: Range(1, 5, 1, 8),
        );
        final RenameService service = _service(
          providers: <RenameProvider>[prepared],
        );
        final RenameLocationResult resolved = await service
            .resolveRenameLocation(
              controller: controller,
              position: const Position(1, 6),
            );
        expect(resolved.text, 'bar');
      });

      test(
        'a rejecting provider is skipped in favour of the next location',
        () async {
          final MonacoEditorController controller = _controller();
          addTearDown(controller.dispose);
          final _PrepareRename rejecting = _PrepareRename(
            rejectReason: 'not renameable',
            prepareRange: Range(1, 1, 1, 4),
          );
          final _PrepareRename accepting = _PrepareRename(
            prepareRange: Range(1, 5, 1, 8),
            placeholder: 'next',
          );
          final RenameService service = _service(
            providers: <RenameProvider>[rejecting, accepting],
          );
          final RenameLocationResult resolved = await service
              .resolveRenameLocation(
                controller: controller,
                position: const Position(1, 2),
              );
          expect(resolved.range, Range(1, 5, 1, 8));
          expect(resolved.text, 'next');
          expect(resolved.rejectReason, isNull);
          expect(rejecting.prepareCalls, 1);
          expect(accepting.prepareCalls, 1);
        },
      );

      test(
        'joins the rejection reasons when no provider prepared a location',
        () async {
          final MonacoEditorController controller = _controller();
          addTearDown(controller.dispose);
          final _PrepareRename first = _PrepareRename(
            rejectReason: 'first reason',
          );
          final _PrepareRename second = _PrepareRename(
            rejectReason: 'second reason',
          );
          final _PlainRename plain = _PlainRename();
          final RenameService service = _service(
            providers: <RenameProvider>[first, second, plain],
          );
          final RenameLocationResult resolved = await service
              .resolveRenameLocation(
                controller: controller,
                position: const Position(1, 2),
              );
          // No location from any prepare provider: the word under the cursor is
          // used, and both rejections are joined with a newline.
          expect(resolved.range, Range(1, 1, 1, 4));
          expect(resolved.text, 'foo');
          expect(resolved.rejectReason, 'first reason\nsecond reason');
          // The loop stops at the first provider without the capability.
          expect(plain.calls, 0);
        },
      );

      test('a null prepare result continues with the next provider', () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _PrepareRename first = _PrepareRename();
        final _PrepareRename second = _PrepareRename(
          prepareRange: Range(1, 5, 1, 8),
          placeholder: 'bar',
        );
        final RenameService service = _service(
          providers: <RenameProvider>[first, second],
        );
        final RenameLocationResult resolved = await service
            .resolveRenameLocation(
              controller: controller,
              position: const Position(1, 6),
            );
        expect(resolved.range, Range(1, 5, 1, 8));
        expect(resolved.text, 'bar');
      });
    },
  );

  group('provideRenameEdits / rawRename (upstream _provideRenameEdits)', () {
    test('starts with the provider that prepared the location', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _PrepareRename rejecting = _PrepareRename(rejectReason: 'nope');
      final _PrepareRename prepared = _PrepareRename(
        prepareRange: Range(1, 5, 1, 8),
        placeholder: 'bar',
        edits: <MonacoTextEdit>[edit(1, 5, 1, 8, 'bar2')],
      );
      final _PlainRename fallback = _PlainRename(
        edits: <MonacoTextEdit>[edit(1, 1, 1, 4, 'fallback')],
      );
      final RenameService service = _service(
        providers: <RenameProvider>[rejecting, prepared, fallback],
      );
      final RenameWorkspaceResult result = await service.rename(
        controller: controller,
        position: const Position(1, 6),
        newName: 'bar2',
      );
      // `_providerRenameIdx` points at the prepared provider, so the edit
      // phase starts there (the higher-priority rejecting provider is not
      // asked again).
      expect(result.edit.textEdits.single.textEdit.newText, 'bar2');
      expect(prepared.calls, 1);
      expect(rejecting.calls, 0);
      expect(fallback.calls, 0);
    });

    test('falls through null results and rejections', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _PlainRename none = _PlainRename(edits: null);
      final _WorkspaceRename rejecting = _WorkspaceRename(
        result: const RenameWorkspaceResult(
          edit: WorkspaceEdit(),
          rejectReason: 'refused',
        ),
      );
      final _PlainRename good = _PlainRename(
        edits: <MonacoTextEdit>[edit(1, 1, 1, 4, 'ok')],
      );
      final RenameService service = _service(
        providers: <RenameProvider>[none, rejecting, good],
      );
      final RenameWorkspaceResult result = await service.rawRename(
        controller: controller,
        position: const Position(1, 2),
        newName: 'ok',
      );
      expect(result.isRejected, isFalse);
      expect(result.edit.textEdits.single.textEdit.newText, 'ok');
      expect(none.calls, 1);
      expect(rejecting.workspaceCalls, 1);
      expect(good.calls, 1);
      expect(good.lastNewName, 'ok');
    });

    test('accumulates "No result." and provider rejections', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _PlainRename none = _PlainRename(edits: null);
      final _WorkspaceRename rejecting = _WorkspaceRename(
        result: const RenameWorkspaceResult(
          edit: WorkspaceEdit(),
          rejectReason: 'refused',
        ),
      );
      final _PlainRename none2 = _PlainRename(edits: null);
      final RenameService service = _service(
        providers: <RenameProvider>[none, rejecting, none2],
      );
      final RenameWorkspaceResult result = await service.rawRename(
        controller: controller,
        position: const Position(1, 2),
        newName: 'x',
      );
      expect(result.isRejected, isTrue);
      expect(result.edit.isEmpty, isTrue);
      // Upstream `rejects.concat(nls.localize('no result', "No result."))`
      // interleaved with the provider's rejectReason, joined by '\n'.
      expect(result.rejectReason, 'No result.\nrefused\nNo result.');
      expect(renameNoResultMessage, 'No result.');
    });

    test(
      'a throwing provider is isolated and contributes "No result."',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _PlainRename broken = _PlainRename(throws: true);
        final _PlainRename good = _PlainRename(
          edits: <MonacoTextEdit>[edit(1, 1, 1, 4, 'ok')],
        );
        final RenameService service = _service(
          providers: <RenameProvider>[broken, good],
        );
        final RenameWorkspaceResult result = await service.rawRename(
          controller: controller,
          position: const Position(1, 2),
          newName: 'ok',
        );
        expect(result.isRejected, isFalse);
        expect(result.edit.textEdits.single.textEdit.newText, 'ok');
      },
    );

    test('no provider yields an empty edit without a rejection', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final RenameWorkspaceResult result = await _service().rawRename(
        controller: controller,
        position: const Position(1, 2),
        newName: 'x',
      );
      expect(result.edit.isEmpty, isTrue);
      expect(result.rejectReason, isNull);
    });
  });

  group('rename (upstream rename)', () {
    test(
      'a rejected location returns early without asking for edits',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _PrepareRename rejecting = _PrepareRename(
          rejectReason: 'cannot rename',
          edits: <MonacoTextEdit>[edit(1, 1, 1, 4, 'never')],
        );
        final RenameService service = _service(
          providers: <RenameProvider>[rejecting],
        );
        final RenameWorkspaceResult result = await service.rename(
          controller: controller,
          position: const Position(1, 2),
          newName: 'never',
        );
        expect(result.isRejected, isTrue);
        expect(result.rejectReason, 'cannot rename');
        expect(result.edit.isEmpty, isTrue);
        expect(rejecting.calls, 0);
      },
    );

    test(
      'a rename is not rejected by preparation rejections that were skipped',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _PrepareRename rejecting = _PrepareRename(rejectReason: 'no');
        final _PrepareRename accepting = _PrepareRename(
          prepareRange: Range(1, 1, 1, 4),
          edits: <MonacoTextEdit>[edit(1, 1, 1, 4, 'renamed')],
        );
        final RenameService service = _service(
          providers: <RenameProvider>[rejecting, accepting],
        );
        final RenameWorkspaceResult result = await service.rename(
          controller: controller,
          position: const Position(1, 2),
          newName: 'renamed',
        );
        expect(result.isRejected, isFalse);
        expect(result.edit.textEdits.single.textEdit.newText, 'renamed');
      },
    );
  });

  group('WorkspaceEdit & Rejection (upstream languages.ts)', () {
    test(
      'a workspace provider keeps text edits, versions and file edits',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final WorkspaceEdit workspaceEdit = WorkspaceEdit(
          edits: <WorkspaceEditOperation>[
            WorkspaceTextEdit(
              resource: 'file:///a.dart',
              textEdit: edit(1, 1, 1, 4, 'renamed'),
              versionId: 3,
            ),
            WorkspaceTextEdit(
              resource: 'file:///b.dart',
              textEdit: edit(2, 3, 2, 7, 'renamed2'),
            ),
            const WorkspaceFileEdit(
              oldResource: 'file:///old.dart',
              newResource: 'file:///new.dart',
              options: WorkspaceFileEditOptions(overwrite: true),
            ),
          ],
        );
        final _WorkspaceRename provider = _WorkspaceRename(
          result: RenameWorkspaceResult(edit: workspaceEdit),
        );
        final RenameService service = _service(
          providers: <RenameProvider>[provider],
        );
        final RenameWorkspaceResult result = await service.rename(
          controller: controller,
          position: const Position(1, 2),
          newName: 'renamed',
        );
        expect(result.isRejected, isFalse);
        expect(result.edit.textEdits, hasLength(2));
        expect(result.edit.textEdits[0].resource, 'file:///a.dart');
        expect(result.edit.textEdits[0].versionId, 3);
        expect(result.edit.textEdits[1].textEdit.newText, 'renamed2');
        expect(result.edit.fileEdits, hasLength(1));
        expect(result.edit.fileEdits.single.oldResource, 'file:///old.dart');
        expect(result.edit.fileEdits.single.newResource, 'file:///new.dart');
        expect(result.edit.fileEdits.single.options?.overwrite, isTrue);
        expect(result.edit.resources, <String>[
          'file:///a.dart',
          'file:///b.dart',
          'file:///old.dart',
          'file:///new.dart',
        ]);
        expect(result.edit.textEditsFor('file:///a.dart'), hasLength(1));
        expect(provider.workspaceCalls, 1);
      },
    );

    test(
      'a plain provider result is wrapped as a text-edit workspace edit',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _PlainRename provider = _PlainRename(
          edits: <MonacoTextEdit>[
            edit(1, 1, 1, 4, 'one'),
            edit(2, 1, 2, 4, 'two'),
          ],
        );
        final RenameService service = _service(
          providers: <RenameProvider>[provider],
        );
        final RenameWorkspaceResult result = await service.rawRename(
          controller: controller,
          position: const Position(1, 2),
          newName: 'one',
        );
        expect(result.edit.textEdits, hasLength(2));
        // Upstream's document-only providers produce edits without a resource;
        // the wrapper uses the empty resource for that case.
        expect(
          result.edit.textEdits.every(
            (WorkspaceTextEdit edit) => edit.resource.isEmpty,
          ),
          isTrue,
        );
        expect(result.edit.fileEdits, isEmpty);
        expect(result.edit.resources, <String>['']);
      },
    );
  });

  group('document-only projection (RenameService.provideRename)', () {
    test('projects workspace text edits to MonacoTextEdit', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _PlainRename provider = _PlainRename(
        edits: <MonacoTextEdit>[
          edit(1, 1, 1, 4, 'renamed'),
          edit(2, 1, 2, 4, 'renamed'),
        ],
      );
      final RenameService service = _service(
        providers: <RenameProvider>[provider],
      );
      final List<MonacoTextEdit>? edits = await service.provideRename(
        controller: controller,
        position: const Position(1, 2),
        newName: 'renamed',
      );
      expect(edits, hasLength(2));
      expect(edits!.first.range, Range(1, 1, 1, 4));
      expect(edits.first.newText, 'renamed');
    });

    test(
      'returns null when every provider rejects or returns nothing',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _WorkspaceRename rejecting = _WorkspaceRename(
          result: const RenameWorkspaceResult(
            edit: WorkspaceEdit(),
            rejectReason: 'no',
          ),
        );
        final _PlainRename none = _PlainRename(edits: null);
        final RenameService service = _service(
          providers: <RenameProvider>[rejecting, none],
        );
        expect(
          await service.provideRename(
            controller: controller,
            position: const Position(1, 2),
            newName: 'x',
          ),
          isNull,
        );
      },
    );
  });
}
