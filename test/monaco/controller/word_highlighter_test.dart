// Word highlighter (`contrib/wordHighlighter/browser/wordHighlighter.ts`).
//
// The controller queries its `DocumentHighlightService` on cursor/selection
// changes, exposes the resulting `highlights` to the widget, and provides the
// `next`/`prev`/`trigger` commands. Upstream behaviours pinned here:
//   * only the primary cursor's word is highlighted (multi-cursor cursors are
//     ignored, as `editor.getSelection()` is used upstream);
//   * the selection must stay inside one word on one line;
//   * moving onto an already highlighted occurrence keeps the decorations and
//     does not call the providers again;
//   * content edits and `occurrencesHighlight: 'off'` clear the highlights;
//   * `occurrencesHighlightFromAllProviders` selects merge mode.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/word_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

typedef _HighlightHandler = Future<List<DocumentHighlight>?> Function(
  Document model,
  Position position,
  CancellationToken token,
);

class _Provider implements DocumentHighlightProvider {
  _Provider(this.handler, {this.priority = 0});

  final _HighlightHandler handler;
  final int priority;
  int calls = 0;
  Position? lastPosition;
  final List<CancellationToken> tokens = <CancellationToken>[];

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    calls++;
    lastPosition = position;
    tokens.add(token);
    return handler(model, position, token);
  }
}

List<DocumentHighlight> _hl(
  List<Range> ranges, {
  DocumentHighlightKind kind = DocumentHighlightKind.text,
}) => <DocumentHighlight>[
  for (final Range range in ranges) DocumentHighlight(range: range, kind: kind),
];

MonacoEditorController _controller({
  String text = 'foo bar\nfoo foo',
  MonacoEditorOptions? options,
  DocumentHighlightService? service,
}) => MonacoEditorController(
  text: text,
  languageId: 'dart',
  options: options,
  documentHighlightService: service,
);

Iterable<Range> _ranges(MonacoEditorController controller) =>
    controller.wordHighlights.map((DocumentHighlight h) => h.range);

