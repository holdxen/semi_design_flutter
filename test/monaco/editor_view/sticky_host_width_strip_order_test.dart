// The sticky host's width and its stacking order against the minimap strip
// (MON-F-55, wave187).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollWidget.ts:193`
//     — `this._rootDomNode.style.width = `${layoutInfo.width -
//     layoutInfo.verticalScrollbarWidth}px``: the widget is as wide as the
//     editor minus the vertical bar, whatever the minimap does. It is
//     left-anchored — `.sticky-widget { right: initial !important }`
//     (`stickyScroll.css:11`) overrides the `right: 50%` the TOP_CENTER
//     overlay placement writes (`overlayWidgets.ts:198-199`), leaving the
//     static position at the overlay container's left edge — so the host is
//     `[0, editorWidth - vss]` on **both** minimap sides;
//   * `src/vs/editor/browser/view.ts:289-290` — the overflow guard appends
//     the overlay widgets first and the minimap node after them, so the strip
//     paints AND hits **above** the sticky widget (an overlay widget itself,
//     `stickyScrollController.ts:465` `addOverlayWidget`) wherever they
//     overlap. With the host at `editorWidth - vss` the strip band
//     (`minimapLeft = outerWidth - minimapWidth - verticalScrollbarWidth`,
//     `editorOptions.ts:2999`) is exactly the host's last `minimapWidth` px;
//   * the sticky context menu is a workbench layer above every editor overlay
//     upstream (`stickyScrollController.ts:411-419` hands the raw event to
//     `IContextMenuService`), so the port must keep it a later `Stack` child
//     than the strip.
//
// The port's host was `outerWidth - mmw` wide — 467 instead of 486 in the
// 500/33/14 harness — and a LATER `Stack` child than the strip, so its last
// pixels painted and hit above the strip where upstream's are covered by it.
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show HitTestEntry, HitTestResult, PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';

import 'upstream_feature_support.dart' show rightClickAt;

/// `scrollbar.verticalScrollbarSize`, the harness's `14` in 500/33/14.
const double _vss = 14;

const ValueKey<String> _stickyRootKey = ValueKey<String>(
  'monaco-sticky-scroll',
);
const ValueKey<String> _stickyMenuKey = ValueKey<String>(
  'monaco-sticky-context-menu',
);
const ValueKey<String> _findSearchKey = ValueKey<String>(
  'monaco-find-search',
);

/// The `EditorMinimap` subtree — the strip's hit box.
Finder get _strip => find.byType(EditorMinimap);

Finder _stickyRow(int line) => find.byKey(ValueKey<String>(
  'monaco-sticky-line-$line',
));

Finder _stickyRowBackground(int line) => find.byKey(ValueKey<String>(
  'monaco-sticky-line-bg-$line',
));

/// The nested scopes the sticky widget projects (the fixture every sticky
/// suite uses: without indentation there is nothing to stick).
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );

/// Pumps the editor with sticky scroll on and the nested scope scrolled under
/// the viewport top, so sticky rows are rendered.
Future<({MonacoEditorController controller, EditorScrollState scroll})> _pump(
  WidgetTester tester, {
  String? minimapSide,
  bool minimap = true,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: _nestedText,
    options: MonacoEditorOptions(
      fontSize: 14,
      lineHeight: 20,
      stickyScroll: true,
      minimap: minimap,
      scrollBeyondLastLine: true,
      extraOptions: minimap && minimapSide != null
          ? <String, Object?>{'minimap': <String, Object?>{'side': minimapSide}}
          : const <String, Object?>{},
    ),
  );
  addTearDown(controller.dispose);
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
  );
  await tester.pump();
  scroll.setScrollPosition(top: 100);
  await tester.pump();
  expect(find.byKey(_stickyRootKey), findsOneWidget);
  return (controller: controller, scroll: scroll);
}

