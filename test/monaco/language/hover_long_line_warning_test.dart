// `MarkdownHoverParticipant.computeSync` (`markdownHoverParticipant.ts:100-148`)
// pushes a synthetic hover part *before* any provider runs when the hover is
// anchored on a line that `editor.stopRenderingLineAfter` truncates and
// `editor.hover.showLongLineWarning` is on: "Rendering paused for long line
// for performance reasons. This can be configured via
// `editor.stopRenderingLineAfter`. [Don't Show Again](command:…)". This pins
// the port's service-layer injection and the "Don't Show Again" suppression.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _MarkerHoverProvider implements HoverProvider {
  const _MarkerHoverProvider();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => null;
}

MonacoEditorController _controller(
  String text, {
  int? stopRenderingLineAfter,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      extraOptions: stopRenderingLineAfter == null
          ? const <String, Object?>{}
          : <String, Object?>{'stopRenderingLineAfter': stopRenderingLineAfter},
    ),
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  test('a truncated line warns before the provider parts', () async {
    final MonacoEditorController controller = _controller(
      'aaaa bbbb cccc dddd eeee ffff gggg hhhh',
      stopRenderingLineAfter: 10,
    );
    final HoverService service = HoverService()..options = const MonacoHoverOptions();
    controller.setSelections(<Selection>[Selection(1, 20, 1, 20)]);

    final MonacoHover? hover = await service.provideHover(
      controller: controller,
      position: const Position(1, 20),
    );
    expect(hover, isNotNull);
    // The synthetic warning part is ordinal 0, before any provider part.
    expect(hover!.parts.first.contents, contains('Rendering paused'));
    expect(hover.parts.first.contents, contains('editor.stopRenderingLineAfter'));
    expect(hover.parts.first.contents, contains('[Don\'t Show Again]'));
    expect(hover.parts.first.copyContent, contains('Rendering paused'));
  });

  test('short lines produce no warning part', () async {
    final MonacoEditorController controller = _controller('short');
    final HoverService service = HoverService();
    controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
    final MonacoHover? hover = await service.provideHover(
      controller: controller,
      position: const Position(1, 1),
    );
    expect(hover, isNull);
  });

  test('Don\'t Show Again suppresses the warning', () async {
    final MonacoEditorController controller = _controller(
      'aaaa bbbb cccc dddd eeee ffff gggg hhhh',
      stopRenderingLineAfter: 10,
    );
    final HoverService service = HoverService()
      ..hideLongLineWarning();
    controller.setSelections(<Selection>[Selection(1, 20, 1, 20)]);
    final MonacoHover? hover = await service.provideHover(
      controller: controller,
      position: const Position(1, 20),
    );
    expect(hover, isNull);
  });
}
