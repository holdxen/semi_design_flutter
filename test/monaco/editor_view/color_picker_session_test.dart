// Color picker editing session tests, MON-F-09.
//
// Derived from `contrib/colorPicker/browser/`:
//  * `colorPickerModel.ts` — `colorPresentations`/`presentationIndex`,
//    `selectNextColorPresentation` (cycle, flush and announce),
//    `guessColorPresentation` (exact label, then the text before `(` as prefix)
//    and `flushColor` firing `onColorFlushed`;
//  * `colorPickerParticipantUtils.ts` — `createColorHover` asks the provider
//    that reported the color, `updateEditorModel` writes the selected
//    presentation's `textEdit` plus `additionalTextEdits` over the tracked
//    range, `updateColorPresentations` refreshes labels when the color changes;
//  * `hoverColorPickerParticipant.ts` / `standaloneColorPickerParticipant.ts`
//    — the hover picker edits live on flush, the standalone picker edits once
//    through `insertColor`;
//  * the overlay contract in `color_picker.dart` — Cancel/Escape/outside click
//    close without editing, so live edits are restored; read-only editors
//    refuse the edit (`editor.action.applyTextEdits`).
//
// Expectations are taken from those sources, not from this port's code.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/color_picker_session.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _PresentationProvider
    implements DocumentColorProvider, ColorPresentationProvider {
  _PresentationProvider(this.presentations);

  final List<MonacoColorPresentation>? presentations;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => const <MonacoColorInformation>[];

  @override
  Future<List<MonacoColorPresentation>?> provideColorPresentations(
    Document model,
    MonacoColorInformation colorInfo,
    CancellationToken token,
  ) async => presentations;
}

MonacoEditorController _controller(String text, {bool readOnly = false}) =>
    MonacoEditorController(
      text: text,
      languageId: 'css',
      options: readOnly
          ? MonacoEditorOptions(readOnly: true)
          : MonacoEditorOptions(),
    );

ColorPickerSession _sessionFor(
  MonacoEditorController controller,
  Range range, {
  String? originalText,
  MonacoColor? color,
  DocumentColorProvider? provider,
  DocumentColorService? service,
  bool live = true,
}) {
  final String text = originalText ?? controller.model.getValueInRange(range);
  final MonacoColor initialColor =
      color ?? (MonacoColorFormat.parse(text) ?? const MonacoColor(0xFF000000));
  return ColorPickerSession(
    controller: controller,
    range: range,
    originalColor: initialColor,
    originalText: text,
    provider: provider,
    documentColorService: service,
    live: live,
  );
}

List<String> _labels(ColorPickerSession session) => <String>[
  for (final MonacoColorPresentation p in session.presentations) p.label,
];

