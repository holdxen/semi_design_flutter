import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

class _Provider implements InlineCompletionProvider {
  _Provider(this.text);
  final String text;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      InlineCompletionList(items: <MonacoInlineCompletion>[
        MonacoInlineCompletion(insertText: text),
      ]);
}

class _Failing implements InlineCompletionProvider {
  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      throw StateError('fail');
}

void main() {
  test('inline completion service returns the first non-empty provider', () async {
    final InlineCompletionService service = InlineCompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Failing(),
      priority: 10,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider('high'),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider('low'),
      priority: 1,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'pri', languageId: 'dart');
    final List<MonacoInlineCompletion> items =
        await service.provideCompletions(
      controller: controller,
      position: const Position(1, 4),
    );
    expect(items.single.insertText, 'high');
    controller.dispose();
  });
}
