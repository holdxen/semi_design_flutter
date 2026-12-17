// `Monaco.createDiffEditor` option passthrough + `IDiffEditor` API.
//
// Upstream references:
//   * `standalone/browser/standaloneEditor.ts` `createDiffEditor(domElement,
//     options?: IStandaloneDiffEditorConstructionOptions)`: the construction
//     options spread `IDiffEditorOptions` (`diffEditorDefaults`) + editor
//     construction options (`readOnly`, `wordWrap`, `ariaLabel`, ...);
//   * `standalone/browser/standaloneCodeEditor.ts` `StandaloneDiffEditor2`:
//     `getOriginalEditor()` / `getModifiedEditor()`, `updateOptions`;
//   * `browser/widget/diffEditor/components/diffEditorEditors.ts`:
//     `_adjustOptionsForLeftHandSide` (`readOnly = !originalEditable`,
//     `wordWrapOverride1 = diffWordWrap`), `_adjustOptionsForRightHandSide`
//     (`readOnly` from editor options), `_adjustOptionsForSubEditor`
//     (`folding = false`, `minimap.enabled = false`, `codeLens = diffCodeLens`,
//     `stickyScroll` disabled when unchanged regions are hidden) and
//     `_updateAriaLabel` (`accessibilityVerbose`);
//   * `common/config/diffEditor.ts` `diffEditorDefaultOptions`;
//   * `browser/widget/diffEditor/diffEditorOptions.ts`: `setWidth`,
//     `temporaryInlineMode`, `resetWidthBasedLayout`, `renderSideBySide`,
//     `renderSideBySideInAutomaticMode`;
//   * `browser/widget/diffEditor/diffEditorWidget.ts`: `goToDiff`,
//     `accessibleDiffViewerNext/Prev`.
//
// The view-state, line-change and reveal tests below are derived from
// `diffEditorWidget.ts` (`saveViewState` / `restoreViewState` /
// `revealFirstDiff` / `getLineChanges` / `getDiffComputationResult`),
// `editorCommon.ts` (`IDiffEditorViewState`), `editorWebWorker.ts`
// (`identical`), and `diffEditorOptions.ts` (`showMoves`).

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_api.dart'
    show translatePosition;
import 'package:semi_design_flutter/src/monaco/diff/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart'
    show Range;

Monaco _monaco() {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  return monaco;
}

({Monaco monaco, MonacoDiffEditor diff}) _diff({
  MonacoEditorOptions? options,
  DiffEditorOptions? diffOptions,
}) {
  final Monaco monaco = _monaco();
  final MonacoModel original = monaco.createModel(
    id: 'original.txt',
    text: 'a\nc',
  );
  final MonacoModel modified = monaco.createModel(
    id: 'modified.txt',
    text: 'a\nb\nc',
  );
  final MonacoDiffEditor diff = monaco.createDiffEditor(
    original: original,
    modified: modified,
    options: options,
    diffOptions: diffOptions,
  );
  return (monaco: monaco, diff: diff);
}

({Monaco monaco, MonacoDiffEditor diff}) _diffTexts({
  required String originalText,
  required String modifiedText,
  MonacoEditorOptions? options,
  DiffEditorOptions? diffOptions,
  EditorScrollState? scrollState,
}) {
  final Monaco monaco = _monaco();
  final MonacoModel original = monaco.createModel(
    id: 'original.txt',
    text: originalText,
  );
  final MonacoModel modified = monaco.createModel(
    id: 'modified.txt',
    text: modifiedText,
  );
  final MonacoDiffEditor diff = monaco.createDiffEditor(
    original: original,
    modified: modified,
    options: options,
    diffOptions: diffOptions,
    scrollState: scrollState,
  );
  return (monaco: monaco, diff: diff);
}

