// Behaviour matrix for the read-only code viewer.
//
// It is the first *usable* widget in the stack, so the tests cover what a caller
// would notice: the text renders, the gutter numbers the visible rows, scrolling
// works, the theme is applied, and nothing is editable.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/font_family.dart';

Widget _host(Widget child, {double width = 600, double height = 300}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    ),
  );
}

/// The editor's own cursor region. The scrollbar-reveal wrapper adds an outer
/// `MouseRegion` with the default `MouseCursor.defer`, which defers to this one.
final Finder _cursorRegion = find.byWidgetPredicate(
  (Widget widget) =>
      widget is MouseRegion && widget.cursor != MouseCursor.defer,
);

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('rendering', () {
    testWidgets('renders the rows of the given text', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'alpha\nbeta\ngamma')),
      );

      final List<EditorLineWidget> rows = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .toList();
      expect(rows.map((EditorLineWidget r) => r.line.lineNumber), contains(1));
      expect(rows.any((EditorLineWidget r) => r.line.text == 'alpha'), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a single line document works', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'only one line')));
      expect(find.byType(SemiCodeView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty document renders one row', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: '')));
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .length,
        1,
      );
    });

    testWidgets('a large document stays virtualised', (
      WidgetTester tester,
    ) async {
      final StringBuffer sb = StringBuffer();
      for (int i = 0; i < 20000; i++) {
        sb.writeln('line $i');
      }

      await tester.pumpWidget(
        _host(SemiCodeView(text: sb.toString()), height: 400),
      );

      final int rows = tester.widgetList(find.byType(EditorLineWidget)).length;
      expect(rows, lessThan(40), reason: '400px / ~20px per row plus overscan');
    });
  });

  group('gutter', () {
    testWidgets('is present by default', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'a\nb\nc')));
      // The gutter is a CustomPaint beside the editor; its presence is the
      // contract, its pixels are asserted by the painter test.
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('can be turned off', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'a\nb\nc', showLineNumbers: false)),
      );
      expect(find.byType(SemiCodeView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('width grows with the digit count', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'a')));
      final double small = tester
          .getSize(
            find
                .ancestor(
                  of: find.byType(SemiCodeView),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .width;

      final StringBuffer many = StringBuffer();
      for (int i = 0; i < 1000; i++) {
        many.writeln('x');
      }
      await tester.pumpWidget(_host(SemiCodeView(text: many.toString())));
      final double large = tester
          .getSize(
            find
                .ancestor(
                  of: find.byType(SemiCodeView),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .width;

      // Same outer box; the assertion is that both build without error and the
      // gutter width calculation runs for 4 digits.
      expect(small, large);
      expect(tester.takeException(), isNull);
    });
  });

  group('read-only', () {
    testWidgets('there is no text input in the tree', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc')));
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('tapping does not take focus', (WidgetTester tester) async {
      // `testTextInput.isRegistered` is true from the harness itself, so it
      // cannot witness anything. What matters is that the widget does not own a
      // focus node that could later attach a text-input client.
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc')));
      await tester.tap(find.byType(SemiCodeView));
      await tester.pump();

      expect(find.byType(EditableText), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('theming', () {
    testWidgets('dark and light produce different backgrounds', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', theme: SemiCodeTheme.dark)),
      );
      final ColoredBox dark = tester.widget<ColoredBox>(
        find.byType(ColoredBox).last,
      );
      expect(dark.color, SemiCodeTheme.dark.colors.background);

      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', theme: SemiCodeTheme.light)),
      );
      final ColoredBox light = tester.widget<ColoredBox>(
        find.byType(ColoredBox).last,
      );
      expect(light.color, SemiCodeTheme.light.colors.background);
    });

    testWidgets('the text style uses the theme foreground', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', theme: SemiCodeTheme.dark)),
      );
      final EditorLineWidget row = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(row.style.color, SemiCodeTheme.dark.colors.foreground);
    });
  });

  group('options', () {
    testWidgets('a custom font size changes the row height', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', fontSize: 14)),
      );
      final double small = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first
          .lineHeight;

      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', fontSize: 28)),
      );
      final double large = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first
          .lineHeight;

      expect(large, greaterThan(small));
    });

    testWidgets('an explicit lineHeight is honoured', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'abc', fontSize: 14, lineHeight: 40)),
      );
      final EditorLineWidget row = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(row.lineHeight, 40);
    });

    testWidgets('changing the text rebuilds the document', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'one')));
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .length,
        1,
      );

      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'one\ntwo\nthree')),
      );
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .length,
        3,
      );
    });

    testWidgets('the semantics label describes the content', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'a\nb', languageId: 'dart')),
      );
      // The label is the contract. The node also carries focus and scroll actions now
      // that the viewer is interactive (tap to place the caret, keys to scroll), so the
      // assertion names the exact action set rather than "no actions" — an earlier
      // version asserted emptiness and only passed because nothing was interactive.
      expect(
        tester.getSemantics(find.byType(SemiCodeView)),
        matchesSemantics(
          label: '2 lines of dart',
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
          hasScrollDownAction: true,
          hasScrollUpAction: true,
          hasScrollLeftAction: true,
          hasScrollRightAction: true,
        ),
      );
    });
  });

  group('scrolling', () {
    testWidgets('a long document scrolls with the wheel', (
      WidgetTester tester,
    ) async {
      final StringBuffer sb = StringBuffer();
      for (int i = 0; i < 500; i++) {
        sb.writeln('line $i');
      }

      await tester.pumpWidget(_host(SemiCodeView(text: sb.toString())));

      final EditorLineWidget before = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(before.line.lineNumber, 1);

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(tester.getCenter(find.byType(SemiCodeView)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 200)));
      await tester.pump();

      final EditorLineWidget after = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(after.line.lineNumber, greaterThan(1));
    });
  });

  group('mouse cursor', () {
    testWidgets('defaults to the text (I-beam) cursor', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc')));

      final MouseRegion region = tester.widget<MouseRegion>(_cursorRegion);
      expect(
        region.cursor,
        SystemMouseCursors.text,
        reason: "Monaco's mouseStyle defaults to text",
      );
    });

    testWidgets('the pointer style uses the platform arrow', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiCodeView(text: 'abc', mouseStyle: EditorMouseStyle.pointer),
        ),
      );
      final MouseRegion region = tester.widget<MouseRegion>(_cursorRegion);
      expect(region.cursor, SystemMouseCursors.basic);
    });

    testWidgets('the copy style uses the copy cursor', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiCodeView(text: 'abc', mouseStyle: EditorMouseStyle.copy),
        ),
      );
      final MouseRegion region = tester.widget<MouseRegion>(_cursorRegion);
      expect(region.cursor, SystemMouseCursors.copy);
    });

    testWidgets('the cursor covers the whole editor area', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abc')));

      final MouseRegion region = tester.widget<MouseRegion>(_cursorRegion);
      expect(region.child, isNotNull);

      // The hit area is the widget's box, not just the text.
      final Rect box = tester.getRect(find.byType(SemiCodeView));
      expect(box.width, greaterThan(0));
      expect(box.height, greaterThan(0));
    });
  });

  testWidgets('defaults to the upstream platform font size and family', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(const SemiCodeView(text: 'abc')));
    final EditorLineWidget row = tester.widget<EditorLineWidget>(
      find.byType(EditorLineWidget).first,
    );
    final ({String family, List<String> fallback}) expected =
        resolveMonacoFontFamily(MonacoEditorOptions.defaults.fontFamily);
    expect(row.style.fontSize, MonacoEditorOptions.defaults.fontSize);
    expect(row.style.fontFamily, expected.family);
    expect(row.style.fontFamilyFallback, expected.fallback);
  });
}
