import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

RenderMonacoEditor _renderBox(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderMonacoEditor>().first;

Future<void> _pumpEditor(WidgetTester tester, MonacoEditorController c) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 200,
          child: MonacoEditor(controller: c),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('smooth caret is off by default (caret jumps)', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'hello world\nsecond line',
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    await _pumpEditor(tester, c);
    c.setCursor(const MonacoPosition(1, 5));
    await tester.pump();
    expect(_renderBox(tester).isCaretAnimating, isFalse);
    expect(tester.takeException(), isNull);
    c.dispose();
  });

  testWidgets('smooth caret animates for the configured duration', (
    tester,
  ) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'hello world\nsecond line',
      options: const MonacoEditorOptions(
        cursorBlinking: false,
        cursorSmoothCaretAnimation: true,
        cursorSmoothCaretAnimationDuration: Duration(milliseconds: 120),
      ),
    );
    await _pumpEditor(tester, c);

    c.setCursor(const MonacoPosition(1, 5));
    await tester.pump();
    expect(_renderBox(tester).isCaretAnimating, isTrue);

    await tester.pump(const Duration(milliseconds: 60));
    expect(
      _renderBox(tester).isCaretAnimating,
      isTrue,
      reason: 'mid-animation',
    );

    await tester.pump(const Duration(milliseconds: 100));
    expect(
      _renderBox(tester).isCaretAnimating,
      isFalse,
      reason: 'past the 120ms duration',
    );
    expect(tester.takeException(), isNull);
    c.dispose();
  });

  testWidgets('scrolling cancels a running caret animation', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: List<String>.generate(200, (int i) => 'line $i').join('\n'),
      options: const MonacoEditorOptions(
        cursorBlinking: false,
        cursorSmoothCaretAnimation: true,
        cursorSmoothCaretAnimationDuration: Duration(seconds: 1),
      ),
    );
    await _pumpEditor(tester, c);
    c.setCursor(const MonacoPosition(1, 4));
    await tester.pump();
    final RenderMonacoEditor ro = _renderBox(tester);
    expect(ro.isCaretAnimating, isTrue);

    ro.scroll.scrollBy(const Offset(0, 40));
    await tester.pump();
    expect(ro.isCaretAnimating, isFalse);
    c.dispose();
  });

  test('copyWith carries smooth caret options', () {
    const MonacoEditorOptions base = MonacoEditorOptions();
    expect(base.cursorSmoothCaretAnimation, isFalse);
    final MonacoEditorOptions copy = base.copyWith(
      cursorSmoothCaretAnimation: true,
      cursorSmoothCaretAnimationDuration: const Duration(milliseconds: 80),
    );
    expect(copy.cursorSmoothCaretAnimation, isTrue);
    expect(
      copy.cursorSmoothCaretAnimationDuration,
      const Duration(milliseconds: 80),
    );
  });
}
