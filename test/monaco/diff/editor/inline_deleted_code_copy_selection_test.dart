// `copySelection.ts` over the inline deleted-code zone, 1:1 with VS Code
// `bfbf12b35b9` (1.148.0):
//
//   * `src/vs/editor/browser/widget/diffEditor/components/diffEditorViewZones/copySelection.ts`:
//     `enableCopySelection` listens for `copy` on the zone's `domNode`, turns the
//     DOM range into model positions with
//     `renderLinesResult.getModelPositionAt(startElement, domRange.startOffset)`
//     / `(endElement, domRange.endOffset)`, deltas both by
//     `diffEntry.original.startLineNumber - 1`, normalises a reversed range
//     (`adjustedEnd.isBefore(adjustedStart)`) and writes
//     `originalModel.getValueInRange(range)` to the clipboard. A collapsed
//     selection returns without copying;
//   * `src/vs/editor/contrib/clipboard/browser/clipboard.ts`:
//     `CopyAction` (`editor.action.clipboardCopyAction`, `CtrlCmd+C`).
//
// The port's zone content is a widget, so its drag maps the pointer to a zone
// column with `InlineDeletedCodeZone.columnAtOffset` (the same measured advance
// `renderLinesResult.getModelPositionAt` uses through the DOM offsets), and the
// `copy` handler remaps through `InlineDeletedCodeZone.copySelectionBetweenZoneLines`.
// Those model-level halves are covered here, and the widget tests at the end
// drive the real gesture: the zone content now receives the pointer (the view
// container hit-tests zone slots before rows and paints them over the rows, so
// the painted and the hit geometry are the same rectangle), and the pane claims
// `CtrlCmd+C` at its own focus while a zone selection exists — the port's
// stand-in for the browser dispatching `copy` to the document.

import 'package:flutter/gestures.dart'
    show HitTestEntry, HitTestResult, HitTestTarget, PointerDeviceKind;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodCall, SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';

/// `line-delete` rows: `one` and `two` are deleted, `X` is inserted, so the
/// zone renders original lines 2..3 (`a\none\ntwo\nz` vs `a\nX\nz`).
const String _original = 'a\none\ntwo\nz';
const String _modified = 'a\nX\nz';

