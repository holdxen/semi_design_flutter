// Textual occurrence highlighting (`TextualDocumentHighlightProvider`) and the
// word-at-position rule shared with the word highlighter.
//
// Upstream registers the textual provider for every language, so plain word
// occurrences are highlighted even without a language provider. In merge mode
// (`occurrencesHighlightFromAllProviders`) upstream drops the textual provider
// as soon as another provider is registered.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements DocumentHighlightProvider {
  _Provider(this.result);

  final List<DocumentHighlight>? result;
  int calls = 0;

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return result;
  }
}

MonacoEditorController _controller({String text = 'foo bar\nfoo'}) =>
    MonacoEditorController(text: text, languageId: 'dart');

void main() {
  group('getWordAtPosition', () {
    test('matches the default word definition and inclusive end column', () {
      final Document model = Document.create('foo bar 3.14');
      addTearDown(model.dispose);
      expect(getWordAtPosition(model, const Position(1, 1))?.word, 'foo');
      expect(getWordAtPosition(model, const Position(1, 3))?.word, 'foo');
      // Column 4 is the trailing edge of "foo": upstream endColumn is inclusive.
      expect(
        getWordAtPosition(model, const Position(1, 4)),
        isA<WordAtPosition>()
            .having((WordAtPosition w) => w.word, 'word', 'foo')
            .having((WordAtPosition w) => w.startColumn, 'start', 1)
            .having((WordAtPosition w) => w.endColumn, 'end', 4),
      );
      // Column 5 is the leading edge of "bar".
      expect(getWordAtPosition(model, const Position(1, 5))?.word, 'bar');
      // Decimal numbers stay one word (upstream's first regex alternative).
      expect(getWordAtPosition(model, const Position(1, 10))?.word, '3.14');
    });

    // 1:1: `DEFAULT_WORD_REGEXP` (`wordHelper.ts:50`) is built from
    // `USUAL_WORD_SEPARATORS = '`~!@#$%^&*()-=+[{]}\\|;:\'",.<>/?'`, so braces
    // are separators: `{"a": 1}` must not treat `1}` as one word.
    test('upstream USUAL_WORD_SEPARATORS make braces word separators', () {
      final Document model = Document.create('{"a": 1}');
      addTearDown(model.dispose);
      // Inside the key string the braces/quotes delimit the word.
      expect(getWordAtPosition(model, const Position(1, 3))?.word, 'a');
      // The value's trailing brace is a separator, so the word is just `1`
      // (`{` `"` `a` `"` `:` ` ` `1` `}` -> `1` sits at column 7).
      final WordAtPosition? value =
          getWordAtPosition(model, const Position(1, 7));
      expect(value?.word, '1');
      expect(value?.startColumn, 7);
      expect(value?.endColumn, 8);
    });

    test('an opening brace starts a new word boundary', () {
      final Document model = Document.create('a{b');
      addTearDown(model.dispose);
      expect(getWordAtPosition(model, const Position(1, 1))?.word, 'a');
      expect(getWordAtPosition(model, const Position(1, 3))?.word, 'b');
    });

    test('returns null between words and on punctuation only', () {
      final Document model = Document.create('foo  bar\n...');
      addTearDown(model.dispose);
      // Column 5 sits between the two spaces.
      expect(getWordAtPosition(model, const Position(1, 5)), isNull);
      expect(getWordAtPosition(model, const Position(2, 2)), isNull);
      // A caret after the last character of a word belongs to that word
      // (inclusive end), while a punctuation-only line has no word at all.
      expect(getWordAtPosition(model, const Position(1, 9))?.word, 'bar');
      expect(getWordAtPosition(model, const Position(2, 4)), isNull);
    });

    test('honours a language wordPattern', () {
      final Document model = Document.create('foo-bar baz');
      addTearDown(model.dispose);
      expect(
        getWordAtPosition(
          model,
          const Position(1, 2),
          wordPattern: r'[a-z-]+',
        )?.word,
        'foo-bar',
      );
    });
  });

  group('DefaultTextualDocumentHighlightProvider', () {
    test('highlights every whole-word occurrence with kind text', () async {
      final Document model = Document.create('foo bar\nfoo foo foobar');
      addTearDown(model.dispose);
      final DefaultTextualDocumentHighlightProvider provider =
          const DefaultTextualDocumentHighlightProvider();
      final List<DocumentHighlight>? highlights = await provider
          .provideDocumentHighlights(
            model,
            const Position(1, 2),
            CancellationTokenSource().token,
          );
      expect(highlights!.map((DocumentHighlight h) => h.range), <Range>[
        Range(1, 1, 1, 4),
        Range(2, 1, 2, 4),
        Range(2, 5, 2, 8),
      ]);
      expect(
        highlights.map((DocumentHighlight h) => h.kind),
        everyElement(DocumentHighlightKind.text),
      );
    });

    test('is case-sensitive and returns empty without a word', () async {
      final Document model = Document.create('Foo  foo  FOO');
      addTearDown(model.dispose);
      final DefaultTextualDocumentHighlightProvider provider =
          const DefaultTextualDocumentHighlightProvider();
      final List<DocumentHighlight>? foo = await provider
          .provideDocumentHighlights(
            model,
            const Position(1, 7),
            CancellationTokenSource().token,
          );
      expect(foo!.single.range, Range(1, 6, 1, 9));
      final List<DocumentHighlight>? none = await provider
          .provideDocumentHighlights(
            model,
            const Position(1, 5),
            CancellationTokenSource().token,
          );
      expect(none, isEmpty);
    });
  });

  group('DocumentHighlightService with the textual fallback', () {
    test('no language provider => textual occurrences', () async {
      final DocumentHighlightService service = DocumentHighlightService();
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final List<DocumentHighlight> highlights = await service
          .provideHighlights(
            controller: controller,
            position: const Position(1, 2),
          );
      expect(highlights.map((DocumentHighlight h) => h.range), <Range>[
        Range(1, 1, 1, 4),
        Range(2, 1, 2, 4),
      ]);
    });

    test('default mode: a null language result falls through to textual, an '
        'empty list stops the search', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);

      final DocumentHighlightService nullService = DocumentHighlightService();
      final _Provider nullProvider = _Provider(null);
      nullService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: nullProvider,
        priority: 10,
      );
      final List<DocumentHighlight> fromNull = await nullService
          .provideHighlights(
            controller: controller,
            position: const Position(1, 2),
          );
      expect(nullProvider.calls, 1);
      expect(
        fromNull,
        isNotEmpty,
        reason: 'textual fallback answers after a null result',
      );

      final DocumentHighlightService emptyService = DocumentHighlightService();
      final _Provider emptyProvider = _Provider(const <DocumentHighlight>[]);
      emptyService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: emptyProvider,
        priority: 10,
      );
      expect(
        await emptyService.provideHighlights(
          controller: controller,
          position: const Position(1, 2),
        ),
        isEmpty,
      );
      expect(emptyProvider.calls, 1);
    });

    test('merge mode excludes the textual fallback when another provider '
        'exists', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final DocumentHighlightService service = DocumentHighlightService();
      final _Provider provider = _Provider(<DocumentHighlight>[
        DocumentHighlight(range: Range(1, 1, 1, 4)),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final List<DocumentHighlight> highlights = await service
          .provideHighlights(
            controller: controller,
            position: const Position(1, 2),
            mergeProviders: true,
          );
      expect(provider.calls, 1);
      expect(highlights.map((DocumentHighlight h) => h.range), <Range>[
        Range(1, 1, 1, 4),
      ], reason: 'the textual occurrence at 2:1 is not merged in');
    });

    test(
      'merge mode uses the textual fallback when it is the only provider',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final DocumentHighlightService service = DocumentHighlightService();
        final List<DocumentHighlight> highlights = await service
            .provideHighlights(
              controller: controller,
              position: const Position(1, 2),
              mergeProviders: true,
            );
        expect(highlights.map((DocumentHighlight h) => h.range), <Range>[
          Range(1, 1, 1, 4),
          Range(2, 1, 2, 4),
        ]);
      },
    );

    test('includeTextualProvider: false disables the fallback', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final DocumentHighlightService service = DocumentHighlightService(
        null,
        false,
      );
      expect(
        await service.provideHighlights(
          controller: controller,
          position: const Position(1, 2),
        ),
        isEmpty,
      );
      // A registered provider still works.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<DocumentHighlight>[
          DocumentHighlight(range: Range(1, 1, 1, 4)),
        ]),
      );
      expect(
        await service.provideHighlights(
          controller: controller,
          position: const Position(1, 2),
        ),
        hasLength(1),
      );
    });

    test(
      'the textual fallback follows the controller language wordPattern',
      () async {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()..register(
              'dash',
              const LanguageConfiguration(wordPattern: r'[a-z-]+'),
            );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo-bar baz',
          languageId: 'dash',
          languageConfigurations: registry,
        );
        addTearDown(controller.dispose);
        final List<DocumentHighlight> highlights = await controller
            .documentHighlightService
            .provideHighlights(
              controller: controller,
              position: const Position(1, 2),
            );
        expect(highlights.map((DocumentHighlight h) => h.range), <Range>[
          Range(1, 1, 1, 8),
        ]);
      },
    );
  });
}
