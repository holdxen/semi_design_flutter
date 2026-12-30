// Upstream-derived tests for the sticky-scroll line-number strip background
// (MON-F-55 residual, wave184): `editorStickyScrollGutter.background`.
//
// Upstream references:
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScroll.css:16-19` —
//    `.monaco-editor .sticky-widget .sticky-widget-line-numbers { float:
//    left; background-color: var(--vscode-editorStickyScrollGutter-background)
//    }`. The strip node is appended before the scrollable lines node
//    (`stickyScrollWidget.ts:92-93`), is `layoutInfo.contentLeft` wide
//    (`_updateWidgetWidth`, `stickyScrollWidget.ts:190-191`) and the widget's
//    full height (`:275`), so it paints under the rows; the rows' own spans
//    inherit `editorStickyScroll.background` (`stickyScroll.css:24-31,42-49`)
//    and never the gutter colour.
//  * The colour id registers the default `editorBackground`
//    (`src/vs/platform/theme/common/colors/editorColors.ts:32-34`): the theme
//    service resolves every registered colour, so a theme without the key
//    still defines the CSS variable as the editor background — the port
//    mirrors that with `color('editorStickyScrollGutter.background',
//    fallback: colors.background)`. The built-in light/dark palettes carry the
//    key equal to the editor background (`upstream_theme_colors.dart`), which
//    is why the strip is invisible there today and only separates from the
//    widget background in themes that override the key.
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

ValueKey<String> _stickyRowBackgroundKey(int line) => ValueKey<String>(
  'monaco-sticky-line-bg-$line',
);

/// 9 lines with two nested scopes (the same fixture as
/// `sticky_scroll_hover_target_test.dart`), so scrolling shows sticky rows.
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const List<FoldingRegion> _nestedFolds = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 8),
  FoldingRegion(startLine: 2, endLine: 7),
];

Future<EditorScrollState> _mount(
  WidgetTester tester, {
  SemiCodeTheme? theme,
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
      ),
    ),
  );
  await tester.pump();
  // Scroll past row 1's scope so at least two sticky rows are pinned.
  scroll.setScrollPosition(top: 97);
  await tester.pump();
  return scroll;
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('the line-number strip paints editorStickyScrollGutter.'
      'background under the rows', (WidgetTester tester) async {
    await _mount(tester);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    final Finder strip = find.byKey(_stripKey);
    // RED before wave184: the port painted nothing on the strip.
    expect(strip, findsOneWidget);

    final Rect stripRect = tester.getRect(strip);
    final Rect root = tester.getRect(find.byKey(_stickyRootKey));
    final Rect content = tester.getRect(
      find.byKey(_stickyRowBackgroundKey(2)),
    );
    // `stickyScrollWidget.ts:190-191`: width = `layoutInfo.contentLeft`, i.e.
    // exactly where the content box starts; `:275`: the widget's full height;
    // `:92-93`: at the widget's left edge, under the rows.
    expect(stripRect.left, closeTo(root.left, 0.01));
    expect(stripRect.right, closeTo(content.left, 0.01));
    expect(stripRect.height, closeTo(root.height, 0.01));
    // The built-in `vs` palette resolves the key to the editor background
    // (`upstream_theme_colors.dart`, `vsThemeColors`).
    expect(
      tester.widget<ColoredBox>(strip).color,
      Color(vsThemeColors['editorStickyScrollGutter.background']!),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a theme that defines editorStickyScrollGutter.background '
      'paints that colour instead of the editor background', (
    WidgetTester tester,
  ) async {
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
        'editorStickyScrollGutter.background': 0xFFAA0000,
      },
    );
    await _mount(tester, theme: theme);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    final Finder strip = find.byKey(_stripKey);
    expect(strip, findsOneWidget);
    expect(
      tester.widget<ColoredBox>(strip).color,
      const Color(0xFFAA0000),
      reason: 'the strip resolves the theme key, not the widget background',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a palette without the key falls back to the editor background '
      '(upstream registered default `editorBackground`)', (
    WidgetTester tester,
  ) async {
    // The CSS `var()` has no fallback (`stickyScroll.css:18`), but the theme
    // service always defines registered colours through their default
    // (`editorColors.ts:32-34` registers `editorStickyScrollGutter.background`
    // with `editorBackground`), so an absent palette key resolves to the
    // editor background — the same fallback the widget root already uses for
    // `editorStickyScroll.background`.
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
      },
    );
    await _mount(tester, theme: theme);
    expect(find.byKey(_stickyRowKey(2)), findsOneWidget);

    final Finder strip = find.byKey(_stripKey);
    expect(strip, findsOneWidget);
    expect(
      tester.widget<ColoredBox>(strip).color,
      theme.colors.background,
    );
    expect(
      tester.widget<ColoredBox>(strip).color,
      const Color(0xFF101010),
    );
    expect(tester.takeException(), isNull);
  });
}
