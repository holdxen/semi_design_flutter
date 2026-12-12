import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

const String _text = '复制这段文字';
const Key _textKey = Key('copyable-text');

void main() {
  late List<String> clipboard;
  late List<(String, bool)> copied;

  setUp(() {
    clipboard = <String>[];
    copied = <(String, bool)>[];
  });

  void mockClipboard({bool fail = false}) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        if (fail) throw PlatformException(code: 'unavailable');
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  Widget app(Widget child, {Locale locale = const Locale('zh', 'CN')}) =>
      SemiApp(
        theme: const SemiThemeData.light(),
        locale: locale,
        home: Center(child: child),
      );

  final Finder copyIcon = find.byWidgetPredicate(
    (Widget w) => w is SemiIcon && w.data == SemiIcons.copy,
  );

  final Finder tickIcon = find.byWidgetPredicate(
    (Widget w) => w is SemiIcon && w.data == SemiIcons.tick,
  );

  /// Taps the copy affordance and lets the clipboard write complete.
  Future<void> tapCopy(WidgetTester t, {Finder? finder}) async {
    await t.tap(finder ?? find.byType(SemiCopyable));
    await t.pump();
  }

  /// Lets the success timer fire; testWidgets rejects pending timers.
  Future<void> finish(WidgetTester t) async {
    await t.pump(const Duration(seconds: 4));
  }

  group('opt-in', () {
    testWidgets('plain text has no copy affordance', (t) async {
      await t.pumpWidget(
        app(
          const Column(
            children: [SemiText('a'), SemiParagraph('b'), SemiTitle('c')],
          ),
        ),
      );
      expect(find.byType(SemiCopyable), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('copyable rejects other values', (t) async {
      expect(() => SemiText('x', copyable: 'yes'), throwsAssertionError);
      expect(() => SemiText('x', copyable: 1), throwsAssertionError);
      expect(SemiText('x', copyable: false).copyable, isFalse);
    });
  });

  group('copy', () {
    testWidgets('the icon copies the text and shows the success tip', (
      t,
    ) async {
      mockClipboard();
      await t.pumpWidget(app(SemiText(_text, key: _textKey, copyable: true)));
      expect(copyIcon, findsOneWidget);
      expect(tickIcon, findsNothing);

      await tapCopy(t);

      expect(clipboard, <String>[_text]);
      expect(find.text('复制成功'), findsOneWidget);
      expect(copyIcon, findsNothing);
      expect(tickIcon, findsOneWidget);
      final colors = const SemiThemeData.light().colors;
      expect(t.widget<Text>(find.text('复制成功')).style!.color, colors.colorText2);
      expect(
        t
            .widget<SemiIconTheme>(
              find.descendant(
                of: find.byType(SemiCopyable),
                matching: find.byType(SemiIconTheme),
              ),
            )
            .data
            .color,
        colors.colorSuccess,
      );
      await finish(t);
      expect(copyIcon, findsOneWidget);
      expect(find.text('复制成功'), findsNothing);
    });

    testWidgets('onCopy reports the content and the result', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: SemiCopyableConfig(
              onCopy: (content, success) => copied.add((content, success)),
            ),
          ),
        ),
      );
      await tapCopy(t);
      expect(copied, <(String, bool)>[(_text, true)]);
      await finish(t);
    });

    testWidgets('content overrides the text', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: SemiCopyableConfig(
              content: 'other',
              onCopy: (content, success) => copied.add((content, success)),
            ),
          ),
        ),
      );
      await tapCopy(t);
      expect(clipboard, <String>['other']);
      expect(copied, <(String, bool)>[('other', true)]);
      await finish(t);
    });

    testWidgets('a failed write reports false and keeps the icon', (t) async {
      mockClipboard(fail: true);
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: SemiCopyableConfig(
              onCopy: (content, success) => copied.add((content, success)),
            ),
          ),
        ),
      );
      await tapCopy(t);
      expect(clipboard, isEmpty);
      expect(copied, <(String, bool)>[(_text, false)]);
      expect(copyIcon, findsOneWidget);
      expect(find.text('复制成功'), findsNothing);
    });

    testWidgets('copying again restarts the success timer', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: SemiCopyableConfig(
              builder: (context, isCopied, doCopy) => GestureDetector(
                key: const Key('custom-copy'),
                onTap: doCopy,
                child: Text(isCopied ? 'done' : 'copy'),
              ),
            ),
          ),
        ),
      );
      const Key button = Key('custom-copy');
      await tapCopy(t, finder: find.byKey(button));
      await t.pump(const Duration(seconds: 2));
      expect(find.text('done'), findsOneWidget);

      await tapCopy(t, finder: find.byKey(button));
      await t.pump(const Duration(seconds: 2));
      expect(
        find.text('done'),
        findsOneWidget,
        reason: 'the second copy restarted the 3s timer',
      );
      await finish(t);
      expect(find.text('copy'), findsOneWidget);
      expect(clipboard, <String>[_text, _text]);
    });

    testWidgets('Enter and Space copy when the icon has focus', (t) async {
      mockClipboard();
      await t.pumpWidget(app(SemiText(_text, copyable: true)));
      Focus.of(t.element(copyIcon)).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(clipboard, <String>[_text]);
      await finish(t);

      Focus.of(t.element(copyIcon)).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(clipboard, <String>[_text, _text]);
      await finish(t);
    });

    testWidgets('unmounting in the success state cancels the timer', (t) async {
      mockClipboard();
      await t.pumpWidget(app(SemiText(_text, copyable: true)));
      await tapCopy(t);
      await t.pumpWidget(app(const SemiText('other')));
      await finish(t);
      expect(t.takeException(), isNull);
      expect(clipboard, <String>[_text]);
    });

    testWidgets('labels and the tooltip follow the locale', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(SemiText(_text, copyable: true), locale: const Locale('en', 'US')),
      );
      final TestGesture mouse = await t.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: t.getCenter(copyIcon));
      await mouse.moveTo(t.getCenter(copyIcon));
      await t.pump(const Duration(milliseconds: 60));
      for (var i = 0; i < 3; i++) {
        await t.pump();
      }
      expect(find.text('Copy'), findsOneWidget);

      await tapCopy(t);
      expect(find.text('Copied'), findsOneWidget);
      await mouse.removePointer();
      await finish(t);
    });
  });

  group('customization', () {
    testWidgets('icon, copyTip and successTip replace the defaults', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: const SemiCopyableConfig(
              icon: SizedBox(key: Key('custom-icon'), width: 10, height: 10),
              copyTip: Text('点我复制'),
              successTip: Text('好了'),
            ),
          ),
        ),
      );
      expect(copyIcon, findsNothing);
      expect(find.byKey(const Key('custom-icon')), findsOneWidget);

      final TestGesture mouse = await t.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: t.getCenter(find.byType(SemiCopyable)));
      await mouse.moveTo(t.getCenter(find.byType(SemiCopyable)));
      await t.pump(const Duration(milliseconds: 60));
      for (var i = 0; i < 3; i++) {
        await t.pump();
      }
      expect(find.text('点我复制'), findsOneWidget);

      await tapCopy(t);
      expect(clipboard, <String>[_text]);
      expect(find.text('好了'), findsOneWidget);
      expect(find.text('复制成功'), findsNothing);
      await mouse.removePointer();
      await finish(t);
    });

    testWidgets('builder replaces the affordance and can trigger the copy', (
      t,
    ) async {
      mockClipboard();
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: SemiCopyableConfig(
              builder: (context, isCopied, doCopy) => GestureDetector(
                key: const Key('custom-copy'),
                onTap: doCopy,
                child: Text(isCopied ? 'done' : 'copy'),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(SemiCopyable), findsOneWidget);
      expect(find.byType(SemiTooltip), findsNothing);
      expect(find.text('copy'), findsOneWidget);

      await tapCopy(t, finder: find.byKey(const Key('custom-copy')));
      expect(clipboard, <String>[_text]);
      expect(find.text('done'), findsOneWidget);
      await finish(t);
    });
  });

  group('composition', () {
    testWidgets('SemiParagraph and SemiTitle pass copyable through', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(
          const Column(
            children: [
              SemiParagraph('段落', copyable: true),
              SemiTitle('标题', copyable: true),
            ],
          ),
        ),
      );
      expect(find.byType(SemiCopyable), findsNWidgets(2));
      await tapCopy(t, finder: find.byType(SemiCopyable).first);
      expect(clipboard, <String>['段落']);
      await finish(t);
    });

    testWidgets('the icon sits outside the selection region', (t) async {
      mockClipboard();
      final List<String> selectionCopies = <String>[];
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: SemiCopyableConfig(
              onCopy: (content, success) => copied.add((content, success)),
            ),
            selectable: true,
            onCopy: selectionCopies.add,
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(SelectableRegion),
          matching: find.byType(SemiCopyable),
        ),
        findsNothing,
      );

      await tapCopy(t);
      expect(clipboard, <String>[_text]);
      expect(copied, <(String, bool)>[(_text, true)]);
      expect(selectionCopies, isEmpty);
      await finish(t);
    });

    testWidgets('the icon is not part of the link', (t) async {
      mockClipboard();
      int taps = 0;
      await t.pumpWidget(
        app(
          SemiText(
            _text,
            copyable: true,
            link: SemiTextLink(onTap: () => taps++),
          ),
        ),
      );
      await tapCopy(t);
      expect(clipboard, <String>[_text]);
      expect(taps, 0);
      await finish(t);
    });

    testWidgets('a bounded width keeps textAlign and the icon visible', (
      t,
    ) async {
      mockClipboard();
      await t.pumpWidget(
        app(
          const SizedBox(
            width: 120,
            child: SemiText(
              '很长很长很长很长很长的文本',
              key: _textKey,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              copyable: true,
            ),
          ),
        ),
      );
      final Rect box = t.getRect(find.byKey(_textKey));
      final Rect icon = t.getRect(find.byType(SemiCopyable));
      expect(icon.left, greaterThanOrEqualTo(box.left));
      expect(icon.right, lessThanOrEqualTo(box.right));
      // The text box fills the space left of the icon, so the alignment
      // still applies to the remaining width.
      final Rect text = t.getRect(find.byType(Text).first);
      expect(text.right, lessThanOrEqualTo(icon.left));
      expect(t.takeException(), isNull);
    });

    testWidgets('an unbounded width shrinks to the content', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(const Row(children: [SemiText(_text, copyable: true)])),
      );
      expect(t.takeException(), isNull);
      final Rect text = t.getRect(find.byType(Text).first);
      final Rect icon = t.getRect(find.byType(SemiCopyable));
      expect(icon.left, greaterThanOrEqualTo(text.right));
      final Rect row = t.getRect(
        find.descendant(of: find.byType(SemiText), matching: find.byType(Row)),
      );
      expect(row.width, lessThan(800));
    });

    testWidgets('textAlign still applies beside the icon', (t) async {
      await t.pumpWidget(
        app(
          const SizedBox(
            width: 200,
            child: SemiText(
              '短',
              key: _textKey,
              textAlign: TextAlign.right,
              copyable: true,
            ),
          ),
        ),
      );
      final RenderParagraph paragraph = t.renderObject<RenderParagraph>(
        find.byType(RichText).first,
      );
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      expect(
        boxes.single.right,
        moreOrLessEquals(paragraph.size.width, epsilon: 0.5),
      );
      final Rect textRight = t.getRect(find.byType(RichText).first);
      expect(
        t.getRect(copyIcon).left,
        moreOrLessEquals(textRight.right + 4, epsilon: 0.5),
      );
    });

    testWidgets('the icon sits outside the code frame', (t) async {
      mockClipboard();
      await t.pumpWidget(
        app(const SemiText('code', code: true, copyable: true)),
      );
      final Finder frame = find
          .ancestor(
            of: find.byType(Text).first,
            matching: find.byType(DecoratedBox),
          )
          .first;
      expect(
        find.descendant(of: frame, matching: find.byType(SemiCopyable)),
        findsNothing,
      );
      await tapCopy(t);
      expect(clipboard, <String>['code']);
      await finish(t);
    });

    testWidgets('RTL puts the icon on the leading side', (t) async {
      await t.pumpWidget(
        app(
          const Directionality(
            textDirection: TextDirection.rtl,
            child: SemiText(_text, copyable: true),
          ),
        ),
      );
      final Rect text = t.getRect(find.byType(Text).first);
      final Rect icon = t.getRect(find.byType(SemiCopyable));
      expect(icon.right, lessThanOrEqualTo(text.left));
    });

    testWidgets('a touch tap copies without leaving the tooltip behind', (
      t,
    ) async {
      mockClipboard();
      await t.pumpWidget(app(SemiText(_text, copyable: true)));
      final TestGesture finger = await t.startGesture(
        t.getCenter(find.byType(SemiCopyable)),
        kind: PointerDeviceKind.touch,
      );
      await finger.up();
      await t.pump();

      expect(clipboard, <String>[_text]);
      expect(find.text('复制成功'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await t.pump();
      }
      expect(find.text('复制'), findsNothing);
      expect(t.takeException(), isNull);
      await finish(t);
    });
  });
}
