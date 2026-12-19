// `onDidChangeModelContent` (`contentHoverController.ts:111`) calls
// `_cancelScheduler()`: a pending hover request is cancelled, so a hover never
// opens for text that has since changed. This pins that a content change
// before the hover delay cancels the pending hover.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _HoverProvider implements HoverProvider {
  const _HoverProvider();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(
    contents: 'hover text',
    range: Range(1, 1, 1, 10),
  );
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
}

void main() {
  testWidgets('a content change before the hover delay cancels the hover', (
    WidgetTester tester,
  ) async {
    final controller = MonacoEditorController(text: 'hello world');
    addTearDown(controller.dispose);
    final service = HoverService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: const _HoverProvider(),
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();

    // Start a hover: the request is scheduled (`editor.hover.delay` = 300ms).
    await _hoverAt(tester, tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.pump(const Duration(milliseconds: 100));
    // The hover has not opened yet (the delay has not elapsed).
    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsNothing);

    // A content change cancels the pending hover request
    // (`contentHoverController.ts:111` `_cancelScheduler()`).
    controller.value = 'hello there';
    await tester.pump(const Duration(milliseconds: 350));
    // The hover never opens for the changed text.
    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsNothing);
  });

  testWidgets('a hover without a content change still opens', (WidgetTester tester) async {
    final controller = MonacoEditorController(text: 'hello world');
    addTearDown(controller.dispose);
    final service = HoverService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: const _HoverProvider(),
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();

    await _hoverAt(tester, tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.pump(const Duration(milliseconds: 350));
    // No content change: the hover opens after the delay.
    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
  });
}
