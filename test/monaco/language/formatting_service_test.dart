import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _Provider implements DocumentFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async =>
      <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'FORMATTED'),
      ];
}

class _RangeProvider implements DocumentRangeFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  ) async =>
      <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 2, 1, 4), newText: 'X'),
      ];
}

class _FailingProvider implements DocumentFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async =>
      throw StateError('boom');
}

class _EmptyProvider implements DocumentFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async =>
      const <MonacoTextEdit>[];
}

void main() {
  test(
    'formatDocument selects the highest-priority provider and does not fall '
    'back when it throws',
    () async {
    final DocumentFormattingService service = DocumentFormattingService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FailingProvider(),
      priority: 10,
    );
    // Explicit low priority: on the candidate-scored path a default
    // (`priority: 0`) registration takes its selector score (10 for an exact
    // language match, `language_selector_score_test.dart` "legacy explicit
    // priority stays as the score when matched"), which would tie with the
    // priority-10 registration above and lose on registration order. The
    // assertion below still requires the priority-10 provider to be selected.
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
      priority: 1,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo', languageId: 'dart');
    final List<MonacoTextEdit>? edits =
        await service.provideFormatting(controller: controller);
    // Upstream `formatDocumentWithSelectedProvider` calls only the selected
    // provider; a failing selected provider yields no edits.
    expect(edits, isNull);
    controller.dispose();
  });

  test(
    'provideFormattingUntilResult falls back past a failing/empty provider',
    () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FailingProvider(),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _EmptyProvider(),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(),
      );
      final MonacoEditorController controller =
          MonacoEditorController(text: 'foo', languageId: 'dart');
      final List<MonacoTextEdit>? edits =
          await service.provideFormattingUntilResult(controller: controller);
      expect(edits!.single.newText, 'FORMATTED');
      controller.dispose();
    },
  );

  test('formatDocument command applies provider edits and is undoable', () async {
    final DocumentFormattingService service = DocumentFormattingService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
      languageId: 'dart',
      formattingService: service,
    );
    expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(controller.value, 'FORMATTED bar');
    controller.undo();
    expect(controller.value, 'foo bar');
    controller.dispose();
  });

  test('formatSelection command applies range provider edits', () async {
    final DocumentRangeFormattingService service =
        DocumentRangeFormattingService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _RangeProvider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
      languageId: 'dart',
      rangeFormattingService: service,
    );
    controller.setSelections(<Selection>[Selection(1, 2, 1, 4)]);
    expect(controller.executeCommand('editor.action.formatSelection'), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(controller.value, 'fX bar');
    controller.undo();
    expect(controller.value, 'foo bar');
    controller.dispose();
  });

  test('read-only blocks formatDocument', () async {
    final DocumentFormattingService service = DocumentFormattingService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
      languageId: 'dart',
      formattingService: service,
      options: MonacoEditorOptions(readOnly: true),
    );
    expect(controller.executeCommand('editor.action.formatDocument'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(controller.value, 'foo bar');
    controller.dispose();
  });

  test('no provider returns null', () async {
    final DocumentFormattingService service = DocumentFormattingService();
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo', languageId: 'dart');
    expect(await service.provideFormatting(controller: controller), isNull);
    controller.dispose();
  });
}
