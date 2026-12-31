// `mouseWheelZoom` modifier keys follow upstream's **platform branch**
// (MON-F-59, wave188 — wave187 §6.4).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0) —
// `src/vs/editor/browser/controller/mouseHandler.ts:190-197`:
//
//   ```ts
//   function hasMouseWheelZoomModifiers(browserEvent: IMouseWheelEvent): boolean {
//       return (
//           platform.isMacintosh
//               // on macOS we support cmd + two fingers scroll (`metaKey` set)
//               // and also the two fingers pinch gesture (`ctrKey` set)
//               ? ((browserEvent.metaKey || browserEvent.ctrlKey) && !browserEvent.shiftKey && !browserEvent.altKey)
//               : (browserEvent.ctrlKey && !browserEvent.metaKey && !browserEvent.shiftKey && !browserEvent.altKey)
//       );
//   }
//   ```
//
//   * `platform.isMacintosh` is darwin only (`base/common/platform.ts:78,104,
//     148`); the port reads `defaultTargetPlatform == TargetPlatform.macOS`
//     (the repo's convention, e.g. `monaco_editor_view.dart:3288,3309` and
//     `click_link_trigger_modifier.dart:33-37`), overridable in tests through
//     `debugDefaultTargetPlatformOverride`;
//   * macOS: Cmd **or** Ctrl (the pinch gesture) — never Shift/Alt;
//   * everything else: Ctrl only, and **not while Cmd is held** — never
//     Shift/Alt;
//
// Before wave188 the shared `EditorWheelZoomGesture` accepted Ctrl **or** Cmd
// on every platform (wave187 kept the view's pinned behaviour), so Cmd+wheel
// zoomed on Windows/Linux and Ctrl+Shift+wheel zoomed everywhere. This suite
// pins the exact `:190-197` branch.
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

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

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

Future<({MonacoEditorController controller, EditorScrollState scroll})>
_pumpEditor(WidgetTester tester) async {
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(scroll.dispose);
  final MonacoEditorController controller = MonacoEditorController(
    text: _lines(300),
    options: MonacoEditorOptions(
      fontSize: 14,
      lineHeight: 20,
      mouseWheelZoom: true,
    ),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
  );
  await tester.pump();
  return (controller: controller, scroll: scroll);
}

/// Runs [body] with [platform] as `defaultTargetPlatform`, always restoring
/// the override before the test framework's invariant check runs (the same
/// pattern as `find_shortcuts_platform_test`).
Future<void> _onPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

/// One wheel notch at the content's centre with [keys] held for the event.
Future<void> _wheelWith(
  WidgetTester tester,
  Offset position,
  List<LogicalKeyboardKey> keys, {
  Offset delta = const Offset(0, 120),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  for (final LogicalKeyboardKey key in keys) {
    await tester.sendKeyDownEvent(key);
  }
  await tester.sendEventToBinding(pointer.scroll(delta));
  for (final LogicalKeyboardKey key in keys.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pump();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('zoom modifiers follow the platform branch', () {
    testWidgets('non-mac: Ctrl+wheel zooms', (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.windows, () async {
        final host = await _pumpEditor(tester);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));

        await _wheelWith(tester, view.center, <LogicalKeyboardKey>[
          LogicalKeyboardKey.controlLeft,
        ]);

        expect(
          host.controller.options.zoomLevel,
          lessThan(0),
          reason:
              'upstream non-mac branch: `ctrlKey && !metaKey && …` '
              '(`mouseHandler.ts:196`)',
        );
        expect(host.scroll.scrollTop, 0, reason: 'zooming never scrolls');
      });
    });

    testWidgets('non-mac: Cmd+wheel does NOT zoom — it scrolls instead', (
      WidgetTester tester,
    ) async {
      // The non-mac branch requires `!browserEvent.metaKey`
      // (`mouseHandler.ts:196`), so Cmd alone must leave the wheel to the
      // scrollable element.
      await _onPlatform(TargetPlatform.windows, () async {
        final host = await _pumpEditor(tester);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));

        await _wheelWith(tester, view.center, <LogicalKeyboardKey>[
          LogicalKeyboardKey.metaLeft,
        ]);

        expect(
          host.controller.options.zoomLevel,
          0,
          reason:
              'Cmd is not a zoom modifier off macOS (`mouseHandler.ts:196`)',
        );
        expect(
          host.scroll.scrollTop,
          closeTo(120, 0.01),
          reason: 'the unclaimed wheel falls through to the scroll half',
        );
      });
    });

    testWidgets('non-mac: Ctrl+Cmd together does NOT zoom', (
      WidgetTester tester,
    ) async {
      // `ctrlKey && !metaKey` — upstream rejects the chord off macOS.
      await _onPlatform(TargetPlatform.windows, () async {
        final host = await _pumpEditor(tester);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));

        await _wheelWith(tester, view.center, <LogicalKeyboardKey>[
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.metaLeft,
        ]);

        expect(
          host.controller.options.zoomLevel,
          0,
          reason: 'the non-mac branch excludes metaKey (`mouseHandler.ts:196`)',
        );
      });
    });

    testWidgets('macOS: Cmd+wheel zooms', (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.macOS, () async {
        final host = await _pumpEditor(tester);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));

        await _wheelWith(tester, view.center, <LogicalKeyboardKey>[
          LogicalKeyboardKey.metaLeft,
        ]);

        expect(
          host.controller.options.zoomLevel,
          lessThan(0),
          reason: 'mac branch: `metaKey || ctrlKey` (`mouseHandler.ts:195`)',
        );
        expect(host.scroll.scrollTop, 0);
      });
    });

    testWidgets('macOS: Ctrl+wheel zooms too (the pinch gesture)', (
      WidgetTester tester,
    ) async {
      // The mac comment at `mouseHandler.ts:193-194` explicitly supports the
      // two-fingers pinch (`ctrlKey` set) alongside Cmd.
      await _onPlatform(TargetPlatform.macOS, () async {
        final host = await _pumpEditor(tester);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));

        await _wheelWith(tester, view.center, <LogicalKeyboardKey>[
          LogicalKeyboardKey.controlLeft,
        ]);

        expect(host.controller.options.zoomLevel, lessThan(0));
        expect(host.scroll.scrollTop, 0);
      });
    });

    testWidgets('neither platform: Ctrl+Shift+wheel does NOT zoom', (
      WidgetTester tester,
    ) async {
      // Both branches end in `!shiftKey && !altKey` (`mouseHandler.ts:195-196`);
      // with Shift held the wheel belongs to the scrollable element (Shift is
      // its horizontal-scroll modifier).
      await _onPlatform(TargetPlatform.windows, () async {
        final host = await _pumpEditor(tester);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));

        await _wheelWith(tester, view.center, <LogicalKeyboardKey>[
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.shiftLeft,
        ]);

        expect(
          host.controller.options.zoomLevel,
          0,
          reason: 'Shift disqualifies the zoom modifiers on every platform',
        );
      });
    });
  });
}
