import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;

void main() {
  const SemiDiffTheme theme = SemiDiffTheme.light;

  test('identical documents produce unchanged rows and no decorations', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['a', 'b'],
      modifiedLines: <String>['a', 'b'],
    );
    final DiffRender render = model.render(theme: theme);

    expect(
      render.rows.map((DiffRow r) => r.kind),
      everyElement(DiffRowKind.unchanged),
    );
    expect(render.originalLineNumbers, <int>[1, 2]);
    expect(render.modifiedLineNumbers, <int>[1, 2]);
    expect(render.originalDecorations, isEmpty);
    expect(render.modifiedDecorations, isEmpty);
  });

  test('an insertion puts a spacer on the original side', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['a', 'c'],
      modifiedLines: <String>['a', 'b', 'c'],
    );
    final DiffRender render = model.render(theme: theme);

    expect(render.rows.map((DiffRow r) => r.kind), <DiffRowKind>[
      DiffRowKind.unchanged,
      DiffRowKind.inserted,
      DiffRowKind.unchanged,
    ]);
    // Both sides have the same number of display rows, which keeps scrolling aligned.
    expect(render.originalLineNumbers, <int>[1, 0, 2]);
    expect(render.modifiedLineNumbers, <int>[1, 2, 3]);

    expect(
      render.originalDecorations.where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.spacer,
      ),
      hasLength(1),
    );
    expect(
      render.modifiedDecorations.where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.line,
      ),
      hasLength(1),
    );
  });

  test('a deletion puts a spacer on the modified side', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['a', 'b', 'c'],
      modifiedLines: <String>['a', 'c'],
    );
    final DiffRender render = model.render(theme: theme);

    expect(render.rows.map((DiffRow r) => r.kind), <DiffRowKind>[
      DiffRowKind.unchanged,
      DiffRowKind.deleted,
      DiffRowKind.unchanged,
    ]);
    expect(render.originalLineNumbers, <int>[1, 2, 3]);
    expect(render.modifiedLineNumbers, <int>[1, 0, 2]);
    expect(
      render.originalDecorations.where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.line,
      ),
      hasLength(1),
    );
    expect(
      render.modifiedDecorations.where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.spacer,
      ),
      hasLength(1),
    );
  });

  test('a modified line has line and inline decorations on both sides', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['foo bar'],
      modifiedLines: <String>['foo baz'],
    );
    final DiffRender render = model.render(theme: theme);

    expect(render.rows.single.kind, DiffRowKind.modified);

    for (final List<EditorDecoration> decorations in <List<EditorDecoration>>[
      render.originalDecorations,
      render.modifiedDecorations,
    ]) {
      expect(
        decorations.where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.line,
        ),
        hasLength(1),
      );
      expect(
        decorations.where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.inline,
        ),
        isNotEmpty,
      );
    }
  });

  test(
    'collapsing keeps the context lines and replaces the middle with a band',
    () {
      final List<String> original = <String>[
        'A',
        for (int i = 0; i < 22; i++) 'same',
        'Z',
      ];
      final List<String> modified = <String>[
        'A2',
        for (int i = 0; i < 22; i++) 'same',
        'Z2',
      ];
      final DiffModel model = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
      );

      final DiffRender collapsed = model.render(
        theme: theme,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
      );

      expect(collapsed.collapsedBands, hasLength(1));
      expect(collapsed.collapsedBands.single.hiddenLineCount, 16);
      // 1 change + 3 context + 1 band + 3 context + 1 change.
      expect(collapsed.rows, hasLength(9));
      expect(
        collapsed.rows[collapsed.collapsedBands.single.displayRowIndex].kind,
        DiffRowKind.collapsed,
      );

      final DiffRender expanded = model.render(
        theme: theme,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
        expanded: <int>{collapsed.collapsedBands.single.expandId},
      );
      expect(expanded.collapsedBands, isEmpty);
      expect(expanded.rows, hasLength(24));
    },
  );

  test('collapse is off by default', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['A', for (int i = 0; i < 22; i++) 'same', 'Z'],
      modifiedLines: <String>['A2', for (int i = 0; i < 22; i++) 'same', 'Z2'],
    );
    final DiffRender render = model.render(theme: theme);
    expect(render.collapsedBands, isEmpty);
    expect(render.rows, hasLength(24));
  });

  group('inline / unified render', () {
    test('an insertion becomes one added row', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'c'],
        modifiedLines: <String>['a', 'b', 'c'],
      );
      final UnifiedDiffRender render = model.renderUnified(theme: theme);

      expect(render.rows.map((DiffRow r) => r.kind), <DiffRowKind>[
        DiffRowKind.unchanged,
        DiffRowKind.inserted,
        DiffRowKind.unchanged,
      ]);
      expect(render.text, <String>['a', 'b', 'c']);
      expect(render.lineNumbers, <int>[1, 2, 3]);
      expect(
        render.decorations.where(
          (EditorDecoration d) =>
              d.kind == EditorDecorationKind.line &&
              d.color == theme.insertedLine,
        ),
        hasLength(1),
      );
    });

    test('a modification becomes a removed row followed by an added row', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['foo bar'],
        modifiedLines: <String>['foo baz'],
      );
      final UnifiedDiffRender render = model.renderUnified(theme: theme);

      expect(render.rows.map((DiffRow r) => r.kind), <DiffRowKind>[
        DiffRowKind.deleted,
        DiffRowKind.inserted,
      ]);
      expect(render.text, <String>['foo bar', 'foo baz']);
      expect(render.lineNumbers, <int>[1, 1]);

      final List<EditorDecoration> lines = render.decorations
          .where((EditorDecoration d) => d.kind == EditorDecorationKind.line)
          .toList();
      expect(lines.map((EditorDecoration d) => d.color), <Color>[
        theme.removedLine,
        theme.insertedLine,
      ]);
      expect(
        render.decorations.where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.inline,
        ),
        isNotEmpty,
      );
    });

    test('a deletion keeps the new-file line numbers for unchanged rows', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'b', 'c'],
        modifiedLines: <String>['a', 'c'],
      );
      final UnifiedDiffRender render = model.renderUnified(theme: theme);

      expect(render.rows.map((DiffRow r) => r.kind), <DiffRowKind>[
        DiffRowKind.unchanged,
        DiffRowKind.deleted,
        DiffRowKind.unchanged,
      ]);
      expect(render.text, <String>['a', 'b', 'c']);
      expect(render.lineNumbers, <int>[1, 2, 2]);
    });

    test('collapse applies to the unified row list', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['A', for (int i = 0; i < 22; i++) 'same', 'Z'],
        modifiedLines: <String>[
          'A2',
          for (int i = 0; i < 22; i++) 'same',
          'Z2',
        ],
      );
      final UnifiedDiffRender render = model.renderUnified(
        theme: theme,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
      );

      expect(render.collapsedBands, hasLength(1));
      expect(render.collapsedBands.single.hiddenLineCount, 16);
      // Top change (2 rows) + 3 context + band + 3 context + bottom change (2).
      expect(render.rows, hasLength(11));
      expect(
        render.rows[render.collapsedBands.single.displayRowIndex].kind,
        DiffRowKind.collapsed,
      );
    });
  });

  group('HC text-border decorations', () {
    SemiDiffTheme hcTheme() => SemiDiffTheme.of(SemiCodeTheme.hcBlack);

    List<EditorDecoration> bordersOf(List<EditorDecoration> decorations) =>
        decorations
            .where(
              (EditorDecoration d) =>
                  d.kind == EditorDecorationKind.bracketMatch,
            )
            .toList();

    test('vs / vs-dark emit no outline decorations', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['foo bar'],
        modifiedLines: <String>['foo baz'],
      );
      for (final SemiDiffTheme theme in <SemiDiffTheme>[
        SemiDiffTheme.light,
        SemiDiffTheme.dark,
      ]) {
        final DiffRender render = model.render(theme: theme);
        expect(bordersOf(render.originalDecorations), isEmpty);
        expect(bordersOf(render.modifiedDecorations), isEmpty);
      }
    });

    test('HC themes outline changed lines and changed character ranges', () {
      final SemiDiffTheme hc = hcTheme();
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['foo bar'],
        modifiedLines: <String>['foo baz'],
      );
      final DiffRender render = model.render(theme: hc);
      final List<EditorDecoration> originalBorders = bordersOf(
        render.originalDecorations,
      );
      final List<EditorDecoration> modifiedBorders = bordersOf(
        render.modifiedDecorations,
      );

      expect(originalBorders, isNotEmpty);
      expect(modifiedBorders, isNotEmpty);
      // Every outline uses the transparent fill (the line/inline decoration
      // already paints the background) and the matching HC border colour.
      for (final EditorDecoration decoration in originalBorders) {
        expect(decoration.color, transparentDiffDecoration);
        expect(decoration.borderColor, hc.removedTextBorder);
      }
      for (final EditorDecoration decoration in modifiedBorders) {
        expect(decoration.color, transparentDiffDecoration);
        expect(decoration.borderColor, hc.insertedTextBorder);
      }
      // A whole-line outline covers the text ('foo bar' has 7 chars -> the
      // exclusive end column is 8), and the changed character range gets its
      // own outline.
      expect(
        originalBorders.any(
          (EditorDecoration d) =>
              d.range.startColumn == 1 && d.range.endColumn == 8,
        ),
        isTrue,
        reason: 'whole-line outline spans the line text',
      );
      expect(
        originalBorders.any(
          (EditorDecoration d) =>
              d.range.startColumn > 1 || d.range.endColumn < 8,
        ),
        isTrue,
        reason: 'the changed character range is outlined separately',
      );
    });

    test('an empty line gets a minimum one-character outline', () {
      final SemiDiffTheme hc = hcTheme();
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'c'],
        modifiedLines: <String>['a', '', 'c'],
      );
      final DiffRender render = model.render(theme: hc);
      final List<EditorDecoration> borders = bordersOf(
        render.modifiedDecorations,
      );
      expect(borders, isNotEmpty);
      // The inserted empty line is at display line 2; endColumn 2 keeps the
      // whole-line outline visible.
      expect(
        borders.any(
          (EditorDecoration d) =>
              d.range.startLineNumber == 2 && d.range.endColumn == 2,
        ),
        isTrue,
      );
      expect(bordersOf(render.originalDecorations), isEmpty);
    });

    test('unified rendering outlines deleted and inserted rows', () {
      final SemiDiffTheme hc = hcTheme();
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['foo bar'],
        modifiedLines: <String>['foo baz'],
      );
      final UnifiedDiffRender render = model.renderUnified(theme: hc);
      final List<EditorDecoration> borders = bordersOf(render.decorations);
      expect(
        borders.where(
          (EditorDecoration d) => d.borderColor == hc.removedTextBorder,
        ),
        isNotEmpty,
      );
      expect(
        borders.where(
          (EditorDecoration d) => d.borderColor == hc.insertedTextBorder,
        ),
        isNotEmpty,
      );
      for (final EditorDecoration decoration in borders) {
        expect(decoration.color, transparentDiffDecoration);
      }
    });
  });
}
