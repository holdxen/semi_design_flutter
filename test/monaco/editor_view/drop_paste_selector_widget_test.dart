// Widget tests for the post-edit chooser (`post_edit_widget.dart`): the
// "Drop as…" / "Paste as…" panel rendering (title / edit title / kind
// description / insert preview), keyboard navigation and Enter/Escape, pointer
// selection and the semantics a screen reader sees.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/post_edit_widget.dart';

DropPasteSelectorRequest _request({
  DropPasteSelectorMode mode = DropPasteSelectorMode.drop,
  int activeIndex = 0,
  int count = 3,
}) {
  return DropPasteSelectorRequest(
    mode: mode,
    activeEditIndex: activeIndex,
    items: <DropPasteSelectorItem>[
      for (int i = 0; i < count; i++)
        DropPasteSelectorItem(
          title: 'Insert Edit $i',
          description: 'custom.kind$i',
          preview: 'preview-$i',
        ),
    ],
  );
}

Widget _host({
  required DropPasteSelectorRequest request,
  required ValueChanged<int> onSelect,
  VoidCallback? onDismiss,
  DropPasteSelectorColors colors = const DropPasteSelectorColors(
    background: Color(0xFF000000),
    foreground: Color(0xFFFFFFFF),
    description: Color(0xFF808080),
    activeBackground: Color(0xFF0000FF),
    activeForeground: Color(0xFFFFFFFF),
    border: Color(0xFF303030),
  ),
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: DropPasteSelectorWidget(
          request: request,
          onSelect: onSelect,
          onDismiss: onDismiss ?? () {},
          colors: colors,
          textStyle: const TextStyle(fontSize: 13),
        ),
      ),
    ),
  );
}

Container _row(WidgetTester tester, int index) => tester.widget<Container>(
  find.byKey(ValueKey<String>('drop-paste-selector-item-$index')),
);

void main() {
  testWidgets(
    'renders the title, edit titles, kind descriptions and previews',
    (WidgetTester tester) async {
      await tester.pumpWidget(_host(request: _request(), onSelect: (int _) {}));
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('drop-paste-selector-title')),
            )
            .data,
        'Drop as…',
      );
      expect(find.text('Insert Edit 0'), findsOneWidget);
      expect(find.text('Insert Edit 1'), findsOneWidget);
      expect(find.text('Insert Edit 2'), findsOneWidget);
      expect(find.text('custom.kind0'), findsOneWidget);
      expect(find.text('preview-0'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('drop-paste-selector-item-2')),
        findsOneWidget,
      );
    },
  );

  testWidgets('the paste mode labels the panel "Paste as…"', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        request: _request(mode: DropPasteSelectorMode.paste, activeIndex: 1),
        onSelect: (int _) {},
      ),
    );
    expect(find.text('Paste as…'), findsOneWidget);
    expect(find.text('Drop as…'), findsNothing);
    // The active row is painted with the active background.
    expect(_row(tester, 1).color, const Color(0xFF0000FF));
    expect(_row(tester, 0).color, isNull);
    expect(_row(tester, 2).color, isNull);
  });

  testWidgets('tapping a row reports that index', (WidgetTester tester) async {
    final List<int> picked = <int>[];
    await tester.pumpWidget(_host(request: _request(), onSelect: picked.add));
    await tester.tap(find.text('Insert Edit 2'));
    await tester.pump();
    expect(picked, <int>[2]);
  });

  testWidgets('ArrowDown/ArrowUp move the highlight and Enter picks it', (
    WidgetTester tester,
  ) async {
    final List<int> picked = <int>[];
    await tester.pumpWidget(_host(request: _request(), onSelect: picked.add));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_row(tester, 1).color, const Color(0xFF0000FF));
    expect(_row(tester, 0).color, isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(picked, <int>[1]);
  });

  testWidgets('ArrowUp wraps to the last row and Home/End jump', (
    WidgetTester tester,
  ) async {
    final List<int> picked = <int>[];
    await tester.pumpWidget(_host(request: _request(), onSelect: picked.add));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_row(tester, 2).color, const Color(0xFF0000FF));

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(_row(tester, 0).color, const Color(0xFF0000FF));

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    expect(picked, <int>[2]);
  });

  testWidgets('Escape dismisses without picking', (WidgetTester tester) async {
    final List<int> picked = <int>[];
    int dismissed = 0;
    await tester.pumpWidget(
      _host(
        request: _request(),
        onSelect: picked.add,
        onDismiss: () => dismissed++,
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(dismissed, 1);
    expect(picked, isEmpty);
  });

  testWidgets('the active row is exposed as selected to semantics', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(request: _request(activeIndex: 1), onSelect: (int _) {}),
    );
    await tester.pump();
    expect(
      tester.getSemantics(
        find.byKey(const ValueKey<String>('drop-paste-selector-item-1')),
      ),
      isSemantics(isSelected: true, isButton: true),
    );
    expect(
      tester.getSemantics(
        find.byKey(const ValueKey<String>('drop-paste-selector-item-0')),
      ),
      isSemantics(isSelected: false, isButton: true),
    );
    handle.dispose();
  });

  testWidgets('a rebuilt request with new items re-renders without error', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(request: _request(activeIndex: 0), onSelect: (int _) {}),
    );
    await tester.pumpWidget(
      _host(
        request: _request(mode: DropPasteSelectorMode.paste, activeIndex: 1),
        onSelect: (int _) {},
      ),
    );
    expect(find.text('Paste as…'), findsOneWidget);
    expect(_row(tester, 1).color, const Color(0xFF0000FF));
    expect(tester.takeException(), isNull);
  });
}
