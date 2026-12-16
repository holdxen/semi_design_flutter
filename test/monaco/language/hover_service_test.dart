import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

class _FixedHover implements HoverProvider {
  _FixedHover(this.contents);
  final String contents;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      MonacoHover(contents: contents);
}

class _FailingHover implements HoverProvider {
  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      throw StateError('provider failed');
}

void main() {
  test('hover service merges provider results by priority', () async {
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedHover('low'),
      priority: 1,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedHover('high'),
      priority: 10,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc', languageId: 'dart');
    final MonacoHover? hover = await service.provideHover(
      controller: controller,
      position: const Position(1, 1),
    );
    expect(hover!.contents, 'high\n\n---\n\nlow');
    controller.dispose();
  });

  test('a failing provider does not break the next provider', () async {
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FailingHover(),
      priority: 10,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedHover('ok'),
      priority: 1,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc', languageId: 'dart');
    final MonacoHover? hover = await service.provideHover(
      controller: controller,
      position: const Position(1, 1),
      token: CancellationTokenSource().token,
    );
    expect(hover!.contents, 'ok');
    controller.dispose();
  });
}
