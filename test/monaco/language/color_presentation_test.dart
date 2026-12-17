// Color presentations and the color-provider chain, MON-F-09.
//
// Derived from upstream:
//  * `src/vs/editor/contrib/colorPicker/test/browser/defaultDocumentColorProvider.test.ts`
//    (rgb/hsl/hex labels and the alpha rules of issues #243746 / #256853);
//  * `src/vs/editor/contrib/colorPicker/browser/color.ts` (`getColorPresentations`
//    asks the provider that reported the color) and `_findColorData`
//    (`editor.defaultColorDecorators`: auto/always/never, provider ordering,
//    "provider returned an array" validity);
//  * `src/vs/editor/contrib/colorPicker/browser/defaultDocumentColorProvider.ts`
//    (each presentation carries a `textEdit` replacing the reported range).
//
// Expectations are taken from those sources, not from this port's code.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

final Range _range = Range(1, 1, 1, 10);

class _PlainProvider implements DocumentColorProvider {
  _PlainProvider(this.colors);

  final List<MonacoColorInformation> colors;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;
}

class _ThrowProvider implements DocumentColorProvider {
  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => throw StateError('provider failed');
}

class _PlainEmptyProvider implements DocumentColorProvider {
  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => const <MonacoColorInformation>[];
}

/// A language provider that also spells the color (the upstream single
/// `DocumentColorProvider` shape).
class _PresentationProvider
    implements DocumentColorProvider, ColorPresentationProvider {
  _PresentationProvider({
    this.colors = const <MonacoColorInformation>[],
    this.presentations,
    this.returnsNull = false,
  });

  final List<MonacoColorInformation> colors;
  final List<MonacoColorPresentation>? presentations;
  final bool returnsNull;

  /// Ranges the presentations were requested for (upstream passes the
  /// reported range through so the `textEdit` covers it).
  final List<Range> requestedRanges = <Range>[];

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;

  @override
  Future<List<MonacoColorPresentation>?> provideColorPresentations(
    Document model,
    MonacoColorInformation colorInfo,
    CancellationToken token,
  ) async {
    requestedRanges.add(colorInfo.range);
    return returnsNull ? null : presentations;
  }
}

MonacoEditorController _controller(String text) =>
    MonacoEditorController(text: text, languageId: 'css');