Widget _host(SemiDiffEditor editor) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 300, child: editor),
    ),
  ),
);

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  InlineDeletedCodeZone zoneOf(DiffModel model) => model
      .renderUnified(theme: SemiDiffTheme.light)
      .inlineDeletedCodeZones
      .single;

  InlineDeletedCodeZone sampleZone() => zoneOf(
    DiffModel.compute(
      originalLines: _original.split('\n'),
      modifiedLines: _modified.split('\n'),
    ),
  );

  group('copySelection.ts column mapping (columnAtOffset)', () {
    test('maps a pointer offset to the nearest character boundary', () {
      final InlineDeletedCodeZone zone = sampleZone();
      // The zone renders `one` verbatim: column n is `dx` past the start of
      // `line.substring(0, n - 1)`.
      expect(zone.lines, <String>['one', 'two']);
      final TextStyle style = const TextStyle(fontSize: 14);
      final TextPainter painter = TextPainter(
        text: TextSpan(text: 'one', style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      double boundary(int column) => painter
          .getOffsetForCaret(TextPosition(offset: column - 1), Rect.zero)
          .dx;
      final double charWidth = boundary(2);
      expect(charWidth, greaterThan(0));
      painter.dispose();

      // Left of the line -> column 1 (`getModelPositionAt` clamps to 1).
      expect(
        zone.columnAtOffset(lineIndex: 0, dx: -10, style: style),
        1,
      );
      expect(
        zone.columnAtOffset(lineIndex: 0, dx: 0, style: style),
        1,
      );
      // Into the second glyph -> column 2, into the third -> column 3.
      expect(
        zone.columnAtOffset(lineIndex: 0, dx: charWidth + 1, style: style),
        2,
      );
      expect(
        zone.columnAtOffset(lineIndex: 0, dx: charWidth * 2 + 1, style: style),
        3,
      );
      // Past the line end -> column lineLength + 1 (`getModelPositionAt`
      // clamps the exclusive end column).
      expect(
        zone.columnAtOffset(lineIndex: 0, dx: charWidth * 10, style: style),
        4,
      );
      // Out-of-range line index behaves like `getModelPositionAt`.
      expect(
        () => zone.columnAtOffset(lineIndex: 2, dx: 0, style: style),
        throwsRangeError,
      );
    });

    test('a drag selection maps to the getValueInRange text', () {
      final InlineDeletedCodeZone zone = sampleZone();
      final TextStyle style = const TextStyle(fontSize: 14);
      final TextPainter painter = TextPainter(
        text: TextSpan(text: 'one', style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final double charWidth = painter
          .getOffsetForCaret(const TextPosition(offset: 1), Rect.zero)
          .dx;
      painter.dispose();
      // Drag from the start of `one` into its second glyph: columns 1..1, i.e.
      // a collapsed selection (`domRange.collapsed`), which copies nothing.
      final int startColumn = zone.columnAtOffset(
        lineIndex: 0,
        dx: 0,
        style: style,
      );
      final int endColumn = zone.columnAtOffset(
        lineIndex: 0,
        dx: 0.1,
        style: style,
      );
      expect(startColumn, endColumn);
      // Drag over the first two glyphs: `on`.
      expect(
        zone.copySelectionBetweenZoneLines(
          startLineIndex: 0,
          startColumn: startColumn,
          endLineIndex: 0,
          endColumn: zone.columnAtOffset(
            lineIndex: 0,
            dx: charWidth * 2 + 1,
            style: style,
          ),
        ),
        'on',
      );
    });
  });

  group('copySelection.ts (inline deleted-code zone)', () {

    testWidgets('a plain click does not copy and leaves the lightbulb path', (
      WidgetTester tester,
    ) async {
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      final DiffEditorPane pane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      // `domRange.collapsed` -> the copy handler returns without writing.
      expect(pane.projection.deletedCodeZones, hasLength(1));
      final Rect line = tester.getRect(
        find.byKey(
          const ValueKey<String>('diff-deleted-code-line-diff-deleted-code-0-0'),
        ),
      );
      await tester.tapAt(line.center);
      await tester.pump();
      expect(copied, isEmpty);
      // The margin lightbulb still opens its action menu.
      final TestGesture hover = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await hover.addPointer(location: Offset.zero);
      addTearDown(hover.removePointer);
      final Rect margin = tester.getRect(
        find.byKey(
          const ValueKey<String>(
            'diff-deleted-code-margin-diff-deleted-code-0',
          ),
        ),
      );
      await hover.moveTo(
        Offset(margin.right - 9, margin.top + line.height / 2),
      );
      await tester.pump();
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
      expect(find.text('Copy changed lines'), findsOneWidget);
    });

    testWidgets(
      'a drag then Ctrl/Cmd+C copies the remapped selection',
      (WidgetTester tester) async {
        final List<String> copied = <String>[];
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _original,
              modifiedText: _modified,
              renderSideBySide: false,
              onCopyText: copied.add,
            ),
          ),
        );
        await tester.pump();
        final Rect line = tester.getRect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-line-diff-deleted-code-0-0',
            ),
          ),
        );
        final TestGesture gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: line.centerLeft);
        await tester.pump();
        await gesture.down(line.centerLeft);
        await tester.pump();
        await gesture.moveTo(line.centerRight - const Offset(4, 0));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        await gesture.removePointer();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        // `one` minus the last glyph -> `on` (`getValueInRange` is end
        // exclusive).
        expect(copied, hasLength(1));
        expect(copied.single, startsWith('on'));
      },
    );

    testWidgets(
      'without onCopyText the copy writes the platform clipboard',
      (WidgetTester tester) async {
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
          _host(
            const SemiDiffEditor(
              originalText: _original,
              modifiedText: _modified,
              renderSideBySide: false,
            ),
          ),
        );
        await tester.pump();
        final Rect line = tester.getRect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-line-diff-deleted-code-0-0',
            ),
          ),
        );
        final TestGesture gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: line.centerLeft);
        await tester.pump();
        await gesture.down(line.centerLeft);
        await tester.pump();
        await gesture.moveTo(line.centerRight - const Offset(4, 0));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        await gesture.removePointer();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        final MethodCall clipboardCall = platformCalls.last;
        expect(clipboardCall.method, 'Clipboard.setData');
        // `one` minus its last glyph, i.e. the remapped range, not the row.
        expect(
          (clipboardCall.arguments as Map<Object?, Object?>)['text'],
          startsWith('on'),
        );
      },
    );

    testWidgets(
      'a read-only editor still copies the zone selection',
      (WidgetTester tester) async {
        // `SemiDiffEditor` defaults to `readOnly: true`; `copySelection.ts` has
        // no readOnly check, so copying must not depend on editability.
        final List<String> copied = <String>[];
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _original,
              modifiedText: _modified,
              renderSideBySide: false,
              readOnly: true,
              onCopyText: copied.add,
            ),
          ),
        );
        await tester.pump();
        final Rect line = tester.getRect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-line-diff-deleted-code-0-0',
            ),
          ),
        );
        final TestGesture gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: line.centerLeft);
        await tester.pump();
        await gesture.down(line.centerLeft);
        await tester.pump();
        await gesture.moveTo(line.centerRight - const Offset(4, 0));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        await gesture.removePointer();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(copied, hasLength(1));
      },
    );
  });

  testWidgets('the pointer over the deleted lines reaches the zone content', (
    WidgetTester tester,
  ) async {
    // The zone node is painted *over* the rows and is the only hit target in its
    // band (upstream its DOM node sits above `linesContent`), so a press on the
    // deleted code must land in the zone's own `Listener` — not on an
    // `EditorLine`, whose recognisers would turn the press into a caret move.
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(
          originalText: _original,
          modifiedText: _modified,
          renderSideBySide: false,
        ),
      ),
    );
    await tester.pump();
    final Rect line = tester.getRect(
      find.byKey(
        const ValueKey<String>('diff-deleted-code-line-diff-deleted-code-0-0'),
      ),
    );
    final RenderBox zoneListener = tester.renderObject<RenderBox>(
      find.byKey(
        const ValueKey<String>('diff-deleted-code-listen-diff-deleted-code-0'),
      ),
    );
    final HitTestResult result = tester.hitTestOnBinding(line.center);
    final List<HitTestTarget> targets = <HitTestTarget>[
      for (final HitTestEntry<HitTestTarget> entry in result.path) entry.target,
    ];
    expect(
      targets,
      contains(zoneListener),
      reason: 'the zone content must be on the hit path under the press',
    );
    for (final HitTestTarget target in targets) {
      expect(
        target,
        isNot(isA<RenderEditorLine>()),
        reason: 'no editor row may take the pointer inside a deleted-code zone',
      );
    }
  });

  testWidgets('the drag selection is highlighted on the zone lines', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(
          originalText: _original,
          modifiedText: _modified,
          renderSideBySide: false,
        ),
      ),
    );
    await tester.pump();
    expect(
      _backgroundsOf(tester, 'diff-deleted-code-line-diff-deleted-code-0-0')
          .map((Color? colour) => colour?.toARGB32()),
      isNot(contains(_zoneSelectionTint.toARGB32())),
      reason: 'no selection yet',
    );

    final Rect line = tester.getRect(
      find.byKey(
        const ValueKey<String>('diff-deleted-code-line-diff-deleted-code-0-0'),
      ),
    );
    final TestGesture gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: line.centerLeft);
    await tester.pump();
    await gesture.down(line.centerLeft);
    await tester.pump();
    await gesture.moveTo(line.centerRight - const Offset(4, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await gesture.removePointer();

    // The selection covers `on` of `one` (columns 1..3), like the copied text.
    final List<Color?> backgrounds = _backgroundsOf(
      tester,
      'diff-deleted-code-line-diff-deleted-code-0-0',
    );
    expect(
      backgrounds.map((Color? colour) => colour?.toARGB32()),
      contains(_zoneSelectionTint.toARGB32()),
      reason: 'the dragged range paints the native-selection tint',
    );
    // The tint covers the dragged line and nothing on the other deleted line
    // (`two`): the drag's extent is the end of `one`, which is the whole line —
    // the copied text then trims to `on` through `getValueInRange`'s own
    // end-column clamp (see the copy tests above).
    expect(_selectedTextOf(tester, '0-0'), 'one');
    expect(_selectedTextOf(tester, '0-1'), isEmpty);

  });
}

