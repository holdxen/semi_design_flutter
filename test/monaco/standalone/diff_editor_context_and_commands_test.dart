// Upstream-derived tests for the diff editor's editability, context keys and
// command surface (`MonacoDiffEditor` in `lib/src/monaco/standalone/monaco.dart`,
// `lib/src/monaco/diff/editor/diff_editor_context_keys.dart`,
// `lib/src/monaco/diff/editor/diff_editor_api.dart`).
//
// Expectations come from VS Code `bfbf12b35b9` (1.148.0):
//   * `browser/widget/diffEditor/components/diffEditorEditors.ts`:
//     `_adjustOptionsForLeftHandSide` sets `result.readOnly =
//     !this._options.originalEditable.get()` (the editor `readOnly` option does
//     not touch the original pane), `_adjustOptionsForRightHandSide` keeps the
//     editor `readOnly`, and `_adjustOptionsForSubEditor` sets `inDiffEditor =
//     true` for both inner editors;
//   * `contrib/readOnlyMessage` + `ViewModelImpl._executeCursorEdit`: editing a
//     read-only model fires `onDidAttemptReadOnlyEdit` and applies no edit;
//   * `browser/widget/diffEditor/diffEditorWidget.ts` context-key bindings
//     (`isInDiffEditor`, `diffEditorHasChanges`, `diffEditorInlineMode`,
//     `diffEditorTemporaryInlineMode`,
//     `diffEditorAutomaticRenderSideBySide`,
//     `diffEditorRenderSideBySideInlineBreakpointReached`,
//     `diffEditorOriginalWritable`, `diffEditorModifiedWritable`,
//     `diffEditorOriginalUri`, `diffEditorModifiedUri`, `isEmbeddedDiffEditor`,
//     `comparingMovedCode`) and `components/diffEditorEditors.ts`
//     `isInDiffLeftEditor` / `isInDiffRightEditor`;
//   * `browser/widget/diffEditor/commands.ts` `ToggleShowMovedCodeBlocks` /
//     `ToggleUseInlineViewWhenSpaceIsLimited` (toggle the configuration values)
//     and `CollapseAllUnchangedRegions` / `ShowAllUnchangedRegions`
//     (`DiffEditorWidget.collapseAllUnchangedRegions` /
//     `showAllUnchangedRegions`);
//   * `browser/widget/diffEditor/diffProviderFactoryService.ts`
//     `publicLog2('diffEditor.computeDiff', ...)` — a telemetry event name, not
//     a command.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_context_keys.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';

({Monaco monaco, MonacoDiffEditor diff}) _diff({
  String original = 'a\nc',
  String modified = 'a\nb\nc',
  MonacoEditorOptions? options,
  DiffEditorOptions? diffOptions,
}) {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  final MonacoModel originalModel = monaco.createModel(
    id: 'original.txt',
    text: original,
  );
  final MonacoModel modifiedModel = monaco.createModel(
    id: 'modified.txt',
    text: modified,
  );
  final MonacoDiffEditor diff = monaco.createDiffEditor(
    original: originalModel,
    modified: modifiedModel,
    options: options,
    diffOptions: diffOptions,
  );
  addTearDown(diff.dispose);
  return (monaco: monaco, diff: diff);
}

/// Types [text] at the end of the document through the platform-input path
/// (`applyTextInput`, upstream `ViewModelImpl.type`).
bool _typeAtEnd(MonacoEditorController controller, String text) {
  final String old = controller.value;
  final String next = '$old$text';
  return controller.applyTextInput(
    next,
    selectionAnchorOffset: next.length,
    selectionExtentOffset: next.length,
  );
}

