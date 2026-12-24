// Upstream-derived tests for the inlay-hint label-part CSS properties,
// `RenderMode` gating and the exact `widthInEm` measurement.
//
// Reference (`bfbf12b35b9`):
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
//    `_updateHintsDecorators` (`cssProperties`: fontSize / fontFamily /
//    verticalAlign / unicodeBidi / cursor / textDecoration / padding /
//    borderRadius / color / backgroundColor; `_fillInColors`; the active-link
//    underline & pointer branches; `[item.anchor.direction]: _activeRenderMode
//    === RenderMode.Normal ? opts : undefined`);
//  * `_update()` (`enabled === 'off'` early return, `onUnlessPressed` /
//    `offUnlessPressed` + `ModifierKeyEmitter`: `e.altKey && e.ctrlKey &&
//    !(e.shiftKey || e.metaKey)`);
//  * `inlayHintsController.ts:565-566` (`widthInPixels = (fontSize / 3) | 0`,
//    `widthInEm = widthInPixels / editorFontSize`) and
//    `monospaceLineBreaksComputer.ts:421/452` (the fixed-width box is
//    `widthInEm * fontInfo.fontSize` pixels, i.e. the editor font size);
//  * `platform/theme/common/colors/editorColors.ts` (the registered ids
//    `editorInlayHint.typeForeground` etc, `editorLink.activeForeground`);
//  * `common/config/fontInfo.ts:222-236` (`EDITOR_FONT_DEFAULTS.fontFamily` is
//    the CSS fallback list).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoInlayHintsEnabled;
import 'package:semi_design_flutter/src/monaco/editor_view/inlay_hints_layer.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart'
    show ModelDecorationInjectedTextOptions;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const InlayHintLayoutInfo _uniform = InlayHintLayoutInfo(
  fontSize: 14,
  fontFamily: 'monospace',
  padding: false,
  isUniform: true,
  editorFontSize: 14,
  editorFontFamily: 'monospace',
);

class _NullProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[];
}

InlayHintItem _item({
  String label = ': int',
  List<InlayHintLabelPart>? labelParts,
  InlayHintKind kind = InlayHintKind.other,
  List<MonacoTextEdit> textEdits = const <MonacoTextEdit>[],
  bool paddingLeft = true,
  bool paddingRight = true,
}) => InlayHintItem(
  MonacoInlayHint(
    position: const Position(1, 4),
    label: label,
    labelParts: labelParts,
    kind: kind,
    paddingLeft: paddingLeft,
    paddingRight: paddingRight,
    textEdits: textEdits,
  ),
  InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
  _NullProvider(),
);

InlayHintsInjectionLayer _layer(Document document) =>
    InlayHintsInjectionLayer(document: document);