void main() {
  group('presentations', () {
    test('open guesses the presentation matching the original text', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      expect(_labels(session), <String>[
        'rgb(255, 0, 0)',
        'hsl(0, 100%, 50%)',
        '#ff0000',
      ]);
      expect(session.presentationIndex, 2, reason: 'exact hex label match');
      expect(session.presentation!.label, '#ff0000');
    });

    test('open guesses rgb/hsl from the original text', () async {
      for (final (String text, int index) in <(String, int)>[
        ('rgb(255, 0, 0)', 0),
        ('rgba(255, 0, 0, 1)', 0),
        ('hsl(0, 100%, 50%)', 1),
      ]) {
        final MonacoEditorController controller = _controller(text);
        addTearDown(controller.dispose);
        final ColorPickerSession session = _sessionFor(
          controller,
          Range(1, 1, 1, text.length + 1),
          originalText: text,
          color: const MonacoColor(0xFFFF0000),
        );
        await session.open();
        expect(session.presentationIndex, index, reason: text);
      }
    });

    test(
      'guess falls back to the label sharing the original text prefix',
      () async {
        final MonacoEditorController controller = _controller(
          'hsl(10, 20%, 30%)',
        );
        addTearDown(controller.dispose);
        final ColorPickerSession session = _sessionFor(
          controller,
          Range(1, 1, 1, 18),
          color: const MonacoColor(0xFFFF0000),
        );
        await session.open();
        // No exact label match; the text before `(` is `hsl`, which prefixes
        // the hsl label (`guessColorPresentation`).
        expect(session.presentationIndex, 1);
      },
    );

    test('no prefix match keeps the initial presentation', () async {
      final MonacoEditorController controller = _controller('var(--c)');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 10),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      expect(session.presentationIndex, 0);
    });

    test(
      'the provider that reported the color supplies presentations',
      () async {
        final DocumentColorService service = DocumentColorService();
        final _PresentationProvider provider = _PresentationProvider(
          <MonacoColorPresentation>[
            MonacoColorPresentation(
              label: 'var(--brand)',
              textEdit: MonacoTextEdit(
                range: Range(1, 1, 1, 8),
                newText: 'var(--brand)',
              ),
            ),
          ],
        );
        service.registry.register(
          selector: const LanguageSelector.language('css'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller('#ff0000');
        addTearDown(controller.dispose);
        final ColorPickerSession session = _sessionFor(
          controller,
          Range(1, 1, 1, 8),
          provider: provider,
          service: service,
          color: const MonacoColor(0xFFFF0000),
        );
        await session.open();
        expect(_labels(session), <String>['var(--brand)']);
        expect(session.presentationIndex, 0);
      },
    );
  });

  group('live edits (hover picker)', () {
    test('setColor refreshes labels without editing the document', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      await session.setColor(const MonacoColor(0xFF00FF00));
      expect(_labels(session), <String>[
        'rgb(0, 255, 0)',
        'hsl(120, 100%, 50%)',
        '#00ff00',
      ]);
      expect(controller.model.getValue(), '#ff0000');
      expect(session.hasLiveEdits, isFalse);
    });

    test(
      'flushColor writes the selected presentation (updateEditorModel)',
      () async {
        final MonacoEditorController controller = _controller('#ff0000');
        addTearDown(controller.dispose);
        final ColorPickerSession session = _sessionFor(
          controller,
          Range(1, 1, 1, 8),
          color: const MonacoColor(0xFFFF0000),
        );
        await session.open();
        expect(session.presentationIndex, 2);
        expect(await session.flushColor(), isTrue);
        expect(controller.model.getValue(), '#ff0000');
        await session.setColor(const MonacoColor(0xFF0000FF));
        expect(await session.flushColor(), isTrue);
        expect(controller.model.getValue(), '#0000ff');
        expect(session.range, Range(1, 1, 1, 8));
        expect(session.hasLiveEdits, isTrue);
      },
    );

    test('selectNextColorPresentation cycles and edits', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      // Hex is selected (index 2); cycling wraps to rgb.
      expect(await session.selectNextPresentation(), isTrue);
      expect(session.presentationIndex, 0);
      expect(controller.model.getValue(), 'rgb(255, 0, 0)');
      expect(session.range, Range(1, 1, 1, 15), reason: '14 characters');
      // rgb -> hsl.
      expect(await session.selectNextPresentation(), isTrue);
      expect(session.presentationIndex, 1);
      expect(controller.model.getValue(), 'hsl(0, 100%, 50%)');
      expect(session.range, Range(1, 1, 1, 18));
    });

    test('presentation index stays when the refreshed labels allow it', () async {
      final MonacoEditorController controller = _controller(
        'hsl(0, 100%, 50%)',
      );
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 18),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      expect(session.presentationIndex, 1);
      await session.setColor(const MonacoColor(0xFF0000FF));
      // The upstream setter only resets to 0 when the index fell out of range.
      expect(session.presentationIndex, 1);
      expect(session.presentation!.label, 'hsl(240, 100%, 50%)');
    });

    test('additionalTextEdits are applied with the main edit', () async {
      final MonacoEditorController controller = _controller('color: #ff0000;');
      addTearDown(controller.dispose);
      final Range colorRange = Range(1, 8, 1, 15);
      final _PresentationProvider provider = _PresentationProvider(
        <MonacoColorPresentation>[
          MonacoColorPresentation(
            label: '#00ff00',
            textEdit: MonacoTextEdit(range: colorRange, newText: '#00ff00'),
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(
                range: Range(1, 1, 1, 1),
                newText: '--brand: #00ff00;\n',
              ),
            ],
          ),
        ],
      );
      final DocumentColorService service = DocumentColorService();
      service.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: provider,
      );
      final ColorPickerSession session = _sessionFor(
        controller,
        colorRange,
        provider: provider,
        service: service,
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      expect(await session.flushColor(), isTrue);
      expect(controller.model.getValue(), '--brand: #00ff00;\ncolor: #00ff00;');
      // The tracked range grows only by the insertion before it.
      expect(session.range, Range(2, 8, 2, 15));
    });

    test('resetToOriginal restores the color and flushes it', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      await session.setColor(const MonacoColor(0xFF00FF00));
      await session.flushColor();
      // The selected presentation stays hex across the color change
      // (`colorPresentations` setter keeps the index), so the flush writes it.
      expect(controller.model.getValue(), '#00ff00');
      expect(await session.resetToOriginal(), isTrue);
      expect(session.color, const MonacoColor(0xFFFF0000));
      expect(controller.model.getValue(), '#ff0000');
    });

    test('onColorFlushed reports the flushed color', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      final List<MonacoColor> flushed = <MonacoColor>[];
      session.onColorFlushed = flushed.add;
      await session.open();
      await session.flushColor();
      expect(flushed, <MonacoColor>[const MonacoColor(0xFFFF0000)]);
    });
  });

  group('cancel and read-only', () {
    test('cancel restores the original text after live edits', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      await session.setColor(const MonacoColor(0xFF0000FF));
      await session.flushColor();
      expect(controller.model.getValue(), '#0000ff');
      expect(session.color, const MonacoColor(0xFF0000FF));
      await session.cancel();
      expect(controller.model.getValue(), '#ff0000');
      expect(session.color, const MonacoColor(0xFFFF0000));
      expect(session.hasLiveEdits, isFalse);
      expect(session.range, Range(1, 1, 1, 8));
    });

    test('cancel without edits leaves the document alone', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      await session.setColor(const MonacoColor(0xFF0000FF));
      await session.cancel();
      expect(controller.model.getValue(), '#ff0000');
      expect(session.color, const MonacoColor(0xFFFF0000));
    });

    test('read-only editors refuse flushes without editing', () async {
      final MonacoEditorController controller = _controller(
        '#ff0000',
        readOnly: true,
      );
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      expect(session.readOnly, isTrue);
      expect(session.canEdit, isFalse);
      await session.setColor(const MonacoColor(0xFF00FF00));
      expect(await session.flushColor(), isFalse);
      expect(await session.apply(), isFalse);
      expect(await session.selectNextPresentation(), isFalse);
      expect(controller.model.getValue(), '#ff0000');
      expect(session.hasLiveEdits, isFalse);
    });
  });

  group('standalone picker', () {
    test(
      'flushColor only records the color; apply performs the edit',
      () async {
        final MonacoEditorController controller = _controller('#ff0000');
        addTearDown(controller.dispose);
        final ColorPickerSession session = _sessionFor(
          controller,
          Range(1, 1, 1, 8),
          color: const MonacoColor(0xFFFF0000),
          live: false,
        );
        await session.open();
        await session.setColor(const MonacoColor(0xFF0000FF));
        expect(await session.flushColor(), isFalse);
        expect(controller.model.getValue(), '#ff0000');
        expect(await session.apply(), isTrue);
        expect(controller.model.getValue(), '#0000ff');
      },
    );

    test(
      'cancel after apply keeps the applied text (no live restore)',
      () async {
        final MonacoEditorController controller = _controller('#ff0000');
        addTearDown(controller.dispose);
        final ColorPickerSession session = _sessionFor(
          controller,
          Range(1, 1, 1, 8),
          color: const MonacoColor(0xFFFF0000),
          live: false,
        );
        await session.open();
        await session.apply();
        expect(controller.model.getValue(), '#ff0000');
        await session.cancel();
        // Standalone edits are committed by insertColor; hiding afterwards only
        // resets the picker model, the document keeps its text.
        expect(controller.model.getValue(), '#ff0000');
      },
    );

    test('read-only editors refuse insertColor', () async {
      final MonacoEditorController controller = _controller(
        '#ff0000',
        readOnly: true,
      );
      addTearDown(controller.dispose);
      final ColorPickerSession session = _sessionFor(
        controller,
        Range(1, 1, 1, 8),
        color: const MonacoColor(0xFFFF0000),
        live: false,
      );
      await session.open();
      await session.setColor(const MonacoColor(0xFF00FF00));
      expect(await session.apply(), isFalse);
      expect(controller.model.getValue(), '#ff0000');
    });
  });
}
