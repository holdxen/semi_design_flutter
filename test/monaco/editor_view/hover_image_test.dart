// Hover markdown images (`![alt](src)` → upstream `<img>`): the port's span
// renderer cannot paint pixels inline, so images are extracted and rendered as
// their own `Image.network` rows below the text row, with the alt text as
// the accessible label (upstream `getAccessibleContent` for an image
// contributes the alt text). This pins that flow.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _ImageHoverProvider implements HoverProvider {
  const _ImageHoverProvider();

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
  testWidgets('hover markdown images render as accessible image rows', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: const _ImageHoverProvider(),
    );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
    final Finder images = find.byType(Image);
    expect(images, findsOneWidget);
    final Image image = tester.widget<Image>(images);
    expect(image.image, isA<NetworkImage>());
    expect(
      (image.image as NetworkImage).url,
      'https://example.com/diagram.png',
    );
    expect(image.semanticLabel, 'diagram');
  });

  testWidgets('a hover without images renders no image rows', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _RangedHover('plain hover'),
    );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('a titled image markdown still yields its image row only', (
    WidgetTester tester,
  ) async {
    // `image rendering conforms to default` (`markdownRenderer.test.ts:
    // 187-197`): `![image](url 'caption')` carries an optional title; the
    // port's `<img>` row is extracted for the titled form too, and the span
    // text keeps no image markup (`renderImage`, `markdownRenderer.ts:
    // 95-113` paints no text).
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: const _RangedHover(
        'see ![diagram](https://example.com/diagram.png "caption") below',
      ),
    );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: service)),
    );
    await tester.pump();
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
    final Finder images = find.byType(Image);
    expect(images, findsOneWidget);
    final Image image = tester.widget<Image>(images);
    expect(
      (image.image as NetworkImage).url,
      'https://example.com/diagram.png',
    );
    expect(image.semanticLabel, 'diagram');
    expect(find.textContaining('!['), findsNothing);
    expect(find.textContaining('caption'), findsNothing);
  });
}

class _RangedHover implements HoverProvider {
  const _RangedHover(this.contents);

  final String contents;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: contents, range: Range(1, 1, 1, 10));
}
