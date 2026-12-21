// Upstream-derived tests for `CopyPasteController`'s lazy paste edit
// resolution (`vs/editor/contrib/dropOrPasteInto/browser/copyPasteController.ts`):
//
//   * automatic paste (`doPasteInline`, `:373-389`) passes the chosen edit
//     through `PostEditWidgetManager.applyEditAndShowIfNeeded`'s resolve
//     callback: when the provider has `resolveDocumentPasteEdit?` (`:374-378`)
//     it runs the hook and replaces the edit's `insertText` / `additionalEdit`
//     with the resolved values (`:384-388`);
//   * while the hook runs, `_pasteProgressManager.showWhile(...)` shows
//     `Resolving paste edit for '{0}'. Click to cancel` at
//     `selections[0].getEndPosition()` with a zero show delay (`:379-382`);
//   * the editor-state token cancels the resolve when the content or selection
//     changes (`postEditWidget.ts:219-226`);
//   * a resolver error never applies: `handleError` returns false and keeps the
//     widget available (`postEditWidget.ts:204-212`);
//   * the explicit `pasteAs` / picker path (`showPasteAsPick`, `:416-510`)
//     applies edits directly through `createCombinedWorkspaceEdit` and never
//     calls `resolveDocumentPasteEdit`;
//   * only the fields the resolver returns replace the proposed edit's
//     `insertText` / `additionalEdit`; the proposal's title, kind, handled MIME
//     type, yield-to list and provider stay (`:384-387`).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/inline_progress.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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

/// A paste provider with the optional upstream `resolveDocumentPasteEdit?`
/// hook (`DocumentPasteEditResolver` in this port). The hook's result
/// deliberately changes every field except `insertText`; the controller must
/// keep the proposal's metadata.
class _ResolvingPasteProvider
    implements DocumentPasteEditProvider, DocumentPasteEditResolver {
  _ResolvingPasteProvider({
    this.id = 'resolving-paste',
    required this.kind,
    required this.insertText,
    this.title = 'Resolve Candidate',
    this.editProviderId,
    this.resolvedInsertText = 'RESOLVED',
  });

  @override
  final String? id;
  final HierarchicalKind kind;
  final String insertText;
  final String title;
  final String? handledMimeType = EditorMimeTypes.text;

  /// Set on the proposed edit itself, to distinguish the edit's provider id
  /// from the provider's `id`.
  final String? editProviderId;
  final String resolvedInsertText;

  int provideCalls = 0;
  int resolveCalls = 0;
  DocumentPasteEdit? seenResolveEdit;
  CancellationToken? seenResolveToken;

  /// When set, `resolveDocumentPasteEdit` waits for this before returning.
  Completer<void>? gate;

  /// When set, `resolveDocumentPasteEdit` throws this instead of resolving.
  Object? resolveError;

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
  ) async {
    provideCalls++;
    return DocumentPasteEditsSession(<DocumentPasteEdit>[
      DocumentPasteEdit(
        insertText: insertText,
        title: title,
        kind: kind,
        handledMimeType: handledMimeType,
        yieldTo: const <DropYieldTo>[
          DropYieldTo.kind(HierarchicalKind('text.plain')),
        ],
        providerId: editProviderId,
      ),
    ]);
  }

  @override
  Future<DocumentPasteEdit> resolveDocumentPasteEdit(
    DocumentPasteEdit edit,
    CancellationToken token,
  ) async {
    resolveCalls++;
    seenResolveEdit = edit;
    seenResolveToken = token;
    final Completer<void>? waitFor = gate;
    if (waitFor != null) await waitFor.future;
    final Object? error = resolveError;
    if (error != null) throw error;
    return DocumentPasteEdit(
      insertText: resolvedInsertText,
      // Every non-insertText field is different from the proposal: upstream
      // `copyPasteController.ts:384-387` only copies `insertText` and
      // `additionalEdit` back into the proposal.
      title: 'Resolver Title',
      kind: const HierarchicalKind('resolver.kind'),
      handledMimeType: 'resolver/mime',
      yieldTo: const <DropYieldTo>[DropYieldTo.mimeType('resolver/mime')],
      providerId: 'resolver-provider-id',
    );
  }
}

/// A paste provider without the optional `resolveDocumentPasteEdit` hook.
class _PlainPasteProvider implements DocumentPasteEditProvider {
  _PlainPasteProvider({this.editProviderId});

