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

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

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
}
