// Upstream-derived tests for the `.sticky-widget.peek` background variant
// (MON-F-55 residual, wave185): the peek-editor overrides of the sticky
// widget's two backgrounds.
//
// Upstream references:
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScroll.css:21-24` —
//    `.monaco-editor .sticky-widget.peek .sticky-widget-line-numbers {
//    background-color: var(--vscode-peekViewEditorStickyScrollGutter-background)
//    }` overrides the normal strip colour (`:16-19`); `:33-34` does the same
//    for `.sticky-widget-lines-scrollable` (`:28-30`,
//    `var(--vscode-peekViewEditorStickyScroll-background)`).
//  * The class comes from `stickyScrollWidget.ts:91`
//    `this._rootDomNode.classList.toggle('peek', editor instanceof
//    EmbeddedCodeEditorWidget)` — the widget root only carries `peek` when its
//    editor *is* an embedded editor, which is the exact condition
//    `PeekContextController` uses to bind `inReferenceSearchEditor`
//    (`peekView.ts:64-75`). The port's host counterpart of that condition is
//    `SemiCodeEditor.isInPeek`, so the override is gated on it.
//  * Both colour ids register their default as `peekViewEditor.background`
//    (`peekView.ts:292-293` -> `:290`), so a theme without the peek sticky key
//    resolves to the peek editor background, not the plain editor background.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/upstream_theme_colors.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

ValueKey<String> get _stickyRootKey => const ValueKey<String>(
  'monaco-sticky-scroll',
);

ValueKey<String> get _stripKey => const ValueKey<String>(
  'monaco-sticky-gutter-bg',
);

ValueKey<String> _stickyRowKey(int line) => ValueKey<String>(
  'monaco-sticky-line-$line',
);

/// 9 lines with two nested scopes (the same fixture as
/// `sticky_scroll_gutter_background_test.dart`), so scrolling shows sticky
/// rows.
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const List<FoldingRegion> _nestedFolds = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 8),
  FoldingRegion(startLine: 2, endLine: 7),
];

Future<void> _mount(
  WidgetTester tester, {
  SemiCodeTheme? theme,
  bool isInPeek = false,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: _nestedText,
  );
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(controller.dispose);
  addTearDown(scroll.dispose);
  controller.options = MonacoEditorOptions(stickyScroll: true);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        foldingRegions: _nestedFolds,
        theme: theme,
        isInPeek: isInPeek,
      ),
    ),
  );
  await tester.pump();
  // Scroll past row 1's scope so at least two sticky rows are pinned.
  scroll.setScrollPosition(top: 97);
  await tester.pump();
}

Color _rootBackground(WidgetTester tester) {
  final Container root = tester.widget<Container>(
    find.byKey(_stickyRootKey),
  );
  return (root.decoration! as BoxDecoration).color!;
}

Color _stripBackground(WidgetTester tester) =>
    tester.widget<ColoredBox>(find.byKey(_stripKey)).color;

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('outside a peek the widget keeps editorStickyScroll.background '
      'and editorStickyScrollGutter.background', (WidgetTester tester) async {
    await _mount(tester);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    expect(
      _rootBackground(tester),
      Color(vsThemeColors['editorStickyScroll.background']!),
      reason: 'normal `.sticky-widget-lines-scrollable` rule '
          '(`stickyScroll.css:28-30`)',
    );
    expect(
      _stripBackground(tester),
      Color(vsThemeColors['editorStickyScrollGutter.background']!),
      reason: 'normal `.sticky-widget-line-numbers` rule '
          '(`stickyScroll.css:16-19`)',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('isInPeek switches both backgrounds to the '
      'peekViewEditorStickyScroll* keys', (WidgetTester tester) async {
    await _mount(tester, isInPeek: true);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    final Color strip = _stripBackground(tester);
    expect(
      strip,
      Color(vsThemeColors['peekViewEditorStickyScrollGutter.background']!),
      reason: '`.sticky-widget.peek` override, `stickyScroll.css:21-24`',
    );
    expect(
      strip,
      isNot(Color(vsThemeColors['editorStickyScrollGutter.background']!)),
      reason: 'the peek palette differs from the normal key in the built-in '
          'theme, so this pins the switch itself',
    );
    expect(
      _rootBackground(tester),
      Color(vsThemeColors['peekViewEditorStickyScroll.background']!),
      reason: '`.sticky-widget.peek` override, `stickyScroll.css:33-34`',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a theme that defines the peek sticky keys paints them while '
      'the editor is in a peek', (WidgetTester tester) async {
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
        'editorStickyScroll.background': 0xFF202020,
        'editorStickyScrollGutter.background': 0xFF303030,
        'peekViewEditorStickyScroll.background': 0xFF404040,
        'peekViewEditorStickyScrollGutter.background': 0xFF505050,
      },
    );
    await _mount(tester, theme: theme, isInPeek: true);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    expect(_rootBackground(tester), const Color(0xFF404040));
    expect(_stripBackground(tester), const Color(0xFF505050));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the same theme outside a peek keeps the normal keys',
      (WidgetTester tester) async {
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
        'editorStickyScroll.background': 0xFF202020,
        'editorStickyScrollGutter.background': 0xFF303030,
        'peekViewEditorStickyScroll.background': 0xFF404040,
        'peekViewEditorStickyScrollGutter.background': 0xFF505050,
      },
    );
    await _mount(tester, theme: theme);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    expect(_rootBackground(tester), const Color(0xFF202020));
    expect(_stripBackground(tester), const Color(0xFF303030));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a peek palette without the peek sticky keys resolves through '
      'the registered default peekViewEditor.background', (
    WidgetTester tester,
  ) async {
    // `peekView.ts:292-293` registers both ids with `peekViewEditorBackground`
    // (`:290`), so an absent peek sticky key resolves to the peek editor
    // background rather than the plain editor background.
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
        'peekViewEditor.background': 0xFF0A2A3F,
      },
    );
    await _mount(tester, theme: theme, isInPeek: true);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    expect(
      _stripBackground(tester),
      const Color(0xFF0A2A3F),
      reason: 'registered default chain `peekViewEditorStickyScrollGutter.'
          'background` -> `peekViewEditor.background`',
    );
    expect(_rootBackground(tester), const Color(0xFF0A2A3F));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a peek palette without any peek key falls back to the editor '
      'background', (WidgetTester tester) async {
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
      },
    );
    await _mount(tester, theme: theme, isInPeek: true);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    expect(_stripBackground(tester), const Color(0xFF101010));
    expect(_rootBackground(tester), const Color(0xFF101010));
    expect(tester.takeException(), isNull);
  });
}