void main() {
  group('InlayHintCssProperties (label part cssProperties)', () {
    test('a uniform layout keeps the editor font and baseline alignment', () {
      final InlayHintItem item = _item();
      final InlayHintCssProperties style = _uniform.labelPartCssProperties(
        item: item,
        partIndex: 0,
        isFirst: true,
        isLastOrTooLong: true,
      );
      expect(style.fontSize, 14);
      expect(style.fontFamily, 'monospace');
      // `var(--code-editorInlayHintsFontFamily), ${EDITOR_FONT_DEFAULTS.fontFamily}`
      expect(style.fontFamilyFallback, editorDefaultFontFamilyFallback());
      expect(style.fontFamilyFallback, contains('monospace'));
      expect(style.verticalAlign, 'baseline');
      expect(style.unicodeBidi, 'isolate');
      expect(style.cursor, isNull);
      expect(style.textDecoration, isNull);
      expect(style.padding, isNull);
      expect(style.borderRadius, isNull);
      expect(style.foregroundColorId, 'editorInlayHint.foreground');
      expect(style.backgroundColorId, 'editorInlayHint.background');
      expect(style.isActiveLink, isFalse);
      expect(style.hasTriggerModifier, isFalse);
      expect(style.hasTextEdits, isFalse);
    });

    test('a non-uniform layout uses middle alignment and the hint font', () {
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        fontSize: 10,
        fontFamily: 'Fira Code',
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      final InlayHintCssProperties style = layout.labelPartCssProperties(
        item: _item(),
        partIndex: 0,
        isFirst: true,
        isLastOrTooLong: true,
      );
      expect(style.fontSize, 10);
      expect(style.fontFamily, 'Fira Code');
      expect(style.verticalAlign, 'middle');
      expect(style.padding, isNull);
    });

    test('the color ids follow _fillInColors per InlayHintKind', () {
      for (final ({InlayHintKind kind, String fg, String bg}) entry
          in <({InlayHintKind kind, String fg, String bg})>[
            (
              kind: InlayHintKind.parameter,
              fg: 'editorInlayHint.parameterForeground',
              bg: 'editorInlayHint.parameterBackground',
            ),
            (
              kind: InlayHintKind.type,
              fg: 'editorInlayHint.typeForeground',
              bg: 'editorInlayHint.typeBackground',
            ),
            (
              kind: InlayHintKind.other,
              fg: 'editorInlayHint.foreground',
              bg: 'editorInlayHint.background',
            ),
          ]) {
        final InlayHintCssProperties style = _uniform.labelPartCssProperties(
          item: _item(kind: entry.kind),
          partIndex: 0,
          isFirst: true,
          isLastOrTooLong: true,
        );
        expect(style.foregroundColorId, entry.fg);
        expect(style.backgroundColorId, entry.bg);
      }
    });

    test('padding: single element, first, middle and last boxes', () {
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        padding: true,
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      // fontSize 14 → quarter = 3, pad = max(1, 3) = 3, radius = 3.
      final InlayHintItem single = _item();
      final InlayHintCssProperties only = layout.labelPartCssProperties(
        item: single,
        partIndex: 0,
        isFirst: true,
        isLastOrTooLong: true,
      );
      expect(only.padding, '1px 3px');
      expect(only.borderRadius, '3px');

      final InlayHintItem three = _item(
        label: 'a b c',
        labelParts: const <InlayHintLabelPart>[
          InlayHintLabelPart(label: 'a'),
          InlayHintLabelPart(label: 'b'),
          InlayHintLabelPart(label: 'c'),
        ],
      );
      InlayHintCssProperties part(int index, bool first, bool lastOrLong) =>
          layout.labelPartCssProperties(
            item: three,
            partIndex: index,
            isFirst: first,
            isLastOrTooLong: lastOrLong,
          );
      final InlayHintCssProperties first = part(0, true, false);
      expect(first.padding, '1px 0 1px 3px');
      expect(first.borderRadius, '3px 0 0 3px');
      final InlayHintCssProperties middle = part(1, false, false);
      expect(middle.padding, '1px 0 1px 0');
      expect(middle.borderRadius, isNull);
      final InlayHintCssProperties last = part(2, false, true);
      expect(last.padding, '1px 3px 1px 0');
      expect(last.borderRadius, '0 3px 3px 0');
    });

    test('the padding box is computed from the resolved hint font size', () {
      // fontSize 9 → quarter/pad = floor(9 / 4) = 2, radius = 2.
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        fontSize: 9,
        padding: true,
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      final InlayHintCssProperties style = layout.labelPartCssProperties(
        item: _item(),
        partIndex: 0,
        isFirst: true,
        isLastOrTooLong: true,
      );
      expect(style.padding, '1px 2px');
      expect(style.borderRadius, '2px');
    });

    test('a part with textEdits gets cursor: default', () {
      final InlayHintCssProperties style = _uniform.labelPartCssProperties(
        item: _item(
          textEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 5, 1, 6), newText: 'y'),
          ],
        ),
        partIndex: 0,
        isFirst: true,
        isLastOrTooLong: true,
      );
      expect(style.hasTextEdits, isTrue);
      expect(style.cursor, 'default');
      expect(style.textDecoration, isNull);
    });

    test(
      'an active link part is underlined; the trigger adds colour/pointer',
      () {
        final InlayHintItem item = _item(
          label: 'go: int',
          labelParts: <InlayHintLabelPart>[
            InlayHintLabelPart(
              label: 'go',
              command: const MonacoCommand(id: 'a.b', title: 'AB'),
              location: MonacoLocation(
                range: Range(1, 1, 1, 2),
                uri: 'file:///target.dart',
              ),
            ),
            const InlayHintLabelPart(label: ': int'),
          ],
        );
        final RenderedInlayHintLabelPart active = RenderedInlayHintLabelPart(
          item,
          0,
        );
        final InlayHintCssProperties hovered = _uniform.labelPartCssProperties(
          item: item,
          partIndex: 0,
          isFirst: true,
          isLastOrTooLong: false,
          activePart: active,
        );
        expect(hovered.isActiveLink, isTrue);
        expect(hovered.textDecoration, 'underline');
        expect(hovered.cursor, isNull);
        expect(hovered.foregroundColorId, 'editorInlayHint.foreground');
        expect(hovered.hasTriggerModifier, isFalse);

        final InlayHintCssProperties triggered = _uniform
            .labelPartCssProperties(
              item: item,
              partIndex: 0,
              isFirst: true,
              isLastOrTooLong: false,
              activePart: active,
              hasTriggerModifier: true,
            );
        expect(triggered.isActiveLink, isTrue);
        expect(triggered.textDecoration, 'underline');
        expect(triggered.cursor, 'pointer');
        expect(triggered.foregroundColorId, activeLinkForegroundColorId);
        expect(activeLinkForegroundColorId, 'editorLink.activeForeground');
        expect(triggered.hasTriggerModifier, isTrue);

        // A non-hovered part of the same item gets none of the active styling,
        // even with the trigger held.
        final InlayHintCssProperties other = _uniform.labelPartCssProperties(
          item: item,
          partIndex: 1,
          isFirst: false,
          isLastOrTooLong: true,
          activePart: active,
          hasTriggerModifier: true,
        );
        expect(other.isActiveLink, isFalse);
        expect(other.textDecoration, isNull);
        expect(other.cursor, isNull);
        expect(other.foregroundColorId, 'editorInlayHint.foreground');

        // Plain (non-link) parts never become active links.
        final InlayHintItem plain = _item();
        final InlayHintCssProperties plainActive = _uniform
            .labelPartCssProperties(
              item: plain,
              partIndex: 0,
              isFirst: true,
              isLastOrTooLong: true,
              activePart: RenderedInlayHintLabelPart(plain, 0),
              hasTriggerModifier: true,
            );
        expect(plainActive.isActiveLink, isFalse);
        expect(plainActive.textDecoration, isNull);
        expect(plainActive.cursor, isNull);
        expect(plainActive.foregroundColorId, 'editorInlayHint.foreground');
      },
    );
  });

  group('the layer attaches CssProperties to specs, runs and hits', () {
    test('label specs/runs/hits carry the style; padding carries none', () {
      final Document document = Document.create('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = _layer(document);
      final InlayHintItem item = _item();
      layer.update(<InlayHintItem>[item], layout: _uniform);

      final List<InlayHintDecorationSpec> specs = layer.buildDecorationSpecs(
        items: <InlayHintItem>[item],
        layout: _uniform,
      );
      final InlayHintDecorationSpec labelSpec = specs.firstWhere(
        (InlayHintDecorationSpec s) =>
            s.attachedData is RenderedInlayHintLabelPart,
      );
      expect(labelSpec.cssProperties, isNotNull);
      expect(labelSpec.cssProperties!.fontSize, 14);
      expect(labelSpec.cssProperties!.fontFamily, 'monospace');
      for (final InlayHintDecorationSpec whitespace in specs.where(
        (InlayHintDecorationSpec s) =>
            s.attachedData is InlayHintWhitespaceData,
      )) {
        expect(whitespace.cssProperties, isNull);
      }

      final List<LineInjectedText> runs = layer.injectedTextForLine(1);
      final LineInjectedText labelRun = runs.firstWhere(
        (LineInjectedText r) => r.options.content.isNotEmpty,
      );
      final InlayHintCssProperties? fromRun = layer.cssPropertiesForRun(
        labelRun,
      );
      expect(fromRun, isNotNull);
      expect(fromRun!.fontSize, 14);
      expect(fromRun.foregroundColorId, 'editorInlayHint.foreground');
      for (final LineInjectedText whitespace in runs.where(
        (LineInjectedText r) => r.options.content.isEmpty,
      )) {
        expect(layer.cssPropertiesForRun(whitespace), isNull);
      }

      final InlayHintInjectedTextHit? labelHit = layer.hitTest(
        lineNumber: 1,
        outputOffset: 4,
      );
      expect(labelHit, isNotNull);
      expect(labelHit!.cssProperties, isNotNull);
      expect(
        labelHit.cssProperties!.foregroundColorId,
        'editorInlayHint.foreground',
      );
      final InlayHintInjectedTextHit? paddingHit = layer.hitTest(
        lineNumber: 1,
        outputOffset: 3,
      );
      expect(paddingHit, isNotNull);
      expect(paddingHit!.isWhitespace, isTrue);
      expect(paddingHit.cssProperties, isNull);
    });

    test('active link + trigger reaches the decoration run', () {
      final Document document = Document.create('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = _layer(document);
      final InlayHintItem item = _item(
        paddingLeft: false,
        paddingRight: false,
        label: 'go',
        labelParts: <InlayHintLabelPart>[
          InlayHintLabelPart(
            label: 'go',
            location: MonacoLocation(
              range: Range(1, 1, 1, 2),
              uri: 'file:///target.dart',
            ),
          ),
        ],
      );
      final RenderedInlayHintLabelPart active = RenderedInlayHintLabelPart(
        item,
        0,
      );
      layer.update(
        <InlayHintItem>[item],
        layout: _uniform,
        activePart: active,
        hasTriggerModifier: true,
      );
      final LineInjectedText run = layer.injectedTextForLine(1).single;
      final InlayHintCssProperties? style = layer.cssPropertiesForRun(run);
      expect(style, isNotNull);
      expect(style!.isActiveLink, isTrue);
      expect(style.textDecoration, 'underline');
      expect(style.cursor, 'pointer');
      expect(style.foregroundColorId, activeLinkForegroundColorId);
      final InlayHintInjectedTextHit? hit = layer.hitTest(
        lineNumber: 1,
        outputOffset: 3,
      );
      expect(hit!.cssProperties!.cursor, 'pointer');
    });

    test('maximumLength truncation makes the truncated part the last box', () {
      final Document document = Document.create('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = _layer(document);
      final InlayHintLayoutInfo padded = InlayHintLayoutInfo.resolve(
        padding: true,
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      // `abc` behind `ab` → `ab…`; the truncated first part is the only box.
      final InlayHintItem onlyTruncated = _item(
        label: 'abcdef',
        labelParts: const <InlayHintLabelPart>[
          InlayHintLabelPart(label: 'abc'),
          InlayHintLabelPart(label: 'def'),
        ],
        paddingLeft: false,
        paddingRight: false,
      );
      final List<InlayHintDecorationSpec> onlySpecs = layer
          .buildDecorationSpecs(
            items: <InlayHintItem>[onlyTruncated],
            layout: padded,
            maximumLength: 2,
          );
      expect(onlySpecs, hasLength(1));
      expect(onlySpecs.single.content, 'ab\u2026');
      expect(onlySpecs.single.cssProperties!.padding, '1px 3px');
      expect(onlySpecs.single.cssProperties!.borderRadius, '3px');

      // `ab` stands; the truncated second part is the last box.
      final InlayHintItem lastTruncated = _item(
        label: 'abcdef',
        labelParts: const <InlayHintLabelPart>[
          InlayHintLabelPart(label: 'ab'),
          InlayHintLabelPart(label: 'cdef'),
        ],
        paddingLeft: false,
        paddingRight: false,
      );
      final List<InlayHintDecorationSpec> lastSpecs = layer
          .buildDecorationSpecs(
            items: <InlayHintItem>[lastTruncated],
            layout: padded,
            maximumLength: 3,
          );
      expect(lastSpecs, hasLength(2));
      expect(lastSpecs[0].cssProperties!.padding, '1px 0 1px 3px');
      expect(lastSpecs[0].cssProperties!.borderRadius, '3px 0 0 3px');
      expect(lastSpecs[1].content, 'c\u2026');
      expect(lastSpecs[1].cssProperties!.padding, '1px 3px 1px 0');
      expect(lastSpecs[1].cssProperties!.borderRadius, '0 3px 3px 0');
    });
  });

  group('inlayHints.enabled render modes', () {
    test('on is always normal and off is always invisible', () {
      for (final bool alt in <bool>[false, true]) {
        for (final bool ctrl in <bool>[false, true]) {
          for (final bool shift in <bool>[false, true]) {
            for (final bool meta in <bool>[false, true]) {
              expect(
                inlayHintRenderModeFor(
                  MonacoInlayHintsEnabled.on,
                  altKey: alt,
                  ctrlKey: ctrl,
                  shiftKey: shift,
                  metaKey: meta,
                ),
                InlayHintRenderMode.normal,
              );
              expect(
                inlayHintRenderModeFor(
                  MonacoInlayHintsEnabled.off,
                  altKey: alt,
                  ctrlKey: ctrl,
                  shiftKey: shift,
                  metaKey: meta,
                ),
                InlayHintRenderMode.invisible,
              );
            }
          }
        }
      }
    });

    test('onUnlessPressed hides only while Alt+Ctrl is the chord pressed', () {
      expect(
        inlayHintRenderModeFor(MonacoInlayHintsEnabled.onUnlessPressed),
        InlayHintRenderMode.normal,
      );
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.onUnlessPressed,
          altKey: true,
          ctrlKey: true,
        ),
        InlayHintRenderMode.invisible,
      );
      // `!(e.shiftKey || e.metaKey)` keeps the default mode.
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.onUnlessPressed,
          altKey: true,
          ctrlKey: true,
          shiftKey: true,
        ),
        InlayHintRenderMode.normal,
      );
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.onUnlessPressed,
          altKey: true,
          ctrlKey: true,
          metaKey: true,
        ),
        InlayHintRenderMode.normal,
      );
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.onUnlessPressed,
          altKey: true,
        ),
        InlayHintRenderMode.normal,
      );
    });

    test('offUnlessPressed shows only while Alt+Ctrl is the chord pressed', () {
      expect(
        inlayHintRenderModeFor(MonacoInlayHintsEnabled.offUnlessPressed),
        InlayHintRenderMode.invisible,
      );
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.offUnlessPressed,
          altKey: true,
          ctrlKey: true,
        ),
        InlayHintRenderMode.normal,
      );
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.offUnlessPressed,
          altKey: true,
          ctrlKey: true,
          shiftKey: true,
        ),
        InlayHintRenderMode.invisible,
      );
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.offUnlessPressed,
          altKey: true,
          ctrlKey: true,
          metaKey: true,
        ),
        InlayHintRenderMode.invisible,
      );
      expect(
        inlayHintRenderModeFor(
          MonacoInlayHintsEnabled.offUnlessPressed,
          ctrlKey: true,
        ),
        InlayHintRenderMode.invisible,
      );
    });

    test('invisible mode keeps decorations/metadata but injects no text', () {
      final Document document = Document.create('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = _layer(document);
      final InlayHintItem item = _item();
      layer.update(
        <InlayHintItem>[item],
        layout: _uniform,
        renderMode: InlayHintRenderMode.invisible,
      );
      expect(layer.decorationIds, isNotEmpty);
      expect(layer.injectedTextForLine(1), isEmpty);
      expect(layer.displayTextForLine(1), 'var x');
      expect(layer.hitTest(lineNumber: 1, outputOffset: 3), isNull);
      expect(layer.hitTest(lineNumber: 1, outputOffset: 4), isNull);
      final Iterable<InlayHintDecorationSpec> metadata = layer.decorationIds
          .map(layer.decorationMetadata)
          .whereType<InlayHintDecorationSpec>();
      expect(metadata, hasLength(3));
      final InlayHintDecorationSpec labelSpec = metadata.firstWhere(
        (InlayHintDecorationSpec s) =>
            s.attachedData is RenderedInlayHintLabelPart,
      );
      // Metadata (including the CSS properties) is still computed upstream.
      expect(labelSpec.cssProperties, isNotNull);

      // Switching the mode back to normal re-creates the injections.
      layer.update(<InlayHintItem>[item], layout: _uniform);
      expect(layer.decorationIds, hasLength(3));
      expect(layer.injectedTextForLine(1), hasLength(3));
      expect(layer.displayTextForLine(1), 'var:\u00a0int x');
    });
  });

  group('widthInEm measurement', () {
    LineInjectedText paddingRun(
      InlayHintsInjectionLayer layer,
      List<LineInjectedText> runs,
    ) {
      return runs.firstWhere((LineInjectedText r) => r.options.content.isEmpty);
    }

    test('the exact pixel width is widthInEm * editor font size', () {
      final Document document = Document.create('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = _layer(document);
      // Hint font size 9 → 3px of whitespace = 3/14 em over the editor font 14.
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        fontSize: 9,
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      layer.update(<InlayHintItem>[_item(paddingRight: false)], layout: layout);
      final LineInjectedText run = paddingRun(
        layer,
        layer.injectedTextForLine(1),
      );
      expect(run.options.widthInEm, closeTo(3 / 14, 1e-9));
      expect(
        layer.decorationMetadata(layer.decorationIds.first)!.widthInEm,
        closeTo(3 / 14, 1e-9),
      );
      expect(
        injectedTextWidthInPixelsForRun(run, fontSize: 14),
        closeTo(3, 1e-9),
      );
      // The em reference is the editor font size: same pixel width on a 28px
      // editor font (widthInEm is then 3/28).
      final InlayHintLayoutInfo bigEditor = InlayHintLayoutInfo.resolve(
        fontSize: 9,
        editorFontSize: 28,
        editorFontFamily: 'monospace',
      );
      expect(
        injectedTextWidthInPixelsForRun(
          LineInjectedText(
            run.ownerId,
            run.lineNumber,
            run.column,
            ModelDecorationInjectedTextOptions(widthInEm: 3 / 28),
            run.order,
          ),
          fontSize: 28,
        ),
        closeTo(3, 1e-9),
      );
      expect(bigEditor.whitespaceWidthInEm, closeTo(3 / 28, 1e-9));
    });

    test('the cell count uses the host text measurement when available', () {
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        fontSize: 30,
        editorFontSize: 40,
        editorFontFamily: 'monospace',
      );
      // `(30 / 3) | 0 = 10px` → 10 / 40 em; on a 40px editor font that is 10px.
      expect(layout.whitespaceWidthInPixels, 10);
      expect(layout.whitespaceWidthInEm, closeTo(10 / 40, 1e-9));
      final LineInjectedText run = LineInjectedText(
        0,
        1,
        4,
        ModelDecorationInjectedTextOptions(
          widthInEm: layout.whitespaceWidthInEm,
        ),
        1,
      );
      expect(
        injectedTextWidthInPixelsForRun(run, fontSize: 40),
        closeTo(10, 1e-9),
      );
      // Without a measurer the supplied char width is the fallback.
      expect(
        injectedTextCellsForRun(run, fontSize: 40, charWidth: 8),
        2,
        reason: 'ceil(10 / 8) = 2 cells',
      );

      String? measured;
      expect(
        injectedTextCellsForRun(
          run,
          fontSize: 40,
          charWidth: 8,
          measureText: (String text) {
            measured = text;
            return 12;
          },
        ),
        1,
        reason: 'ceil(10 / 12) = 1 measured cell',
      );
      expect(measured, ' ');
      // Even a zero charWidth is fine when the host measured the font.
      expect(
        injectedTextCellsForRun(
          run,
          fontSize: 40,
          charWidth: 0,
          measureText: (_) => 12,
        ),
        1,
      );
    });

    test('unavailable or invalid measurement falls back to charWidth', () {
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        fontSize: 30,
        editorFontSize: 40,
        editorFontFamily: 'monospace',
      );
      final LineInjectedText run = LineInjectedText(
        0,
        1,
        4,
        ModelDecorationInjectedTextOptions(
          widthInEm: layout.whitespaceWidthInEm,
        ),
        1,
      );
      for (final double bad in <double>[0, -1, double.nan, double.infinity]) {
        expect(
          injectedTextCellsForRun(
            run,
            fontSize: 40,
            charWidth: 8,
            measureText: (_) => bad,
          ),
          2,
          reason: 'measurement $bad falls back to charWidth 8',
        );
      }
      expect(
        injectedTextCellsForRun(
          run,
          fontSize: 40,
          charWidth: 8,
          measureText: (_) => throw StateError('no font available'),
        ),
        2,
      );
    });

    test('runs without a positive widthInEm occupy zero cells', () {
      final LineInjectedText contentRun = LineInjectedText(
        0,
        1,
        4,
        const ModelDecorationInjectedTextOptions(content: 'abc'),
        1,
      );
      expect(
        injectedTextCellsForRun(contentRun, fontSize: 14, charWidth: 8),
        0,
      );
      for (final double? width in <double?>[null, 0, -1]) {
        final LineInjectedText run = LineInjectedText(
          0,
          1,
          4,
          ModelDecorationInjectedTextOptions(widthInEm: width),
          1,
        );
        expect(injectedTextWidthInPixelsForRun(run, fontSize: 14), 0);
        expect(injectedTextCellsForRun(run, fontSize: 14, charWidth: 8), 0);
      }
      final LineInjectedText valid = LineInjectedText(
        0,
        1,
        4,
        const ModelDecorationInjectedTextOptions(widthInEm: 1),
        1,
      );
      expect(injectedTextWidthInPixelsForRun(valid, fontSize: 0), 0);
      expect(injectedTextCellsForRun(valid, fontSize: 0, charWidth: 8), 0);
      expect(
        injectedTextCellsForRun(valid, fontSize: 14, charWidth: 0),
        0,
        reason: 'neither a measurement nor a positive char width',
      );
    });

    test('the existing fallback cell rule is unchanged', () {
      // fontSize 14 → `(14 / 3) | 0 = 4px` = 4/14 em; 4px / 8px char = one
      // cell (the value the view tests pin).
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      final LineInjectedText run = LineInjectedText(
        0,
        1,
        4,
        ModelDecorationInjectedTextOptions(
          widthInEm: layout.whitespaceWidthInEm,
        ),
        1,
      );
      expect(layout.whitespaceWidthInEm, closeTo(4 / 14, 1e-9));
      expect(injectedTextCellsForRun(run, fontSize: 14, charWidth: 8), 1);
      expect(injectedTextCellsForRun(run, fontSize: 14, charWidth: 2), 2);
    });
  });
}