/// Whether [renderObject] is on the hit-test path of a press at [point].
bool _hit(WidgetTester tester, Offset point, RenderObject renderObject) {
  final HitTestResult result = tester.hitTestOnBinding(point);
  for (final HitTestEntry entry in result.path) {
    if (identical(entry.target, renderObject)) return true;
  }
  return false;
}

/// The index of [stack]'s direct child whose subtree contains [inside].
int _childIndex(Stack stack, Finder inside) {
  for (int i = 0; i < stack.children.length; i++) {
    if (find
        .descendant(of: find.byWidget(stack.children[i]), matching: inside)
        .evaluate()
        .isNotEmpty) {
      return i;
    }
  }
  return -1;
}

/// The viewpart `Stack` that lists the strip among its direct children — its
/// child order is the paint and hit order of everything it holds.
Stack _viewpartStack(WidgetTester tester) {
  final Iterable<Element> stacks = find
      .ancestor(of: find.byKey(_stickyRootKey), matching: find.byType(Stack))
      .evaluate();
  for (final Element element in stacks) {
    final Stack stack = element.widget as Stack;
    if (_childIndex(stack, _strip) >= 0) return stack;
  }
  return fail('no ancestor Stack holds the strip as a direct child');
}

/// The x where the strip and the sticky host overlap (midpoint), valid both
/// before and after the host widens to `editorWidth - vss`.
double _overlapX(WidgetTester tester) {
  final Rect strip = tester.getRect(_strip);
  final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));
  expect(
    sticky.right,
    greaterThan(strip.left),
    reason: 'the host must run under the strip for the stacking to matter',
  );
  return (math.max(strip.left, sticky.left) +
          math.min(strip.right, sticky.right)) /
      2;
}

/// Hovers the mouse pointer at [position] and pumps a frame.
Future<TestGesture> _hoverAt(WidgetTester tester, Offset position) async {
  final TestGesture mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
  );
  addTearDown(mouse.removePointer);
  await mouse.addPointer();
  await mouse.moveTo(position);
  await tester.pump();
  return mouse;
}