void main() {
  setUp(WordHighlighterRegistry.resetForTesting);
  tearDown(WordHighlighterRegistry.resetForTesting);

  group('cursor word highlighting', () {
    test('highlights every occurrence of the word under the cursor', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;

      expect(_ranges(controller), <Range>[
        Range(1, 1, 1, 4),
        Range(2, 1, 2, 4),
        Range(2, 5, 2, 8),
      ]);
      expect(
        controller.wordHighlights.map((DocumentHighlight h) => h.kind),
        everyElement(DocumentHighlightKind.text),
      );
      expect(controller.hasWordHighlights, isTrue);
      expect(controller.wordHighlighter.currentWord, 'foo');
      expect(controller.wordHighlighter.currentWordRange, Range(1, 1, 1, 4));
    });

    test('a caret at the end of a word still highlights that word', () async {
      final MonacoEditorController controller = _controller(text: 'foo bar');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        // Column 4 is the trailing edge of "foo" (upstream endColumn is
        // inclusive).
        Selection.collapsed(const Position(1, 4)),
      ]);
      await controller.wordHighlighter.settled;
      expect(_ranges(controller), <Range>[Range(1, 1, 1, 4)]);
      expect(controller.wordHighlighter.currentWord, 'foo');
    });

    test('moving to another word replaces the highlights', () async {
      final MonacoEditorController controller = _controller(
        text: 'foo bar foo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(_ranges(controller), <Range>[
        Range(1, 1, 1, 4),
        Range(1, 9, 1, 12),
      ]);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);
      await controller.wordHighlighter.settled;
      expect(_ranges(controller), <Range>[Range(1, 5, 1, 8)]);
      expect(controller.wordHighlighter.currentWord, 'bar');
    });

    test('caret between words (whitespace) clears the highlights', () async {
      final MonacoEditorController controller = _controller(text: 'foo  bar');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.hasWordHighlights, isTrue);

      // Column 5 sits between the two spaces: no word touches it.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.wordHighlights, isEmpty);
      expect(controller.hasWordHighlights, isFalse);
      expect(controller.wordHighlighter.currentWord, isNull);
    });

    test('punctuation-only positions do not highlight', () async {
      final MonacoEditorController controller = _controller(text: '... foo');
      addTearDown(controller.dispose);
      final _Provider provider = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            _hl(<Range>[Range(1, 1, 1, 4)]),
      );
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.wordHighlights, isEmpty);
      expect(provider.calls, 0, reason: 'no word => no provider request');
    });

    test(
      'selection inside a word highlights it and queries at the active end',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'foo bar foo',
        );
        addTearDown(controller.dispose);
        final _Provider provider = _Provider(
          (Document model, Position position, CancellationToken token) async =>
              _hl(<Range>[Range(1, 1, 1, 4), Range(1, 9, 1, 12)]),
          priority: 10,
        );
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        controller.setSelections(<Selection>[Selection(1, 2, 1, 3)]);
        await controller.wordHighlighter.settled;
        expect(provider.lastPosition, const Position(1, 3));
        expect(_ranges(controller), <Range>[
          Range(1, 1, 1, 4),
          Range(1, 9, 1, 12),
        ]);
      },
    );

    test('selection spanning beyond the word clears highlights', () async {
      final MonacoEditorController controller = _controller(
        text: 'foo bar foo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.hasWordHighlights, isTrue);

      // "oo b" starts inside "foo" and ends inside "bar": not one word.
      controller.setSelections(<Selection>[Selection(1, 2, 1, 6)]);
      await controller.wordHighlighter.settled;
      expect(controller.wordHighlights, isEmpty);
      expect(controller.hasWordHighlights, isFalse);
    });

    test('a multi-line selection clears highlights', () async {
      final MonacoEditorController controller = _controller(
        text: 'foo bar\nfoo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.hasWordHighlights, isTrue);

      controller.setSelections(<Selection>[Selection(1, 2, 2, 2)]);
      await controller.wordHighlighter.settled;
      expect(controller.wordHighlights, isEmpty);
    });

    test(
      'only the primary cursor drives the highlight (multi-cursor)',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'foo bar foo',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)),
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(_ranges(controller), <Range>[Range(1, 5, 1, 8)]);
        expect(controller.wordHighlighter.currentWord, 'bar');
      },
    );

    test(
      'uses the language wordPattern for the cursor word and occurrences',
      () async {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()..register(
              'dash',
              const LanguageConfiguration(wordPattern: r'[a-z-]+'),
            );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo-bar baz foo-bar',
          languageId: 'dash',
          languageConfigurations: registry,
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(controller.wordHighlighter.currentWord, 'foo-bar');
        expect(_ranges(controller), <Range>[
          Range(1, 1, 1, 8),
          Range(1, 13, 1, 20),
        ]);
      },
    );
  });

  group('provider semantics', () {
    test('an empty provider result clears the highlights', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _Provider empty = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            const <DocumentHighlight>[],
        priority: 10,
      );
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: empty,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(empty.calls, 1);
      expect(controller.wordHighlights, isEmpty);
      expect(controller.hasWordHighlights, isFalse);
    });

    test(
      'a null provider result falls back to the textual occurrences',
      () async {
        // Upstream always registers TextualDocumentHighlightProvider for '*',
        // so a language provider returning null is followed by the textual
        // fallback.
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        final _Provider empty = _Provider(
          (Document model, Position position, CancellationToken token) async =>
              null,
          priority: 10,
        );
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: empty,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(empty.calls, 1);
        expect(_ranges(controller), <Range>[
          Range(1, 1, 1, 4),
          Range(2, 1, 2, 4),
          Range(2, 5, 2, 8),
        ]);
      },
    );

    test('a failing provider falls back to the textual occurrences', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _Provider failing = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            throw StateError('provider failed'),
        priority: 10,
      );
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: failing,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(failing.calls, 1);
      expect(controller.hasWordHighlights, isTrue);
    });

    test('provider ranges and kinds are preserved', () async {
      final MonacoEditorController controller = _controller(
        text: 'foo bar foo',
      );
      addTearDown(controller.dispose);
      final List<DocumentHighlight> custom = <DocumentHighlight>[
        DocumentHighlight(
          range: Range(1, 1, 1, 4),
          kind: DocumentHighlightKind.write,
        ),
        DocumentHighlight(
          range: Range(1, 9, 1, 12),
          kind: DocumentHighlightKind.read,
        ),
      ];
      final _Provider provider = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            custom,
        priority: 10,
      );
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.wordHighlights, custom);
      expect(
        controller.wordHighlights.map((DocumentHighlight h) => h.kind),
        <DocumentHighlightKind>[
          DocumentHighlightKind.write,
          DocumentHighlightKind.read,
        ],
      );
    });

    test(
      'merge mode is selected by occurrencesHighlightFromAllProviders',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'foo bar foo',
        );
        addTearDown(controller.dispose);
        final _Provider high = _Provider(
          (Document model, Position position, CancellationToken token) async =>
              _hl(<Range>[Range(1, 1, 1, 4)]),
          priority: 5,
        );
        final _Provider low = _Provider(
          (Document model, Position position, CancellationToken token) async =>
              _hl(<Range>[Range(1, 1, 1, 4), Range(1, 9, 1, 12)]),
          priority: 1,
        );
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: low,
          priority: low.priority,
        );
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: high,
          priority: high.priority,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        // Default: first non-null provider wins.
        expect(_ranges(controller), <Range>[Range(1, 1, 1, 4)]);
        expect(low.calls, 0);

        controller.options = controller.options.copyWith(
          extraOptions: <String, Object?>{
            'occurrencesHighlightFromAllProviders': true,
          },
        );
        await controller.wordHighlighter.settled;
        expect(_ranges(controller), <Range>[
          Range(1, 1, 1, 4),
          Range(1, 9, 1, 12),
        ]);
        expect(low.calls, 1);
        expect(high.calls, 2);
      },
    );

    test('a provider for another language is ignored', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _Provider other = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            _hl(<Range>[Range(1, 1, 1, 4)]),
        priority: 99,
      );
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: other,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(other.calls, 0);
      expect(
        controller.hasWordHighlights,
        isTrue,
        reason: 'the textual fallback still matches dart',
      );
    });
  });

  group('options', () {
    test(
      'occurrencesHighlight off disables querying and clears decorations',
      () async {
        final _Provider provider = _Provider(
          (Document model, Position position, CancellationToken token) async =>
              _hl(<Range>[Range(1, 1, 1, 4)]),
          priority: 10,
        );
        final MonacoEditorController controller = _controller(
          options: MonacoEditorOptions(
            extraOptions: const <String, Object?>{
              'occurrencesHighlight': 'off',
            },
          ),
        );
        addTearDown(controller.dispose);
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(provider.calls, 0);
        expect(controller.wordHighlights, isEmpty);

        await controller.refreshWordHighlights();
        expect(provider.calls, 0, reason: 'trigger is a no-op while off');

        // Switching back to singleFile makes the current cursor highlight.
        controller.options = controller.options.copyWith(
          extraOptions: <String, Object?>{'occurrencesHighlight': 'singleFile'},
        );
        await controller.wordHighlighter.settled;
        expect(provider.calls, 1);
        expect(_ranges(controller), <Range>[Range(1, 1, 1, 4)]);

        // Turning it off again removes the decorations.
        controller.options = controller.options.copyWith(
          extraOptions: <String, Object?>{'occurrencesHighlight': 'off'},
        );
        await controller.wordHighlighter.settled;
        expect(controller.wordHighlights, isEmpty);
        expect(controller.hasWordHighlights, isFalse);
      },
    );

    test('multiFile behaves like singleFile within one editor', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      controller.options = controller.options.copyWith(
        extraOptions: const <String, Object?>{'occurrencesHighlight': 'off'},
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.wordHighlights, isEmpty);

      controller.options = controller.options.copyWith(
        extraOptions: const <String, Object?>{
          'occurrencesHighlight': 'multiFile',
        },
      );
      await controller.wordHighlighter.settled;
      expect(controller.hasWordHighlights, isTrue);
      expect(_ranges(controller), contains(Range(1, 1, 1, 4)));
    });

    test(
      'occurrencesHighlightDelay defers rendering until the delay elapses',
      () async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        controller.options = controller.options.copyWith(
          extraOptions: const <String, Object?>{
            'occurrencesHighlightDelay': 20,
          },
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        // The query is in flight; nothing is rendered yet.
        expect(controller.wordHighlights, isEmpty);
        await controller.wordHighlighter.settled;
        expect(controller.hasWordHighlights, isTrue);
      },
    );

    test('unrelated option changes do not re-query', () async {
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final _Provider provider = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            _hl(<Range>[Range(1, 1, 1, 4)]),
        priority: 10,
      );
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(provider.calls, 1);
      controller.options = controller.options.copyWith(fontSize: 18);
      await controller.wordHighlighter.settled;
      expect(provider.calls, 1);
      expect(controller.hasWordHighlights, isTrue);
    });
  });

  group('cancellation and invalidation', () {
    test(
      'a superseded request is cancelled and its result is dropped',
      () async {
        final List<Completer<List<DocumentHighlight>?>> completers =
            <Completer<List<DocumentHighlight>?>>[];
        final _Provider provider = _Provider((
          Document model,
          Position position,
          CancellationToken token,
        ) {
          final Completer<List<DocumentHighlight>?> completer =
              Completer<List<DocumentHighlight>?>();
          completers.add(completer);
          return completer.future;
        }, priority: 10);
        final MonacoEditorController controller = _controller(text: 'foo bar');
        addTearDown(controller.dispose);
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(completers, hasLength(1));

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(completers, hasLength(2));
        expect(
          provider.tokens[0].isCancelled,
          isTrue,
          reason: 'the first request is cancelled when the word changes',
        );

        // The stale "foo" answer must not overwrite the current query.
        completers[0].complete(_hl(<Range>[Range(1, 1, 1, 4)]));
        await Future<void>.delayed(Duration.zero);
        expect(controller.wordHighlights, isEmpty);

        completers[1].complete(_hl(<Range>[Range(1, 5, 1, 8)]));
        await controller.wordHighlighter.settled;
        expect(_ranges(controller), <Range>[Range(1, 5, 1, 8)]);
        expect(controller.wordHighlighter.currentWord, 'bar');
      },
    );

    test(
      'a content change clears and invalidates an in-flight request',
      () async {
        final Completer<List<DocumentHighlight>?> completer =
            Completer<List<DocumentHighlight>?>();
        final _Provider provider = _Provider(
          (Document model, Position position, CancellationToken token) =>
              completer.future,
          priority: 10,
        );
        final MonacoEditorController controller = _controller(text: 'foo bar');
        addTearDown(controller.dispose);
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(provider.tokens, hasLength(1));

        controller.value = 'foo bar!';
        expect(controller.wordHighlights, isEmpty);
        expect(controller.hasWordHighlights, isFalse);
        expect(provider.tokens.first.isCancelled, isTrue);

        completer.complete(_hl(<Range>[Range(1, 1, 1, 4)]));
        await Future<void>.delayed(Duration.zero);
        expect(
          controller.wordHighlights,
          isEmpty,
          reason: 'the stale result is dropped after the content edit',
        );
      },
    );

    test(
      'stop clears highlights and invalidates an in-flight request',
      () async {
        final Completer<List<DocumentHighlight>?> completer =
            Completer<List<DocumentHighlight>?>();
        final _Provider provider = _Provider(
          (Document model, Position position, CancellationToken token) =>
              completer.future,
          priority: 10,
        );
        final MonacoEditorController controller = _controller(text: 'foo bar');
        addTearDown(controller.dispose);
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await Future<void>.delayed(Duration.zero);
        controller.stopWordHighlighting();
        expect(controller.hasWordHighlights, isFalse);
        expect(provider.tokens.first.isCancelled, isTrue);

        completer.complete(_hl(<Range>[Range(1, 1, 1, 4)]));
        await Future<void>.delayed(Duration.zero);
        expect(controller.wordHighlights, isEmpty);
      },
    );
  });

  group('content changes and refresh', () {
    test('a content edit clears the highlights', () async {
      final MonacoEditorController controller = _controller(
        text: 'foo bar foo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.hasWordHighlights, isTrue);

      controller.value = 'foo bar foo!';
      expect(controller.wordHighlights, isEmpty);
      expect(controller.hasWordHighlights, isFalse);
      expect(controller.wordHighlighter.currentWord, isNull);
      await controller.wordHighlighter.settled;
      expect(
        controller.wordHighlights,
        isEmpty,
        reason: 'a content edit alone does not re-query',
      );
    });

    test(
      'trigger re-queries at the current cursor after a content edit',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'foo bar foo',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        controller.value = 'foo bar foo foo';
        expect(controller.hasWordHighlights, isFalse);

        expect(
          controller.executeCommand('editor.action.wordHighlight.trigger'),
          isTrue,
        );
        await controller.wordHighlighter.settled;
        expect(_ranges(controller), <Range>[
          Range(1, 1, 1, 4),
          Range(1, 9, 1, 12),
          Range(1, 13, 1, 16),
        ]);
      },
    );

    test(
      'moving within an already highlighted occurrence does not re-query',
      () async {
        final _Provider provider = _Provider(
          (Document model, Position position, CancellationToken token) async =>
              _hl(<Range>[Range(1, 1, 1, 4), Range(1, 9, 1, 12)]),
          priority: 10,
        );
        final MonacoEditorController controller = _controller(
          text: 'foo bar foo',
        );
        addTearDown(controller.dispose);
        controller.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(provider.calls, 1);

        // Another occurrence of the same word is inside a stored decoration.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 10)),
        ]);
        await controller.wordHighlighter.settled;
        expect(provider.calls, 1);
        expect(_ranges(controller), <Range>[
          Range(1, 1, 1, 4),
          Range(1, 9, 1, 12),
        ]);

        // A different word is not highlighted, so the provider runs again.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)),
        ]);
        await controller.wordHighlighter.settled;
        expect(provider.calls, 2);
      },
    );
  });

  group('next / prev navigation', () {
    test('cycles the sorted occurrences and wraps around', () async {
      final _Provider provider = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            _hl(<Range>[
              Range(1, 9, 1, 12),
              Range(1, 1, 1, 4),
              Range(2, 1, 2, 4),
            ]),
        priority: 10,
      );
      final MonacoEditorController controller = _controller(
        text: 'foo bar foo\nfoo',
      );
      addTearDown(controller.dispose);
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(provider.calls, 1);

      expect(
        controller.executeCommand('editor.action.wordHighlight.next'),
        isTrue,
      );
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 9)),
      );

      controller.executeCommand('editor.action.wordHighlight.next');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
      );

      controller.executeCommand('editor.action.wordHighlight.next');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
        reason: 'next wraps from the last occurrence to the first',
      );

      controller.executeCommand('editor.action.wordHighlight.prev');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
        reason: 'prev wraps from the first occurrence to the last',
      );

      controller.executeCommand('editor.action.wordHighlight.prev');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 9)),
      );

      // Upstream ignores the position change caused by its own navigation:
      // no extra provider request and the decorations are unchanged.
      expect(provider.calls, 1);
      expect(controller.wordHighlights, hasLength(3));
      expect(controller.hasWordHighlights, isTrue);
    });

    test(
      'stay put and keep the command registered without highlights',
      () async {
        final MonacoEditorController controller = _controller(text: 'foo  bar');
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 5)),
        ]);
        await controller.wordHighlighter.settled;
        expect(controller.hasWordHighlights, isFalse);

        expect(
          controller.executeCommand('editor.action.wordHighlight.next'),
          isTrue,
        );
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 5)),
        );
        expect(
          controller.executeCommand('editor.action.wordHighlight.prev'),
          isTrue,
        );
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 5)),
        );
      },
    );

    test('a cursor outside every occurrence moves to an occurrence', () async {
      final _Provider provider = _Provider(
        (Document model, Position position, CancellationToken token) async =>
            _hl(<Range>[Range(1, 1, 1, 4), Range(1, 9, 1, 12)]),
        priority: 10,
      );
      final MonacoEditorController controller = _controller(
        text: 'foo bar foo',
      );
      addTearDown(controller.dispose);
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      // Move the caret outside both stored ranges; the provider still answers
      // with the same ranges, so the highlights remain while the caret is not
      // contained in any of them.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.wordHighlights, hasLength(2));
      // Upstream: index -1 => (index + 1) % length == 0, i.e. the first range.
      controller.executeCommand('editor.action.wordHighlight.next');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
    });
  });

  group('read-only', () {
    test(
      'highlighting and next/prev/trigger stay available on read-only models',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'foo bar foo',
          options: MonacoEditorOptions(readOnly: true),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(controller.hasWordHighlights, isTrue);

        expect(
          controller.executeCommand('editor.action.wordHighlight.next'),
          isTrue,
        );
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 9)),
        );
        expect(
          controller.executeCommand('editor.action.wordHighlight.prev'),
          isTrue,
        );
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 1)),
        );
        expect(
          controller.executeCommand('editor.action.wordHighlight.trigger'),
          isTrue,
        );
        await controller.wordHighlighter.settled;
        expect(controller.hasWordHighlights, isTrue);
        expect(controller.value, 'foo bar foo');
      },
    );
  });

  group('WordHighlighter state', () {
    test('settled completes for calls made when already on a word', () async {
      final MonacoEditorController controller = _controller(text: 'foo foo');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      // The initial cursor is already on the word: trigger forces a query.
      expect(controller.hasWordHighlights, isFalse);
      await controller.refreshWordHighlights();
      expect(controller.hasWordHighlights, isTrue);
      expect(controller.wordHighlighter, isA<WordHighlighter>());
      expect(controller.wordHighlights, hasLength(2));
    });

    test('stop and blur are equivalent ways to clear highlights', () async {
      final MonacoEditorController controller = _controller(text: 'foo foo');
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.hasWordHighlights, isTrue);
      controller.wordHighlighter.blur();
      expect(controller.hasWordHighlights, isFalse);
      expect(controller.wordHighlighter.currentWord, isNull);
    });
  });

  // `occurrencesHighlight: 'multiFile'` (wordHighlighter.ts
  // `getOtherModelsToHighlight` + `getOccurrencesAcrossMultipleModels`): the
  // editor that owns the query highlights the same word in the other
  // registered editors of the same URI scheme. `singleFile`/`off` never cross.
  group('multiFile', () {
    MonacoEditorOptions _occurrences(String value) => MonacoEditorOptions(
      extraOptions: <String, Object?>{'occurrencesHighlight': value},
    );

    test(
      'multiFile highlights the same word in the other registered editors',
      () async {
        final MonacoEditorController first = _controller(
          text: 'foo bar\nfoo foo',
          options: _occurrences('multiFile'),
        );
        final MonacoEditorController second = _controller(
          text: 'bar foo baz foo',
          options: _occurrences('multiFile'),
        );
        addTearDown(first.dispose);
        addTearDown(second.dispose);

        first.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await first.wordHighlighter.settled;

        expect(_ranges(first), <Range>[
          Range(1, 1, 1, 4),
          Range(2, 1, 2, 4),
          Range(2, 5, 2, 8),
        ]);
        // Upstream `renderDecorations` applies the per-model result to every
        // editor whose model is in the map, including the link-less second one.
        expect(_ranges(second), <Range>[
          Range(1, 5, 1, 8),
          Range(1, 13, 1, 16),
        ]);
        expect(second.wordHighlighter.currentWord, 'foo');
        expect(second.hasWordHighlights, isTrue);
      },
    );

    test(
      'singleFile does not highlight the other registered editors',
      () async {
        final MonacoEditorController first = _controller(text: 'foo bar');
        final MonacoEditorController second = _controller(text: 'foo baz');
        addTearDown(first.dispose);
        addTearDown(second.dispose);

        first.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await first.wordHighlighter.settled;

        expect(_ranges(first), <Range>[Range(1, 1, 1, 4)]);
        expect(second.wordHighlights, isEmpty);
      },
    );

    test('off does not highlight the other registered editors', () async {
      final MonacoEditorController first = _controller(
        text: 'foo bar',
        options: _occurrences('off'),
      );
      final MonacoEditorController second = _controller(
        text: 'foo baz',
        options: _occurrences('multiFile'),
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      first.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await first.wordHighlighter.settled;

      expect(first.wordHighlights, isEmpty);
      expect(second.wordHighlights, isEmpty);
    });

    test(
      'enabling and disabling multiFile adds and clears the other editors',
      () async {
        final MonacoEditorController first = _controller(text: 'foo foo');
        final MonacoEditorController second = _controller(text: 'foo bar');
        addTearDown(first.dispose);
        addTearDown(second.dispose);

        first.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await first.wordHighlighter.settled;
        expect(second.wordHighlights, isEmpty);

        // Upstream `onDidChangeConfiguration` case 'multiFile': `_run(true)`.
        first.options = first.options.copyWith(
          extraOptions: const <String, Object?>{
            'occurrencesHighlight': 'multiFile',
          },
        );
        await first.wordHighlighter.settled;
        expect(_ranges(first), <Range>[Range(1, 1, 1, 4), Range(1, 5, 1, 8)]);
        expect(_ranges(second), <Range>[Range(1, 1, 1, 4)]);

        // Case 'off': `_stopAll` removes the decorations of every editor.
        first.options = first.options.copyWith(
          extraOptions: const <String, Object?>{'occurrencesHighlight': 'off'},
        );
        await first.wordHighlighter.settled;
        expect(first.wordHighlights, isEmpty);
        expect(second.wordHighlights, isEmpty);
        expect(second.hasWordHighlights, isFalse);
      },
    );
  });

  // wordHighlighter.ts `moveNext` / `moveBack`: upstream sets the position,
  // calls `editor.revealRangeInCenterIfOutsideViewport(dest)` and announces
  // "`${lineContent}, ${newIndex + 1} of ${highlights.length} for
  // '${word.word}'`" through `aria.alert`.
  group('navigation reveal and announcement', () {
    test(
      'next reveals the destination and announces the upstream text',
      () async {
        final MonacoEditorController controller = _controller(
          text: 'foo bar\nfoo foo',
        );
        addTearDown(controller.dispose);
        final List<Range> revealed = <Range>[];
        final List<String> announced = <String>[];
        controller.onRevealWordHighlightInCenterIfOutsideViewport =
            revealed.add;
        controller.addAnnouncementListener(announced.add);

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        controller.wordHighlighter.moveNext();

        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(2, 1)),
        );
        expect(revealed, <Range>[Range(2, 1, 2, 4)]);
        expect(announced, <String>["foo foo, 2 of 3 for 'foo'"]);
      },
    );

    test('prev wraps to the last occurrence and announces its index', () async {
      final MonacoEditorController controller = _controller(
        text: 'foo bar\nfoo foo',
      );
      addTearDown(controller.dispose);
      final List<Range> revealed = <Range>[];
      final List<String> announced = <String>[];
      controller.onRevealWordHighlightInCenterIfOutsideViewport = revealed.add;
      controller.addAnnouncementListener(announced.add);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      controller.wordHighlighter.moveBack();

      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 5)),
      );
      expect(revealed, <Range>[Range(2, 5, 2, 8)]);
      expect(announced, <String>["foo foo, 3 of 3 for 'foo'"]);
    });

    test(
      'navigation without highlights reveals and announces nothing',
      () async {
        final MonacoEditorController controller = _controller(text: 'bar  baz');
        addTearDown(controller.dispose);
        final List<Range> revealed = <Range>[];
        final List<String> announced = <String>[];
        controller.onRevealWordHighlightInCenterIfOutsideViewport =
            revealed.add;
        controller.addAnnouncementListener(announced.add);

        controller.setSelections(<Selection>[
          // The second space (column 5) is outside both words.
          Selection.collapsed(const Position(1, 5)),
        ]);
        await controller.wordHighlighter.settled;
        controller.wordHighlighter.moveNext();

        expect(revealed, isEmpty);
        expect(announced, isEmpty);
      },
    );
  });
}
