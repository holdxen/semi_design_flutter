// Upstream-derived tests for `editor.inlayHints` and its layout info.
//
// Reference (`bfbf12b35b9`):
//  * `src/vs/editor/common/config/editorOptions.ts` — `IEditorInlayHintsOptions`,
//    `EditorInlayHints.defaults = { enabled: 'on', fontSize: 0, fontFamily: '',
//    padding: false, maximumLength: 43 }`;
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
//    `_getLayoutInfo` — `fontSize === 0 || fontSize < 5 || fontSize > editorFontSize`
//    falls back to the editor font size, an empty `fontFamily` falls back to the
//    editor font family, and `isUniform` only when padding is off and the
//    resolved font matches the editor's;
//  * `_updateHintsDecorators`' `maxLength !== 0` guard and its
//    `textLabel.substring(0, keep) + '…'` truncation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inlay_hints_layer.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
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

InlayHintItem _after(String label) => InlayHintItem(
  MonacoInlayHint(
    position: const Position(1, 4),
    label: label,
    paddingLeft: false,
    paddingRight: false,
  ),
  InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
  _NullProvider(),
);

String _labelOf(InlayHintsInjectionLayer layer) => layer
    .injectedTextForLine(1)
    .map((run) => run.options.content)
    .firstWhere((content) => content.isNotEmpty);