/// The tint the zone paints over a dragged selection (its equivalent of the
/// browser's native `::selection` over `line-delete-selectable` text).
///
/// 1:1: `::selection` is `editor.selectionBackground`, and the inactive variant
/// is `editor.inactiveSelectionBackground` (`editorColors.ts`). A drag inside the
/// zone does not focus the modified editor, so the selection is the *inactive*
/// one: `vs`'s `#E5EBF1`, the colour `SemiDiffTheme.light` carries.
const Color _zoneSelectionTint = Color(0xFFE5EBF1);

/// The background colours of the spans of zone line [zoneLineKey].
List<Color?> _backgroundsOf(WidgetTester tester, String zoneLineKey) {
  final List<Color?> result = <Color?>[];
  void visit(InlineSpan span) {
    if (span is TextSpan) {
      final Paint? background = span.style?.background;
      result.add(
        background is Paint ? background.color : span.style?.backgroundColor,
      );
      for (final InlineSpan child in span.children ?? const <InlineSpan>[]) {
        visit(child);
      }
    }
  }

  // The deleted-code lines are ordinary `Text.rich` widgets whose keys the pane
  // builds (`diff-deleted-code-line-<zoneId>-<line>`); the shaped span tree lives
  // in the `RichText` that `Text` builds beneath it.
  final Text row = tester.widget<Text>(
    find.byWidgetPredicate(
      (Widget widget) => widget is Text && '$widget.key'.contains(zoneLineKey),
    ),
  );
  visit(row.textSpan!);
  return result;
}

