import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/on_type_formatting.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _OnTypeProvider implements OnTypeFormattingEditProvider {
  _OnTypeProvider(
    this.autoFormatTriggerCharacters, {
    this.edits,
    this.onCall,
    this.throwError = false,
  });

  @override
  final List<String> autoFormatTriggerCharacters;

  final List<MonacoTextEdit>? edits;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;

  int calls = 0;
  Position? lastPosition;
  String? lastCh;
  MonacoFormattingOptions? lastOptions;

  @override
  Future<List<MonacoTextEdit>?> provideOnTypeFormattingEdits(
    Document model,
    Position position,
    String ch,
    MonacoFormattingOptions options,
    CancellationToken token,
  ) async {
    calls++;
    lastPosition = position;
    lastCh = ch;
    lastOptions = options;
    onCall?.call(token);
    if (throwError) throw StateError('on-type formatting failed');
    return edits;
  }
}

MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(text: 'if (a) {\n}', languageId: languageId);

void main() {
  group('OnTypeFormattingService', () {
    test('only the highest-priority provider is consulted and only for its '
        'trigger characters', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      final _OnTypeProvider low = _OnTypeProvider(
        <String>[';'],
        edits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'LOW'),
        ],
      );
      final _OnTypeProvider high = _OnTypeProvider(
        <String>[';'],
        edits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'HIGH'),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: low,
        // Explicit low priority: a default (`priority: 0`) registration takes
        // its selector score (10 for an exact language match) on the
        // candidate-scored path, which would outrank `high`'s priority 5.
        priority: 1,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: high,
        priority: 5,
      );
      expect(service.triggerCharactersFor('dart'), <String>[';']);
      final MonacoEditorController controller = _controller();

      final List<MonacoTextEdit>? edits = await service.provideFormatting(
        controller: controller,
        position: const Position(1, 8),
        ch: ';',
      );
      expect(edits!.single.newText, 'HIGH');
      expect(low.calls, 0);
      expect(high.calls, 1);

      // `}` is only in the lower-priority provider's trigger list; upstream
      // reads `providers[0].autoFormatTriggerCharacters` and does not fall
      // back, so nothing is produced and no provider is called.
      final int highCallsBefore = high.calls;
      expect(
        await service.provideFormatting(
          controller: controller,
          position: const Position(1, 8),
          ch: '}',
        ),
        isNull,
      );
      expect(high.calls, highCallsBefore);
      expect(low.calls, 0);
      controller.dispose();
    });

    test('forwards position, character and formatting options', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      final _OnTypeProvider provider = _OnTypeProvider(
        <String>[';'],
        edits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'x'),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      const MonacoFormattingOptions options = MonacoFormattingOptions(
        tabSize: 2,
        insertSpaces: false,
      );
      final List<MonacoTextEdit>? edits = await service.provideFormatting(
        controller: controller,
        position: const Position(1, 8),
        ch: ';',
        options: options,
      );
      expect(edits, isNotNull);
      expect(provider.lastPosition, const Position(1, 8));
      expect(provider.lastCh, ';');
      expect(provider.lastOptions, same(options));
      expect(provider.lastOptions!.tabSize, 2);
      expect(provider.lastOptions!.insertSpaces, isFalse);
      controller.dispose();
    });

    test('default options use editor defaults', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      final _OnTypeProvider provider = _OnTypeProvider(
        <String>[';'],
        edits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'x'),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      await service.provideFormatting(
        controller: controller,
        position: const Position(1, 8),
        ch: ';',
      );
      expect(provider.lastOptions!.tabSize, 4);
      expect(provider.lastOptions!.insertSpaces, isTrue);
      controller.dispose();
    });

    test('failing provider yields no edits and is not replaced by a lower '
        'priority provider', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      final _OnTypeProvider fallback = _OnTypeProvider(
        <String>[';'],
        edits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'fallback'),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _OnTypeProvider(<String>[';'], throwError: true),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fallback,
        // Explicit low priority (see the `low` registration above): keeps the
        // throwing priority-5 provider first on the candidate-scored path too.
        priority: 1,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideFormatting(
          controller: controller,
          position: const Position(1, 8),
          ch: ';',
        ),
        isNull,
      );
      expect(fallback.calls, 0);
      controller.dispose();
    });

    test('null or empty edits yield null', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _OnTypeProvider(<String>[';'], edits: null),
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideFormatting(
          controller: controller,
          position: const Position(1, 8),
          ch: ';',
        ),
        isNull,
      );
      final OnTypeFormattingService emptyService = OnTypeFormattingService();
      emptyService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _OnTypeProvider(<String>[
          ';',
        ], edits: const <MonacoTextEdit>[]),
      );
      expect(
        await emptyService.provideFormatting(
          controller: controller,
          position: const Position(1, 8),
          ch: ';',
        ),
        isNull,
      );
      controller.dispose();
    });

    test('language selectors and provider disposal are honored', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      final _OnTypeProvider jsonProvider = _OnTypeProvider(
        <String>[';'],
        edits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'json'),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: jsonProvider,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideFormatting(
          controller: controller,
          position: const Position(1, 8),
          ch: ';',
        ),
        isNull,
      );
      expect(jsonProvider.calls, 0);
      expect(service.triggerCharactersFor('dart'), isEmpty);

      final MonacoDisposable disposeHigh = service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _OnTypeProvider(<String>[';']),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _OnTypeProvider(<String>['}', '\n']),
      );
      expect(service.triggerCharactersFor('dart'), <String>[';']);
      disposeHigh();
      expect(service.triggerCharactersFor('dart'), <String>['}', '\n']);
      controller.dispose();
    });

    test('cancelled token skips providers and drops in-flight edits', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      final _OnTypeProvider provider = _OnTypeProvider(
        <String>[';'],
        edits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'x'),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();

      final CancellationTokenSource cancelled = CancellationTokenSource()
        ..cancel();
      expect(
        await service.provideFormatting(
          controller: controller,
          position: const Position(1, 8),
          ch: ';',
          token: cancelled.token,
        ),
        isNull,
      );
      expect(provider.calls, 0);

      final OnTypeFormattingService cancelling = OnTypeFormattingService();
      final CancellationTokenSource source = CancellationTokenSource();
      cancelling.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _OnTypeProvider(
          <String>[';'],
          edits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 1, 1, 2), newText: 'x'),
          ],
          onCall: (CancellationToken token) => source.cancel(),
        ),
      );
      expect(
        await cancelling.provideFormatting(
          controller: controller,
          position: const Position(1, 8),
          ch: ';',
          token: source.token,
        ),
        isNull,
      );
      controller.dispose();
    });
  });
}