void main() {
  group('DefaultDocumentColorProvider presentations', () {
    const DefaultDocumentColorProvider provider =
        DefaultDocumentColorProvider();

    List<MonacoColorPresentation> presentationsFor(MonacoColor color) =>
        provider.provideColorPresentationsSync(
          MonacoColorInformation(range: _range, color: color),
        );

    test('should not include alpha channel when alpha is 1', () {
      final List<MonacoColorPresentation> opaquePresentations =
          presentationsFor(const MonacoColor(0xFFFF0000));
      expect(opaquePresentations[0].label, 'rgb(255, 0, 0)');
      expect(opaquePresentations[1].label, 'hsl(0, 100%, 50%)');
      expect(opaquePresentations[2].label, '#ff0000');
    });

    test('should include alpha channel when alpha is 0', () {
      final List<MonacoColorPresentation> transparentPresentations =
          presentationsFor(const MonacoColor(0x00000000));
      expect(transparentPresentations[0].label, 'rgba(0, 0, 0, 0)');
      expect(transparentPresentations[1].label, 'hsla(0, 0%, 0%, 0.00)');
      expect(transparentPresentations[2].label, '#00000000');
    });

    test('should include alpha channel when alpha is between 0 and 1', () {
      final List<MonacoColorPresentation> semiTransparentPresentations =
          presentationsFor(const MonacoColor(0xABAB0000));
      expect(semiTransparentPresentations[0].label, 'rgba(171, 0, 0, 0.67)');
      expect(semiTransparentPresentations[1].label, 'hsla(0, 100%, 34%, 0.67)');
      expect(semiTransparentPresentations[2].label, '#ab0000ab');
    });

    test(
      'issue #243746: opacity is preserved when switching to hex format',
      () {
        final List<MonacoColorPresentation> presentations = presentationsFor(
          const MonacoColor(0x80808080),
        );
        expect(presentations[2].label, '#80808080');
      },
    );

    test('issue #256853: fully opaque colors have no alpha suffix', () {
      final List<MonacoColorPresentation> presentations = presentationsFor(
        const MonacoColor(0xFF945CA6),
      );
      expect(presentations[2].label, '#945ca6');
    });

    test('each presentation replaces the reported range', () {
      final List<MonacoColorPresentation> presentations = presentationsFor(
        const MonacoColor(0xFF0000FF),
      );
      expect(presentations.length, 3);
      for (final MonacoColorPresentation presentation in presentations) {
        expect(presentation.textEdit, isNotNull);
        expect(presentation.textEdit!.range, _range);
        expect(
          presentation.textEdit!.newText,
          presentation.label,
          reason: 'upstream `textEdit: {range, text: label}`',
        );
      }
    });
  });

  group('DocumentColorService.provideColors (defaultColorDecorators)', () {
    test(
      'auto: a language provider that returns colors wins (default skipped)',
      () async {
        final DocumentColorService service = DocumentColorService();
        service.registerDefaultDocumentColorProvider();
        service.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: _PlainProvider(<MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(1, 1, 1, 4),
              color: const MonacoColor(0xFFFF0000),
            ),
          ]),
        );
        final MonacoEditorController controller = _controller(
          '#ff0000\n#00ff00',
        );
        addTearDown(controller.dispose);
        final List<MonacoColorInformation> colors = await service.provideColors(
          controller: controller,
        );
        expect(colors.length, 1);
        expect(colors.first.color, const MonacoColor(0xFFFF0000));
        expect(colors.first.provider, isA<_PlainProvider>());
      },
    );

    test(
      'auto: an empty array is still a valid provider (upstream Array.isArray)',
      () async {
        final DocumentColorService service = DocumentColorService();
        service.registerDefaultDocumentColorProvider();
        service.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: _PlainEmptyProvider(),
        );
        final MonacoEditorController controller = _controller('#ff0000');
        addTearDown(controller.dispose);
        expect(
          await service.provideColors(controller: controller),
          isEmpty,
          reason: 'the empty array from the language provider wins over auto',
        );
      },
    );

    test(
      'auto: default provider reports colors when nothing else does',
      () async {
        final DocumentColorService service = DocumentColorService();
        service.registerDefaultDocumentColorProvider();
        final MonacoEditorController controller = _controller(
          "#ff0000\nrgb(0, 255, 0)\nhsl(240, 100%, 50%)",
        );
        addTearDown(controller.dispose);
        final List<MonacoColorInformation> colors = await service.provideColors(
          controller: controller,
        );
        expect(colors.length, 3);
        expect(colors[0].color, const MonacoColor(0xFFFF0000));
        expect(colors[1].color, const MonacoColor(0xFF00FF00));
        expect(colors[2].color, const MonacoColor(0xFF0000FF));
        for (final MonacoColorInformation color in colors) {
          expect(color.provider, isA<DefaultDocumentColorProvider>());
        }
      },
    );

    test(
      'always: merges the default provider with language providers',
      () async {
        final DocumentColorService service = DocumentColorService();
        service.registerDefaultDocumentColorProvider();
        service.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: _PlainProvider(<MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(1, 1, 1, 4),
              color: const MonacoColor(0xFFFF0000),
            ),
          ]),
        );
        final MonacoEditorController controller = _controller('#00ff00');
        addTearDown(controller.dispose);
        final List<MonacoColorInformation> colors = await service.provideColors(
          controller: controller,
          defaultColorDecorators: MonacoDefaultColorDecorators.always,
        );
        expect(colors.map((MonacoColorInformation c) => c.color), <MonacoColor>[
          // Upstream loops the ordered providers from last to first, so the
          // lowest-priority (wildcard) provider reports first.
          const MonacoColor(0xFF00FF00),
          const MonacoColor(0xFFFF0000),
        ]);
      },
    );

    test('never: default provider colors are excluded', () async {
      final DocumentColorService service = DocumentColorService();
      service.registerDefaultDocumentColorProvider();
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      expect(
        await service.provideColors(
          controller: controller,
          defaultColorDecorators: MonacoDefaultColorDecorators.never,
        ),
        isEmpty,
      );
    });

    test(
      'providers that throw are skipped (default provider takes over)',
      () async {
        final DocumentColorService service = DocumentColorService();
        service.registerDefaultDocumentColorProvider();
        service.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: _ThrowProvider(),
        );
        final MonacoEditorController controller = _controller('#ff0000');
        addTearDown(controller.dispose);
        final List<MonacoColorInformation> colors = await service.provideColors(
          controller: controller,
        );
        expect(colors.length, 1);
        expect(colors.first.provider, isA<DefaultDocumentColorProvider>());
      },
    );

    test('disposing the default provider registration removes it', () async {
      final DocumentColorService service = DocumentColorService();
      final MonacoDisposable registration = service
          .registerDefaultDocumentColorProvider();
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      expect((await service.provideColors(controller: controller)).length, 1);
      registration();
      expect(await service.provideColors(controller: controller), isEmpty);
    });
  });

  group('DocumentColorService.provideColorPresentations', () {
    test('asks the language provider that reported the color', () async {
      final _PresentationProvider provider = _PresentationProvider(
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
        presentations: <MonacoColorPresentation>[
          MonacoColorPresentation(
            label: 'red',
            textEdit: MonacoTextEdit(range: Range(1, 1, 1, 8), newText: 'red'),
          ),
        ],
      );
      final DocumentColorService service = DocumentColorService();
      service.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final List<MonacoColorInformation> colors = await service.provideColors(
        controller: controller,
      );
      expect(colors.single.provider, same(provider));
      final List<MonacoColorPresentation> presentations = await service
          .provideColorPresentations(
            controller: controller,
            colorInfo: colors.single,
          );
      expect(presentations.single.label, 'red');
      expect(provider.requestedRanges.single, Range(1, 1, 1, 8));
    });

    test('an explicit provider overrides the reported one', () async {
      final _PresentationProvider reported = _PresentationProvider(
        presentations: <MonacoColorPresentation>[
          const MonacoColorPresentation(label: 'reported'),
        ],
      );
      final _PresentationProvider explicit = _PresentationProvider(
        presentations: <MonacoColorPresentation>[
          const MonacoColorPresentation(label: 'explicit'),
        ],
      );
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final List<MonacoColorPresentation> presentations = await service
          .provideColorPresentations(
            controller: controller,
            colorInfo: MonacoColorInformation(
              range: _range,
              color: const MonacoColor(0xFFFF0000),
              provider: reported,
            ),
            provider: explicit,
          );
      expect(presentations.single.label, 'explicit');
      expect(explicit.requestedRanges.single, _range);
    });

    test('falls back to the default presenter for a provider without presentations', () async {
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final List<MonacoColorPresentation> presentations = await service
          .provideColorPresentations(
            controller: controller,
            colorInfo: MonacoColorInformation(
              range: _range,
              color: const MonacoColor(0xFFFF0000),
              provider: _PlainProvider(const <MonacoColorInformation>[]),
            ),
          );
      expect(
        presentations.map((MonacoColorPresentation p) => p.label),
        <String>['rgb(255, 0, 0)', 'hsl(0, 100%, 50%)', '#ff0000'],
      );
    });

    test('no provider at all uses the default presenter', () async {
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final List<MonacoColorPresentation> presentations = await service
          .provideColorPresentations(
            controller: controller,
            colorInfo: MonacoColorInformation(
              range: _range,
              color: const MonacoColor(0xFF0000FF),
            ),
          );
      expect(
        presentations.map((MonacoColorPresentation p) => p.label),
        <String>['rgb(0, 0, 255)', 'hsl(240, 100%, 50%)', '#0000ff'],
      );
    });

    test('null presentations become an empty list (upstream || [])', () async {
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final List<MonacoColorPresentation> presentations = await service
          .provideColorPresentations(
            controller: controller,
            colorInfo: MonacoColorInformation(
              range: _range,
              color: const MonacoColor(0xFFFF0000),
              provider: _PresentationProvider(returnsNull: true),
            ),
          );
      expect(presentations, isEmpty);
    });
  });
}