void main() {
  group('MonacoInlayHintsOptions mirrors EditorInlayHints', () {
    test('defaults are upstream `EditorInlayHints.defaults`', () {
      const MonacoInlayHintsOptions options = MonacoInlayHintsOptions();
      expect(options.enabled, isTrue); // `enabled: 'on'`
      expect(options.fontSize, 0);
      expect(options.fontFamily, '');
      expect(options.padding, isFalse);
      expect(options.maximumLength, 43);
    });

    test('maximumLength accepts 0 as "unlimited"', () {
      const MonacoInlayHintsOptions options = MonacoInlayHintsOptions(
        maximumLength: 0,
      );
      expect(options.maximumLength, 0);
    });

    test('copyWith replaces every field and keeps the rest', () {
      const MonacoInlayHintsOptions base = MonacoInlayHintsOptions();
      final MonacoInlayHintsOptions copy = base.copyWith(
        enabled: false,
        fontSize: 12,
        fontFamily: 'Fira Code',
        padding: true,
        maximumLength: 0,
      );
      expect(copy.enabled, isFalse);
      expect(copy.fontSize, 12);
      expect(copy.fontFamily, 'Fira Code');
      expect(copy.padding, isTrue);
      expect(copy.maximumLength, 0);
      expect(base.enabled, isTrue, reason: 'copyWith is not a mutation');
    });

    test('value equality covers every option field', () {
      const MonacoInlayHintsOptions left = MonacoInlayHintsOptions(
        fontSize: 12,
        fontFamily: 'Fira Code',
        maximumLength: 20,
      );
      const MonacoInlayHintsOptions same = MonacoInlayHintsOptions(
        fontSize: 12,
        fontFamily: 'Fira Code',
        maximumLength: 20,
      );
      expect(left, same);
      expect(left.hashCode, same.hashCode);
      expect(
        left == const MonacoInlayHintsOptions(maximumLength: 20),
        isFalse,
        reason: 'fontSize/fontFamily participate in equality',
      );
    });

    test('optionValue reports the typed fields over the captured defaults', () {
      final MonacoEditorOptions options = MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(
          fontSize: 12,
          fontFamily: 'Fira Code',
          padding: true,
          maximumLength: 7,
        ),
      );
      final Map<String, Object?> value =
          options.optionValue('inlayHints')! as Map<String, Object?>;
      expect(value['enabled'], 'on');
      expect(value['fontSize'], 12);
      expect(value['fontFamily'], 'Fira Code');
      expect(value['padding'], isTrue);
      expect(value['maximumLength'], 7);

      // A default `MonacoEditorOptions` answers the captured upstream defaults.
      final Map<String, Object?> defaults =
          MonacoEditorOptions().optionValue('inlayHints')!
              as Map<String, Object?>;
      expect(defaults['maximumLength'], 43);
      expect(defaults['fontSize'], 0);
      expect(defaults['fontFamily'], '');
      expect(defaults['padding'], isFalse);
    });
  });

  group('InlayHintLayoutInfo.resolve mirrors _getLayoutInfo', () {
    test(
      'fontSize falls back to the editor font size when unset or invalid',
      () {
        for (final int fontSize in <int>[0, 4, 15, 30]) {
          final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
            fontSize: fontSize,
            editorFontSize: 14,
            editorFontFamily: 'monospace',
          );
          expect(layout.fontSize, 14, reason: 'fontSize $fontSize is rejected');
          expect(layout.isUniform, isTrue);
        }
      },
    );

    test('a valid fontSize stays and makes the layout non-uniform', () {
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        fontSize: 12,
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      expect(layout.fontSize, 12);
      expect(layout.isUniform, isFalse);
      // `(fontSize / 3) | 0` on the resolved size: 12 -> 4px -> 4/14 em.
      expect(layout.whitespaceWidthInEm, closeTo(4 / 14, 1e-9));
    });

    test('fontFamily falls back only when empty', () {
      expect(
        InlayHintLayoutInfo.resolve(
          editorFontSize: 14,
          editorFontFamily: 'monospace',
        ).fontFamily,
        'monospace',
      );
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        fontFamily: 'Fira Code',
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      expect(layout.fontFamily, 'Fira Code');
      expect(layout.isUniform, isFalse);
      expect(layout.editorFontFamily, 'monospace');
    });

    test('padding always makes the layout non-uniform', () {
      final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
        padding: true,
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      );
      expect(layout.isUniform, isFalse);
      expect(layout.padding, isTrue);
    });

    test('the padding width follows the resolved hint font size', () {
      double width(int fontSize) => InlayHintLayoutInfo.resolve(
        fontSize: fontSize,
        editorFontSize: 14,
        editorFontFamily: 'monospace',
      ).whitespaceWidthInEm;
      // floor(9 / 3) = 3px, floor(14 / 3) = 4px, over the editor's 14px font.
      expect(width(9), closeTo(3 / 14, 1e-9));
      expect(width(0), closeTo(4 / 14, 1e-9));
    });
  });

  group('maximumLength truncation', () {
    Document doc(String text) => Document.create(text);

    test('the default is 43 characters plus a trailing ellipsis', () {
      // `layer.update` defaults `maximumLength` to 43, upstream's default.
      final Document document = doc('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: document,
      );
      layer.update(<InlayHintItem>[_after('x' * 60)], layout: _uniform);
      expect(_labelOf(layer), '${'x' * 43}\u2026');
      expect(layer.displayTextForLine(1), 'var${'x' * 43}\u2026 x');
    });

    test('a smaller maximumLength truncates earlier', () {
      final Document document = doc('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: document,
      );
      layer.update(
        <InlayHintItem>[_after('x' * 60)],
        layout: _uniform,
        maximumLength: 5,
      );
      expect(_labelOf(layer), '${'x' * 5}\u2026');
    });

    test('maximumLength 0 keeps the whole label', () {
      final Document document = doc('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: document,
      );
      layer.update(
        <InlayHintItem>[_after('x' * 60)],
        layout: _uniform,
        maximumLength: 0,
      );
      expect(_labelOf(layer), 'x' * 60);
    });

    test('a label shorter than maximumLength is left alone', () {
      final Document document = doc('var x');
      addTearDown(document.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: document,
      );
      layer.update(
        <InlayHintItem>[_after('abcdefghij')],
        layout: _uniform,
        maximumLength: 12,
      );
      expect(_labelOf(layer), 'abcdefghij');
    });
  });
}
