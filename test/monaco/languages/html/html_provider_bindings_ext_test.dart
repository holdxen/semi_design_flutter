// Adapter tests for the completion/hover/formatting providers added in WP8-M:
// the pure HTML core results bound to the existing `CompletionService`,
// `HoverService`, `DocumentFormattingService`, `DocumentRangeFormattingService`
// and the controller's formatting commands.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'html_test_support.dart';

CancellationToken _activeToken() => CancellationTokenSource().token;

void main() {
  final HtmlLanguageService service = HtmlLanguageService();
  final CancellationToken token = _activeToken();

  group('completion conversion helpers', () {
    test('LSP kinds map to the existing CompletionItemKind', () {
      expect(
        htmlCompletionItemKind(HtmlCompletionItemKind.property),
        CompletionItemKind.property,
      );
      expect(
        htmlCompletionItemKind(HtmlCompletionItemKind.function),
        CompletionItemKind.function,
      );
      expect(
        htmlCompletionItemKind(HtmlCompletionItemKind.keyword),
        CompletionItemKind.keyword,
      );
      // Upstream attribute values use LSP `unit` (11); the existing interface
      // has no unit kind, so it maps to value (documented lossy adaptation).
      expect(
        htmlCompletionItemKind(HtmlCompletionItemKind.unit),
        CompletionItemKind.value,
      );
    });

    test('completion items keep label/insertText/range/documentation', () {
      final HtmlCompletionItem tagItem =
          service.completion('<div', const Position(1, 5)).items.firstWhere(
                (HtmlCompletionItem item) => item.label == 'div',
              );
      final CompletionItem converted = htmlToCompletionItem(tagItem);
      expect(converted.label, 'div');
      expect(converted.insertText, 'div');
      expect(converted.filterText, isNull);
      expect(converted.sortText, isNull);
      expect(converted.range, tagItem.textEdit.range);
      expect(converted.kind, CompletionItemKind.property);
      expect(converted.documentation, contains('The div element'));
      expect(converted.insertTextRules, CompletionItemInsertTextRule.none);
      expect(converted.insertAsSnippet, isFalse);
    });

    test('auto-close snippet keeps raw template with InsertAsSnippet rule', () {
      final HtmlCompletionItem item =
          service.completion('<div>', const Position(1, 6)).items.single;
      expect(item.label, '</div>');
      final CompletionItem converted = htmlToCompletionItem(item);
      expect(converted.insertText, r'$0</div>');
      expect(
        converted.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(converted.insertAsSnippet, isTrue);
      expect(converted.filterText, '</div>');
    });
  });

  group('HtmlCompletionProvider', () {
    test('feeds CompletionService with tag suggestions', () async {
      final CompletionService completion = CompletionService();
      completion.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: HtmlCompletionProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<div ',
        languageId: 'html',
      );
      final CompletionList? list = await completion.provideCompletions(
        controller: controller,
        position: const Position(1, 6),
      );
      expect(list, isNotNull);
      // Same item count as the captured `tag_open_with_space` case.
      final Map<String, dynamic> reference = referenceCase(
        'completion',
        'tag_open_with_space',
      );
      expect(
        list!.items,
        hasLength((reference['result']['items'] as List<dynamic>).length),
      );
      // Upstream `provideSuggestionItems` sorts the merged provider list, so
      // compare the label *sets* (the provider still returns every item).
      expect(
        list.items.map((CompletionItem item) => item.label).toSet(),
        ((reference['result']['items'] as List<dynamic>)
                .cast<Map<String, dynamic>>()
                .map((Map<String, dynamic> item) => item['label']))
            .toSet(),
      );
      expect(
        list.items.firstWhere((CompletionItem item) => item.label == 'style').kind,
        CompletionItemKind.value,
      );
      controller.dispose();
    });

    test('exposes Monaco HTML trigger characters', () {
      expect(
        HtmlCompletionProvider(service).triggerCharacters,
        htmlCompletionTriggerCharacters,
      );
      expect(
        htmlCompletionTriggerCharacters,
        <String>{'.', ':', '<', '"', '=', '/'},
      );
    });

    test('respects cancellation', () async {
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      final Document model = Document.create('<div ');
      expect(
        await HtmlCompletionProvider(service).provideCompletionItems(
          model,
          const Position(1, 6),
          source.token,
        ),
        isNull,
      );
    });

    test('forwards attributeDefaultValue', () async {
      final CompletionList? single = await HtmlCompletionProvider(
        service,
        options: const HtmlCompletionOptions(
          attributeDefaultValue: HtmlAttributeDefaultValue.singleQuotes,
        ),
      ).provideCompletionItems(
        Document.create('<div '),
        const Position(1, 6),
        token,
      );
      final CompletionItem classItem = single!.items.firstWhere(
        (CompletionItem item) => item.label == 'class',
      );
      expect(classItem.insertText, "class='\$1'");
      expect(
        classItem.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
    });
  });

  group('HtmlHoverProvider', () {
    test('feeds HoverService with the tag markdown and range', () async {
      final HoverService hover = HoverService();
      hover.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: HtmlHoverProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<div></div>',
        languageId: 'html',
      );
      final MonacoHover? result = await hover.provideHover(
        controller: controller,
        position: const Position(1, 3),
      );
      final Map<String, dynamic> reference = referenceCase(
        'hover',
        'tag_start_name',
      );
      final Map<String, dynamic> expected =
          reference['hover'] as Map<String, dynamic>;
      expect(result, isNotNull);
      expect(result!.contents, (expected['contents'] as Map<String, dynamic>)['value']);
      expect(rangeList(result.range!), expected['range']);
      controller.dispose();
    });

    test('returns null where upstream hovers nothing', () async {
      final HtmlHoverProvider provider = HtmlHoverProvider(service);
      expect(
        await provider.provideHover(
          Document.create('<div>x</div>'),
          const Position(1, 6),
          token,
        ),
        isNull,
      );
    });

    test('respects cancellation and documentation switches', () async {
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(
        await HtmlHoverProvider(service).provideHover(
          Document.create('<div></div>'),
          const Position(1, 3),
          source.token,
        ),
        isNull,
      );
      final MonacoHover? noDocumentation = await HtmlHoverProvider(
        service,
        options: const HtmlDocumentationOptions(documentation: false),
      ).provideHover(
        Document.create('<div></div>'),
        const Position(1, 3),
        token,
      );
      expect(noDocumentation!.contents, startsWith('[MDN Reference]('));
    });
  });

  group('formatting providers', () {
    test('DocumentFormattingProvider re-indents through the controller', () async {
      final DocumentFormattingService formatting = DocumentFormattingService();
      formatting.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: HtmlFormattingProvider(
          service,
          options: const HtmlFormatOptions(tabSize: 2, insertSpaces: true),
        ),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<div>\n<span>x</span>\n</div>',
        languageId: 'html',
        formattingService: formatting,
      );
      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await Future<void>.delayed(Duration.zero);
      // Same output as the captured `nested_indent` formatting case.
      final Map<String, dynamic> reference = referenceCase(
        'formatting',
        'nested_indent',
      );
      expect(
        controller.value,
        ((reference['edits'] as List<dynamic>).single
            as Map<String, dynamic>)['newText'],
      );
      controller.dispose();
    });

    test('DocumentRangeFormattingProvider edits only the selected range',
        () async {
      final DocumentRangeFormattingService formatting =
          DocumentRangeFormattingService();
      formatting.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: HtmlRangeFormattingProvider(
          service,
          options: const HtmlFormatOptions(tabSize: 2, insertSpaces: true),
        ),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<div>\n<span>x</span>\n</div>',
        languageId: 'html',
      );
      final List<MonacoTextEdit>? edits = await formatting.provideFormatting(
        controller: controller,
        range: Range(2, 1, 3, 1),
      );
      expect(edits, isNotNull);
      expect(edits, hasLength(1));
      final Map<String, dynamic> reference = referenceCase(
        'formatting',
        'whole_line_range_unindented',
      );
      expect(
        edits!.single.newText,
        ((reference['edits'] as List<dynamic>).single
            as Map<String, dynamic>)['newText'],
      );
      expect(
        rangeList(edits.single.range),
        ((reference['edits'] as List<dynamic>).single
            as Map<String, dynamic>)['range'],
      );
      controller.dispose();
    });

    test('formatting providers respect cancellation', () async {
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      final Document model = Document.create('<div>\n<span>x</span>\n</div>');
      expect(
        await HtmlFormattingProvider(service).provideDocumentFormattingEdits(
          model,
          source.token,
        ),
        isNull,
      );
      expect(
        await HtmlRangeFormattingProvider(service)
            .provideDocumentRangeFormattingEdits(
          model,
          Range(1, 1, 1, 2),
          source.token,
        ),
        isNull,
      );
    });
  });
}
