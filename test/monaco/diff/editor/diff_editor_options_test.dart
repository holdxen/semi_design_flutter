// Diff editor options + width-based layout state.
//
// Expected values come from upstream
// `src/vs/editor/common/config/diffEditor.ts` (`diffEditorDefaultOptions`),
// `diffEditorOptions.ts` (`validateDiffEditorOptions`, `DiffEditorOptions`),
// `editorOptions.ts` (`clampedInt` / `clampedFloat`) and
// `diffEditorWidget.ts` (`setWidth` smooth-resize + `temporaryInlineMode`).
//
// These tests exercise the pure option / layout layer. Widget behaviour
// (compact mode, inline layout flipping, disclosure keyboard semantics) lives
// in `diff_compact_mode_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_options.dart';
import 'package:semi_design_flutter/src/monaco/diff/line_range.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';

DetailedLineRangeMapping _mapping(int oStart, int oEnd, int mStart, int mEnd) =>
    DetailedLineRangeMapping(
      LineRange(oStart, oEnd),
      LineRange(mStart, mEnd),
      null,
    );

void main() {
  group('DiffEditorOptions defaults (upstream diffEditorDefaultOptions)', () {
    test('every diff-specific default matches upstream', () {
      final DiffEditorOptions o = DiffEditorOptions();
      expect(o.enableSplitViewResizing, isTrue);
      expect(o.splitViewDefaultRatio, 0.5);
      expect(o.renderSideBySide, isTrue);
      expect(o.renderMarginRevertIcon, isTrue);
      expect(o.renderGutterMenu, isTrue);
      expect(o.maxComputationTime, 5000);
      expect(o.maxFileSize, 50);
      expect(o.ignoreTrimWhitespace, isTrue);
      expect(o.renderIndicators, isTrue);
      expect(o.originalEditable, isFalse);
      expect(o.diffCodeLens, isFalse);
      expect(o.renderOverviewRuler, isTrue);
      expect(o.diffWordWrap, DiffWordWrap.inherit);
      expect(o.accessibilityVerbose, isFalse);
      expect(o.isInEmbeddedEditor, isFalse);
      expect(o.onlyShowAccessibleDiffViewer, isFalse);
      expect(o.renderSideBySideInlineBreakpoint, 900);
      expect(o.useInlineViewWhenSpaceIsLimited, isTrue);
      expect(o.compactMode, isFalse);
      expect(o.hideOriginalLineNumbers, isFalse);
      expect(o.automaticLayout, isFalse);
      expect(o.originalAriaLabel, isNull);
      expect(o.modifiedAriaLabel, isNull);
      expect(o.hideUnchangedRegionsEnabled, isFalse);
      expect(o.inlineViewHideOriginalLineNumbers, isFalse);
    });

    test('experimental and hideUnchangedRegions defaults match upstream', () {
      final DiffEditorOptions o = DiffEditorOptions();
      expect(o.experimental.showMoves, isFalse);
      expect(o.experimental.showEmptyDecorations, isTrue);
      expect(o.experimental.useTrueInlineView, isFalse);
      expect(o.hideUnchangedRegions.enabled, isFalse);
      expect(o.hideUnchangedRegions.contextLineCount, 3);
      expect(o.hideUnchangedRegions.minimumLineCount, 3);
      expect(o.hideUnchangedRegions.revealLineCount, 20);
    });
  });

  group('validation (upstream validateDiffEditorOptions)', () {
    test('counts clamp to >= 0 like clampedInt', () {
      final DiffEditorOptions o = DiffEditorOptions(
        maxComputationTime: -1,
        maxFileSize: -5,
        renderSideBySideInlineBreakpoint: -10,
      );
      expect(o.maxComputationTime, 0);
      expect(o.maxFileSize, 0);
      expect(o.renderSideBySideInlineBreakpoint, 0);

      final DiffHideUnchangedRegionsOptions h = DiffHideUnchangedRegionsOptions(
        contextLineCount: -3,
        minimumLineCount: -4,
        revealLineCount: -5,
      );
      expect(h.contextLineCount, 0);
      expect(h.minimumLineCount, 0);
      expect(h.revealLineCount, 0);
    });

    test('splitViewDefaultRatio clamps to 0.1..0.9 and NaN falls back', () {
      expect(
        DiffEditorOptions(splitViewDefaultRatio: 0).splitViewDefaultRatio,
        0.1,
      );
      expect(
        DiffEditorOptions(splitViewDefaultRatio: 0.95).splitViewDefaultRatio,
        0.9,
      );
      expect(
        DiffEditorOptions(splitViewDefaultRatio: double.nan)
            .splitViewDefaultRatio,
        0.5,
      );
      expect(
        DiffEditorOptions(splitViewDefaultRatio: 0.25).splitViewDefaultRatio,
        0.25,
      );
    });

    test('explicit values are preserved', () {
      final DiffEditorOptions o = DiffEditorOptions(
        renderSideBySide: false,
        ignoreTrimWhitespace: false,
        originalEditable: true,
        renderIndicators: false,
        diffCodeLens: true,
        diffWordWrap: DiffWordWrap.on,
        compactMode: true,
        hideOriginalLineNumbers: true,
        accessibilityVerbose: true,
        renderSideBySideInlineBreakpoint: 640,
        useInlineViewWhenSpaceIsLimited: false,
        hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
          enabled: true,
          contextLineCount: 5,
          minimumLineCount: 7,
          revealLineCount: 12,
        ),
        experimental: DiffExperimentalOptions(
          showMoves: true,
          showEmptyDecorations: false,
          useTrueInlineView: true,
        ),
        originalAriaLabel: 'Original side',
        modifiedAriaLabel: 'Modified side',
      );
      expect(o.renderSideBySide, isFalse);
      expect(o.ignoreTrimWhitespace, isFalse);
      expect(o.originalEditable, isTrue);
      expect(o.renderIndicators, isFalse);
      expect(o.diffCodeLens, isTrue);
      expect(o.diffWordWrap, DiffWordWrap.on);
      expect(o.compactMode, isTrue);
      expect(o.hideOriginalLineNumbers, isTrue);
      expect(o.accessibilityVerbose, isTrue);
      expect(o.renderSideBySideInlineBreakpoint, 640);
      expect(o.useInlineViewWhenSpaceIsLimited, isFalse);
      expect(o.hideUnchangedRegions.enabled, isTrue);
      expect(o.hideUnchangedRegions.contextLineCount, 5);
      expect(o.hideUnchangedRegions.minimumLineCount, 7);
      expect(o.hideUnchangedRegions.revealLineCount, 12);
      expect(o.experimental.showMoves, isTrue);
      expect(o.experimental.showEmptyDecorations, isFalse);
      expect(o.experimental.useTrueInlineView, isTrue);
      expect(o.originalAriaLabel, 'Original side');
      expect(o.modifiedAriaLabel, 'Modified side');
    });
  });

  group('copyWith / equality / inlineViewHideOriginalLineNumbers', () {
    test('copyWith keeps untouched values and can clear aria labels', () {
      final DiffEditorOptions base = DiffEditorOptions(
        renderSideBySide: false,
        diffWordWrap: DiffWordWrap.off,
        originalAriaLabel: 'Original',
        modifiedAriaLabel: 'Modified',
      );
      final DiffEditorOptions changed = base.copyWith(
        renderSideBySide: true,
        hideOriginalLineNumbers: true,
        originalAriaLabel: null,
      );
      expect(changed.renderSideBySide, isTrue);
      expect(changed.diffWordWrap, DiffWordWrap.off);
      expect(changed.hideOriginalLineNumbers, isTrue);
      expect(changed.originalAriaLabel, isNull);
      expect(changed.modifiedAriaLabel, 'Modified');
      expect(changed.hideUnchangedRegions, base.hideUnchangedRegions);
      expect(changed.experimental, base.experimental);
    });

    test('equality + hashCode are structural', () {
      final DiffEditorOptions a = DiffEditorOptions(
        compactMode: true,
        hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
          enabled: true,
          revealLineCount: 9,
        ),
        experimental: DiffExperimentalOptions(showMoves: true),
        originalAriaLabel: 'O',
      );
      final DiffEditorOptions b = DiffEditorOptions(
        compactMode: true,
        hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
          enabled: true,
          revealLineCount: 9,
        ),
        experimental: DiffExperimentalOptions(showMoves: true),
        originalAriaLabel: 'O',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          a.copyWith(
            hideUnchangedRegions: a.hideUnchangedRegions.copyWith(
              revealLineCount: 10,
            ),
          ),
        ),
      );
      expect(a, isNot(a.copyWith(experimental: DiffExperimentalOptions())));
    });

    test('inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers || compactMode', () {
      expect(DiffEditorOptions().inlineViewHideOriginalLineNumbers, isFalse);
      expect(
        DiffEditorOptions(hideOriginalLineNumbers: true)
            .inlineViewHideOriginalLineNumbers,
        isTrue,
      );
      expect(
        DiffEditorOptions(compactMode: true).inlineViewHideOriginalLineNumbers,
        isTrue,
      );
    });
  });

  group('isSimpleLineDiff (upstream isSimpleDiff)', () {
    test('pure insertions and deletions are simple', () {
      expect(
        isSimpleLineDiff(<DetailedLineRangeMapping>[
          _mapping(1, 1, 1, 3), // insertion of 2 modified lines
          _mapping(5, 7, 9, 9), // deletion of 2 original lines
        ]),
        isTrue,
      );
      expect(isSimpleLineDiff(const <DetailedLineRangeMapping>[]), isTrue);
    });

    test('a replacement mapping is not simple', () {
      expect(
        isSimpleLineDiff(<DetailedLineRangeMapping>[
          _mapping(1, 2, 1, 2), // 1 original line replaced by 1 modified line
        ]),
        isFalse,
      );
    });
  });

  group('DiffEditorLayoutController (width-based rendering)', () {
    test('default width 0 is below the breakpoint -> inline', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      expect(layout.couldShowInlineViewBecauseOfSize, isTrue);
      expect(layout.renderSideBySideInAutomaticMode, isFalse);
      expect(layout.renderSideBySide, isFalse);
      expect(layout.temporaryInlineMode, isFalse);
    });

    test('breakpoint is inclusive: 900 inline, 901 side by side', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      layout.setWidth(900);
      expect(layout.couldShowInlineViewBecauseOfSize, isTrue);
      expect(layout.renderSideBySide, isFalse);
      expect(layout.renderSideBySideInAutomaticMode, isFalse);
      layout.setWidth(901);
      expect(layout.couldShowInlineViewBecauseOfSize, isFalse);
      expect(layout.renderSideBySide, isTrue);
      expect(layout.renderSideBySideInAutomaticMode, isTrue);
    });

    test('useInlineViewWhenSpaceIsLimited: false keeps side by side', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController(
        useInlineViewWhenSpaceIsLimited: false,
      );
      layout.setWidth(500);
      // `couldShowInlineViewBecauseOfSize` is independent of the fallback flag.
      expect(layout.couldShowInlineViewBecauseOfSize, isTrue);
      expect(layout.renderSideBySide, isTrue);
      // Automatic mode asks "is the width above the breakpoint": no.
      expect(layout.renderSideBySideInAutomaticMode, isFalse);
    });

    test('renderSideBySide: false stays inline at any width', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController(
        renderSideBySide: false,
      );
      layout.setWidth(2000);
      expect(layout.couldShowInlineViewBecauseOfSize, isFalse);
      expect(layout.renderSideBySide, isFalse);
      // Automatic mode ignores the option and reports the width decision.
      expect(layout.renderSideBySideInAutomaticMode, isTrue);
    });

    test('temporary inline: smooth crossing up keeps inline until reset', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      layout.setWidth(700);
      expect(layout.renderSideBySide, isFalse);
      expect(layout.temporaryInlineMode, isFalse);

      // Smooth resize started at 700 and crossed above 900.
      layout.setWidth(1000, smoothResizeStartWidth: 700);
      expect(layout.temporaryInlineMode, isTrue);
      expect(layout.renderSideBySide, isFalse);
      expect(layout.renderSideBySideInAutomaticMode, isTrue);

      // Continued resizing above the breakpoint keeps the memory.
      layout.setWidth(1200, smoothResizeStartWidth: 700);
      expect(layout.temporaryInlineMode, isTrue);
      expect(layout.renderSideBySide, isFalse);

      layout.resetWidthBasedLayout();
      expect(layout.temporaryInlineMode, isFalse);
      expect(layout.renderSideBySide, isTrue);
    });

    test(
      'one-shot resize above the breakpoint does not enter temporary inline',
      () {
        final DiffEditorLayoutController layout = DiffEditorLayoutController();
        layout.setWidth(700);
        layout.setWidth(1000);
        expect(layout.temporaryInlineMode, isFalse);
        expect(layout.renderSideBySide, isTrue);
      },
    );

    test(
      'a smooth resize starting above the breakpoint does not pin inline',
      () {
        final DiffEditorLayoutController layout = DiffEditorLayoutController();
        layout.setWidth(950, smoothResizeStartWidth: 950);
        expect(layout.temporaryInlineMode, isFalse);
        expect(layout.renderSideBySide, isTrue);
      },
    );

    test('dropping to or below the breakpoint clears temporary inline', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      layout.setWidth(700);
      layout.setWidth(1000, smoothResizeStartWidth: 700);
      expect(layout.temporaryInlineMode, isTrue);
      layout.setWidth(900, smoothResizeStartWidth: 1000);
      expect(layout.temporaryInlineMode, isFalse);
      expect(layout.renderSideBySide, isFalse);
      layout.setWidth(1000, smoothResizeStartWidth: 900);
      expect(layout.temporaryInlineMode, isTrue);
    });

    test(
      'configureLayout resets temporary inline when layout options change',
      () {
        final DiffEditorLayoutController layout = DiffEditorLayoutController();
        layout.setWidth(700);
        layout.setWidth(1000, smoothResizeStartWidth: 700);
        expect(layout.temporaryInlineMode, isTrue);

        // Only compactMode changes (not one of the three resetting options):
        // upstream `updateOptions` keeps the temporary layout.
        layout.configureLayout(
          renderSideBySide: true,
          useInlineViewWhenSpaceIsLimited: true,
          renderSideBySideInlineBreakpoint: 900,
          compactMode: true,
        );
        expect(layout.temporaryInlineMode, isTrue);

        // Changing any of renderSideBySide / useInlineViewWhenSpaceIsLimited /
        // renderSideBySideInlineBreakpoint resets it to automatic.
        layout.configureLayout(
          renderSideBySide: true,
          useInlineViewWhenSpaceIsLimited: true,
          renderSideBySideInlineBreakpoint: 1200,
          compactMode: true,
        );
        expect(layout.temporaryInlineMode, isFalse);
        // Width 1000 <= 1200 -> automatic inline.
        expect(layout.renderSideBySide, isFalse);
      },
    );

    test('updateOptions delegates to configureLayout', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      layout.updateOptions(DiffEditorOptions(renderSideBySide: false));
      layout.setWidth(2000);
      expect(layout.renderSideBySide, isFalse);
      layout.updateOptions(
        DiffEditorOptions(
          renderSideBySide: true,
          renderSideBySideInlineBreakpoint: 3000,
        ),
      );
      expect(layout.renderSideBySide, isFalse);
      layout.updateOptions(
        DiffEditorOptions(
          renderSideBySide: true,
          renderSideBySideInlineBreakpoint: 1000,
        ),
      );
      expect(layout.renderSideBySide, isTrue);
    });

    test(
      'compactMode + simple diff always renders inline (automatic mode too)',
      () {
        final DiffEditorLayoutController layout = DiffEditorLayoutController(
          compactMode: true,
        );
        layout.setWidth(2000);
        expect(layout.renderSideBySide, isTrue);
        expect(layout.renderSideBySideInAutomaticMode, isTrue);

        layout.setSimpleDiff(true);
        expect(layout.shouldRenderInlineViewInSmartMode, isTrue);
        expect(layout.renderSideBySide, isFalse);
        expect(layout.renderSideBySideInAutomaticMode, isFalse);
        // Not a temporary layout: resetWidthBasedLayout does not change it.
        expect(layout.temporaryInlineMode, isFalse);
        layout.resetWidthBasedLayout();
        expect(layout.renderSideBySide, isFalse);
      },
    );

    test('compactMode + non-simple diff keeps the normal width rules', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController(
        compactMode: true,
      );
      layout.setWidth(2000);
      expect(layout.renderSideBySide, isTrue);
      layout.setWidth(800);
      expect(layout.renderSideBySide, isFalse);
      expect(layout.renderSideBySideInAutomaticMode, isFalse);
    });

    test(
      'compactMode + simple diff does not enter temporary inline on resize',
      () {
        final DiffEditorLayoutController layout = DiffEditorLayoutController(
          compactMode: true,
        );
        layout.setSimpleDiff(true);
        layout.setWidth(700);
        layout.setWidth(1000, smoothResizeStartWidth: 700);
        expect(layout.temporaryInlineMode, isFalse);
        expect(layout.renderSideBySide, isFalse);
      },
    );

    test('screen reader mode disables both inline fallbacks', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      layout.setScreenReaderMode(true);
      layout.setWidth(500);
      expect(layout.couldShowInlineViewBecauseOfSize, isTrue);
      expect(layout.renderSideBySide, isTrue);
      expect(layout.renderSideBySideInAutomaticMode, isTrue);

      layout.setWidth(1000, smoothResizeStartWidth: 500);
      expect(layout.temporaryInlineMode, isFalse);
      expect(layout.renderSideBySide, isTrue);
    });

    test('listeners fire only when the effective layout changes', () {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      int notifications = 0;
      layout.addListener(() => notifications++);

      // Initial width 0 is already inline; 500 stays inline.
      layout.setWidth(500);
      expect(notifications, 0);
      layout.setWidth(900);
      expect(notifications, 0);
      // Cross above the breakpoint: inline -> side by side.
      layout.setWidth(901);
      expect(notifications, 1);
      // Wider still: no effective change.
      layout.setWidth(1000);
      expect(notifications, 1);
      // Back inline.
      layout.setWidth(700);
      expect(notifications, 2);
      // Smooth crossing pins the temporary inline layout: side-by-side stays
      // false but the automatic / temporary state changes.
      layout.setWidth(1000, smoothResizeStartWidth: 700);
      expect(notifications, 3);
      // Reset returns to side by side.
      layout.resetWidthBasedLayout();
      expect(notifications, 4);
      // Resetting again is a no-op.
      layout.resetWidthBasedLayout();
      expect(notifications, 4);
      layout.dispose();
    });
  });

  group('shouldRenderOldRevertArrows (diffEditorOptions.ts)', () {
    test('renderMarginRevertIcon && renderSideBySide && !readOnly && '
        '!renderGutterMenu', () {
      final DiffEditorOptions defaults = DiffEditorOptions();
      // Default renderGutterMenu is true, so the old arrows stay off.
      expect(
        defaults.shouldRenderOldRevertArrows(
          renderSideBySide: true,
          readOnly: false,
        ),
        isFalse,
      );
      // renderGutterMenu off + side by side + writable -> arrows.
      expect(
        DiffEditorOptions(renderGutterMenu: false).shouldRenderOldRevertArrows(
          renderSideBySide: true,
          readOnly: false,
        ),
        isTrue,
      );
      // renderMarginRevertIcon off hides them.
      expect(
        DiffEditorOptions(
          renderMarginRevertIcon: false,
          renderGutterMenu: false,
        ).shouldRenderOldRevertArrows(
          renderSideBySide: true,
          readOnly: false,
        ),
        isFalse,
      );
      // Inline layout or a read-only editor hides them.
      expect(
        DiffEditorOptions(renderGutterMenu: false).shouldRenderOldRevertArrows(
          renderSideBySide: false,
          readOnly: false,
        ),
        isFalse,
      );
      expect(
        DiffEditorOptions(renderGutterMenu: false).shouldRenderOldRevertArrows(
          renderSideBySide: true,
          readOnly: true,
        ),
        isFalse,
      );
    });
  });
}
