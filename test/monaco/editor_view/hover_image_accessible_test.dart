// `getAccessibleContent` for an `<img>` contributes the alt text
// (`hoverAccessibleViews.ts` `getAccessibleContent` → `innerText` includes the
// alt). The port renders images as separate `Image.network` rows, so their
// alt text is not in the row's `_hoverRowInnerText`; `_hoverRowAccessibleContent`
// appends it. This pins that a hover part with an image contributes the alt
// text to the accessible content.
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

class _ImageAltHoverProvider implements HoverProvider {
  const _ImageAltHoverProvider();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(
    contents: 'see ![diagram](https://example.com/diagram.png) below',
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
  testWidgets('image alt text contributes to the accessible content', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: 'abcdef');
    addTearDown(controller.dispose);
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: const _ImageAltHoverProvider(),
    );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();
    await _hoverAt(tester, tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
      find.byType(SemiCodeEditor),
    );
    final String? accessible = state.hoverAccessibleViewContentForTest();
    expect(accessible, contains('diagram'));
  });
}
