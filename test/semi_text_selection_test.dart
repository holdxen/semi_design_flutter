import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
// Only for the "renders without any Material dependency" assertion.
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// The test font draws every glyph as a square, so glyph `n` spans
/// `rect.left + n * glyph` to `rect.left + (n + 1) * glyph`.
const String _text = 'Hello world';
const Key _textKey = Key('selectable-text');

void main() {
  late List<String> copied;
  late List<String> clipboard;

  setUp(() {
    copied = <String>[];
    clipboard = <String>[];
  });

  void mockClipboard() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  /// Runs [body] with the platform the framework branches on. The override is
  /// a debug variable the test binding verifies after the body, so it is
  /// cleared here instead of in a tear-down.
  Future<void> onPlatform(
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

  Widget app(Widget child, {Locale locale = const Locale('zh', 'CN')}) =>
      SemiApp(
        theme: const SemiThemeData.light(),
        locale: locale,
        home: Center(child: child),
      );

  Widget selectableText({SemiTextLink? link, bool paragraph = false}) =>
      paragraph
      ? SemiParagraph(
          _text,
          key: _textKey,
          selectable: true,
          onCopy: copied.add,
        )
      : SemiText(
          _text,
          key: _textKey,
          selectable: true,
          onCopy: copied.add,
          link: link,
        );

  Rect textRect(WidgetTester tester) => tester.getRect(find.byKey(_textKey));

  /// Centre of glyph [index] in [_text].
  Offset glyph(WidgetTester tester, int index) {
    final Rect rect = textRect(tester);
    final double width = rect.width / _text.length;
    return Offset(rect.left + width * (index + 0.5), rect.center.dy);
  }

  /// A point just right of the boundary before glyph [index].
  Offset boundary(WidgetTester tester, int index) {
    final Rect rect = textRect(tester);
    return Offset(
      rect.left + rect.width / _text.length * index + 1,
      rect.center.dy,
    );
  }

  Future<void> rightClick(WidgetTester tester, Offset point) async {
    await tester.tapAt(point, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
  }

  Future<void> shortcut(
    WidgetTester tester,
    LogicalKeyboardKey modifier,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: from);
    await mouse.down(from);
    await tester.pump();
    await mouse.moveTo(to);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    await mouse.removePointer();
  }

  group('opt-in', () {
    testWidgets('plain text stays a plain Text', (t) async {
      await t.pumpWidget(
        app(
          const Column(
            children: [SemiText('a'), SemiParagraph('b'), SemiTitle('c')],
          ),
        ),
      );
      expect(find.byType(SelectableRegion), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('selectable text renders a region without Material', (t) async {
      await t.pumpWidget(app(selectableText()));
      expect(find.byType(SelectableRegion), findsOneWidget);
      expect(find.byType(MaterialApp), findsNothing);
      expect(t.takeException(), isNull);
      expect(
        t
            .widget<DefaultSelectionStyle>(find.byType(DefaultSelectionStyle))
            .selectionColor,
        const SemiThemeData.light().colors.colorPrimary.withValues(alpha: 0.4),
      );
    });

    testWidgets('selectable text needs an Overlay ancestor', (t) async {
      await t.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SemiTheme(
            data: SemiThemeData.light(),
            child: SemiText('x', selectable: true),
          ),
        ),
      );
      expect(t.takeException(), isAssertionError);
    });
  });

  group('selection menu on desktop', () {
    testWidgets('right-click opens the Semi menu at the pointer', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        final Offset point = glyph(t, 8);
        await rightClick(t, point);

        expect(find.byType(SemiMenuSurface), findsOneWidget);
        expect(find.text('复制'), findsOneWidget);
        expect(find.text('全选'), findsOneWidget);
        // The menu is centred on the pointer and sits above it when it fits.
        final Rect menu = t.getRect(find.byType(SemiMenuSurface));
        expect(menu.center.dx, moreOrLessEquals(point.dx, epsilon: 0.5));
        expect(menu.bottom, moreOrLessEquals(point.dy - 4, epsilon: 0.5));
        expect(menu.left, greaterThanOrEqualTo(8));
        expect(menu.right, lessThanOrEqualTo(800 - 8));
      });
    });

    testWidgets('copy writes the selected word, not the whole text', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        await rightClick(t, glyph(t, 8));
        await t.tap(find.text('复制'));
        await t.pumpAndSettle();

        expect(clipboard, <String>['world']);
        expect(copied, <String>['world']);
        expect(find.byType(SemiMenuSurface), findsNothing);
      });
    });

    testWidgets('the copy shortcut writes the same selection', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        await rightClick(t, glyph(t, 8));
        await shortcut(t, LogicalKeyboardKey.meta, LogicalKeyboardKey.keyC);

        expect(clipboard, <String>['world']);
        expect(copied, <String>['world']);
      });
    });

    testWidgets('select all then copy writes the whole text', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        await rightClick(t, glyph(t, 8));
        await t.tap(find.text('全选'));
        await t.pumpAndSettle();
        expect(find.byType(SemiMenuSurface), findsNothing);
        expect(clipboard, isEmpty);

        await shortcut(t, LogicalKeyboardKey.meta, LogicalKeyboardKey.keyC);
        expect(clipboard, <String>[_text]);
        expect(copied, <String>[_text]);
      });
    });

    testWidgets('dragging selects a substring that copy writes verbatim', (
      t,
    ) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        await drag(t, boundary(t, 0), boundary(t, 5));
        await shortcut(t, LogicalKeyboardKey.meta, LogicalKeyboardKey.keyC);

        expect(clipboard, <String>['Hello']);
        expect(copied, <String>['Hello']);
      });
    });

    testWidgets('nothing is copied without a selection', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        await t.tapAt(glyph(t, 2));
        await t.pumpAndSettle();
        await shortcut(t, LogicalKeyboardKey.meta, LogicalKeyboardKey.keyC);

        expect(clipboard, isEmpty);
        expect(copied, isEmpty);
      });
    });

    testWidgets('a press outside the text and the menu closes the menu', (
      t,
    ) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        await rightClick(t, glyph(t, 8));
        expect(find.byType(SemiMenuSurface), findsOneWidget);

        await t.tapAt(const Offset(8, 8));
        await t.pumpAndSettle();
        expect(find.byType(SemiMenuSurface), findsNothing);

        // The selection itself survives, so the shortcut still copies it.
        await shortcut(t, LogicalKeyboardKey.meta, LogicalKeyboardKey.keyC);
        expect(clipboard, <String>['world']);
      });
    });

    testWidgets('a press inside the text closes the menu too', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText()));
        await rightClick(t, glyph(t, 8));
        await t.tapAt(glyph(t, 1));
        await t.pumpAndSettle();
        expect(find.byType(SemiMenuSurface), findsNothing);
      });
    });

    testWidgets('menu labels follow the app locale', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(
          app(selectableText(), locale: const Locale('en', 'US')),
        );
        await rightClick(t, glyph(t, 8));
        expect(find.text('Copy'), findsOneWidget);
        expect(find.text('Select all'), findsOneWidget);
      });
    });
  });

  group('touch', () {
    testWidgets('long-press shows the menu and the handles', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.android, () async {
        await t.pumpWidget(app(selectableText()));
        final TestGesture finger = await t.startGesture(
          glyph(t, 8),
          kind: PointerDeviceKind.touch,
        );
        await t.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await finger.up();
        await t.pumpAndSettle();

        expect(find.byType(SemiMenuSurface), findsOneWidget);
        expect(
          semiTextSelectionControls.getHandleSize(14),
          const Size.square(22),
        );

        await t.tap(find.text('复制'));
        await t.pumpAndSettle();
        expect(clipboard, <String>['world']);
      });
    });

    testWidgets('desktop platforms get no handles', (t) async {
      await onPlatform(TargetPlatform.macOS, () async {
        expect(semiTextSelectionControls.getHandleSize(14), Size.zero);
      });
    });
  });

  group('composition', () {
    testWidgets('SemiParagraph passes selectable through', (t) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        await t.pumpWidget(app(selectableText(paragraph: true)));
        await rightClick(t, glyph(t, 8));
        await t.tap(find.text('复制'));
        await t.pumpAndSettle();
        expect(clipboard, <String>['world']);
      });
    });

    testWidgets('a link stays tappable and its text stays selectable', (
      t,
    ) async {
      mockClipboard();
      await onPlatform(TargetPlatform.macOS, () async {
        int taps = 0;
        await t.pumpWidget(
          app(selectableText(link: SemiTextLink(onTap: () => taps++))),
        );

        await t.tapAt(glyph(t, 2));
        await t.pumpAndSettle();
        expect(taps, 1, reason: 'a click still activates the link');

        await drag(t, boundary(t, 0), boundary(t, 5));
        await shortcut(t, LogicalKeyboardKey.meta, LogicalKeyboardKey.keyC);
        expect(clipboard, <String>['Hello']);
        expect(taps, 1, reason: 'a drag selects instead of activating');
      });
    });
  });
}