/// Sends one wheel notch at [position] and returns the new scroll offset.
Future<double> _wheelAt(
  WidgetTester tester,
  EditorScrollState scroll,
  Offset position,
) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(const Offset(0, 60)));
  await tester.pump();
  return scroll.scrollTop;
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });

  group('sticky host width — stickyScrollWidget.ts:193', () {
    testWidgets(
      'minimap side: right — the host is editorWidth - verticalScrollbarWidth '
      'wide and runs under the strip',
      (WidgetTester tester) async {
        await _pump(tester, minimapSide: 'right');
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));
        final Rect strip = tester.getRect(_strip);

        // The harness geometry: strip [453, 486], bar [486, 500].
        expect(strip.left, closeTo(453, 0.01));
        expect(strip.right, closeTo(486, 0.01));

        expect(sticky.left, closeTo(editor.left, 0.01),
            reason: 'left-anchored: `right: initial !important` '
                '(`stickyScroll.css:11`) beats the TOP_CENTER `right: 50%`');
        expect(sticky.right, closeTo(editor.right - _vss, 0.01),
            reason: 'stickyScrollWidget.ts:193 subtracts the vertical '
                'scrollbar, never the minimap');
        expect(sticky.width, closeTo(editor.width - _vss, 0.01));
        // The overlap is the whole point: upstream lets the strip cover it.
        expect(sticky.right, greaterThan(strip.left));
      },
    );

    testWidgets(
      'minimap side: left — the host still starts at the editor edge and the '
      'rows stay on the gutter',
      (WidgetTester tester) async {
        await _pump(tester, minimapSide: 'left');
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));
        final Rect strip = tester.getRect(_strip);
        expect(strip.left, closeTo(editor.left, 0.01));

        expect(sticky.left, closeTo(editor.left, 0.01),
            reason: 'the width equation does not depend on `minimap.side`');
        expect(sticky.right, closeTo(editor.right - _vss, 0.01));
        expect(sticky.width, closeTo(editor.width - _vss, 0.01));

        // The rows keep lining up with the real gutter, which `side: left`
        // shifts right by the strip (`editorOptions.ts:3103-3109`).
        final Rect row = tester.getRect(_stickyRow(1));
        expect(row.left, closeTo(strip.right, 0.01));
        final Rect gutter = tester.getRect(find.byType(EditorLineNumberGutter));
        expect(row.left, closeTo(gutter.left, 0.01));
      },
    );

    testWidgets(
      'minimap off — the host still stops at the vertical bar',
      (WidgetTester tester) async {
        await _pump(tester, minimap: false);
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));
        expect(find.byType(EditorMinimap), findsNothing);

        expect(sticky.left, closeTo(editor.left, 0.01));
        expect(sticky.right, closeTo(editor.right - _vss, 0.01),
            reason: 'the bar is drawn at the editor edge either way '
                '(`verticalScrollbar.ts:76-81`)');
        expect(sticky.width, closeTo(editor.width - _vss, 0.01));
      },
    );
  });

  group('the strip stacks above the sticky host — view.ts:289-290', () {
    testWidgets('the strip is a later viewpart Stack child', (
      WidgetTester tester,
    ) async {
      await _pump(tester, minimapSide: 'right');
      final Stack stack = _viewpartStack(tester);
      final int stickyIndex = _childIndex(stack, find.byKey(_stickyRootKey));
      final int stripIndex = _childIndex(stack, _strip);
      expect(stickyIndex, greaterThanOrEqualTo(0),
          reason: 'the sticky host must be a direct child of the viewpart '
              'Stack for this ordering to decide anything');
      expect(stripIndex, greaterThan(stickyIndex),
          reason: 'view.ts:289 appends the overlay widgets, `:290` the '
              'minimap node after them, so the strip paints and hits above '
              'the sticky widget');
    });

    testWidgets('a press in the overlap hits the strip, not the host', (
      WidgetTester tester,
    ) async {
      await _pump(tester, minimapSide: 'right');
      final double overlapX = _overlapX(tester);
      final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));
      final Offset point = Offset(overlapX, sticky.top + 10);
      final RenderObject stripBox = tester.renderObject(_strip);
      final RenderObject stickyBox = tester.renderObject(
        find.byKey(_stickyRootKey),
      );

      expect(_hit(tester, point, stripBox), isTrue,
          reason: 'the strip owns its band, including the part the widened '
              'host now runs under');
      expect(_hit(tester, point, stickyBox), isFalse,
          reason: 'a Stack stops at the first child that is hit');
    });

    testWidgets('the hover background covers the row only outside the overlap', (
      WidgetTester tester,
    ) async {
      await _pump(tester, minimapSide: 'right');
      final Rect row = tester.getRect(_stickyRow(2));
      final double overlapX = _overlapX(tester);
      // Left of the strip: a content-box hover still paints
      // (`.sticky-line-content:hover`, `stickyScroll.css:70-73`).
      final TestGesture mouse = await _hoverAt(
        tester,
        Offset(row.left + 200, row.center.dy),
      );
      expect(
        tester.widget<Container>(_stickyRowBackground(2)).color,
        isNotNull,
        reason: 'rows left of the strip stay interactive',
      );

      // Inside the overlap the strip wins the hit test, so the row never sees
      // the pointer — upstream's minimap node covers the widget there.
      await mouse.moveTo(Offset(overlapX, row.center.dy));
      await tester.pump();
      expect(
        tester.widget<Container>(_stickyRowBackground(2)).color,
        isNull,
        reason: 'view.ts:290 puts the minimap above the overlay widgets',
      );
      await mouse.removePointer();
    });

    testWidgets('a click in the overlap does not activate the row', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, EditorScrollState scroll})
      h = await _pump(tester, minimapSide: 'right');
      final Rect row = tester.getRect(_stickyRow(2));
      final double overlapX = _overlapX(tester);
      expect(
        h.controller.primarySelection.getPosition().lineNumber,
        1,
        reason: 'the harness starts with the caret on line 1',
      );

      await tester.tapAt(Offset(overlapX, row.center.dy));
      await tester.pump();
      expect(
        h.controller.primarySelection.getPosition().lineNumber,
        1,
        reason: 'the strip takes the press, so the sticky row does not jump',
      );

      // The same press one strip-width to the left still jumps. The strip tap
      // above may have moved the viewport (a minimap press jumps), so the
      // scroll and the row are restored first.
      h.scroll.setScrollPosition(top: 100);
      await tester.pump();
      final Rect row2 = tester.getRect(_stickyRow(2));
      await tester.tapAt(Offset(row2.left + 200, row2.center.dy));
      await tester.pump();
      expect(
        h.controller.primarySelection.getPosition().lineNumber,
        2,
        reason: 'sticky row clicks keep working outside the overlap',
      );
    });

    testWidgets('a wheel in the overlap still scrolls the editor', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, EditorScrollState scroll})
      h = await _pump(tester, minimapSide: 'right');
      final double overlapX = _overlapX(tester);
      final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));
      final double before = h.scroll.scrollTop;

      final double after = await _wheelAt(
        tester,
        h.scroll,
        Offset(overlapX, sticky.top + 10),
      );
      expect(
        after,
        greaterThan(before),
        reason: 'wave187 regression: the strip owns the overlap now, and its '
            'wheel handler (wave186) must still reach the scroll state',
      );
    });

    testWidgets('the sticky menu stays clear of the strip and above it', (
      WidgetTester tester,
    ) async {
      await _pump(tester, minimapSide: 'right');
      final Rect strip = tester.getRect(_strip);
      final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));

      await rightClickAt(tester, Offset(strip.left - 3, sticky.top + 10));
      expect(find.byKey(_stickyMenuKey), findsOneWidget);
      final Rect menu = tester.getRect(find.byKey(_stickyMenuKey));
      expect(menu.right, closeTo(strip.left, 0.5),
          reason: 'the menu keeps the wave186 `minimapLeft` clamp');
      expect(
        _hit(tester, menu.center, tester.renderObject(find.byKey(_stickyMenuKey))),
        isTrue,
        reason: 'the menu is reachable where it paints',
      );

      final Stack stack = _viewpartStack(tester);
      expect(
        _childIndex(stack, find.byKey(_stickyMenuKey)),
        greaterThan(_childIndex(stack, _strip)),
        reason: 'upstream renders the context view as a workbench layer above '
            'every editor overlay, minimap included',
      );
    });

    testWidgets('the find band changes neither the width nor the order', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, EditorScrollState scroll})
      h = await _pump(tester, minimapSide: 'right');
      final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
      final Rect strip = tester.getRect(_strip);

      expect(
        h.controller.executeCommand('editor.actions.findWithArgs',
            <String, Object?>{'searchString': 'foo'}),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_findSearchKey), findsOneWidget);

      // `overlayWidgets.ts:183`: `maxRight = 2 * vss + minimapWidth`, measured
      // from the editor's right edge — unchanged by the sticky host.
      final Rect bar = tester.getRect(
        find
            .ancestor(of: find.byKey(_findSearchKey), matching: find.byType(Material))
            .last,
      );
      expect(bar.right, closeTo(editor.right - 2 * _vss - strip.width, 0.01));

      final Rect sticky = tester.getRect(find.byKey(_stickyRootKey));
      expect(sticky.left, closeTo(editor.left, 0.01));
      expect(sticky.right, closeTo(editor.right - _vss, 0.01));

      final Stack stack = _viewpartStack(tester);
      expect(
        _childIndex(stack, _strip),
        greaterThan(_childIndex(stack, find.byKey(_stickyRootKey))),
        reason: 'the band shifts the content down, never the strip',
      );
    });
  });
}
