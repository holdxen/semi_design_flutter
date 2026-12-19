// `HoverAccessibleViewProvider.provideContent` (`hoverAccessibleViews.ts`)
// presents the hover's accessible text. When a verbosity action re-queries the
// provider and replaces the hover (`_updateRenderedHoverPart`), the accessible
// view content must follow — the port computes it from the live hover at build
// time, so a `setState` rebuild refreshes it. This pins that real-time sync.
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

class _VerbosityProvider implements HoverVerbosityProvider {
  const _VerbosityProvider();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(
    contents: 'short tip',
    range: Range(1, 1, 1, 4),
    canIncreaseVerbosity: true,
    canDecreaseVerbosity: false,
  );

  @override
  Future<MonacoHover?> provideHoverWithVerbosity(
    Document model,
    Position position,
    CancellationToken token,
    MonacoHoverContext context,
  ) async {
    final int delta = context.verbosityRequest!.verbosityDelta;
    return MonacoHover(
      contents: delta > 0 ? 'detailed tip' : 'concise tip',
      range: Range(1, 1, 1, 4),
      canIncreaseVerbosity: true,
      canDecreaseVerbosity: false,
    );
  }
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
  testWidgets('the accessible view follows a verbosity action in real time', (
    WidgetTester tester,
  ) async {
    final controller = MonacoEditorController(text: 'abcdef');
    addTearDown(controller.dispose);
    final service = HoverService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: const _VerbosityProvider(),
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();
    await _hoverAt(tester, tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    final state = tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
    // The base hover's accessible content.
    expect(state.hoverAccessibleViewContentForTest(), contains('short tip'));

    // Increase the verbosity: the provider answers 'detailed tip' and the
    // hover is replaced (`_updateRenderedHoverPart`).
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-hover-verbosity-increase-0')),
    );
    await tester.pump();
    await tester.pump();

    // The accessible view follows the new hover content in real time.
    expect(state.hoverAccessibleViewContentForTest(), contains('detailed tip'));
  });
}
