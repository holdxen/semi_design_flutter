// The inline deleted-code view zone of the single-column layout, 1:1 with
// VS Code `bfbf12b35b9` (1.148.0):
//
//   * `src/vs/editor/browser/widget/diffEditor/components/diffEditorViewZones/diffEditorViewZones.ts`:
//     for `!renderSideBySide` and
//     `!useTrueInlineDiffRendering || !allowsTrueInlineDiffRendering(a.diff)`,
//     a non-empty `originalRange` pushes a **modified pane** view zone
//     `{ afterLineNumber: a.modifiedRange.startLineNumber - 1, domNode: renderLines(...),
//       heightInPx: result.heightInLines * modLineHeight, marginDomNode }` whose
//     content is the original model's deleted lines;
//   * `components/diffEditorViewZones/inlineDiffDeletedCodeMargin.ts`:
//     the `inline-deleted-margin-view-zone` margin, the `−` (`renderIndicators`)
//     sign per zone line, "Copy deleted line(s)" actions and the
//     `copySelection.ts` copy handler;
//   * `diffEditorWidget.ts`: the inline layout is the modified editor plus those
//     zones, with the original editor collapsed to a narrow line-number strip
//     unless `inlineViewHideOriginalLineNumbers`
//     (`hideOriginalLineNumbers || compactMode`).
//
// The port materialises the zone's lines as deleted display rows of the unified
// display document, and `UnifiedDiffRender.inlineDeletedCodeZones` keeps the
// zone structure: anchor, height in lines, margin numbers and copy payload.

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show MethodCall, SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';

const SemiDiffTheme _theme = SemiDiffTheme.light;