  @override
  String? get id => 'plain-paste';
  final HierarchicalKind kind = const HierarchicalKind('custom.plain');
  final String insertText = 'PLAIN';
  final String title = 'Plain Candidate';
  final String? editProviderId;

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
  ) async {
    return DocumentPasteEditsSession(<DocumentPasteEdit>[
      DocumentPasteEdit(
        insertText: insertText,
        title: title,
        kind: kind,
        handledMimeType: EditorMimeTypes.text,
        yieldTo: const <DropYieldTo>[
          DropYieldTo.kind(HierarchicalKind('text.plain')),
        ],
        providerId: editProviderId,
      ),
    ]);
  }
}

Future<void> _flushMicrotasks() async {
  for (int i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('automatic paste resolves the chosen edit (copyPasteController.ts:373-389)', () {
    test('resolved insertText is applied at every target range; proposal metadata and provider are preserved', () async {
      final MonacoEditorController controller = _controller('abc\ndef');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(2, 2)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: const HierarchicalKind('custom.resolve'),
        insertText: 'placeholder',
        editProviderId: 'edit-owner',
      );
      drop.registerPasteProvider(provider);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(result.reason, isNull);
      expect(result.selectorShown, isFalse);
      expect(controller.value, 'aRESOLVEDbc\ndRESOLVEDef');
      expect(provider.provideCalls, 1);
      expect(provider.resolveCalls, 1);
      expect(result.edit?.insertText, 'RESOLVED');
      // The resolved edit replaces the proposal in the result list too
      // (upstream mutates the same edit object).
      expect(result.edits, hasLength(1));
      expect(result.edits.single.insertText, 'RESOLVED');

      // `resolveDocumentPasteEdit(edit, token)` receives the proposed edit
      // with its provider attached (`getPasteEdits` `{ ...edit, provider }`,
      // `copyPasteController.ts:607`) and the operation token.
      final DocumentPasteEdit seen = provider.seenResolveEdit!;
      expect(seen.insertText, 'placeholder');
      expect(seen.provider, same(provider));
      expect(seen.providerId, 'edit-owner');
      expect(provider.seenResolveToken, isNotNull);
      expect(provider.seenResolveToken!.isCancelled, isFalse);

      // Only insertText is copied from the resolved edit; upstream mutates
      // only `insertText` / `additionalEdit` (`:384-387`).
      final DocumentPasteEdit applied = result.edit! as DocumentPasteEdit;
      expect(applied.insertText, 'RESOLVED');
      expect(applied.title, 'Resolve Candidate');
      expect(applied.kind, const HierarchicalKind('custom.resolve'));
      expect(applied.handledMimeType, EditorMimeTypes.text);
      expect(applied.yieldTo.map((DropYieldTo y) => y.kind), <HierarchicalKind>[
        const HierarchicalKind('text.plain'),
      ]);
      expect(applied.providerId, 'edit-owner');
      expect(applied.provider, same(provider));
    });

    test(
      'a provider without the resolve hook applies the proposed edit unchanged',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _PlainPasteProvider provider = _PlainPasteProvider(
          editProviderId: 'plain-owner',
        );
        drop.registerPasteProvider(provider);
        expect(provider, isNot(isA<DocumentPasteEditResolver>()));

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(controller.value, 'aPLAINbc');
        expect(result.edit?.insertText, 'PLAIN');
        expect(result.edit?.title, 'Plain Candidate');
        expect(result.edit?.providerId, 'plain-owner');
        expect((result.edit! as DocumentPasteEdit).provider, same(provider));
      },
    );

    test('only the active edit resolves; re-picking another selector row resolves that edit lazily before applying it', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider first = _ResolvingPasteProvider(
        id: 'first',
        kind: const HierarchicalKind('custom.first'),
        insertText: 'FIRST_PLACEHOLDER',
        title: 'First Edit',
        resolvedInsertText: 'FIRST_RESOLVED',
      );
      final _ResolvingPasteProvider second = _ResolvingPasteProvider(
        id: 'second',
        kind: const HierarchicalKind('custom.second'),
        insertText: 'SECOND_PLACEHOLDER',
        title: 'Second Edit',
        resolvedInsertText: 'SECOND_RESOLVED',
      );
      drop.registerPasteProvider(second);
      drop.registerPasteProvider(first, priority: 10);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // Only the active (highest-priority) edit is resolved.
      expect(first.resolveCalls, 1);
      expect(second.resolveCalls, 0);
      expect(result.applied, isTrue);
      expect(controller.value, 'aFIRST_RESOLVEDbc');
      expect(result.selectorShown, isTrue);
      expect(drop.selector!.length, 2);
      expect(drop.selector!.items[0].preview, 'FIRST_RESOLVED');
      expect(drop.selector!.items[1].preview, 'SECOND_PLACEHOLDER');

      // The post-edit selector's re-pick goes through the same resolve
      // callback as upstream's `onDidSelectEdit` -> `applyEditAndShowIfNeeded`.
      final bool picked = await drop.selectSelectorItem(1);

      expect(picked, isTrue);
      expect(first.resolveCalls, 1);
      expect(second.resolveCalls, 1);
      expect(second.seenResolveEdit?.insertText, 'SECOND_PLACEHOLDER');
      expect(second.seenResolveEdit?.title, 'Second Edit');
      expect(controller.value, 'aSECOND_RESOLVEDbc');
      expect(drop.hasSelector, isFalse);
    });

    test(
      'an empty insertText from the resolver applies nothing (empty-edit)',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerPasteProvider(
          _ResolvingPasteProvider(
            kind: const HierarchicalKind('custom.empty'),
            insertText: 'placeholder',
            resolvedInsertText: '',
          ),
        );

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'empty-edit');
        expect(controller.value, 'abc');
      },
    );
  });

  group('explicit paste-as / picker paths never resolve (showPasteAsPick)', () {
    test(
      'pasteAs with a kind preference applies the proposed edit directly',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
          kind: const HierarchicalKind('custom.pick'),
          insertText: 'PLACEHOLDER',
        );
        drop.registerPasteProvider(provider);

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.only('custom.pick'),
        );

        expect(result.applied, isTrue);
        expect(provider.resolveCalls, 0);
        expect(result.edit?.insertText, 'PLACEHOLDER');
        expect(controller.value, 'aPLACEHOLDERbc');
      },
    );

    test(
      'pasteAs without a preference applies a single edit without resolving',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
          kind: const HierarchicalKind('custom.pick'),
          insertText: 'PLACEHOLDER',
        );
        drop.registerPasteProvider(provider);

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(provider.resolveCalls, 0);
        expect(result.edit?.insertText, 'PLACEHOLDER');
        expect(controller.value, 'aPLACEHOLDERbc');
      },
    );

    test(
      'pasteAs picker selection applies the proposed edit without resolving',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _ResolvingPasteProvider first = _ResolvingPasteProvider(
          id: 'pick-first',
          kind: const HierarchicalKind('custom.first'),
          insertText: 'FIRST_PLACEHOLDER',
          title: 'First Edit',
        );
        final _ResolvingPasteProvider second = _ResolvingPasteProvider(
          id: 'pick-second',
          kind: const HierarchicalKind('custom.second'),
          insertText: 'SECOND_PLACEHOLDER',
          title: 'Second Edit',
        );
        drop.registerPasteProvider(second);
        drop.registerPasteProvider(first, priority: 10);

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'selector');
        expect(drop.selector!.length, 2);
        expect(controller.value, 'abc');

        final bool picked = await drop.selectSelectorItem(1);

        expect(picked, isTrue);
        expect(first.resolveCalls, 0);
        expect(second.resolveCalls, 0);
        expect(controller.value, 'aSECOND_PLACEHOLDERbc');
        expect(drop.hasSelector, isFalse);
      },
    );

    test(
      'pasteInto with an explicit preference does not resolve the chosen edit',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
          kind: const HierarchicalKind('custom.pick'),
          insertText: 'PLACEHOLDER',
        );
        drop.registerPasteProvider(provider);

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.only('custom.pick'),
        );

        expect(result.applied, isTrue);
        expect(provider.resolveCalls, 0);
        expect(controller.value, 'aPLACEHOLDERbc');
      },
    );

    test('pasteInto with triggerKind pasteAs does not resolve even without a preference', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: const HierarchicalKind('custom.pick'),
        insertText: 'PLACEHOLDER',
      );
      drop.registerPasteProvider(provider);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
        triggerKind: DocumentPasteTriggerKind.pasteAs,
      );

      expect(result.applied, isTrue);
      expect(provider.resolveCalls, 0);
      expect(controller.value, 'aPLACEHOLDERbc');
    });
  });

  group('cancellation of a pending resolveDocumentPasteEdit', () {
    test('cancelPending cancels the resolver token, discards the late resolved text and leaves the document unchanged', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: const HierarchicalKind('custom.resolve'),
        insertText: 'placeholder',
      )..gate = Completer<void>();
      drop.registerPasteProvider(provider);

      final Future<DropOrPasteEditResult> pending = drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      await _flushMicrotasks();
      expect(provider.resolveCalls, 1);
      expect(drop.isBusy, isTrue);
      expect(provider.seenResolveToken!.isCancelled, isFalse);

      drop.cancelPending();
      expect(drop.isBusy, isFalse);
      expect(provider.seenResolveToken!.isCancelled, isTrue);
      provider.gate!.complete();
      final DropOrPasteEditResult result = await pending;
      await _flushMicrotasks();

      expect(result.applied, isFalse);
      expect(result.cancelled, isTrue);
      expect(result.reason, 'cancelled');
      expect(controller.value, 'abc');
    });

    test('a selection change while the resolver is pending cancels it (editor-state token)', () async {
      final MonacoEditorController controller = _controller('abc');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: const HierarchicalKind('custom.resolve'),
        insertText: 'placeholder',
      )..gate = Completer<void>();
      drop.registerPasteProvider(provider);

      final Future<DropOrPasteEditResult> pending = drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      await _flushMicrotasks();
      expect(provider.resolveCalls, 1);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      expect(provider.seenResolveToken!.isCancelled, isTrue);
      provider.gate!.complete();
      final DropOrPasteEditResult result = await pending;

      expect(result.applied, isFalse);
      expect(result.cancelled, isTrue);
      expect(result.reason, 'cancelled');
      expect(controller.value, 'abc');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
      );
    });

    test('a content change while the resolver is pending cancels it (editor-state token)', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: const HierarchicalKind('custom.resolve'),
        insertText: 'placeholder',
      )..gate = Completer<void>();
      drop.registerPasteProvider(provider);

      final Future<DropOrPasteEditResult> pending = drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      await _flushMicrotasks();
      expect(provider.resolveCalls, 1);

      controller.value = 'changed';
      expect(provider.seenResolveToken!.isCancelled, isTrue);
      provider.gate!.complete();
      final DropOrPasteEditResult result = await pending;

      expect(result.applied, isFalse);
      expect(result.cancelled, isTrue);
      expect(controller.value, 'changed');
    });

    test(
      'a new paste operation cancels the previous pending resolve',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _ResolvingPasteProvider slow = _ResolvingPasteProvider(
          id: 'slow-resolve',
          kind: const HierarchicalKind('custom.slow'),
          insertText: 'SLOW_PLACEHOLDER',
          resolvedInsertText: 'SLOW_RESOLVED',
        )..gate = Completer<void>();
        final _ResolvingPasteProvider fast = _ResolvingPasteProvider(
          id: 'fast-resolve',
          kind: const HierarchicalKind('custom.fast'),
          insertText: 'FAST_PLACEHOLDER',
          resolvedInsertText: 'FAST_RESOLVED',
        );
        drop.registerPasteProvider(slow, priority: 10);

        final Future<DropOrPasteEditResult> firstPending = drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        await _flushMicrotasks();
        expect(slow.resolveCalls, 1);

        // Replace the provider stack by cancelling the slow one and letting a
        // fresh (fast) paste complete.
        drop.cancelPending();
        final _ResolvingPasteProvider replacement = fast;
        drop.registerPasteProvider(replacement, priority: 20);
        final DropOrPasteEditResult second = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        slow.gate!.complete();
        final DropOrPasteEditResult first = await firstPending;

        expect(second.applied, isTrue);
        expect(second.edit?.insertText, 'FAST_RESOLVED');
        expect(controller.value, 'aFAST_RESOLVEDbc');
        expect(first.applied, isFalse);
        expect(first.cancelled, isTrue);
        expect(slow.seenResolveToken!.isCancelled, isTrue);
      },
    );
  });

  group('resolver errors (PostEditWidgetManager.handleError)', () {
    test('a throwing resolver applies nothing, records the error and opens the selector when canShowWidget', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        showPasteSelector: DropPasteSelectorTiming.afterApply,
      );
      addTearDown(drop.dispose);
      final StateError error = StateError('resolve boom');
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: const HierarchicalKind('custom.fail'),
        insertText: 'placeholder',
      )..resolveError = error;
      drop.registerPasteProvider(provider);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isFalse);
      expect(result.cancelled, isFalse);
      expect(result.reason, 'resolve-error');
      expect(result.errors, hasLength(1));
      expect(result.errors.single, same(error));
      expect(controller.value, 'abc');
      // Upstream `handleError` shows the widget when `canShowWidget`, even
      // for a single edit; the user may retry or pick another edit.
      expect(result.selectorShown, isTrue);
      expect(drop.hasSelector, isTrue);
      expect(drop.selector!.length, 1);

      // Retrying the same row resolves (and applies) it once the provider
      // stops failing.
      provider.resolveError = null;
      final bool applied = await drop.selectSelectorItem(0);

      expect(applied, isTrue);
      expect(provider.resolveCalls, 2);
      expect(controller.value, 'aRESOLVEDbc');
      expect(drop.hasSelector, isFalse);
    });

    test(
      'with showPasteSelector never a throwing resolver only records the error',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
          showPasteSelector: DropPasteSelectorTiming.never,
        );
        addTearDown(drop.dispose);
        final StateError error = StateError('resolve boom');
        final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
          kind: const HierarchicalKind('custom.fail'),
          insertText: 'placeholder',
        )..resolveError = error;
        drop.registerPasteProvider(provider);

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'resolve-error');
        expect(result.errors, hasLength(1));
        expect(result.errors.single, same(error));
        expect(result.selectorShown, isFalse);
        expect(drop.hasSelector, isFalse);
        expect(controller.value, 'abc');
      },
    );

    test('a throwing re-pick undoes the applied edit, keeps the selector open and applies nothing', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider first = _ResolvingPasteProvider(
        id: 'error-first',
        kind: const HierarchicalKind('custom.first'),
        insertText: 'FIRST_PLACEHOLDER',
        title: 'First Edit',
        resolvedInsertText: 'FIRST_RESOLVED',
      );
      final _ResolvingPasteProvider second = _ResolvingPasteProvider(
        id: 'error-second',
        kind: const HierarchicalKind('custom.second'),
        insertText: 'SECOND_PLACEHOLDER',
        title: 'Second Edit',
        resolvedInsertText: 'SECOND_RESOLVED',
      )..resolveError = StateError('re-pick boom');
      drop.registerPasteProvider(second);
      drop.registerPasteProvider(first, priority: 10);

      await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(controller.value, 'aFIRST_RESOLVEDbc');
      expect(drop.selector!.activeEditIndex, 0);

      final bool picked = await drop.selectSelectorItem(1);

      expect(picked, isFalse);
      expect(second.resolveCalls, 1);
      // Upstream `onDidSelectEdit` undoes the applied edit before resolving
      // the picked one; the resolver error leaves the document undone.
      expect(controller.value, 'abc');
      expect(drop.hasSelector, isTrue);
      expect(drop.selector!.activeEditIndex, 1);

      // The selector remains usable and the retry applies the resolved edit.
      second.resolveError = null;
      final bool retried = await drop.selectSelectorItem(1);

      expect(retried, isTrue);
      expect(second.resolveCalls, 2);
      expect(controller.value, 'aSECOND_RESOLVEDbc');
      expect(drop.hasSelector, isFalse);
    });
  });

  group('resolve progress (copyPasteController.ts:379-382)', () {
    test('the paste progress manager shows the resolveProcess title at the selection end with a zero delay and cancels the resolve', () async {
      final MonacoEditorController controller = _controller('abcdef');
      controller.setSelections(<Selection>[Selection(1, 2, 1, 4)]);
      final InlineProgressManager manager =
          InlineProgressManager.pasteIntoEditor();
      addTearDown(manager.dispose);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        pasteProgressManager: manager,
      );
      addTearDown(drop.dispose);
      final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
        kind: const HierarchicalKind('custom.progress'),
        insertText: 'placeholder',
        title: 'Progress Edit',
      )..gate = Completer<void>();
      drop.registerPasteProvider(provider);

      final Future<DropOrPasteEditResult> pending = drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      for (int i = 0; i < 10 && !manager.isShowing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(provider.resolveCalls, 1);
      expect(manager.isShowing, isTrue);
      expect(
        manager.current!.title,
        "Resolving paste edit for 'Progress Edit'. Click to cancel",
      );
      expect(
        manager.current!.title,
        BuiltInInlineProgress.resolvePasteEditTitle('Progress Edit'),
      );
      // Upstream anchors at `selections[0].getEndPosition()`.
      expect(manager.current!.position, const Position(1, 4));

      // Clicking the progress widget cancels the resolving paste.
      expect(manager.cancel(), isTrue);
      expect(provider.seenResolveToken!.isCancelled, isTrue);
      provider.gate!.complete();
      final DropOrPasteEditResult result = await pending;
      await _flushMicrotasks();

      expect(result.applied, isFalse);
      expect(result.cancelled, isTrue);
      expect(result.reason, 'cancelled');
      expect(controller.value, 'abcdef');
      expect(manager.isShowing, isFalse);
      expect(manager.current, isNull);
    });

    test('a resolver that finishes before the show delay never leaves progress behind', () async {
      final MonacoEditorController controller = _controller('abc');
      final InlineProgressManager manager =
          InlineProgressManager.pasteIntoEditor();
      addTearDown(manager.dispose);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        pasteProgressManager: manager,
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _ResolvingPasteProvider(
          kind: const HierarchicalKind('custom.fast'),
          insertText: 'placeholder',
          title: 'Fast Edit',
        ),
      );

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'aRESOLVEDbc');
      expect(manager.isShowing, isFalse);
      expect(manager.current, isNull);
    });

    testWidgets(
      'the resolveProcess progress renders inline and clicking it cancels the paste without applying',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc\ndef\nghi\n',
        );
        addTearDown(controller.dispose);
        final InlineProgressManager manager =
            InlineProgressManager.pasteIntoEditor();
        addTearDown(manager.dispose);
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
          pasteProgressManager: manager,
        );
        addTearDown(drop.dispose);
        final _ResolvingPasteProvider provider = _ResolvingPasteProvider(
          kind: const HierarchicalKind('custom.progress'),
          insertText: 'placeholder',
          title: 'Progress Edit',
        )..gate = Completer<void>();
        drop.registerPasteProvider(provider);

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                width: 640,
                height: 300,
                child: SemiCodeEditor(
                  controller: controller,
                  dropIntoEditor: drop,
                  inlineProgressManagers: <InlineProgressManager>[manager],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);

        final Future<DropOrPasteEditResult> pending = drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        // Flush the provider future and the zero-delay progress timer.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1));

        final ValueKey<String> key = const ValueKey<String>(
          'monaco-inline-progress-pasteIntoEditor',
        );
        expect(provider.resolveCalls, 1);
        expect(find.byKey(key), findsOneWidget);
        expect(
          tester
              .widget<Tooltip>(
                find.ancestor(
                  of: find.byKey(key),
                  matching: find.byType(Tooltip),
                ),
              )
              .message,
          "Resolving paste edit for 'Progress Edit'. Click to cancel",
        );
        final List<EditorDecoration> decorations = _progressDecorations(tester);
        expect(decorations, hasLength(1));
        expect(decorations.single.range, Range(1, 2, 1, 2));

        // Clicking the X cancels the resolve; the late result is not applied.
        await tester.tap(find.byKey(key));
        await tester.pump();
        expect(provider.seenResolveToken!.isCancelled, isTrue);
        provider.gate!.complete();
        final DropOrPasteEditResult result = await pending;
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 1));
        }

        expect(result.applied, isFalse);
        expect(result.cancelled, isTrue);
        expect(controller.model.getValue(), 'abc\ndef\nghi\n');
        expect(find.byKey(key), findsNothing);
        expect(_progressDecorations(tester), isEmpty);
      },
    );
  });
}

List<EditorDecoration> _progressDecorations(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return const <EditorDecoration>[];
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  if (layers.isEmpty) return const <EditorDecoration>[];
  return layers
      .expand((EditorContentDecorationsLayer layer) => layer.decorations)
      .where(
        (EditorDecoration decoration) =>
            decoration.kind == EditorDecorationKind.inlineProgress,
      )
      .toList();
}
