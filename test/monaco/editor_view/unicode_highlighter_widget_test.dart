// Widget-level behaviour for `contrib/unicodeHighlighter` (MON-F-60 UI).
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts` —
//     `UnicodeHighlighter` resolves the `unicodeHighlight` option and delegates
//     to `DocumentUnicodeHighlighter`, which debounces 250ms, hides ranges in
//     comments/strings through token metadata (`hideInCommentTokens` /
//     `hideInStringTokens`), and paints with the `.unicode-highlight` CSS rule
//     (`editorUnicodeHighlight.border` / `editorUnicodeHighlight.background`,
//     whose defaults derive from `editorWarning.*`). A 1001st highlight sets
//     `hasMore`, suppresses every decoration and shows the "many characters"
//     banner instead.
//   * `common/languages/modesRegistry.ts` — the `[plaintext]` language default
//     disables `ambiguousCharacters` and `invisibleCharacters`.
//
// This port scans asynchronously in cancellable line chunks (no worker) and,
// like upstream `DocumentUnicodeHighlighter._update`, withholds decorations
// when `hasMore` is set and shows the `unicodeHighlightBanner` instead.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _invisible = '\u200B'; // ZERO WIDTH SPACE

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  String languageId = 'dart',
  MonacoEditorOptions? options,
  SemiCodeTheme theme = SemiCodeTheme.vsDark,
  UnicodeHighlighter? unicodeHighlighter,
  MonacoEditorController? controller,
}) async {
  final MonacoEditorController c =
      controller ??
      MonacoEditorController(
        text: text,
        languageId: languageId,
        options: options,
      );
  final FocusNode focus = FocusNode();
  addTearDown(() {
    if (controller == null) c.dispose();
    focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 300,
          child: SemiCodeEditor(
            controller: c,
            focusNode: focus,
            theme: theme,
            unicodeHighlighter: unicodeHighlighter,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  // The view schedules the upstream 250ms document debounce.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return c;
}

/// Rebuilds the same editor after mutating options/content and waits for the
/// debounced rescan.
Future<void> _settleScan(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

List<EditorDecoration> _unicodeDecorations(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return const <EditorDecoration>[];
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  if (layers.isEmpty) return const <EditorDecoration>[];
  return layers.single.decorations
      .where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.unicodeHighlight,
      )
      .toList(growable: false);
}

void main() {
  test('options_registry reports unicodeHighlight as implemented', () {
    final MonacoOptionSpec spec = monacoOptionSpecByKey['unicodeHighlight']!;
    expect(spec.status, MonacoOptionStatus.implemented);
    expect(spec.note, contains('SemiCodeEditor'));
    expect(spec.note, contains('plaintext'));
    expect(
      spec.note,
      contains('editorUnicodeHighlight.border'),
      reason: 'the note names the theme colors the decorations use',
    );
    // Still the exact captured Monaco 0.57 default shape.
    expect(spec.defaultValue, isA<Map<String, Object?>>());
    expect(
      (spec.defaultValue! as Map<String, Object?>)['nonBasicASCII'],
      'inUntrustedWorkspace',
    );
  });

  group('decoration rendering', () {
    testWidgets(
      'renders an invisible character with the theme border and transparent '
      'background (upstream .unicode-highlight)',
      (WidgetTester tester) async {
        await _pumpEditor(tester, text: 'a${_invisible}b');

        final List<EditorDecoration> decorations = _unicodeDecorations(tester);
        expect(decorations, hasLength(1));
        final EditorDecoration decoration = decorations.single;
        expect(decoration.range, Range(1, 2, 1, 3));
        // vsDark `editorUnicodeHighlight.border` = #CCA700.
        expect(decoration.borderColor!.toARGB32(), 0xFFCCA700);
        // Upstream's default background is `editorWarning.background` = null.
        expect(decoration.color.toARGB32(), 0x00000000);
      },
    );

    testWidgets('a host-supplied UnicodeHighlighter is used as-is', (
      WidgetTester tester,
    ) async {
      // `é` is non-basic ASCII. With `nonBasicASCII` enabled and trust not
      // filtering it out, the whole word is highlighted as nonBasicAscii.
      final UnicodeHighlighter host = UnicodeHighlighter(
        options: const UnicodeHighlightOptions(
          nonBasicASCII: UnicodeHighlightToggle.enabled,
        ),
      );
      await _pumpEditor(
        tester,
        text: 'aé',
        languageId: 'plaintext',
        unicodeHighlighter: host,
      );

      final List<EditorDecoration> decorations = _unicodeDecorations(tester);
      expect(decorations, hasLength(1));
      expect(decorations.single.range, Range(1, 2, 1, 3));
      expect(decorations.single.borderColor!.toARGB32(), 0xFFCCA700);
    });

    testWidgets('plaintext and diff use the upstream language defaults (off)', (
      WidgetTester tester,
    ) async {
      // [plaintext] disables ambiguous and invisible highlighting; with the
      // trusted default `nonBasicASCII: inUntrustedWorkspace` nothing is left.
      await _pumpEditor(
        tester,
        text: 'a${_invisible}bé',
        languageId: 'plaintext',
      );
      expect(_unicodeDecorations(tester), isEmpty);

      await _pumpEditor(tester, text: 'a${_invisible}bé', languageId: 'diff');
      expect(_unicodeDecorations(tester), isEmpty);
    });

    testWidgets(
      'a host-supplied service owns its options: no implicit plaintext '
      'override is applied',
      (WidgetTester tester) async {
        final UnicodeHighlighter host = UnicodeHighlighter(
          workspaceTrusted: false,
        );
        await _pumpEditor(
          tester,
          text: 'a${_invisible}bé',
          languageId: 'plaintext',
          unicodeHighlighter: host,
        );
        // Host-supplied service owns its options, so the language override is
        // not applied: invisible + non-basic are both highlighted.
        final List<EditorDecoration> decorations = _unicodeDecorations(tester);
        expect(
          decorations.map((EditorDecoration d) => d.range).toList(),
          <Range>[Range(1, 2, 1, 3), Range(1, 4, 1, 5)],
        );
      },
    );

    testWidgets(
      'the JSON tokenizer filters comment highlights by default and keeps '
      'string highlights; changing the option flips the filter',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: '{"a": "x${_invisible}y"}\n// c${_invisible}d',
          languageId: 'json',
        );

        // Trusted defaults: includeComments=false (hidden), includeStrings=true.
        expect(
          _unicodeDecorations(tester)
              .map((EditorDecoration d) => d.range)
              .toList(),
          <Range>[Range(1, 9, 1, 10)],
        );

        controller.options = controller.options.copyWith(
          extraOptions: const <String, Object?>{
            'unicodeHighlight': <String, Object?>{
              'includeComments': true,
              'includeStrings': false,
              'invisibleCharacters': true,
              'ambiguousCharacters': false,
            },
          },
        );
        await _settleScan(tester);
        expect(
          _unicodeDecorations(tester)
              .map((EditorDecoration d) => d.range)
              .toList(),
          <Range>[Range(2, 5, 2, 6)],
        );
      },
    );

    testWidgets('severity and theme colors drive the decoration styles', (
      WidgetTester tester,
    ) async {
      // A legacy theme without `editorUnicodeHighlight.*` keys falls back to
      // the severity-specific editor colors.
      final SemiCodeTheme legacy = SemiCodeTheme.fromColors(
        0xFF1E1E1E,
        0xFFD4D4D4,
      );
      final UnicodeHighlighter errorHighlighter = UnicodeHighlighter(
        options: UnicodeHighlightOptions.fromConfig(const <String, Object?>{
          'severity': 'error',
        }),
      );
      await _pumpEditor(
        tester,
        text: 'a${_invisible}b',
        theme: legacy,
        unicodeHighlighter: errorHighlighter,
      );
      EditorDecoration decoration = _unicodeDecorations(tester).single;
      expect(decoration.borderColor!.toARGB32(), 0xFFF48771);
      expect(decoration.color.toARGB32(), 0x00000000);

      // A theme carrying the upstream keys wins over the severity fallback.
      final SemiCodeTheme themed = SemiCodeTheme(
        colors: legacy.colors,
        themeColors: const <String, int>{
          'editorUnicodeHighlight.border': 0xFF112233,
          'editorUnicodeHighlight.background': 0x44FF0000,
        },
      );
      await _pumpEditor(
        tester,
        text: 'a${_invisible}b',
        theme: themed,
        unicodeHighlighter: UnicodeHighlighter(
          options: UnicodeHighlightOptions.fromConfig(const <String, Object?>{
            'severity': 'error',
          }),
        ),
      );
      decoration = _unicodeDecorations(tester).single;
      expect(decoration.borderColor!.toARGB32(), 0xFF112233);
      expect(decoration.color.toARGB32(), 0x44FF0000);
    });

    testWidgets('turning the option off clears the decorations', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_invisible}b',
      );
      expect(_unicodeDecorations(tester), hasLength(1));

      controller.options = controller.options.copyWith(
        extraOptions: const <String, Object?>{
          'unicodeHighlight': <String, Object?>{
            'nonBasicASCII': 'inUntrustedWorkspace',
            'invisibleCharacters': false,
            'ambiguousCharacters': false,
          },
        },
      );
      await _settleScan(tester);
      expect(_unicodeDecorations(tester), isEmpty);
    });

    testWidgets('content edits rescan and update the precise range', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_invisible}b',
      );
      expect(
        _unicodeDecorations(tester)
            .map((EditorDecoration d) => d.range)
            .toList(),
        <Range>[Range(1, 2, 1, 3)],
      );

      controller.value = 'ab${_invisible}c';
      await _settleScan(tester);
      expect(
        _unicodeDecorations(tester)
            .map((EditorDecoration d) => d.range)
            .toList(),
        <Range>[Range(1, 3, 1, 4)],
      );
    });

    testWidgets('a 1001st highlight suppresses decorations like upstream', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester, text: 'a${_invisible * 1001}');
      expect(_unicodeDecorations(tester), isEmpty);
    });
  });
}
