// `mouseWheelZoom` in the diff panes (MON-F-59, wave190): before this suite
// neither pane claimed a wheel for zoom, so a Ctrl+wheel over a diff pane
// always scrolled — the residual "diff pane has no `onZoomChange`, hence no
// wheel zoom" (wave187 §6.5 / wave188 §3).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `diffEditorWidget.ts:114-118` builds `div.monaco-diff-editor` with two
//     absolute `.editor.original` / `.editor.modified` containers (`:184-191`
//     sets their `left`/`width`, so they never overlap) and `:288-293` ->
//     `:499-501` create a full `CodeEditorWidget` per container through
//     `DiffEditorEditors` (`diffEditorEditors.ts:64-65,96-100`). Every
//     inner editor is complete, so its `viewDomNode` (`view.ts:187-194`)
//     carries the one zoom listener (`mouseHandler.ts:135,188`, capture,
//     gated at `:152` on `EditorOption.mouseWheelZoom`) *and* the
//     scrollable element's wheel listener (`editorScrollbar.ts:45` +
//     `:58-63`);
//   * the zoom target is the global `EditorZoom` (`mouseHandler.ts:161-163,
//     182`; clamp `-5..20` at `editorZoom.ts:26`) and every editor's
//     configuration recomputes on it (`editorConfiguration.ts:94`), so
//     zooming in one pane zooms **both** panes;
//   * the gesture locals are one closure per `MouseHandler`
//     (`mouseHandler.ts:140-147`, 50 ms window `:171-176`, accumulate at
//     `:179` and apply `delta / 5` at `:182`), i.e. one accumulator per
//     inner editor: a gesture that crosses panes does **not** accumulate;
//   * the root-level strips are outside every `viewDomNode` and carry their
//     own scroll-only wheel listeners: the 35 px revert gutter
//     (`gutterFeature.ts:64,166-170`, gated on the modified editor's
//     `handleMouseWheel`) and the 30 px diff overview
//     (`overviewRulerFeature.ts:57-59,64-66`) — a wheel there scrolls the
//     modified editor and never zooms.
//
// The port's panes mirror that structure: the inner `MonacoEditorView` is the
// viewDomNode's content half, while the line-number gutter, glyph margin,
// bands and scrollbars are siblings under the pane's own `Listener`
// (`diff_editor_pane.dart` / `diff_pane.dart`), so the pane handler must run
// the same zoom half before its scroll gates — through one
// `EditorWheelZoomGesture` per pane (upstream keeps one accumulator per
// inner editor), with the revert gutter excluded.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';

const double _baseFontSize = 12;