void main() {
  group('readOnly / originalEditable enforcement (diffEditorEditors.ts)', () {
    test('defaults: the original pane rejects edits, the modified accepts them', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      expect(diff.originalWritable, isFalse);
      expect(diff.modifiedWritable, isTrue);

      int originalAttempts = 0;
      diff.originalController.addAttemptReadOnlyEditListener(
        () => originalAttempts++,
      );
      final String originalText = diff.originalController.value;
      expect(_typeAtEnd(diff.originalController, 'x'), isFalse);
      expect(diff.originalController.value, originalText);
      expect(originalAttempts, 1);

      expect(_typeAtEnd(diff.modifiedController, 'x'), isTrue);
      expect(diff.modifiedController.value, endsWith('x'));
    });

    test('originalEditable: true makes the original pane writable', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        diffOptions: DiffEditorOptions(originalEditable: true),
      );
      final MonacoDiffEditor diff = d.diff;
      expect(diff.originalWritable, isTrue);
      expect(diff.originalController.readOnly, isFalse);
      expect(_typeAtEnd(diff.originalController, 'x'), isTrue);
      expect(diff.originalController.value, endsWith('x'));
    });

    test('editor readOnly closes the modified pane but not the original pane', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        options: MonacoEditorOptions(readOnly: true),
        diffOptions: DiffEditorOptions(originalEditable: true),
      );
      final MonacoDiffEditor diff = d.diff;
      // `_adjustOptionsForLeftHandSide` ignores the editor readOnly.
      expect(diff.originalWritable, isTrue);
      expect(diff.modifiedWritable, isFalse);

      int modifiedAttempts = 0;
      diff.modifiedController.addAttemptReadOnlyEditListener(
        () => modifiedAttempts++,
      );
      expect(_typeAtEnd(diff.modifiedController, 'x'), isFalse);
      expect(modifiedAttempts, 1);
      expect(_typeAtEnd(diff.originalController, 'x'), isTrue);
    });

    test('updateOptions re-applies the projection live', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      expect(diff.originalController.readOnly, isTrue);

      diff.updateOptions(
        diffOptions: diff.diffOptions.copyWith(originalEditable: true),
      );
      expect(diff.originalController.readOnly, isFalse);
      expect(diff.originalWritable, isTrue);

      // Revert through a fresh option object.
      diff.updateOptions(diffOptions: DiffEditorOptions());
      expect(diff.originalController.readOnly, isTrue);
      expect(diff.originalWritable, isFalse);
    });
  });

  group('diff context keys', () {
    test('applies the upstream keys for the current state', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      final ContextKeyService context = ContextKeyService();

      // Width 0 is below the inline breakpoint -> inline mode.
      diff.applyContextKeys(context, isInDiffLeftEditor: true);
      expect(context.getBool('isInDiffEditor'), isTrue);
      // `EditorContextKeys.inDiffEditor` is set for both inner editors.
      expect(context.getBool('inDiffEditor'), isTrue);
      expect(context.getBool('isInDiffLeftEditor'), isTrue);
      expect(context.getBool('isInDiffRightEditor'), isFalse);
      expect(context.getBool('diffEditorHasChanges'), isTrue);
      expect(context.getBool('diffEditorInlineMode'), isTrue);
      expect(context.getBool('diffEditorTemporaryInlineMode'), isFalse);
      expect(context.getBool('diffEditorAutomaticRenderSideBySide'), isFalse);
      expect(
        context.getBool('diffEditorRenderSideBySideInlineBreakpointReached'),
        isTrue,
      );
      // Defaults: original not editable, modified writable.
      expect(context.getBool('diffEditorOriginalWritable'), isFalse);
      expect(context.getBool('diffEditorModifiedWritable'), isTrue);
      expect(context.getString('diffEditorOriginalUri'), 'original.txt');
      expect(context.getString('diffEditorModifiedUri'), 'modified.txt');
      expect(context.getBool('isEmbeddedDiffEditor'), isFalse);
      expect(context.getBool('comparingMovedCode'), isFalse);
      expect(context.getBool('accessibleDiffViewerVisible'), isFalse);
    });

    test('side-by-side layout clears diffEditorInlineMode', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      final ContextKeyService context = ContextKeyService();
      diff.setWidth(1000);
      diff.applyContextKeys(context, isInDiffRightEditor: true);
      expect(diff.renderSideBySide, isTrue);
      expect(context.getBool('diffEditorInlineMode'), isFalse);
      expect(context.getBool('diffEditorAutomaticRenderSideBySide'), isTrue);
      expect(
        context.getBool('diffEditorRenderSideBySideInlineBreakpointReached'),
        isFalse,
      );
      expect(context.getBool('isInDiffRightEditor'), isTrue);
      expect(context.getBool('isInDiffLeftEditor'), isFalse);
    });

    test('writability keys follow originalEditable and readOnly', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        options: MonacoEditorOptions(readOnly: true),
        diffOptions: DiffEditorOptions(originalEditable: true),
      );
      final ContextKeyService context = ContextKeyService();
      d.diff.applyContextKeys(context);
      expect(context.getBool('diffEditorOriginalWritable'), isTrue);
      expect(context.getBool('diffEditorModifiedWritable'), isFalse);
    });

    test('diffEditorHasChanges is false for identical documents', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        original: 'a\nb',
        modified: 'a\nb',
      );
      final ContextKeyService context = ContextKeyService();
      d.diff.applyContextKeys(context);
      expect(context.getBool('diffEditorHasChanges'), isFalse);
    });

    test('values come from contextKeyValues', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final DiffEditorContextKeyValues values = d.diff.contextKeyValues(
        accessibleDiffViewerVisible: true,
      );
      expect(values.hasChanges, isTrue);
      expect(values.renderSideBySide, isFalse);
      expect(values.accessibleDiffViewerVisible, isTrue);
      expect(values.originalUri, 'original.txt');
      expect(values.modifiedUri, 'modified.txt');
      expect(values.originalEditable, isFalse);
      expect(values.readOnly, isFalse);
    });
  });

  group('command surface', () {
    test('the command id constants match upstream commands.ts', () {
      expect(
        toggleShowMovedCodeBlocksCommandId,
        'diffEditor.toggleShowMovedCodeBlocks',
      );
      expect(
        toggleUseInlineViewWhenSpaceIsLimitedCommandId,
        'diffEditor.toggleUseInlineViewWhenSpaceIsLimited',
      );
      expect(
        toggleCollapseUnchangedRegionsCommandId,
        'diffEditor.toggleCollapseUnchangedRegions',
      );
      expect(switchSideCommandId, 'diffEditor.switchSide');
      expect(exitCompareMoveCommandId, 'diffEditor.exitCompareMove');
      expect(
        collapseAllUnchangedRegionsCommandId,
        'diffEditor.collapseAllUnchangedRegions',
      );
      expect(
        showAllUnchangedRegionsCommandId,
        'diffEditor.showAllUnchangedRegions',
      );
      expect(revertCommandId, 'diffEditor.revert');
      expect(
        accessibleDiffViewerNextCommandId,
        'editor.action.accessibleDiffViewer.next',
      );
      expect(
        accessibleDiffViewerPrevCommandId,
        'editor.action.accessibleDiffViewer.prev',
      );
    });

    test('diffEditor.computeDiff is a telemetry event, not a command', () {
      expect(computeDiffTelemetryEventName, 'diffEditor.computeDiff');
      // `diffProviderFactoryService.ts` logs it with `publicLog2`; no
      // `diffEditor.computeDiff` action exists in `commands.ts`.
      expect(
        <String>[
          toggleShowMovedCodeBlocksCommandId,
          toggleUseInlineViewWhenSpaceIsLimitedCommandId,
          collapseAllUnchangedRegionsCommandId,
          showAllUnchangedRegionsCommandId,
          switchSideCommandId,
          revertCommandId,
        ],
        isNot(contains(computeDiffTelemetryEventName)),
      );
    });

    test('toggleUseInlineViewWhenSpaceIsLimited flips the option', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      expect(diff.diffOptions.useInlineViewWhenSpaceIsLimited, isTrue);
      diff.toggleUseInlineViewWhenSpaceIsLimited();
      expect(diff.diffOptions.useInlineViewWhenSpaceIsLimited, isFalse);
      // The layout controller is updated with the new option.
      expect(
        diff.layoutController.useInlineViewWhenSpaceIsLimited,
        isFalse,
      );
      diff.setWidth(500);
      expect(diff.renderSideBySide, isTrue);
      diff.toggleUseInlineViewWhenSpaceIsLimited();
      expect(diff.diffOptions.useInlineViewWhenSpaceIsLimited, isTrue);
      expect(diff.renderSideBySide, isFalse);
    });

    test('toggleShowMovedCodeBlocks flips experimental.showMoves', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      expect(diff.diffOptions.experimental.showMoves, isFalse);
      diff.toggleShowMovedCodeBlocks();
      expect(diff.diffOptions.experimental.showMoves, isTrue);
      diff.setWidth(1000);
      expect(diff.renderSideBySide, isTrue);
      expect(diff.getDiffComputationResult(), isNotNull);
      diff.toggleShowMovedCodeBlocks();
      expect(diff.diffOptions.experimental.showMoves, isFalse);
    });

    test('goToDiff / accessibleDiffViewer dispatch upstream command ids', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      // Without a host-registered handler the dispatch reports no handler ran.
      expect(diff.goToDiff(next: true), isFalse);
      expect(diff.accessibleDiffViewerNext(), isFalse);
      expect(diff.accessibleDiffViewerPrev(), isFalse);
    });
  });

  group('diffAlgorithm through the facade', () {
    const String original = 'a\nb\nc\nd\ne';
    const String modified = 'a\nc\nb\nd\ne';

    test('the facade computes with the configured algorithm', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) legacy = _diff(
        original: original,
        modified: modified,
        diffOptions: DiffEditorOptions(diffAlgorithm: DiffAlgorithm.legacy),
      );
      final ({Monaco monaco, MonacoDiffEditor diff}) advanced = _diff(
        original: original,
        modified: modified,
        diffOptions: DiffEditorOptions(diffAlgorithm: DiffAlgorithm.advanced),
      );

      // The legacy computer reports the moved lines without inner changes; the
      // advanced (default) computer computes them.
      final List<DetailedLineRangeMapping> legacyChanges =
          legacy.diff.getDiffComputationResult()!.changes2;
      final List<DetailedLineRangeMapping> advancedChanges =
          advanced.diff.getDiffComputationResult()!.changes2;
      expect(legacyChanges, hasLength(advancedChanges.length));
      expect(legacyChanges.first.innerChanges, isNull);
      expect(advancedChanges.first.innerChanges, isNotNull);
      expect(legacy.diff.diffOptions.diffAlgorithm, DiffAlgorithm.legacy);
      expect(advanced.diff.diffOptions.diffAlgorithm, DiffAlgorithm.advanced);
    });

    test('updateOptions switches the algorithm', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        original: original,
        modified: modified,
      );
      final MonacoDiffEditor diff = d.diff;
      expect(diff.diffOptions.diffAlgorithm, DiffAlgorithm.advanced);
      expect(
        diff.getDiffComputationResult()!.changes2.first.innerChanges,
        isNotNull,
      );
      diff.updateOptions(
        diffOptions: diff.diffOptions.copyWith(
          diffAlgorithm: DiffAlgorithm.legacy,
        ),
      );
      expect(diff.diffOptions.diffAlgorithm, DiffAlgorithm.legacy);
      expect(diff.getDiffComputationResult()!.changes2.first.innerChanges, isNull);
    });
  });
}
