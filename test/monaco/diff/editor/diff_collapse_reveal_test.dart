import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/diff/line_range.dart';

void main() {
  const SemiDiffTheme theme = SemiDiffTheme.light;

  /// 24 rows: `A` / `same` x22 / `Z` on both sides, first and last changed.
  ///
  /// Context 3 hides 16 unchanged rows (model lines 5..20).
  DiffModel model24() => DiffModel.compute(
    originalLines: <String>['A', for (int i = 0; i < 22; i++) 'same', 'Z'],
    modifiedLines: <String>['A2', for (int i = 0; i < 22; i++) 'same', 'Z2'],
  );

  DiffRender collapse(
    DiffModel model, {
    Map<int, DiffCollapseReveal> revealed = const <int, DiffCollapseReveal>{},
  }) => model.render(
    theme: theme,
    hideUnchangedRegions: true,
    contextLineCount: 3,
    minimumLineCount: 3,
    revealed: revealed,
  );

  test('collapsed band records the whole hidden middle and no reveal', () {
    final DiffRender render = collapse(model24());

    expect(render.rows, hasLength(9));
    expect(render.collapsedBands, hasLength(1));
    final DiffCollapsedBand band = render.collapsedBands.single;
    expect(band.expandId, 1);
    expect(band.displayRowIndex, 4);
    expect(band.hiddenLineCount, 16);
    expect(band.hiddenOriginalRange, LineRange(5, 21));
    expect(band.hiddenModifiedRange, LineRange(5, 21));
    expect(band.revealedTop, 0);
    expect(band.revealedBottom, 0);
    expect(render.rows[band.displayRowIndex].kind, DiffRowKind.collapsed);
  });

  test(
    'revealing the top keeps context above and shrinks the hidden range',
    () {
      final DiffRender render = collapse(
        model24(),
        revealed: const <int, DiffCollapseReveal>{
          1: DiffCollapseReveal(top: 5),
        },
      );

      // 1 change + 3 context + 5 revealed + 1 band + 3 context + 1 change.
      expect(render.rows, hasLength(14));
      expect(render.collapsedBands, hasLength(1));
      final DiffCollapsedBand band = render.collapsedBands.single;
      expect(band.expandId, 1);
      expect(band.displayRowIndex, 9);
      expect(band.hiddenLineCount, 11);
      expect(band.hiddenOriginalRange, LineRange(10, 21));
      expect(band.hiddenModifiedRange, LineRange(10, 21));
      expect(band.revealedTop, 5);
      expect(band.revealedBottom, 0);

      // The revealed rows are ordinary aligned unchanged rows above the band.
      expect(render.rows[4].originalLine, 5);
      expect(render.rows[4].modifiedLine, 5);
      expect(render.rows[8].originalLine, 9);
      expect(render.rows[8].modifiedLine, 9);
      expect(render.rows[9].kind, DiffRowKind.collapsed);
      // Context lines after the band stay in place.
      expect(render.rows[10].originalLine, 21);
      expect(render.rows[10].modifiedLine, 21);
      expect(render.rows[13].originalLine, 24);
      expect(render.rows[13].modifiedLine, 24);
    },
  );

  test('revealing both top and bottom keeps the middle band and alignment', () {
    final DiffRender render = collapse(
      model24(),
      revealed: const <int, DiffCollapseReveal>{
        1: DiffCollapseReveal(top: 5, bottom: 5),
      },
    );

    // 1 + 3 + 5 + 1 band + 5 + 3 + 1.
    expect(render.rows, hasLength(19));
    final DiffCollapsedBand band = render.collapsedBands.single;
    expect(band.displayRowIndex, 9);
    expect(band.hiddenLineCount, 6);
    expect(band.hiddenOriginalRange, LineRange(10, 16));
    expect(band.hiddenModifiedRange, LineRange(10, 16));
    expect(band.revealedTop, 5);
    expect(band.revealedBottom, 5);

    expect(render.rows[9].kind, DiffRowKind.collapsed);
    // Bottom-revealed rows 16..20 sit between the band and the bottom context.
    for (int line = 16; line <= 20; line++) {
      final DiffRow row = render.rows[9 + (line - 15)];
      expect(row.originalLine, line);
      expect(row.modifiedLine, line);
    }
    expect(render.rows[15].originalLine, 21);
    expect(render.rows[18].originalLine, 24);
  });

  test('revealing at least the hidden count expands the run completely', () {
    final DiffRender both = collapse(
      model24(),
      revealed: const <int, DiffCollapseReveal>{
        1: DiffCollapseReveal(top: 10, bottom: 10),
      },
    );
    expect(both.collapsedBands, isEmpty);
    expect(both.rows, hasLength(24));

    final DiffRender over = collapse(
      model24(),
      revealed: const <int, DiffCollapseReveal>{
        1: DiffCollapseReveal(top: 100, bottom: 100),
      },
    );
    expect(over.collapsedBands, isEmpty);
    expect(over.rows, hasLength(24));
  });

  test('negative reveal counts clamp to the collapsed state', () {
    final DiffRender render = collapse(
      model24(),
      revealed: const <int, DiffCollapseReveal>{
        1: DiffCollapseReveal(top: -5, bottom: -2),
      },
    );
    expect(render.rows, hasLength(9));
    final DiffCollapsedBand band = render.collapsedBands.single;
    expect(band.hiddenLineCount, 16);
    expect(band.revealedTop, 0);
    expect(band.revealedBottom, 0);
  });

  test('reveal state for an unknown or already-expanded run is ignored', () {
    final DiffRender render = collapse(
      model24(),
      revealed: const <int, DiffCollapseReveal>{
        999: DiffCollapseReveal(top: 5),
      },
    );
    expect(render.rows, hasLength(9));

    final DiffRender expanded = model24().render(
      theme: theme,
      hideUnchangedRegions: true,
      contextLineCount: 3,
      minimumLineCount: 3,
      expanded: <int>{1},
      revealed: const <int, DiffCollapseReveal>{1: DiffCollapseReveal(top: 5)},
    );
    expect(expanded.collapsedBands, isEmpty);
    expect(expanded.rows, hasLength(24));
  });

  test('unified rendering supports the same partial reveal', () {
    final UnifiedDiffRender collapsed = model24().renderUnified(
      theme: theme,
      hideUnchangedRegions: true,
      contextLineCount: 3,
      minimumLineCount: 3,
    );
    expect(collapsed.rows, hasLength(11));
    final DiffCollapsedBand collapsedBand = collapsed.collapsedBands.single;
    expect(collapsedBand.expandId, 2);
    expect(collapsedBand.displayRowIndex, 5);
    expect(collapsedBand.hiddenOriginalRange, LineRange(5, 21));

    final UnifiedDiffRender partial = model24().renderUnified(
      theme: theme,
      hideUnchangedRegions: true,
      contextLineCount: 3,
      minimumLineCount: 3,
      revealed: const <int, DiffCollapseReveal>{
        2: DiffCollapseReveal(top: 5, bottom: 5),
      },
    );
    // 2 change rows + 3 context + 5 + band + 5 + 3 context + 2 change rows.
    expect(partial.rows, hasLength(21));
    final DiffCollapsedBand band = partial.collapsedBands.single;
    expect(band.expandId, 2);
    expect(band.displayRowIndex, 10);
    expect(band.hiddenLineCount, 6);
    expect(band.hiddenOriginalRange, LineRange(10, 16));
    expect(band.hiddenModifiedRange, LineRange(10, 16));
    expect(partial.rows[10].kind, DiffRowKind.collapsed);
    expect(partial.rows[9].originalLine, 9);
    expect(partial.rows[11].originalLine, 16);
    expect(partial.lineNumbers[11], 16);
  });

  test('DiffCollapseReveal is a value type with copyWith', () {
    const DiffCollapseReveal reveal = DiffCollapseReveal(top: 2, bottom: 3);
    expect(reveal.total, 5);
    expect(
      reveal.copyWith(top: 7),
      const DiffCollapseReveal(top: 7, bottom: 3),
    );
    expect(
      reveal.copyWith(bottom: 8),
      const DiffCollapseReveal(top: 2, bottom: 8),
    );
    expect(reveal.copyWith(), reveal);
    expect(reveal, const DiffCollapseReveal(top: 2, bottom: 3));
    expect(
      reveal.hashCode,
      const DiffCollapseReveal(top: 2, bottom: 3).hashCode,
    );
    expect(DiffCollapseReveal.none, const DiffCollapseReveal());
  });

  test('persistentCollapseControl keeps a fully revealed run as a band', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['a', for (int i = 1; i <= 38; i++) 'same$i', 'z'],
      modifiedLines: <String>[
        'a2',
        for (int i = 1; i <= 38; i++) 'same$i',
        'z2',
      ],
    );
    final DiffRender collapsed = model.render(
      theme: theme,
      hideUnchangedRegions: true,
      persistentCollapseControl: true,
    );
    expect(collapsed.collapsedBands, hasLength(1));
    expect(collapsed.collapsedBands.single.fullyRevealed, isFalse);
    expect(collapsed.collapsedBands.single.hiddenLineCount, 32);
    expect(collapsed.rows, hasLength(9));

    final DiffRender expanded = model.render(
      theme: theme,
      hideUnchangedRegions: true,
      persistentCollapseControl: true,
      expanded: <int>{collapsed.collapsedBands.single.expandId},
    );
    expect(expanded.rows, hasLength(40));
    expect(expanded.collapsedBands, hasLength(1));
    final DiffCollapsedBand control = expanded.collapsedBands.single;
    expect(control.fullyRevealed, isTrue);
    expect(control.hiddenLineCount, 0);
    expect(control.displayRowIndex, 4);
    expect(control.hiddenOriginalRange, LineRange(5, 5));
    expect(control.hiddenModifiedRange, LineRange(5, 5));
    expect(control.expandId, collapsed.collapsedBands.single.expandId);

    // Without the persistent flag, a fully revealed run renders no band.
    final DiffRender defaultExpanded = model.render(
      theme: theme,
      hideUnchangedRegions: true,
      expanded: <int>{collapsed.collapsedBands.single.expandId},
    );
    expect(defaultExpanded.collapsedBands, isEmpty);
    expect(defaultExpanded.rows, hasLength(40));
  });
}