Widget _host(Widget child, {double width = 1000, double height = 400}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

/// The modified text with its first two lines changed, so the split layout
/// has one hunk at modified lines 1-2: the revert-gutter toolbar's
/// `diff-gutter-revert-1` key renders for the cursor there (a single-row
/// hunk is shorter than `diffGutterToolbarHeight` (20) and would be
/// skipped by `_toolbarTop`).
String _modifiedWithHunk(int count) => List<String>.generate(
  count,
  (int i) => i < 2 ? 'CHANGED $i' : 'line $i',
).join('\n');

Future<void> _pumpDiff(
  WidgetTester tester, {
  required EditorScrollState scroll,
  String? modifiedText,
  bool mouseWheelZoom = false,
  bool handleMouseWheel = true,
  bool readOnly = true,
}) async {
  await tester.pumpWidget(
    _host(
      SemiDiffEditor(
        scrollState: scroll,
        originalText: _lines(200),
        modifiedText: modifiedText ?? _lines(200),
        fontSize: _baseFontSize,
        mouseWheelZoom: mouseWheelZoom,
        handleMouseWheel: handleMouseWheel,
        readOnly: readOnly,
        useInlineViewWhenSpaceIsLimited: false,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The effective font size of one inner editor: index 0 is the original
/// pane, index 1 the modified one (tree order of the split `Row`).
double _fontSize(WidgetTester tester, {required bool modified}) => tester
    .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
    .elementAt(modified ? 1 : 0)
    .metrics
    .fontSize;

Offset _contentPoint(WidgetTester tester, {required bool modified}) =>
    tester.getRect(find.byType(MonacoEditorView).at(modified ? 1 : 0)).center;

/// The modified pane's line-number gutter (`diff-gutter-modified`).
Offset _gutterPoint(WidgetTester tester) => tester
    .getRect(find.byKey(const ValueKey<String>('diff-gutter-modified')))
    .center;

/// The 35 px split revert gutter: the modified pane's first Row child
/// (`diffEditorWidget.ts:165-167` puts `gutterLeft = sashLeft - gutterWidth`
/// immediately left of the modified editor).
Offset _revertGutterPoint(WidgetTester tester) {
  final Rect pane = tester.getRect(find.byType(DiffEditorPane).last);
  return Offset(pane.left + 17, pane.center.dy);
}

Future<void> _wheelAt(
  WidgetTester tester,
  Offset position, {
  Offset delta = const Offset(0, 60),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

Future<void> _ctrlWheelAt(
  WidgetTester tester,
  Offset position, {
  Offset delta = const Offset(0, -120),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  setUp(clearFontMeasurementCache);

  group('mouseWheelZoom in the diff panes', () {
    testWidgets('a Ctrl+wheel over the modified content zooms both panes', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpDiff(tester, scroll: scroll, mouseWheelZoom: true);
      expect(_fontSize(tester, modified: true), _baseFontSize);

      // Start mid-scroll so "did not scroll" is observable in both
      // directions.
      scroll.setScrollPosition(top: 120);
      await tester.pump();

      await _ctrlWheelAt(tester, _contentPoint(tester, modified: true));

      expect(
        _fontSize(tester, modified: true),
        greaterThan(_baseFontSize),
        reason:
            'the inner editor carries the zoom listener '
            '(`mouseHandler.ts:149-188`, gated at `:152`), so a Ctrl+wheel '
            'over the pane content zooms',
      );
      expect(
        _fontSize(tester, modified: false),
        greaterThan(_baseFontSize),
        reason:
            'the zoom target is the global `EditorZoom` that both inner '
            'editors follow (`editorConfiguration.ts:94`)',
      );
      expect(
        scroll.scrollTop,
        120,
        reason:
            'the zoom claim must not scroll as well (upstream '
            '`preventDefault`/`stopPropagation`, `mouseHandler.ts:164-165,'
            '183-184`)',
      );
    });

    testWidgets('a Ctrl+wheel over the line-number gutter zooms too', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpDiff(tester, scroll: scroll, mouseWheelZoom: true);
      scroll.setScrollPosition(top: 120);
      await tester.pump();

      // The gutter is a sibling of the inner `MonacoEditorView` in the
      // pane's Row, so only the pane-level listener sees this wheel — the
      // port's counterpart of upstream's gutter living *inside* the
      // viewDomNode (`view.ts:187-194`).
      await _ctrlWheelAt(tester, _gutterPoint(tester));

      expect(
        _fontSize(tester, modified: true),
        greaterThan(_baseFontSize),
        reason:
            'the pane handler runs the zoom half before its scroll gates '
            '(`mouseHandler.ts:188` capture listener precedes '
            '`editorScrollbar.ts:45`)',
      );
      expect(
        scroll.scrollTop,
        120,
        reason: 'the zoom claim consumes the wheel, so nothing scrolls',
      );
    });

    testWidgets('the 35 px revert gutter scrolls but never zooms '
        '(gutterFeature.ts:166-170)', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpDiff(
        tester,
        scroll: scroll,
        modifiedText: _modifiedWithHunk(200),
        mouseWheelZoom: true,
        readOnly: false,
      );
      // The strip exists: the hunk toolbar at modified line 1 renders.
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-revert-1')),
        findsOneWidget,
      );
      final Offset strip = _revertGutterPoint(tester);
      scroll.setScrollPosition(top: 120);
      await tester.pump();

      await _ctrlWheelAt(tester, strip, delta: const Offset(0, 60));

      expect(
        scroll.scrollTop,
        180,
        reason:
            'upstream delegates the strip wheel to the modified editor\'s '
            'scroll (`gutterFeature.ts:166-170`), gated on '
            '`handleMouseWheel`',
      );
      expect(
        _fontSize(tester, modified: true),
        _baseFontSize,
        reason:
            'the strip is outside both viewDomNodes, so no zoom listener '
            'reaches it',
      );
    });

    testWidgets(
      'the revert gutter never zooms when handleMouseWheel is off either',
      (WidgetTester tester) async {
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await _pumpDiff(
          tester,
          scroll: scroll,
          modifiedText: _modifiedWithHunk(200),
          mouseWheelZoom: true,
          handleMouseWheel: false,
          readOnly: false,
        );
        expect(
          find.byKey(const ValueKey<String>('diff-gutter-revert-1')),
          findsOneWidget,
        );
        scroll.setScrollPosition(top: 120);
        await tester.pump();

        await _ctrlWheelAt(tester, _revertGutterPoint(tester));

        expect(scroll.scrollTop, 120, reason: 'handleMouseWheel gates scroll');
        expect(
          _fontSize(tester, modified: true),
          _baseFontSize,
          reason:
              'upstream never zooms from the strip: its listener only '
              'delegates scroll and only when `handleMouseWheel` is on '
              '(`gutterFeature.ts:167`)',
        );
      },
    );

    testWidgets('with the option off (default) the pane wheel still scrolls', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpDiff(tester, scroll: scroll);
      final Offset content = _contentPoint(tester, modified: true);

      // One notch over the content scrolls 60 px (wave156/157 pin).
      await _wheelAt(tester, content);
      expect(scroll.scrollTop, closeTo(60, 0.01));

      // A Ctrl+wheel scrolls like any other wheel: `mouseHandler.ts:152`
      // returns before the claim when the option is off (default false,
      // `editorOptions.ts:6614-6615`).
      await _ctrlWheelAt(tester, content, delta: const Offset(0, 120));
      expect(scroll.scrollTop, closeTo(180, 0.01));
      expect(_fontSize(tester, modified: true), _baseFontSize);
      expect(_fontSize(tester, modified: false), _baseFontSize);
    });

    testWidgets('the zoom half is not gated by handleMouseWheel', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpDiff(
        tester,
        scroll: scroll,
        mouseWheelZoom: true,
        handleMouseWheel: false,
      );

      await _ctrlWheelAt(tester, _contentPoint(tester, modified: true));

      expect(
        _fontSize(tester, modified: true),
        greaterThan(_baseFontSize),
        reason:
            'the capture zoom listener runs before the scrollable element\'s '
            'and `handleMouseWheel` only gates the scroll half '
            '(`mouseHandler.ts:188` vs `editorScrollbar.ts:45,60`)',
      );
      expect(scroll.scrollTop, 0, reason: 'the scroll half stays gated');
    });

    testWidgets('one gesture does not accumulate across panes '
        '(per-editor MouseHandler)', (WidgetTester tester) async {
      // Upstream keeps the gesture locals per `MouseHandler`
      // (`mouseHandler.ts:140-147`): each inner editor has its own
      // accumulator, so 3 x 10 px in the original pane plus 3 x 10 px in
      // the modified pane is 30 + 30, below the port's 40 px step
      // threshold (`EditorWheelZoomGesture.apply`); a shared accumulator
      // would reach 60 and take one step.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpDiff(tester, scroll: scroll, mouseWheelZoom: true);

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      pointer.hover(_contentPoint(tester, modified: false));
      for (int i = 0; i < 3; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -10)));
      }
      await tester.pump();
      expect(
        _fontSize(tester, modified: true),
        _baseFontSize,
        reason: '3 x 10 px is below the 40 px step threshold',
      );

      pointer.hover(_contentPoint(tester, modified: true));
      for (int i = 0; i < 3; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -10)));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(
        _fontSize(tester, modified: true),
        _baseFontSize,
        reason:
            'the second pane starts a fresh accumulator (30 px), it does '
            'not continue the first pane\'s 30 px',
      );
    });
  });
}
