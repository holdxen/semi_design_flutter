// The sticky context menu yields the minimap strip (MON-F-59, wave186):
// right-clicking near the right edge of a sticky row used to park the 196px
// menu so that its last `verticalScrollbarSize` px sat inside the strip band,
// i.e. on top of the minimap.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollController.ts:
//     120-121` — the `contextmenu` listener is registered on the sticky
//     widget's **root** DOM node, and `:411-419` `_onContextMenu` hands the
//     raw event to `_contextMenuService.showContextMenu({ getAnchor: () =>
//     event })`. There is **no** minimap-aware clamp anywhere on that path:
//     the context view is a workbench layer (`#context-view`) rendered above
//     the whole editor, minimap included, so upstream can simply overlay the
//     strip;
//   * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollWidget.ts:193`
//     — the sticky root is `layoutInfo.width - verticalScrollbarWidth` wide;
//   * `src/vs/editor/common/config/editorOptions.ts:2999` — the strip sits
//     at `minimapLeft = outerWidth - minimapWidth - verticalScrollbarWidth`
//     when `minimap.side` is `right`.
//
// The port has no overlay layer: its menus are `Positioned` children of the
// editor's own Stack. The editor menu and the workbench scrollbar menu
// already keep themselves clear of the strip (`viewportWidth - vss - 196`,
// measured from the content viewport), and the sticky menu has to do the
// same — with the minimap on the right the strip covers the sticky host's
// last `mmw` px (wave187: the host is `editorWidth - vss` wide,
// `stickyScrollWidget.ts:193`), so the band left to yield is everything right
// of `minimapLeft = outerWidth - mmw - vss` (`editorOptions.ts:2999`). With
// the minimap on the left the strip sits behind the anchor point (it wins the
// hit test there) and with the minimap off there is no strip: both keep
// reaching the editor's right edge.
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';

import 'upstream_feature_support.dart' show rightClickAt;

const ValueKey<String> _stickyMenuKey = ValueKey<String>(
  'monaco-sticky-context-menu',
);
const ValueKey<String> _stickyRootKey = ValueKey<String>(
  'monaco-sticky-scroll',
);

/// The nested scopes the sticky widget projects (the same fixture the wave142
/// sticky suite uses: without indentation there is nothing to stick).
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
/// the viewport top, so at least one sticky row is rendered.
Future<void> _pump(WidgetTester tester, {String? minimapSide, bool minimap = true}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: _nestedText,
    options: MonacoEditorOptions(
      fontSize: 14,
      lineHeight: 20,
      stickyScroll: true,
      minimap: minimap,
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
}

Future<Rect> _openAt(WidgetTester tester, Offset pointer) async {
  await rightClickAt(tester, pointer);
  expect(
    find.byKey(_stickyMenuKey),
    findsOneWidget,
    reason: 'the press must land on the sticky widget root',
  );
  return tester.getRect(find.byKey(_stickyMenuKey));
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });

  group('minimap side: right', () {
    testWidgets(
      'a press at the right edge keeps the whole menu clear of the strip',
      (WidgetTester tester) async {
        await _pump(tester);
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(find.byType(EditorMinimap));
        final Rect root = tester.getRect(find.byKey(_stickyRootKey));
        // Inside the sticky root, one pixel short of the strip's left edge —
        // the deepest press the host allows before the strip takes over.
        final Offset pointer = Offset(strip.left - 3, root.top + 10);

        final Rect menu = await _openAt(tester, pointer);

        expect(
          menu.right,
          closeTo(strip.left, 0.5),
          reason:
              'the menu must stop at `minimapLeft` (`editorOptions.ts:2999`) '
              'instead of running `vss` px into the strip',
        );
        expect(
          menu.left,
          closeTo(strip.left - 196, 0.5),
          reason: 'the 196px menu is anchored at the clamped position',
        );
        expect(menu.top, closeTo(pointer.dy, 0.5));
        // Fully inside the editor either way.
        expect(menu.right, lessThanOrEqualTo(editor.right + 0.5));
        expect(menu.left, greaterThanOrEqualTo(editor.left - 0.5));
      },
    );

    testWidgets('a press inside the viewport is not clamped', (
      WidgetTester tester,
    ) async {
      await _pump(tester);
      final Offset pointer = const Offset(60, 10);

      final Rect menu = await _openAt(tester, pointer);

      expect(menu.left, closeTo(pointer.dx, 0.5));
      expect(menu.top, closeTo(pointer.dy, 0.5));
    });
  });

  group('unchanged layouts', () {
    testWidgets(
      'minimap side: left — the menu still reaches the editor right edge',
      (WidgetTester tester) async {
        await _pump(tester, minimapSide: 'left');
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(find.byType(EditorMinimap));
        final Rect root = tester.getRect(find.byKey(_stickyRootKey));
        expect(strip.left, closeTo(editor.left, 0.01));

        // The host starts after the strip and ends at the editor's edge, so
        // its right-edge press is the clamp's upper bound.
        final Rect menu = await _openAt(
          tester,
          Offset(root.right - 2, root.top + 10),
        );

        expect(menu.right, closeTo(editor.right, 0.5));
        expect(menu.left, closeTo(editor.right - 196, 0.5));
        expect(
          menu.left,
          greaterThanOrEqualTo(strip.right - 0.5),
          reason: 'the left strip is already yielded by `leftInset`',
        );
      },
    );

    testWidgets(
      'minimap off — the menu still reaches the editor right edge',
      (WidgetTester tester) async {
        await _pump(tester, minimap: false);
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        expect(find.byType(EditorMinimap), findsNothing);
        final Rect root = tester.getRect(find.byKey(_stickyRootKey));

        // The host stops `verticalScrollbarSize` short of the editor edge now,
        // so the press has to land inside it rather than at the editor edge.
        final Rect menu = await _openAt(
          tester,
          Offset(root.right - 2, root.top + 10),
        );

        expect(menu.right, closeTo(editor.right, 0.5));
        expect(menu.left, closeTo(editor.right - 196, 0.5));
      },
    );
  });
}