/// The text covered by the zone-selection tint on zone line `zoneSuffix`.
String _selectedTextOf(WidgetTester tester, String zoneSuffix) {
  final InlineSpan root = _spanOf(tester, zoneSuffix);
  final StringBuffer selected = StringBuffer();
  // Leaf spans only: the selection range is split into pieces, so each tinted
  // piece is one leaf and the root's own style says nothing about the range.
  void collect(InlineSpan span) {
    if (span is! TextSpan) return;
    final List<InlineSpan> children = span.children ?? const <InlineSpan>[];
    for (final InlineSpan child in children) {
      collect(child);
    }
    if (children.isNotEmpty) return;
    final Paint? background = span.style?.background;
    final Color? colour = background is Paint
        ? background.color
        : span.style?.backgroundColor;
    if (colour?.toARGB32() == _zoneSelectionTint.toARGB32()) {
      selected.write(span.text ?? '');
    }
  }

  collect(root);
  return selected.toString();
}

/// The span tree of zone line `zoneSuffix`.
///
/// The pane builds the tree itself (`Text.rich`), so it is the `Text` widget's
/// own `textSpan`; the `RichText` beneath it only wraps that tree in the
/// default style.
InlineSpan _spanOf(WidgetTester tester, String zoneSuffix) => tester
    .widget<Text>(
      find.byWidgetPredicate(
        (Widget widget) =>
            widget is Text &&
            '$widget.key'.contains(
              'diff-deleted-code-line-diff-deleted-code-$zoneSuffix',
            ),
      ),
    )
    .textSpan!;