void main() {
  group('createDiffEditor defaults (upstream diffEditorDefaultOptions)', () {
    test('diff options, controller options and IDiffEditor getters', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;

      expect(diff.diffOptions, DiffEditorOptions());
      expect(diff.ignoreTrimWhitespace, isTrue);
      expect(diff.maxComputationTime, 5000);

      // IDiffEditor model accessors.
      expect(diff.getOriginalEditor(), same(diff.originalController));
      expect(diff.getModifiedEditor(), same(diff.modifiedController));
      expect(diff.getModel().original, same(diff.original));
      expect(diff.getModel().modified, same(diff.modified));

      // originalEditable defaults to false -> original read-only; modified
      // follows `editor.readOnly` (default false).
      expect(diff.originalController.readOnly, isTrue);
      expect(diff.modifiedController.readOnly, isFalse);

      // `_adjustOptionsForSubEditor`: folding/minimap off, codeLens follows
      // diffCodeLens, stickyScroll kept while unchanged regions are not hidden.
      expect(diff.originalController.options.folding, isFalse);
      expect(diff.originalController.options.minimap, isFalse);
      expect(diff.originalController.options.codeLens, isFalse);
      expect(diff.originalController.options.stickyScroll, isTrue);
      expect(diff.modifiedController.options.folding, isFalse);
      expect(diff.modifiedController.options.minimap, isFalse);
      expect(diff.modifiedController.options.codeLens, isFalse);
      expect(diff.modifiedController.options.stickyScroll, isTrue);

      // `diffWordWrap: inherit` keeps the editor's wordWrap (default off).
      expect(diff.originalController.options.wordWrap, MonacoWordWrap.off);
      expect(diff.modifiedController.options.wordWrap, MonacoWordWrap.off);

      // Width starts at 0: below the 900 breakpoint -> inline, not temporary.
      expect(diff.renderSideBySide, isFalse);
      expect(diff.renderSideBySideInAutomaticMode, isFalse);
      expect(diff.temporaryInlineMode, isFalse);
    });
  });

  group('createDiffEditor option passthrough', () {
    test('diffEditor options reach the facade, layout and IDiffEditor', () {
      final DiffEditorOptions options = DiffEditorOptions(
        renderSideBySide: true,
        ignoreTrimWhitespace: false,
        originalEditable: true,
        automaticLayout: true,
        renderSideBySideInlineBreakpoint: 500,
        useInlineViewWhenSpaceIsLimited: false,
        hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
          enabled: true,
          contextLineCount: 4,
          minimumLineCount: 5,
          revealLineCount: 7,
        ),
        compactMode: true,
        hideOriginalLineNumbers: true,
        accessibilityVerbose: true,
        diffWordWrap: DiffWordWrap.on,
        renderIndicators: false,
        diffCodeLens: true,
        renderMarginRevertIcon: false,
        renderGutterMenu: false,
        renderOverviewRuler: false,
        experimental: DiffExperimentalOptions(showMoves: true),
        originalAriaLabel: 'Original side',
        modifiedAriaLabel: 'Modified side',
      );
      final MonacoEditorOptions editorOptions = MonacoEditorOptions(
        readOnly: true,
        wordWrap: MonacoWordWrap.wordWrapColumn,
        stickyScroll: true,
      );
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        options: editorOptions,
        diffOptions: options,
      );
      final MonacoDiffEditor diff = d.diff;

      expect(diff.diffOptions, options);
      expect(
        diff.diffOptions.hideUnchangedRegions,
        DiffHideUnchangedRegionsOptions(
          enabled: true,
          contextLineCount: 4,
          minimumLineCount: 5,
          revealLineCount: 7,
        ),
      );
      expect(diff.diffOptions.experimental.showMoves, isTrue);
      expect(diff.diffOptions.automaticLayout, isTrue);

      // IDiffEditor getters reflect the diff options.
      expect(diff.ignoreTrimWhitespace, isFalse);
      expect(diff.maxComputationTime, 5000);
      expect(diff.temporaryInlineMode, isFalse);
      // Breakpoint 500, useInlineViewWhenSpaceIsLimited false, width 0.
      expect(diff.renderSideBySideInAutomaticMode, isFalse);
      expect(diff.layoutController.renderSideBySideOption, isTrue);
      expect(diff.layoutController.renderSideBySideInlineBreakpoint, 500);
      expect(diff.layoutController.useInlineViewWhenSpaceIsLimited, isFalse);

      // `originalEditable: true` wins over the editor options' readOnly for the
      // original side; the modified side still follows `editor.readOnly`.
      expect(diff.originalController.readOnly, isFalse);
      expect(diff.modifiedController.readOnly, isTrue);

      // `diffWordWrap: on` overrides wordWrap on both editors.
      expect(diff.originalController.options.wordWrap, MonacoWordWrap.on);
      expect(diff.modifiedController.options.wordWrap, MonacoWordWrap.on);

      // `diffCodeLens: true` enables codeLens on both inner editors.
      expect(diff.originalController.options.codeLens, isTrue);
      expect(diff.modifiedController.options.codeLens, isTrue);

      // `hideUnchangedRegions.enabled` disables sticky scroll on both editors.
      expect(diff.originalController.options.stickyScroll, isFalse);
      expect(diff.modifiedController.options.stickyScroll, isFalse);

      // `accessibilityVerbose` appends the navigation tip to the aria labels;
      // the construction labels override the editor ariaLabel.
      expect(
        diff.originalController.options.ariaLabel,
        'Original side use Alt+F1 to open the accessibility help.',
      );
      expect(
        diff.modifiedController.options.ariaLabel,
        'Modified side use Alt+F1 to open the accessibility help.',
      );
      expect(diff.diffOptions.renderIndicators, isFalse);
      expect(diff.diffOptions.renderMarginRevertIcon, isFalse);
      expect(diff.diffOptions.renderGutterMenu, isFalse);
      expect(diff.diffOptions.renderOverviewRuler, isFalse);
      expect(diff.diffOptions.hideOriginalLineNumbers, isTrue);
      expect(diff.diffOptions.inlineViewHideOriginalLineNumbers, isTrue);

      // Layout with useInlineViewWhenSpaceIsLimited off: 1000 > 500 -> side by
      // side regardless of compactMode + simple diff? compactMode + simple diff
      // forces inline, so use a replacement diff (non-simple) to check width.
      diff.modifiedController.value = 'b\nc';
      diff.setWidth(1000);
      expect(diff.renderSideBySide, isTrue);
      expect(diff.renderSideBySideInAutomaticMode, isTrue);
      diff.setWidth(500);
      expect(diff.renderSideBySide, isTrue); // fallback disabled
      expect(diff.renderSideBySideInAutomaticMode, isFalse); // 500 <= 500
    });

    test('originalEditable / readOnly matrix', () {
      // readOnly false + originalEditable false: original read-only.
      final ({Monaco monaco, MonacoDiffEditor diff}) a = _diff();
      expect(a.diff.originalController.readOnly, isTrue);
      expect(a.diff.modifiedController.readOnly, isFalse);

      // readOnly true + originalEditable false: both read-only.
      final ({Monaco monaco, MonacoDiffEditor diff}) b = _diff(
        options: MonacoEditorOptions(readOnly: true),
      );
      expect(b.diff.originalController.readOnly, isTrue);
      expect(b.diff.modifiedController.readOnly, isTrue);

      // readOnly false + originalEditable true: both editable.
      final ({Monaco monaco, MonacoDiffEditor diff}) c = _diff(
        diffOptions: DiffEditorOptions(originalEditable: true),
      );
      expect(c.diff.originalController.readOnly, isFalse);
      expect(c.diff.modifiedController.readOnly, isFalse);

      // readOnly true + originalEditable true: original editable, modified
      // read-only (upstream: original readOnly = !originalEditable).
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        options: MonacoEditorOptions(readOnly: true),
        diffOptions: DiffEditorOptions(originalEditable: true),
      );
      expect(d.diff.originalController.readOnly, isFalse);
      expect(d.diff.modifiedController.readOnly, isTrue);
    });

    test('diffWordWrap: off / on / inherit', () {
      // inherit keeps the editor's wordWrap (bounded here).
      final ({Monaco monaco, MonacoDiffEditor diff}) inherit = _diff(
        options: MonacoEditorOptions(wordWrap: MonacoWordWrap.bounded),
      );
      expect(
        inherit.diff.originalController.options.wordWrap,
        MonacoWordWrap.bounded,
      );
      expect(
        inherit.diff.modifiedController.options.wordWrap,
        MonacoWordWrap.bounded,
      );

      final ({Monaco monaco, MonacoDiffEditor diff}) off = _diff(
        options: MonacoEditorOptions(wordWrap: MonacoWordWrap.on),
        diffOptions: DiffEditorOptions(diffWordWrap: DiffWordWrap.off),
      );
      expect(off.diff.originalController.options.wordWrap, MonacoWordWrap.off);
      expect(off.diff.modifiedController.options.wordWrap, MonacoWordWrap.off);

      final ({Monaco monaco, MonacoDiffEditor diff}) on = _diff(
        options: MonacoEditorOptions(wordWrap: MonacoWordWrap.off),
        diffOptions: DiffEditorOptions(diffWordWrap: DiffWordWrap.on),
      );
      expect(on.diff.originalController.options.wordWrap, MonacoWordWrap.on);
      expect(on.diff.modifiedController.options.wordWrap, MonacoWordWrap.on);
    });

    test('accessibilityVerbose false keeps labels and strips an old tip', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) plain = _diff(
        options: MonacoEditorOptions(ariaLabel: 'Editor content'),
      );
      expect(plain.diff.originalController.options.ariaLabel, 'Editor content');
      expect(plain.diff.modifiedController.options.ariaLabel, 'Editor content');

      // `_updateAriaLabel`: non-verbose strips the navigation tip.
      final ({Monaco monaco, MonacoDiffEditor diff}) stripped = _diff(
        options: MonacoEditorOptions(
          ariaLabel: 'Editor content$diffAccessibilityNavigationTip',
        ),
      );
      expect(
        stripped.diff.originalController.options.ariaLabel,
        'Editor content',
      );

      // Non-verbose construction labels are used verbatim.
      final ({Monaco monaco, MonacoDiffEditor diff}) labels = _diff(
        diffOptions: DiffEditorOptions(
          originalAriaLabel: 'Original',
          modifiedAriaLabel: 'Modified',
        ),
      );
      expect(labels.diff.originalController.options.ariaLabel, 'Original');
      expect(labels.diff.modifiedController.options.ariaLabel, 'Modified');
    });

    test('automaticLayout and aria construction options are accepted', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        diffOptions: DiffEditorOptions(
          automaticLayout: false,
          originalAriaLabel: 'Orig',
          modifiedAriaLabel: 'Mod',
        ),
      );
      expect(d.diff.diffOptions.automaticLayout, isFalse);
      expect(d.diff.originalController.options.ariaLabel, 'Orig');
      expect(d.diff.modifiedController.options.ariaLabel, 'Mod');
    });

    test('createMultiFileDiffEditor forwards options to each editor', () {
      final Monaco monaco = _monaco();
      final MonacoModel o = monaco.createModel(id: 'o', text: 'a');
      final MonacoModel m = monaco.createModel(id: 'm', text: 'b');
      final MonacoMultiFileDiffEditor multi = monaco.createMultiFileDiffEditor(
        originalModels: <MonacoModel>[o],
        modifiedModels: <MonacoModel>[m],
        options: MonacoEditorOptions(readOnly: true),
        diffOptions: DiffEditorOptions(
          compactMode: true,
          ignoreTrimWhitespace: false,
        ),
      );
      addTearDown(multi.dispose);
      expect(multi.editors, hasLength(1));
      final MonacoDiffEditor editor = multi.editors.single;
      expect(editor.diffOptions.compactMode, isTrue);
      expect(editor.ignoreTrimWhitespace, isFalse);
      expect(editor.modifiedController.readOnly, isTrue);
    });

    test('MonacoEditorAPI.createDiffEditor forwards diff options', () {
      final Monaco monaco = _monaco();
      final MonacoModel o = monaco.createModel(id: 'o', text: 'a');
      final MonacoModel m = monaco.createModel(id: 'm', text: 'b');
      final MonacoDiffEditor diff = monaco
          .createMonacoEditorAPI()
          .createDiffEditor(
            original: o,
            modified: m,
            options: MonacoEditorOptions(readOnly: true),
            diffOptions: DiffEditorOptions(compactMode: true),
          );
      expect(diff.diffOptions.compactMode, isTrue);
      expect(diff.modifiedController.readOnly, isTrue);
    });
  });

  group('IDiffEditor width-based layout / temporaryInlineMode', () {
    test('setWidth / temporaryInlineMode / resetWidthBasedLayout', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      int notifications = 0;
      diff.addListener(() => notifications++);

      diff.setWidth(800);
      expect(diff.renderSideBySide, isFalse);
      expect(diff.renderSideBySideInAutomaticMode, isFalse);
      expect(diff.temporaryInlineMode, isFalse);
      expect(notifications, 0);

      // Smooth resize started at 800 and crossed the 900 breakpoint.
      diff.setWidth(1000, smoothResizeStartWidth: 800);
      expect(diff.temporaryInlineMode, isTrue);
      expect(diff.renderSideBySide, isFalse);
      expect(diff.renderSideBySideInAutomaticMode, isTrue);
      expect(notifications, 1);

      // A one-shot width report above the breakpoint keeps the memory.
      diff.setWidth(1100);
      expect(diff.temporaryInlineMode, isTrue);
      expect(diff.renderSideBySide, isFalse);

      diff.resetWidthBasedLayout();
      expect(diff.temporaryInlineMode, isFalse);
      expect(diff.renderSideBySide, isTrue);
      expect(notifications, 2);

      // A one-shot resize does not enter the temporary layout.
      diff.setWidth(700);
      expect(diff.temporaryInlineMode, isFalse);
      diff.setWidth(1000);
      expect(diff.temporaryInlineMode, isFalse);
      expect(diff.renderSideBySide, isTrue);

      // Dropping to <= breakpoint clears a temporary layout.
      diff.setWidth(700);
      diff.setWidth(1000, smoothResizeStartWidth: 700);
      expect(diff.temporaryInlineMode, isTrue);
      diff.setWidth(900);
      expect(diff.temporaryInlineMode, isFalse);
      expect(diff.renderSideBySide, isFalse);
    });

    test('layout options: breakpoint, useInlineViewWhenSpaceIsLimited, '
        'renderSideBySide', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) a = _diff(
        diffOptions: DiffEditorOptions(
          renderSideBySideInlineBreakpoint: 500,
          useInlineViewWhenSpaceIsLimited: true,
        ),
      );
      a.diff.setWidth(600);
      expect(a.diff.renderSideBySide, isTrue);
      a.diff.setWidth(500);
      expect(a.diff.renderSideBySide, isFalse);

      final ({Monaco monaco, MonacoDiffEditor diff}) b = _diff(
        diffOptions: DiffEditorOptions(useInlineViewWhenSpaceIsLimited: false),
      );
      b.diff.setWidth(500);
      expect(b.diff.renderSideBySide, isTrue);
      expect(b.diff.renderSideBySideInAutomaticMode, isFalse);

      final ({Monaco monaco, MonacoDiffEditor diff}) c = _diff(
        diffOptions: DiffEditorOptions(renderSideBySide: false),
      );
      c.diff.setWidth(2000);
      expect(c.diff.renderSideBySide, isFalse);
      expect(c.diff.renderSideBySideInAutomaticMode, isTrue);
    });

    test('compactMode + simple diff forces inline on the facade too', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        diffOptions: DiffEditorOptions(compactMode: true),
      );
      d.diff.setWidth(2000);
      // 'a\nc' -> 'a\nb\nc' is a pure insertion: simple.
      expect(d.diff.renderSideBySide, isFalse);
      expect(d.diff.renderSideBySideInAutomaticMode, isFalse);
      expect(d.diff.temporaryInlineMode, isFalse);

      // Changing the modified text to a replacement makes the diff non-simple:
      // the normal width rule applies (2000 > 900 -> side by side).
      d.diff.modifiedController.value = 'b\nc';
      expect(d.diff.renderSideBySide, isTrue);
      expect(d.diff.renderSideBySideInAutomaticMode, isTrue);

      // Back to a pure deletion: simple again -> inline.
      d.diff.modifiedController.value = 'a';
      expect(d.diff.renderSideBySide, isFalse);
      expect(d.diff.renderSideBySideInAutomaticMode, isFalse);
    });

    test('compactMode + non-simple diff keeps the normal width rules', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        diffOptions: DiffEditorOptions(compactMode: true),
      );
      d.diff.modifiedController.value = 'b\nc';
      d.diff.setWidth(2000);
      expect(d.diff.renderSideBySide, isTrue);
      d.diff.setWidth(800);
      expect(d.diff.renderSideBySide, isFalse);
    });
  });

  group('IDiffEditor updateOptions', () {
    test('re-applies editor and diff options to controllers and layout', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        options: MonacoEditorOptions(readOnly: true),
      );
      final MonacoDiffEditor diff = d.diff;
      expect(diff.originalController.readOnly, isTrue);
      expect(diff.modifiedController.readOnly, isTrue);
      expect(diff.originalController.options.codeLens, isFalse);

      // Changing only the diff options keeps the editor options.
      diff.updateOptions(
        diffOptions: DiffEditorOptions(
          originalEditable: true,
          diffWordWrap: DiffWordWrap.off,
          diffCodeLens: true,
          accessibilityVerbose: true,
          renderSideBySide: false,
          renderSideBySideInlineBreakpoint: 300,
        ),
      );
      expect(diff.originalController.readOnly, isFalse);
      expect(diff.modifiedController.readOnly, isTrue); // editor readOnly kept
      expect(diff.originalController.options.wordWrap, MonacoWordWrap.off);
      expect(diff.modifiedController.options.wordWrap, MonacoWordWrap.off);
      expect(diff.originalController.options.codeLens, isTrue);
      expect(
        diff.originalController.options.ariaLabel,
        'Editor content use Alt+F1 to open the accessibility help.',
      );

      diff.setWidth(1000);
      expect(diff.renderSideBySide, isFalse); // renderSideBySide: false

      // Restore the width rules, then enter a temporary inline layout.
      diff.updateOptions(
        diffOptions: diff.diffOptions.copyWith(
          renderSideBySide: true,
          renderSideBySideInlineBreakpoint: 900,
          useInlineViewWhenSpaceIsLimited: true,
        ),
      );
      expect(diff.renderSideBySide, isTrue); // 1000 > 900
      diff.setWidth(500);
      diff.setWidth(1000, smoothResizeStartWidth: 500);
      expect(diff.temporaryInlineMode, isTrue);

      // Layout option update resets temporary inline and changes the layout.
      diff.updateOptions(
        diffOptions: diff.diffOptions.copyWith(
          renderSideBySideInlineBreakpoint: 1200,
        ),
      );
      expect(diff.temporaryInlineMode, isFalse);
      expect(diff.renderSideBySide, isFalse); // 1000 <= 1200
      expect(diff.renderSideBySideInAutomaticMode, isFalse);

      diff.updateOptions(
        diffOptions: diff.diffOptions.copyWith(
          renderSideBySideInlineBreakpoint: 900,
        ),
      );
      expect(diff.renderSideBySide, isTrue);
      expect(diff.renderSideBySideInAutomaticMode, isTrue);

      // Editor options update: readOnly now reaches the modified editor.
      diff.updateOptions(
        options: MonacoEditorOptions(readOnly: false, ariaLabel: 'Fresh'),
        diffOptions: diff.diffOptions.copyWith(
          originalEditable: false,
          accessibilityVerbose: false,
        ),
      );
      expect(diff.originalController.readOnly, isTrue);
      expect(diff.modifiedController.readOnly, isFalse);
      expect(diff.originalController.options.ariaLabel, 'Fresh');
      expect(diff.modifiedController.options.ariaLabel, 'Fresh');
    });
  });

  group('IDiffEditor commands', () {
    test('goToDiff / accessibleDiffViewerNext/Prev dispatch upstream ids', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      final MonacoDiffEditor diff = d.diff;
      final List<String> calls = <String>[];
      void record(String id) => diff.modifiedController.registerCommand(
        id,
        (_) => calls.add(id),
        allowReadOnly: true,
      );
      record('workbench.action.compareEditor.nextChange');
      record('workbench.action.compareEditor.previousChange');
      record('editor.action.accessibleDiffViewer.next');
      record('editor.action.accessibleDiffViewer.prev');

      expect(diff.goToDiff(next: true), isTrue);
      expect(diff.goToDiff(next: false), isTrue);
      expect(diff.accessibleDiffViewerNext(), isTrue);
      expect(diff.accessibleDiffViewerPrev(), isTrue);
      expect(calls, <String>[
        'workbench.action.compareEditor.nextChange',
        'workbench.action.compareEditor.previousChange',
        'editor.action.accessibleDiffViewer.next',
        'editor.action.accessibleDiffViewer.prev',
      ]);
    });

    test('commands without a registered handler return false', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      expect(d.diff.goToDiff(next: true), isFalse);
      expect(d.diff.accessibleDiffViewerNext(), isFalse);
    });
  });

  group('shared layout controller', () {
    test('createDiffEditor accepts an external layout controller', () {
      final Monaco monaco = _monaco();
      final MonacoModel o = monaco.createModel(id: 'o', text: 'a\nc');
      final MonacoModel m = monaco.createModel(id: 'm', text: 'a\nb\nc');
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      addTearDown(layout.dispose);
      final MonacoDiffEditor diff = monaco.createDiffEditor(
        original: o,
        modified: m,
        diffOptions: DiffEditorOptions(compactMode: true),
        layoutController: layout,
      );
      expect(diff.layoutController, same(layout));
      diff.setWidth(2000);
      // Simple diff + compact mode -> inline through the shared controller.
      expect(layout.renderSideBySide, isFalse);
      expect(layout.renderSideBySideInAutomaticMode, isFalse);

      // Disposing the editor must not dispose a caller-owned layout.
      diff.dispose();
      var notified = false;
      layout.addListener(() => notified = true);
      layout.setWidth(2000);
      expect(notified, isFalse); // no effective change
      layout.resetWidthBasedLayout();
      expect(layout.temporaryInlineMode, isFalse);
    });
  });

  group('IDiffEditor.getLineChanges (toLineChanges)', () {
    test('replacement keeps the legacy inclusive range and char changes', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: 'a\nb',
        modifiedText: 'a\nc',
      );
      final changes = d.diff.getLineChanges();
      expect(changes, hasLength(1));
      final change = changes!.single;
      expect(change.originalStartLineNumber, 2);
      expect(change.originalEndLineNumber, 2);
      expect(change.modifiedStartLineNumber, 2);
      expect(change.modifiedEndLineNumber, 2);
      expect(change.charChanges, isNotNull);
      expect(change.charChanges!.single.originalStartColumn, 1);
      expect(change.charChanges!.single.originalEndColumn, 2);
    });

    test('insertion / deletion use upstream zero-line convention', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) insertion = _diffTexts(
        originalText: 'a\nb',
        modifiedText: 'a\nx\nb',
      );
      final inserted = insertion.diff.getLineChanges()!.single;
      expect(inserted.originalStartLineNumber, 1);
      expect(inserted.originalEndLineNumber, 0);
      expect(inserted.modifiedStartLineNumber, 2);
      expect(inserted.modifiedEndLineNumber, 2);
      expect(inserted.charChanges, isNull);

      final ({Monaco monaco, MonacoDiffEditor diff}) deletion = _diffTexts(
        originalText: 'a\nx\nb',
        modifiedText: 'a\nb',
      );
      final deleted = deletion.diff.getLineChanges()!.single;
      expect(deleted.originalStartLineNumber, 2);
      expect(deleted.originalEndLineNumber, 2);
      expect(deleted.modifiedStartLineNumber, 1);
      expect(deleted.modifiedEndLineNumber, 0);
      expect(deleted.charChanges, isNull);
    });

    test('identical documents and disposed editors', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) same = _diffTexts(
        originalText: 'a\nb',
        modifiedText: 'a\nb',
      );
      expect(same.diff.getLineChanges(), isEmpty);
      same.diff.dispose();
      expect(same.diff.getLineChanges(), isNull);
      expect(same.diff.getDiffComputationResult(), isNull);
    });
  });

  group('IDiffEditor.getDiffComputationResult', () {
    test('changes / changes2 / identical / quitEarly', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: 'a\nb',
        modifiedText: 'a\nc',
      );
      final DiffComputationResult? result = d.diff.getDiffComputationResult();
      expect(result, isNotNull);
      expect(result!.changes, hasLength(1));
      expect(result.changes2, hasLength(1));
      expect(
        result.changes2.single.modified.startLineNumber,
        result.changes.single.modifiedStartLineNumber,
      );
      expect(result.identical, isFalse);
      expect(result.quitEarly, isFalse);
      expect(result.moves, isEmpty);
    });

    test('identical requires byte-wise equality, not just no changes', () {
      // `ignoreTrimWhitespace` hides the trailing space, so the computed diff
      // has no changes while the documents are not identical (upstream
      // `_modelsAreIdentical`).
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: 'a',
        modifiedText: 'a ',
      );
      final DiffComputationResult result = d.diff.getDiffComputationResult()!;
      expect(result.changes, isEmpty);
      expect(result.identical, isFalse);

      final ({Monaco monaco, MonacoDiffEditor diff}) same = _diffTexts(
        originalText: 'a\nb',
        modifiedText: 'a\nb',
      );
      expect(same.diff.getDiffComputationResult()!.identical, isTrue);
    });

    test('quitEarly reports the maxComputationTime timeout', () {
      // 3000 completely different lines: the advanced computer cannot finish
      // inside 1 ms, so `hitTimeout` propagates to `quitEarly`.
      final List<String> original = <String>[
        for (int i = 0; i < 3000; i++) 'original line $i',
      ];
      final List<String> modified = <String>[
        for (int i = 0; i < 3000; i++) 'modified line $i',
      ];
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: original.join('\n'),
        modifiedText: modified.join('\n'),
        diffOptions: DiffEditorOptions(maxComputationTime: 1),
      );
      final DiffComputationResult result = d.diff.getDiffComputationResult()!;
      expect(result.quitEarly, isTrue);
    });

    test('moves follow experimental.showMoves && renderSideBySide', () {
      // Upstream fixture `move-1` (VS Code diffing fixtures) is known to
      // produce moved text blocks with the advanced algorithm.
      final String original = File(
        'test/monaco/diff/fixtures/move-1/1.tst',
      ).readAsStringSync();
      final String modified = File(
        'test/monaco/diff/fixtures/move-1/2.tst',
      ).readAsStringSync();

      final ({Monaco monaco, MonacoDiffEditor diff}) off = _diffTexts(
        originalText: original,
        modifiedText: modified,
      );
      off.diff.setWidth(1200);
      expect(off.diff.getDiffComputationResult()!.moves, isEmpty);

      // `experimental.showMoves` only applies while side by side is effective
      // (`showMoves = experimental.showMoves && renderSideBySide`).
      final ({Monaco monaco, MonacoDiffEditor diff}) inline = _diffTexts(
        originalText: original,
        modifiedText: modified,
        diffOptions: DiffEditorOptions(
          experimental: DiffExperimentalOptions(showMoves: true),
        ),
      );
      expect(inline.diff.renderSideBySide, isFalse);
      expect(inline.diff.getDiffComputationResult()!.moves, isEmpty);

      final ({Monaco monaco, MonacoDiffEditor diff}) on = _diffTexts(
        originalText: original,
        modifiedText: modified,
        diffOptions: DiffEditorOptions(
          experimental: DiffExperimentalOptions(showMoves: true),
        ),
      );
      on.diff.setWidth(1200);
      expect(on.diff.renderSideBySide, isTrue);
      expect(on.diff.getDiffComputationResult()!.moves, isNotEmpty);
    });
  });

  group('IDiffEditor.saveViewState / restoreViewState', () {
    test('headless round-trip restores both panes\' cursor state', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nb\nc',
      );
      d.diff.originalController.setSelections(<Selection>[
        Selection(2, 1, 3, 1),
      ]);
      d.diff.modifiedController.setSelections(<Selection>[
        Selection(3, 2, 3, 2),
      ]);
      final DiffEditorViewState state = d.diff.saveViewState();
      expect(state.original!.selections, hasLength(1));
      expect(state.modified!.selections, hasLength(1));
      expect(state.original!.selections.single.positionLineNumber, 3);
      expect(state.modified!.selections.single.positionLineNumber, 3);

      d.diff.originalController.setSelections(<Selection>[
        Selection(1, 1, 1, 1),
      ]);
      d.diff.modifiedController.setSelections(<Selection>[
        Selection(1, 1, 1, 1),
      ]);
      d.diff.restoreViewState(state);
      expect(
        d.diff.originalController.selections.single.selectionStartLineNumber,
        2,
      );
      expect(d.diff.originalController.selections.single.positionLineNumber, 3);
      expect(d.diff.modifiedController.selections.single.positionLineNumber, 3);
    });

    test('a state without both panes is ignored (upstream guard)', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: 'a',
        modifiedText: 'b',
      );
      d.diff.originalController.setSelections(<Selection>[
        Selection(1, 1, 1, 1),
      ]);
      d.diff.restoreViewState(
        const DiffEditorViewState(original: null, modified: null),
      );
      expect(d.diff.originalController.selections.single.positionColumn, 1);
    });
  });

  group('IDiffEditor.revealFirstDiff', () {
    test('moves the modified cursor to the first change', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nc\nb',
      );
      d.diff.modifiedController.setSelections(<Selection>[
        Selection(1, 1, 1, 1),
      ]);
      d.diff.revealFirstDiff();
      final DiffComputationResult result = d.diff.getDiffComputationResult()!;
      expect(
        d.diff.modifiedController.selections.single.positionLineNumber,
        result.changes2.first.modified.startLineNumber,
      );
      expect(d.diff.modifiedController.selections.single.positionColumn, 1);
      // No mounted widget: the reveal command has no handler.
      expect(
        d.diff.modifiedController.executeCommand(revealFirstDiffCommandId),
        isFalse,
      );
    });

    test('identical documents leave the cursor alone', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: 'a\nb',
        modifiedText: 'a\nb',
      );
      d.diff.modifiedController.setSelections(<Selection>[
        Selection(2, 1, 2, 1),
      ]);
      d.diff.revealFirstDiff();
      expect(d.diff.modifiedController.selections.single.positionLineNumber, 2);
    });
  });

  group('mounted view integration (handles)', () {
    testWidgets('attached handles save/restore scroll + selections', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final List<String> originalLines = <String>[
        for (int i = 1; i <= 100; i++) 'line $i',
      ];
      final List<String> modifiedLines = List<String>.of(originalLines)
        ..[59] = 'line 60 changed';
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diffTexts(
        originalText: originalLines.join('\n'),
        modifiedText: modifiedLines.join('\n'),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: SemiCodeEditor(
                  controller: d.diff.originalController,
                  handle: d.diff.originalHandle,
                  scrollState: d.diff.scrollState,
                ),
              ),
              Expanded(
                child: SemiCodeEditor(
                  controller: d.diff.modifiedController,
                  handle: d.diff.modifiedHandle,
                  scrollState: d.diff.scrollState,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      d.diff.modifiedController.setSelections(<Selection>[
        Selection(60, 1, 60, 1),
      ]);
      await tester.pump();
      d.diff.scrollState.setScrollPosition(top: 500);
      await tester.pump();
      final DiffEditorViewState state = d.diff.saveViewState();
      final double savedTop = state.original!.scrollTop;
      expect(state.original!.scrollTop, closeTo(500, 0.01));
      expect(state.modified!.scrollTop, closeTo(500, 0.01));
      expect(state.modified!.selections.single.positionLineNumber, 60);

      d.diff.scrollState.setScrollPosition(top: 0);
      d.diff.modifiedController.setSelections(<Selection>[
        Selection(1, 1, 1, 1),
      ]);
      d.diff.restoreViewState(state);
      await tester.pump();
      await tester.pump();
      expect(d.diff.scrollState.scrollTop, closeTo(savedTop, 0.01));
      expect(d.diff.modifiedController.selections.single.positionLineNumber, 60);
    });
  });

  group('IDiffEditor remaining API (mapToOtherSide / switchSide / waitForDiff / content height / toggleCollapse)', () {
    test('translatePosition follows upstream utils.ts', () {
      // Original: a, c. Modified: a, b, c (an insertion before line 2).
      final DetailedLineRangeMapping insertion = DetailedLineRangeMapping(
        LineRange(2, 2),
        LineRange(2, 3),
        <RangeMapping>[
          RangeMapping(Range(2, 1, 2, 1), Range(2, 1, 2, 3)),
        ],
      );
      final DetailedLineRangeMapping replacement = DetailedLineRangeMapping(
        LineRange(4, 5),
        LineRange(5, 6),
        null,
      );
      final DetailedLineRangeMapping innerChanges = DetailedLineRangeMapping(
        LineRange(6, 7),
        LineRange(7, 8),
        <RangeMapping>[
          RangeMapping(Range(6, 1, 6, 3), Range(7, 1, 7, 4)),
        ],
      );
      final List<DetailedLineRangeMapping> mappings = <DetailedLineRangeMapping>[
        insertion,
        replacement,
        innerChanges,
      ];
      // No mapping before line 1: position unchanged.
      expect(
        translatePosition(const Position(1, 1), mappings).getStartPosition().lineNumber,
        1,
      );
      // After the insertion (line 3): shifted by the inserted line.
      final Range translated =
          translatePosition(const Position(3, 1), mappings);
      expect(translated.getStartPosition().lineNumber, 4);
      expect(translated.getStartPosition().column, 1);
      // Inside a replacement without inner changes (legacy only): modified
      // start, column 1.
      final Range inside =
          translatePosition(const Position(4, 2), mappings);
      expect(inside.getStartPosition().lineNumber, 5);
      expect(inside.getStartPosition().column, 1);
      // Inside an inner change range: the modified range is returned.
      final Range inner =
          translatePosition(const Position(6, 2), mappings);
      expect(inner.startLineNumber, 7);
      expect(inner.startColumn, 1);
      expect(inner.endLineNumber, 7);
      expect(inner.endColumn, 4);
    });

    test('toggleCollapseUnchangedRegions flips hideUnchangedRegions.enabled', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      expect(d.diff.diffOptions.hideUnchangedRegions.enabled, isFalse);
      d.diff.toggleCollapseUnchangedRegions();
      expect(d.diff.diffOptions.hideUnchangedRegions.enabled, isTrue);
      d.diff.toggleCollapseUnchangedRegions();
      expect(d.diff.diffOptions.hideUnchangedRegions.enabled, isFalse);
    });

    test('waitForDiff completes (synchronous diff computation)', () async {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      await d.diff.waitForDiff();
      expect(d.diff.getLineChanges(), isNotNull);
    });

    test('getContentHeight reflects the modified pane handle', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      expect(d.diff.getContentHeight(), 0);
      expect(d.diff.onDidContentSizeChange, isNotNull);
    });

    test('mapToOtherSide translates the original selection to the modified side', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff();
      d.diff.originalController.setSelections(<Selection>[
        Selection(2, 1, 2, 2),
      ]);
      final ({MonacoEditorController destination, Range? destinationSelection})
      mapped = d.diff.mapToOtherSide();
      expect(mapped.destination, d.diff.modifiedController);
      // 'a\nc' -> 'a\nb\nc': the original line 2 maps to modified line 3.
      expect(mapped.destinationSelection!.startLineNumber, 3);
      d.diff.switchSide();
      expect(d.diff.modifiedController.selections.single.startLineNumber, 3);
    });
  });
}
