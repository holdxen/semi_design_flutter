// Pure unit tests for `folding_controls_visibility.dart` (`editor.showFoldingControls`
// visibility policy, derived from upstream `foldingDecorations.ts` `getDecorationOption`,
// `folding.css` opacity rules, and `stickyScrollWidget.ts` `_renderFoldingIconForLine` /
// `_setFoldingHoverListeners` / `_setFoldingIconsVisibility`).
//
// Pure Dart only: these tests pass with or without the `semi_code_editor.dart` hunks.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/folding_controls_visibility.dart';

void main() {
  const modes = <MonacoShowFoldingControls>[
    MonacoShowFoldingControls.always,
    MonacoShowFoldingControls.mouseover,
    MonacoShowFoldingControls.never,
  ];

  group(
    'mainFoldIconVisible (foldingDecorations.ts:142-162 + folding.css:5-31)',
    () {
      test('truth table across mode × collapsed × marginHovered', () {
        for (final MonacoShowFoldingControls mode in modes) {
          for (final bool isCollapsed in <bool>[false, true]) {
            for (final bool hovered in <bool>[false, true]) {
              final bool actual = mainFoldIconVisible(
                showControls: mode,
                isCollapsed: isCollapsed,
                marginHovered: hovered,
              );
              final bool expected = switch (mode) {
                MonacoShowFoldingControls.never => false,
                MonacoShowFoldingControls.always => true,
                MonacoShowFoldingControls.mouseover => isCollapsed || hovered,
              };
              expect(
                actual,
                expected,
                reason:
                    'mode=$mode collapsed=$isCollapsed marginHovered=$hovered',
              );
            }
          }
        }
      });

      test(
        'mouseover collapsed stays visible unhovered; expanded needs hover',
        () {
          expect(
            mainFoldIconVisible(
              showControls: MonacoShowFoldingControls.mouseover,
              isCollapsed: true,
              marginHovered: false,
            ),
            isTrue,
            reason: 'folding.css `.codicon-folding-collapsed` opacity: 1',
          );
          expect(
            mainFoldIconVisible(
              showControls: MonacoShowFoldingControls.mouseover,
              isCollapsed: false,
              marginHovered: false,
            ),
            isFalse,
            reason: 'EXPANDED_AUTO_HIDE_VISUAL_DECORATION base opacity: 0',
          );
          expect(
            mainFoldIconVisible(
              showControls: MonacoShowFoldingControls.mouseover,
              isCollapsed: false,
              marginHovered: true,
            ),
            isTrue,
            reason: '.margin-view-overlays:hover .codicon opacity: 1',
          );
        },
      );

      test(
        'mainFoldIconMaterialized is false only for never or folding off',
        () {
          for (final MonacoShowFoldingControls mode in modes) {
            expect(
              mainFoldIconMaterialized(folding: true, showControls: mode),
              mode != MonacoShowFoldingControls.never,
            );
            expect(
              mainFoldIconMaterialized(folding: false, showControls: mode),
              isFalse,
            );
          }
        },
      );
    },
  );

  group('collapsed decoration survivors independent of showFoldingControls', () {
    test('folded-background highlight survives never and requires foldingHighlight', () {
      for (final bool highlight in <bool>[true, false]) {
        for (final MonacoShowFoldingControls mode in modes) {
          expect(
            foldedBackgroundHighlightApplies(
              folding: true,
              isCollapsed: true,
              isHidden: false,
              showFoldingHighlights: highlight,
            ),
            highlight,
            reason:
                'NO_CONTROLS_COLLAPSED_HIGHLIGHTED_RANGE_DECORATION vs '
                'NO_CONTROLS_COLLAPSED_RANGE_DECORATION (mode=$mode, highlight=$highlight)',
          );
        }
      }
      // Expanded and hidden ranges never carry folded-background.
      expect(
        foldedBackgroundHighlightApplies(
          folding: true,
          isCollapsed: false,
          isHidden: false,
          showFoldingHighlights: true,
        ),
        isFalse,
      );
      expect(
        foldedBackgroundHighlightApplies(
          folding: true,
          isCollapsed: true,
          isHidden: true,
          showFoldingHighlights: true,
        ),
        isFalse,
      );
      expect(
        foldedBackgroundHighlightApplies(
          folding: false,
          isCollapsed: true,
          isHidden: false,
          showFoldingHighlights: true,
        ),
        isFalse,
      );
    });

    test('inline-folded ⋯ placeholder applies to every non-hidden collapsed range', () {
      // NO_CONTROLS_COLLAPSED_RANGE_DECORATION also sets
      // afterContentClassName: 'inline-folded', even with foldingHighlight off.
      expect(
        inlineFoldPlaceholderApplies(
          folding: true,
          isCollapsed: true,
          isHidden: false,
        ),
        isTrue,
      );
      expect(
        inlineFoldPlaceholderApplies(
          folding: true,
          isCollapsed: false,
          isHidden: false,
        ),
        isFalse,
      );
      expect(
        inlineFoldPlaceholderApplies(
          folding: true,
          isCollapsed: true,
          isHidden: true,
        ),
        isFalse,
      );
      expect(
        inlineFoldPlaceholderApplies(
          folding: false,
          isCollapsed: true,
          isHidden: false,
        ),
        isFalse,
      );
    });
  });

  group('sticky fold icons (stickyScrollWidget.ts:282-300,537-568)', () {
    test(
      'stickyFoldIconMaterialized: never and non-scope lines create no icon',
      () {
        for (final bool isScope in <bool>[false, true]) {
          expect(
            stickyFoldIconMaterialized(
              folding: true,
              showControls: MonacoShowFoldingControls.never,
              isFoldingScope: isScope,
            ),
            isFalse,
            reason: "upstream `if (showFoldingControls === 'never') return;`",
          );
        }
        for (final MonacoShowFoldingControls mode
            in <MonacoShowFoldingControls>[
              MonacoShowFoldingControls.always,
              MonacoShowFoldingControls.mouseover,
            ]) {
          expect(
            stickyFoldIconMaterialized(
              folding: true,
              showControls: mode,
              isFoldingScope: true,
            ),
            isTrue,
          );
          expect(
            stickyFoldIconMaterialized(
              folding: true,
              showControls: mode,
              isFoldingScope: false,
            ),
            isFalse,
          );
        }
        expect(
          stickyFoldIconMaterialized(
            folding: false,
            showControls: MonacoShowFoldingControls.always,
            isFoldingScope: true,
          ),
          isFalse,
        );
      },
    );

    test('stickyFoldIconVisible truth table across mode × collapsed × marginHovered', () {
      for (final MonacoShowFoldingControls mode in modes) {
        for (final bool folding in <bool>[true, false]) {
          for (final bool isCollapsed in <bool>[false, true]) {
            for (final bool marginHovered in <bool>[false, true]) {
              final bool actual = stickyFoldIconVisible(
                folding: folding,
                showControls: mode,
                isCollapsed: isCollapsed,
                marginHovered: marginHovered,
              );
              final bool expected =
                  folding &&
                  mode != MonacoShowFoldingControls.never &&
                  (mode == MonacoShowFoldingControls.always ||
                      isCollapsed ||
                      marginHovered);
              expect(
                actual,
                expected,
                reason:
                    'folding=$folding mode=$mode collapsed=$isCollapsed '
                    'marginHovered=$marginHovered',
              );
            }
          }
        }
      }
    });

    test('sticky mouseover reveals on sticky margin strip hover, not per-row index', () {
      // Global marginHovered models `_isOnGlyphMargin` on `_lineNumbersDomNode`:
      // hovering the strip reveals both expanded and collapsed sticky icons on
      // every sticky row simultaneously; on leave collapsed stays visible.
      expect(
        stickyFoldIconVisible(
          folding: true,
          showControls: MonacoShowFoldingControls.mouseover,
          isCollapsed: false,
          marginHovered: true,
        ),
        isTrue,
      );
      expect(
        stickyFoldIconVisible(
          folding: true,
          showControls: MonacoShowFoldingControls.mouseover,
          isCollapsed: false,
          marginHovered: false,
        ),
        isFalse,
      );
      expect(
        stickyFoldIconVisible(
          folding: true,
          showControls: MonacoShowFoldingControls.mouseover,
          isCollapsed: true,
          marginHovered: false,
        ),
        isTrue,
        reason: 'on MOUSE_LEAVE `_setFoldingIconsVisibility(false)` sets `isCollapsed`',
      );
    });
  });
}
