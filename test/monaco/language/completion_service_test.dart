import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

class _Provider implements CompletionProvider {
  _Provider(this.labels, {this.incomplete = false});
  final List<String> labels;
  final bool incomplete;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      CompletionList(
        items: <CompletionItem>[
          for (final String label in labels) CompletionItem(label: label),
        ],
        isIncomplete: incomplete,
      );
}

class _FailingProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      throw StateError('boom');
}

void main() {
  test('completion service merges providers in priority order', () async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(<String>['low']),
      priority: 1,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(<String>['high'], incomplete: true),
      priority: 5,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'ab', languageId: 'dart');
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 2),
    );
    expect(list!.items.map((CompletionItem i) => i.label),
        <String>['high', 'low']);
    expect(list.isIncomplete, isTrue);
    controller.dispose();
  });

  test('failing completion provider is skipped', () async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FailingProvider(),
      priority: 10,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(<String>['ok']),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'ab', languageId: 'dart');
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 1),
    );
    expect(list!.items.single.label, 'ok');
    controller.dispose();
  });

  test('no matching provider returns null', () async {
    final CompletionService service = CompletionService();
    final MonacoEditorController controller =
        MonacoEditorController(text: 'ab', languageId: 'dart');
    expect(
      await service.provideCompletions(
        controller: controller,
        position: const Position(1, 1),
      ),
      isNull,
    );
    controller.dispose();
  });
}
