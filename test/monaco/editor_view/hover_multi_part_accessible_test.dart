// `ContentHoverRendered.getAccessibleContent` (`contentHoverRendered.ts`) joins
// every rendered row's accessible text with a blank line, so a hover with several
// provider parts presents each part's text as its own block. This pins the
// port's per-row accessible content (`_hoverAccessibleContent`) for a
// multi-part hover.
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

class _FirstProvider implements HoverProvider {
  const _FirstProvider();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: 'first tip', range: Range(1, 1, 1, 4));
}

class _SecondProvider implements HoverProvider {
  const _SecondProvider();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: 'second tip', range: Range(2, 1, 2, 4));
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
  testWidgets('a multi-part hover presents each part as its own block', (
    WidgetTester tester,
  ) async {
    final controller = MonacoEditorController(text: 'abcdef');
    addTearDown(controller.dispose);
    final service = HoverService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: const _FirstProvider(),
      )
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: const _SecondProvider(),
      );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();
    await _hoverAt(tester, tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    final state = tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
    final String? accessible = state.hoverAccessibleViewContentForTest();
    expect(accessible, contains('first tip'));
    expect(accessible, contains('second tip'));
    // Each part is its own block (upstream `getAccessibleContent` joins with a
    // blank line), so the two tips are separated, not concatenated. Equal
    // priorities are ordered later-registration-first, matching upstream
    // `LanguageFeatureRegistry.ordered(model)` (`languageFeatureRegistry.ts:
    // 206-227`), so the second provider's tip comes first.
    expect(accessible, contains('second tip\n\nfirst tip'));
  });
}
