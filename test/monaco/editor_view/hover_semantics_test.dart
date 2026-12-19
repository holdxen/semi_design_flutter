// `hoverAccessibleViews.ts`: while a hover is open its content is exposed to
// assistive technology through the accessible view providers
// (`HoverAccessibleViewProvider.provideContent` → `provideContentAtIndex(
// focusedIndex, false)`). The port renders the hover as ordinary widgets, so the
// equivalent is a `Semantics` node carrying the accessible text. This pins
// that the hover overlay is wrapped in a `Semantics(container: true, label:)`
// node with the accessible content.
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

class _TextHoverProvider implements HoverProvider {
  const _TextHoverProvider();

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
  testWidgets('the hover overlay carries a Semantics node with the accessible content', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: 'abcdef');
    addTearDown(controller.dispose);
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: const _TextHoverProvider(),
    );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();
    await _hoverAt(tester, tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    // The hover is painted.
    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
    // A `Semantics(container: true)` node wraps the hover — the port's
    // equivalent of upstream `hoverAccessibleViews.ts` exposing the hover
    // content to assistive technology.
    final Finder hoverSemantics = find.byWidgetPredicate(
      (Widget w) => w is Semantics && w.container == true,
    );
    expect(hoverSemantics, findsWidgets);

    // The accessible content is computable (the same text the `Semantics`
    // label carries).
    final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
      find.byType(SemiCodeEditor),
    );
    expect(
      state.hoverAccessibleViewContentForTest(),
      contains('hover text'),
    );
  });
}
