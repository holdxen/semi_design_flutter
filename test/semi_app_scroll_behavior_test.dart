import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// `SemiApp` installs [SemiScrollBehavior], so plain scrollables — no
/// `SemiScrollBar` wrapper of their own — get the Semi scrollbar.
void main() {
  Widget wrap(Widget child, {ScrollBehavior? behavior, bool semiApp = true}) {
    if (semiApp) {
      return SemiApp(
        scrollBehavior: behavior ?? const SemiScrollBehavior(),
        builder: (_, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(width: 200, height: 200, child: child),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: SizedBox(width: 200, height: 200, child: child)),
    );
  }

  final semiBar = find.byWidgetPredicate(
    (widget) => widget is SemiScrollBar && widget.thickness == null,
  );
  final anyRawBar = find.byWidgetPredicate((widget) => widget is RawScrollbar);

  Widget list({Axis axis = Axis.vertical}) => ListView.builder(
    scrollDirection: axis,
    itemCount: 30,
    itemBuilder: (_, index) =>
        SizedBox(width: 40, height: 40, child: Text('$index')),
  );

  testWidgets('plain ListView shows a SemiScrollBar under SemiApp', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(list()));
    await tester.pumpAndSettle();

    expect(semiBar, findsOneWidget);
    // The Semi bar is itself a RawScrollbar; no second, platform-default bar.
    expect(anyRawBar, findsOneWidget);
    expect(
      tester.widget<SemiScrollBar>(semiBar).controller,
      isNotNull,
      reason: 'must be bound to the Scrollable it decorates',
    );

    final light = const SemiThemeData.light();
    final painter = tester.widget<CustomPaint>(
      find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.foregroundPainter is ScrollbarPainter,
      ),
    ).foregroundPainter! as ScrollbarPainter;
    expect(painter.thickness, 8);
    expect(painter.radius, const Radius.circular(6));
    expect(painter.color, light.colors.colorFill2);
  });

  testWidgets('horizontal ListView is decorated too', (tester) async {
    await tester.pumpWidget(wrap(list(axis: Axis.horizontal)));
    await tester.pumpAndSettle();
    expect(semiBar, findsOneWidget);
  });

  testWidgets('without SemiApp a plain ListView has no SemiScrollBar', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(list(), semiApp: false));
    await tester.pumpAndSettle();
    expect(semiBar, findsNothing);
  });

  testWidgets('scrollBehavior can restore the Flutter default', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(list(), behavior: const ScrollBehavior().copyWith(scrollbars: false)),
    );
    await tester.pumpAndSettle();
    expect(semiBar, findsNothing);
    expect(anyRawBar, findsNothing);
  });
}