DiffModel _model(String original, String modified) => DiffModel.compute(
  originalLines: original.split('\n'),
  modifiedLines: modified.split('\n'),
);

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('inlineDeletedCodeZones (diffEditorViewZones.ts)', () {
    test('one zone per change, anchored before its modified lines', () {
      final DiffModel model = _model('a\nb\nc', 'a\nB\nc');
      expect(model.changes, hasLength(1));

      final UnifiedDiffRender render = model.renderUnified(theme: _theme);
      // Deleted row first, then the modified row that replaces it.
      expect(render.text, <String>['a', 'b', 'B', 'c']);
      expect(render.inlineDeletedCodeZones, hasLength(1));

      final InlineDeletedCodeZone zone = render.inlineDeletedCodeZones.single;
      // `afterLineNumber: a.modifiedRange.startLineNumber - 1`.
      expect(zone.afterModifiedLine, 1);
      expect(zone.changeIndex, 0);
      // The zone is display row 1 (row index, 0-based); `afterDisplayLine`
      // counts the display rows above it.
      expect(zone.afterDisplayLine, 1);
      expect(zone.displayRows, <int>[1]);
      expect(zone.displayRowStart, 1);
      // Content = the original deleted lines, in order.
      expect(zone.originalStartLine, 2);
      expect(zone.originalLineNumbers, <int>[2]);
      expect(zone.lines, <String>['b']);
      expect(zone.text, 'b');
      // `heightInPx: result.heightInLines * modLineHeight`.
      expect(zone.heightInLines, 1);
      expect(zone.containsDisplayRow(1), isTrue);
      expect(zone.containsDisplayRow(0), isFalse);
      expect(zone.containsDisplayRow(2), isFalse);
    });

    test('a multi-line deletion is one zone with all deleted lines', () {
      // `one`/`two` -> `X`: the change deletes two original lines and inserts
      // one, so the display document pairs `one` with `X` and keeps `two`
      // below it; upstream still renders one zone containing both deleted
      // lines.
      final DiffModel model = _model('a\none\ntwo\nz', 'a\nX\nz');
      expect(model.changes, hasLength(1));

      final UnifiedDiffRender render = model.renderUnified(theme: _theme);
      expect(render.text, <String>['a', 'one', 'X', 'two', 'z']);

      final InlineDeletedCodeZone zone = render.inlineDeletedCodeZones.single;
      expect(zone.displayRows, <int>[1, 3]);
      expect(zone.afterDisplayLine, 1);
      expect(zone.lines, <String>['one', 'two']);
      expect(zone.originalLineNumbers, <int>[2, 3]);
      expect(zone.originalStartLine, 2);
      expect(zone.heightInLines, 2);
      expect(zone.text, 'one\ntwo');
      // The zone's lines are the deleted display rows of that change only.
      expect(zone.containsDisplayRow(2), isFalse, reason: 'the inserted row');
      expect(render.rows[1].kind, DiffRowKind.deleted);
      expect(render.rows[3].kind, DiffRowKind.deleted);
    });

    test('two changes produce two zones with their own anchors', () {
      final DiffModel model = _model('a\nb\nc\nd\ne\nf', 'a\nB\nc\nd\nE\nf');
      expect(model.changes, hasLength(2));

      final UnifiedDiffRender render = model.renderUnified(theme: _theme);
      expect(render.inlineDeletedCodeZones, hasLength(2));

      final InlineDeletedCodeZone first = render.inlineDeletedCodeZones.first;
      final InlineDeletedCodeZone second = render.inlineDeletedCodeZones.last;
      expect(first.changeIndex, 0);
      expect(first.afterModifiedLine, 1);
      expect(first.originalLineNumbers, <int>[2]);
      expect(second.changeIndex, 1);
      expect(second.afterModifiedLine, 4);
      expect(second.originalLineNumbers, <int>[5]);
      expect(render.text[first.displayRows.single], 'b');
      expect(render.text[second.displayRows.single], 'e');
    });

    test('a pure insertion has no deleted-code zone', () {
      // Upstream: `if (!a.originalRange.isEmpty) { ...push the view zone... }`.
      final DiffModel model = _model('a\nc', 'a\nb\nc');
      expect(model.changes, hasLength(1));
      expect(model.changes.single.original.isEmpty, isTrue);

      final UnifiedDiffRender render = model.renderUnified(theme: _theme);
      expect(render.inlineDeletedCodeZones, isEmpty);
      expect(render.text, <String>['a', 'b', 'c']);
    });

    test(
      'true inline rendering skips the zone and injects the deleted text',
      () {
        final DiffModel model = _model('a\nb\nc', 'a\nB\nc');
        final UnifiedDiffRender render = model.renderUnified(
          theme: _theme,
          useTrueInlineView: true,
        );
        // `allowsTrueInlineDiffRendering`: the deleted-code view zone is not
        // rendered (`diffEditorViewZones.ts`).
        expect(render.inlineDeletedCodeZones, isEmpty);
        expect(render.rows, hasLength(3));
        expect(render.text, <String>['a', 'bB', 'c']);
      },
    );

    test('a mapping that rejects true inline keeps its deleted-code zone', () {
      // Multi-line original inner change -> `allowsTrueInlineDiffRendering` is
      // false, so the zone stays even with `useTrueInlineView`.
      final DiffModel model = _model('a\none\ntwo\nz', 'a\nX\nz');
      final UnifiedDiffRender render = model.renderUnified(
        theme: _theme,
        useTrueInlineView: true,
      );
      expect(render.text, <String>['a', 'one', 'X', 'two', 'z']);
      expect(render.inlineDeletedCodeZones, hasLength(1));
      expect(render.inlineDeletedCodeZones.single.originalLineNumbers, <int>[
        2,
        3,
      ]);
    });

    test('the margin hides the original line numbers, the zone keeps them', () {
      // `inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
      // compactMode` hides the narrow original strip; the zone itself still
      // carries the original line numbers.
      final DiffModel model = _model('a\nb\nc', 'a\nB\nc');
      final UnifiedDiffRender hidden = model.renderUnified(
        theme: _theme,
        hideOriginalLineNumbers: true,
      );
      final InlineDeletedCodeZone zone = hidden.inlineDeletedCodeZones.single;
      expect(zone.originalLineNumbers, <int>[2]);
      expect(hidden.lineNumbers[zone.displayRows.single], 0);
    });

    test('zones follow the collapsed display rows', () {
      final List<String> original = <String>[
        'head',
        for (int i = 0; i < 24; i++) 'line $i',
        'old',
        for (int i = 0; i < 24; i++) 'tail $i',
      ];
      final List<String> modified = <String>[
        'head',
        for (int i = 0; i < 24; i++) 'line $i',
        'new',
        for (int i = 0; i < 24; i++) 'tail $i',
      ];
      final DiffModel model = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
      );
      expect(model.changes, hasLength(1));

      final UnifiedDiffRender render = model.renderUnified(
        theme: _theme,
        hideUnchangedRegions: true,
      );
      expect(render.inlineDeletedCodeZones, hasLength(1));
      final InlineDeletedCodeZone zone = render.inlineDeletedCodeZones.single;
      final int row = zone.displayRows.single;
      // The zone's row index still points at the deleted row of the collapsed
      // display document, and the row is the original deleted line.
      expect(render.rows[row].kind, DiffRowKind.deleted);
      expect(render.text[row], 'old');
      expect(zone.originalLineNumbers, <int>[26]);
      expect(zone.afterDisplayLine, row);
      expect(zone.afterModifiedLine, 25);
    });
  });

  group('inlineDiffDeletedCodeMargin copy actions', () {
    test(
      'copyDeletedContent = getValueInRange(original.toExclusiveRange())',
      () {
        final DiffModel model = _model('a\none\ntwo\nz', 'a\nX\nz');
        final InlineDeletedCodeZone zone = model
            .renderUnified(theme: _theme)
            .inlineDeletedCodeZones
            .single;
        expect(zone.copyDeletedContent(), 'one\ntwo');
      },
    );

    test('copyDeletedLine copies one original line', () {
      final DiffModel model = _model('a\none\ntwo\nz', 'a\nX\nz');
      final InlineDeletedCodeZone zone = model
          .renderUnified(theme: _theme)
          .inlineDeletedCodeZones
          .single;
      expect(zone.copyDeletedLine(2), 'one');
      expect(zone.copyDeletedLine(3), 'two');
      expect(
        () => zone.copyDeletedLine(1),
        throwsArgumentError,
        reason: 'line 1 is not inside the zone',
      );
      expect(() => zone.copyDeletedLine(4), throwsArgumentError);
    });

    test('an empty deleted line copies as the EOL sequence', () {
      // Upstream: `if (lineContent === '') { lineContent = eof === LF ? '\n' : '\r\n' }`.
      // The port normalises every line ending to `\n`.
      final DiffModel model = _model('a\n\nc', 'a\nX\nc');
      expect(model.changes, hasLength(1));
      final UnifiedDiffRender render = model.renderUnified(theme: _theme);
      expect(render.inlineDeletedCodeZones, hasLength(1));
      final InlineDeletedCodeZone zone = render.inlineDeletedCodeZones.single;
      expect(zone.lines.single, '');
      expect(zone.copyDeletedLine(zone.originalLineNumbers.single), '\n');
      // `getValueInRange` of the empty line returns the empty string.
      expect(zone.copyDeletedContent(), '');
    });
  });

  group('DiffEditorPane(inline deleted-code view zones)', () {
    Widget host(SemiDiffEditor editor) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 500, height: 300, child: editor),
        ),
      ),
    );

    testWidgets('the inline layout is the real modified editor pane', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      // `diffEditorWidget.ts`'s inline layout: one inner editor over the
      // **modified model document**, no display document.
      expect(find.byType(DiffPane), findsNothing);
      expect(find.byType(DiffEditorPane), findsOneWidget);
      final DiffEditorPane pane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      expect(pane.sideLabel, 'unified');
      expect(pane.isOriginal, isFalse);
      expect(pane.document.getLineCount(), 3);
      expect(pane.document.getLineContent(2), 'B');
      expect(pane.projection.deletedCodeZones, hasLength(1));
      final DiffDeletedCodeZone zone = pane.projection.deletedCodeZones.single;
      expect(zone.zone.originalLineNumbers, <int>[2]);
      expect(zone.afterModelLine, 1);
      // The pane's own gutter keeps using the edited row's margin indicator.
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-content-diff-deleted-code-0',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('true inline keeps the display-document fallback', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
            useTrueInlineView: true,
          ),
        ),
      );
      await tester.pump();
      // The port's inner editor cannot inject deleted text
      // (`diffEditorWidget.ts`'s `InjectedText`), so the true inline mode keeps
      // the display-document renderer.
      final DiffPane pane = tester.widget<DiffPane>(find.byType(DiffPane));
      expect(pane.inlineDeletedCodeZones, isEmpty);
      expect(pane.document.getLineContent(2), 'bB');
      expect(find.byType(DiffEditorPane), findsNothing);
    });

    testWidgets('the zone is mounted as a modified-editor ViewZoneSpec', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      final DiffEditorPane pane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final List<ViewZoneSpec> zones = view.viewZoneController!.zones;
      // One zone for the single deleted line; the modified document itself has
      // no spacer zones and no band zones in this diff.
      expect(zones, hasLength(1));
      final ViewZoneSpec spec = zones.single;
      // `afterLineNumber: a.modifiedRange.startLineNumber - 1`.
      expect(spec.afterModelLine, 1);
      // `heightInPx: result.heightInLines * modLineHeight`.
      expect(spec.heightInPx, pane.metrics.lineHeight);
      // `showInHiddenAreas: true` in the upstream zone spec.
      expect(spec.showInHiddenAreas, isTrue);
      // `suppressMouseDown: false`: the click reaches the editor's mouse handler
      // (`_helpPositionJumpOverViewZone` jumps the caret over the zone), i.e. the
      // nearest-line policy (`capture` mirrors `suppressMouseDown: true`).
      expect(spec.hitPolicy, ViewZoneHitPolicy.nearestLine);
      expect(spec.kind, ViewZoneKind.custom);
      expect(spec.builder, isNotNull);
      expect(pane.projection.deletedCodeZones.single.heightInLines, 1);
    });

    testWidgets('the zone content renders the deleted lines and their margin', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      // `renderLines(original lines)`: the deleted text of the original model.
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-line-diff-deleted-code-0-0',
          ),
        ),
        findsOneWidget,
      );
      final Text line = tester.widget<Text>(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-line-diff-deleted-code-0-0',
          ),
        ),
      );
      expect(line.textSpan!.toPlainText(), 'b');
      // `.inline-deleted-margin-view-zone`: the original line number and the
      // `−` `delete-sign` icon.
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-margin-diff-deleted-code-0',
          ),
        ),
        findsOneWidget,
      );
      final Text number = tester.widget<Text>(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-number-diff-deleted-code-0-0',
          ),
        ),
      );
      expect(number.data, '2');
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-sign-diff-deleted-code-0-0',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a multi-line deletion is one zone of n * lineHeight', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\none\ntwo\nz',
            modifiedText: 'a\nX\nz',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      final DiffEditorPane pane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      // The real modified document is `a`, `X`, `z`; the two deleted lines are
      // the zone's content, not document rows.
      expect(pane.document.getLineCount(), 3);
      expect(pane.projection.deletedCodeZones, hasLength(1));
      final DiffDeletedCodeZone zone = pane.projection.deletedCodeZones.single;
      // `afterLineNumber: a.modifiedRange.startLineNumber - 1`.
      expect(zone.afterModelLine, 1);
      // `heightInPx: result.heightInLines * modLineHeight`.
      expect(zone.heightInLines, 2);
      expect(zone.heightPx, 2 * pane.metrics.lineHeight);
      expect(zone.zone.lines, <String>['one', 'two']);
      expect(zone.zone.originalLineNumbers, <int>[2, 3]);
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final ViewZoneSpec spec = view.viewZoneController!.zones.single;
      expect(spec.afterModelLine, 1);
      expect(spec.heightInPx, 2 * pane.metrics.lineHeight);
      // Both deleted lines are rendered, numbered 2 and 3 in the zone margin.
      for (final int lineOffset in <int>[0, 1]) {
        expect(
          find.byKey(
            ValueKey<String>(
              'diff-deleted-code-line-diff-deleted-code-0-$lineOffset',
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(
                  ValueKey<String>(
                    'diff-deleted-code-number-diff-deleted-code-0-$lineOffset',
                  ),
                ),
              )
              .data,
          '${2 + lineOffset}',
        );
      }
    });

    testWidgets('renderIndicators: false keeps the zone without the − icons', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
            renderIndicators: false,
          ),
        ),
      );
      await tester.pump();
      final DiffEditorPane pane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      // Upstream gates the `delete-sign` icons on `renderIndicators`; the zone
      // (and its margin background/number) stays.
      expect(pane.renderIndicators, isFalse);
      expect(pane.projection.deletedCodeZones, hasLength(1));
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-sign-diff-deleted-code-0-0',
          ),
        ),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-number-diff-deleted-code-0-0',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('compact mode hides the original line numbers, not the zone', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
            compactMode: true,
          ),
        ),
      );
      await tester.pump();
      final DiffEditorPane pane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      expect(pane.projection.deletedCodeZones, hasLength(1));
      final DiffDeletedCodeZone zone = pane.projection.deletedCodeZones.single;
      expect(zone.zone.originalLineNumbers, <int>[2]);
      // `inlineViewHideOriginalLineNumbers` (implied by compact mode): the
      // zone keeps the numbers, the margin does not paint them.
      expect(zone.hideOriginalLineNumbers, isTrue);
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-number-diff-deleted-code-0-0',
          ),
        ),
        findsNothing,
      );
    });
  });

  group('copySelection.ts', () {
    late DiffModel model;
    late UnifiedDiffRender render;
    late InlineDeletedCodeZone zone;

    setUp(() {
      // Display rows: `a`, `one` (zone row 1), `X` (inserted), `two` (zone
      // row 3), `z` — the 1-based display lines of the zone are 2 and 4.
      model = _model('a\none\ntwo\nz', 'a\nX\nz');
      render = model.renderUnified(theme: _theme);
      zone = render.inlineDeletedCodeZones.single;
    });

    test('copies a single-line selection', () {
      expect(
        zone.copySelectedText(
          startDisplayLine: 2,
          startColumn: 2,
          endDisplayLine: 2,
          endColumn: 4,
        ),
        'ne',
      );
    });

    test('copies a selection spanning the zone lines', () {
      // `one` from column 2, then `two` up to the exclusive end column 2
      // (`getValueInRange` is end-exclusive) -> `ne\nt`.
      expect(
        zone.copySelectedText(
          startDisplayLine: 2,
          startColumn: 2,
          endDisplayLine: 4,
          endColumn: 2,
        ),
        'ne\nt',
      );
      expect(
        zone.copySelectedText(
          startDisplayLine: 2,
          startColumn: 1,
          endDisplayLine: 4,
          endColumn: 3,
        ),
        'one\ntw',
      );
    });

    test('normalises a reversed selection like adjustedEnd.isBefore(adjustedStart)', () {
      expect(
        zone.copySelectedText(
          startDisplayLine: 4,
          startColumn: 2,
          endDisplayLine: 2,
          endColumn: 2,
        ),
        'ne\nt',
      );
      // Same-line reversed selection.
      expect(
        zone.copySelectedText(
          startDisplayLine: 2,
          startColumn: 4,
          endDisplayLine: 2,
          endColumn: 2,
        ),
        'ne',
      );
    });

    test('clamps columns like getValueInRange', () {
      expect(
        zone.copySelectedText(
          startDisplayLine: 2,
          startColumn: 1,
          endDisplayLine: 2,
          endColumn: 99,
        ),
        'one',
      );
      expect(
        zone.copySelectedText(
          startDisplayLine: 2,
          startColumn: 0,
          endDisplayLine: 2,
          endColumn: 2,
        ),
        'o',
      );
    });

    test('rejects display lines that are not zone rows', () {
      // Display line 3 is the inserted `X`, not deleted code.
      expect(
        () => zone.copySelectedText(
          startDisplayLine: 3,
          startColumn: 1,
          endDisplayLine: 3,
          endColumn: 2,
        ),
        throwsArgumentError,
      );
      expect(
        () => zone.copySelectedText(
          startDisplayLine: 1,
          startColumn: 1,
          endDisplayLine: 2,
          endColumn: 2,
        ),
        throwsArgumentError,
      );
    });

    test('inlineDeletedCodeZoneAt resolves the zone from a display line', () {
      expect(render.inlineDeletedCodeZoneAt(2), same(zone));
      expect(render.inlineDeletedCodeZoneAt(4), same(zone));
      expect(render.inlineDeletedCodeZoneAt(1), isNull, reason: 'unchanged');
      expect(render.inlineDeletedCodeZoneAt(3), isNull, reason: 'inserted');
      expect(render.inlineDeletedCodeZoneAt(5), isNull, reason: 'unchanged');
      expect(
        _model(
          'a\nc',
          'a\nb\nc',
        ).renderUnified(theme: _theme).inlineDeletedCodeZoneAt(2),
        isNull,
        reason: 'a pure insertion has no zone',
      );
    });
  });

  group('inlineDiffDeletedCodeMargin copySelection model positions', () {
    test('getModelPositionAt is renderLinesResult.getModelPositionAt', () {
      final InlineDeletedCodeZone zone = _model(
        'a\none\ntwo\nz',
        'a\nX\nz',
      ).renderUnified(theme: _theme).inlineDeletedCodeZones.single;
      // `renderLines` renders the deleted original lines into the zone:
      // rendered line 0 -> original line `originalStartLine` (= 2), line 1 -> 3.
      expect(zone.getModelPositionAt(lineIndex: 0, column: 2), (
        lineNumber: 2,
        column: 2,
      ));
      expect(zone.getModelPositionAt(lineIndex: 1, column: 3), (
        lineNumber: 3,
        column: 3,
      ));
      // `getValueInRange` clamps a position to `[1, lineLength + 1]`.
      expect(zone.getModelPositionAt(lineIndex: 1, column: 0), (
        lineNumber: 3,
        column: 1,
      ));
      expect(zone.getModelPositionAt(lineIndex: 1, column: 99), (
        lineNumber: 3,
        column: 4,
      ));
      expect(
        () => zone.getModelPositionAt(lineIndex: 2, column: 1),
        throwsRangeError,
        reason: 'the zone only renders lines 0..1',
      );
    });

    test('copySelectionBetweenZoneLines copies the remapped range', () {
      final InlineDeletedCodeZone zone = _model(
        'a\none\ntwo\nz',
        'a\nX\nz',
      ).renderUnified(theme: _theme).inlineDeletedCodeZones.single;
      // Same expectation as the display-row `copySelectedText`: `one` columns
      // 2..4 (end-exclusive) -> `ne`.
      expect(
        zone.copySelectionBetweenZoneLines(
          startLineIndex: 0,
          startColumn: 2,
          endLineIndex: 0,
          endColumn: 4,
        ),
        'ne',
      );
      // Spanning both zone lines: `ne\nt`.
      expect(
        zone.copySelectionBetweenZoneLines(
          startLineIndex: 0,
          startColumn: 2,
          endLineIndex: 1,
          endColumn: 2,
        ),
        'ne\nt',
      );
      // `adjustedEnd.isBefore(adjustedStart)` swaps the endpoints.
      expect(
        zone.copySelectionBetweenZoneLines(
          startLineIndex: 1,
          startColumn: 2,
          endLineIndex: 0,
          endColumn: 2,
        ),
        'ne\nt',
      );
      expect(
        () => zone.copySelectionBetweenZoneLines(
          startLineIndex: 0,
          startColumn: 1,
          endLineIndex: 2,
          endColumn: 1,
        ),
        throwsRangeError,
      );
    });

    test('isDeletion follows _diff.modified.isEmpty', () {
      final InlineDeletedCodeZone deletion = _model(
        'a\nb\nc',
        'a\nc',
      ).renderUnified(theme: _theme).inlineDeletedCodeZones.single;
      expect(deletion.isDeletion, isTrue);
      expect(deletion.originalLineNumbers, <int>[2]);

      final InlineDeletedCodeZone replacement = _model(
        'a\nb\nc',
        'a\nB\nc',
      ).renderUnified(theme: _theme).inlineDeletedCodeZones.single;
      expect(replacement.isDeletion, isFalse);

      final InlineDeletedCodeZone multi = _model(
        'a\none\ntwo\nz',
        'a\nz',
      ).renderUnified(theme: _theme).inlineDeletedCodeZones.single;
      expect(multi.isDeletion, isTrue);
      expect(multi.lines, <String>['one', 'two']);
    });
  });

  group('DiffEditorPane(inline deleted-code margin actions)', () {
    Widget host(SemiDiffEditor editor) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 500, height: 300, child: editor),
        ),
      ),
    );

    Future<TestGesture> startHover(WidgetTester tester) async {
      final TestGesture gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(() => gesture.removePointer());
      return gesture;
    }

    Future<void> hoverMargin(
      WidgetTester tester,
      TestGesture gesture, {
      int line = 0,
    }) async {
      final Finder margin = find.byKey(
        const ValueKey<String>('diff-deleted-code-margin-diff-deleted-code-0'),
      );
      expect(margin, findsOneWidget, reason: 'the margin lane is painted');
      final Rect rect = tester.getRect(margin);
      final double lineHeight = tester
          .widget<DiffEditorPane>(find.byType(DiffEditorPane))
          .metrics
          .lineHeight;
      // `_updateLightBulbPosition` reads `y - top` inside the margin; the
      // lightbulb sits at `right: 0`, so hover over the glyph column.
      await gesture.moveTo(
        Offset(rect.right - 9, rect.top + line * lineHeight + lineHeight / 2),
      );
      await tester.pump();
    }

    Future<void> openActions(
      WidgetTester tester,
      TestGesture gesture, {
      int line = 0,
    }) async {
      await hoverMargin(tester, gesture, line: line);
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-lightbulb-diff-deleted-code-0',
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-actions-diff-deleted-code-0',
          ),
        ),
        findsOneWidget,
      );
    }

    const ValueKey<String> bulbKey = ValueKey<String>(
      'diff-deleted-code-lightbulb-diff-deleted-code-0',
    );
    const ValueKey<String> menuKey = ValueKey<String>(
      'diff-deleted-code-actions-diff-deleted-code-0',
    );

    testWidgets('hovering the margin shows the lightbulb, leaving hides it', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      // `this._diffActions.style.visibility = 'hidden'` until hover.
      expect(find.byKey(bulbKey), findsNothing);
      final TestGesture gesture = await startHover(tester);
      await hoverMargin(tester, gesture);
      expect(find.byKey(bulbKey), findsOneWidget);
      // Moving off the view zone hides the lightbulb again.
      await gesture.moveTo(tester.getCenter(find.byType(MonacoEditorView)));
      await tester.pump();
      expect(find.byKey(bulbKey), findsNothing);
    });

    testWidgets('the lightbulb snaps to the hovered zone line', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\none\ntwo\nz',
            modifiedText: 'a\nX\nz',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      final TestGesture gesture = await startHover(tester);
      await hoverMargin(tester, gesture, line: 0);
      final Rect first = tester.getRect(find.byKey(bulbKey));
      await hoverMargin(tester, gesture, line: 1);
      final Rect second = tester.getRect(find.byKey(bulbKey));
      final double lineHeight = tester
          .widget<DiffEditorPane>(find.byType(DiffEditorPane))
          .metrics
          .lineHeight;
      // `this._diffActions.style.top = lineNumberOffset * lineHeight`.
      expect(second.top - first.top, closeTo(lineHeight, 0.01));
      expect(second.right, first.right);
    });

    testWidgets(
      'a replacement offers Copy changed line(s) and the default read-only',
      (WidgetTester tester) async {
        final List<String> copied = <String>[];
        await tester.pumpWidget(
          host(
            SemiDiffEditor(
              originalText: 'a\none\ntwo\nz',
              modifiedText: 'a\nX\nz',
              renderSideBySide: false,
              onCopyText: copied.add,
            ),
          ),
        );
        await tester.pump();
        final TestGesture gesture = await startHover(tester);
        await openActions(tester, gesture, line: 1);
        // `_diff.original.length > 1` -> plural labels; the second action is
        // numbered with the lightbulb's rendered line (`original.startLineNumber
        // + currentLineNumberOffset` = 2 + 1 = 3).
        expect(find.text('Copy changed lines'), findsOneWidget);
        expect(find.text('Copy changed line (3)'), findsOneWidget);
        // `const readOnly = _modifiedEditor.getOption(EditorOption.readOnly);
        //  if (!readOnly)` — SemiDiffEditor defaults to `readOnly: true`.
        expect(find.text('Revert this change'), findsNothing);

        await tester.tap(
          find.byKey(
            const ValueKey<String>('diff-deleted-code-action-copy-content'),
          ),
        );
        await tester.pump();
        expect(copied, <String>['one\ntwo']);
        expect(find.byKey(menuKey), findsNothing);
      },
    );

    testWidgets('a deletion offers Copy deleted line (N) and copies it', (
      WidgetTester tester,
    ) async {
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        host(
          SemiDiffEditor(
            originalText: 'a\none\ntwo\nz',
            modifiedText: 'a\nz',
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      final TestGesture gesture = await startHover(tester);
      await openActions(tester, gesture, line: 0);
      // `isDeletion = _diff.modified.isEmpty` -> `Copy deleted ...`.
      expect(find.text('Copy deleted lines'), findsOneWidget);
      expect(find.text('Copy deleted line (2)'), findsOneWidget);

      await tester.tap(
        find.byKey(
          const ValueKey<String>('diff-deleted-code-action-copy-line'),
        ),
      );
      await tester.pump();
      expect(copied, <String>['one']);
      expect(find.byKey(menuKey), findsNothing);
    });

    testWidgets('a single changed line offers the singular label only', (
      WidgetTester tester,
    ) async {
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        host(
          SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      final TestGesture gesture = await startHover(tester);
      await openActions(tester, gesture);
      expect(find.text('Copy changed line'), findsOneWidget);
      expect(find.text('Copy changed lines'), findsNothing);
      expect(
        find.byKey(
          const ValueKey<String>('diff-deleted-code-action-copy-line'),
        ),
        findsNothing,
        reason: '_diff.original.length == 1',
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('diff-deleted-code-action-copy-content'),
        ),
      );
      await tester.pump();
      expect(copied, <String>['b']);
    });

    testWidgets(
      'Revert this change appears for a writable modified editor and reverts',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          host(
            const SemiDiffEditor(
              originalText: 'a\nb\nc',
              modifiedText: 'a\nB\nc',
              renderSideBySide: false,
              readOnly: false,
            ),
          ),
        );
        await tester.pump();
        final TestGesture gesture = await startHover(tester);
        await openActions(tester, gesture);
        expect(find.text('Revert this change'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('diff-deleted-code-action-revert')),
        );
        await tester.pump();
        await tester.pump();
        // `this._editor.revert(this._diff)` restores the original line.
        final MonacoEditorView view = tester.widget<MonacoEditorView>(
          find.byType(MonacoEditorView),
        );
        expect(view.document.getLineContent(2), 'b');
        // The change is gone, so the zone, its lightbulb and the menu are gone.
        expect(find.byKey(bulbKey), findsNothing);
        expect(find.byKey(menuKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('without onCopyText the action writes the platform clipboard', (
      WidgetTester tester,
    ) async {
      final List<MethodCall> platformCalls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          platformCalls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      final TestGesture gesture = await startHover(tester);
      await openActions(tester, gesture);
      await tester.tap(
        find.byKey(
          const ValueKey<String>('diff-deleted-code-action-copy-content'),
        ),
      );
      await tester.pump();
      final MethodCall clipboardCall = platformCalls.last;
      expect(clipboardCall.method, 'Clipboard.setData');
      expect((clipboardCall.arguments as Map<Object?, Object?>)['text'], 'b');
    });

    testWidgets('tapping outside closes the action menu without copying', (
      WidgetTester tester,
    ) async {
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        host(
          SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      final TestGesture gesture = await startHover(tester);
      await openActions(tester, gesture);
      await tester.tapAt(
        tester.getBottomRight(find.byType(DiffEditorPane)) -
            const Offset(120, 120),
      );
      await tester.pump();
      expect(find.byKey(menuKey), findsNothing);
      expect(copied, isEmpty);
    });
  });
}
