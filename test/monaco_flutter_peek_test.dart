import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

PeekState _state() => const PeekState(
      title: 'References',
      locations: <PeekLocation>[
        PeekLocation(
          title: 'a.dart',
          text: 'void a() {}\n',
          line: 1,
        ),
        PeekLocation(
          title: 'b.dart',
          subtitle: 'B',
          text: 'void b() {}\n',
          line: 1,
        ),
      ],
    );

Future<void> _pump(WidgetTester tester, MonacoEditorController c) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SizedBox(width: 420, height: 300, child: MonacoEditor(controller: c)),
    ),
  ));
  await tester.pump();
}

void main() {
  test('PeekState navigation wraps and clamps', () {
    final PeekState s = _state();
    expect(s.count, 2);
    expect(s.current.title, 'a.dart');
    expect(s.copyWith(index: 1).current.title, 'b.dart');
    expect(s.copyWith(index: 9).index, 1);
  });

  testWidgets('peek view shows the snippet and navigates locations',
      (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'void main() {}',
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    await _pump(tester, c);

    c.showPeek(_state());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('monaco-peek')), findsOneWidget);
    expect(find.text('References'), findsOneWidget);
    expect(find.text('a.dart'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('peek-next')));
    await tester.pumpAndSettle();
    expect(find.textContaining('b.dart'), findsOneWidget);
    expect(find.text('2 of 2'), findsOneWidget);
    expect(find.text('1 of 2'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('peek-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('monaco-peek')), findsNothing);
    expect(c.peek, isNull);
    expect(tester.takeException(), isNull);
    c.dispose();
  });

  testWidgets('Escape closes the peek view', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'void main() {}',
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    await _pump(tester, c);
    c.showPeek(_state());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('monaco-peek')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('monaco-peek')), findsNothing);
    expect(c.peek, isNull);
    c.dispose();
  });

  testWidgets('a single location hides the pager', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'x',
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    await _pump(tester, c);
    c.showPeek(const PeekState(
      title: 'Definition',
      locations: <PeekLocation>[
        PeekLocation(title: 'only.dart', text: 'class A {}\n'),
      ],
    ));
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsNothing);
    expect(find.byKey(const ValueKey('peek-next')), findsNothing);
    expect(find.text('only.dart'), findsOneWidget);
    c.dispose();
  });

  test('showPeek ignores empty location lists', () {
    final MonacoEditorController c = MonacoEditorController(text: 'x');
    c.showPeek(const PeekState(title: 't', locations: <PeekLocation>[]));
    expect(c.peek, isNull);
    c.dispose();
  });
}