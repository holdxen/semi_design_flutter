// Gutter folding control glyphs, colour and tooltip, derived from upstream
// `src/vs/editor/contrib/folding/browser/foldingDecorations.ts` and
// `folding.css`:
//
//  * `foldingExpandedIcon = registerIcon('folding-expanded', Codicon.chevronDown)`
//    and `foldingCollapsedIcon = registerIcon('folding-collapsed',
//    Codicon.chevronRight)`; the visual decorations carry
//    `ThemeIcon.asClassName(...)`, i.e. the codicon font glyphs — not a text
//    arrow character;
//  * `.cldr.codicon.codicon-folding-*` takes its colour from
//    `--vscode-editorGutter-foldingControlForeground`
//    (`editorGutter.foldingControlForeground`), whose registered default is
//    `iconForeground`: `#424242` light, `#C5C5C5` dark, `#FFFFFF` hc-dark,
//    `#292929` hc-light (`platform/theme/common/colors/baseColors.ts`);
//  * `linesDecorationsTooltip` is "Click to expand the range." on a collapsed
//    range and "Click to collapse the range." on an expanded one.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

Widget _host(Widget child, {bool overlay = false}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 500,
        height: 240,
        child: overlay
            ? Overlay(
                initialEntries: <OverlayEntry>[
                  OverlayEntry(builder: (BuildContext context) => child),
                ],
              )
            : child,
      ),
    ),
  ),
);

const List<FoldingRegion> _regions = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 3),
  FoldingRegion(startLine: 5, endLine: 6, isCollapsed: true),
];

class _Harness {
  _Harness(this.tester, {this.theme, MonacoEditorOptions? options})
    : controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
        options: options,
      ) {
    addTearDown(controller.dispose);
  }

  final WidgetTester tester;
  final MonacoEditorController controller;
  final SemiCodeTheme? theme;

  Future<void> pump({bool overlay = false}) async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          theme: theme,
          foldingRegions: _regions,
        ),
        overlay: overlay,
      ),
    );
    await tester.pump();
  }
}

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

CodiconIcon _foldIcon(WidgetTester tester, int startLine) {
  return tester.widget<CodiconIcon>(
    find.descendant(
      of: _foldToggle(startLine),
      matching: find.byType(CodiconIcon),
    ),
  );
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('fold controls use the folding-expanded/collapsed codicons', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    await harness.pump();

    final CodiconIcon expanded = _foldIcon(tester, 1);
    final CodiconIcon collapsed = _foldIcon(tester, 5);
    expect(
      expanded.icon?.codePoint,
      Codicon.chevronDown.codePoint,
      reason: 'foldingExpandedIcon = Codicon.chevronDown',
    );
    expect(
      collapsed.icon?.codePoint,
      Codicon.chevronRight.codePoint,
      reason: 'foldingCollapsedIcon = Codicon.chevronRight',
    );
    // The gutter icon is a codicon, not the old text arrows.
    expect(
      find.descendant(of: _foldToggle(1), matching: find.text('▾')),
      findsNothing,
    );
    expect(
      find.descendant(of: _foldToggle(5), matching: find.text('▸')),
      findsNothing,
    );

    // Tapping keeps collapsing and swaps to the collapsed chevron.
    await tester.tap(_foldToggle(1));
    await tester.pump();
    expect(
      _foldIcon(tester, 1).icon?.codePoint,
      Codicon.chevronRight.codePoint,
    );
  });

  testWidgets(
    'fold control colour follows editorGutter.foldingControlForeground',
    (WidgetTester tester) async {
      const Map<MonacoTheme, int> expected = <MonacoTheme, int>{
        MonacoThemes.vs: 0xFF424242,
        MonacoThemes.vsDark: 0xFFC5C5C5,
        MonacoThemes.hcBlack: 0xFFFFFFFF,
        MonacoThemes.hcLight: 0xFF292929,
      };
      for (final MapEntry<MonacoTheme, int> entry in expected.entries) {
        final _Harness harness = _Harness(tester, theme: entry.key.semiTheme);
        await harness.pump();
        final Color? resolved = entry.key.semiTheme.colorOrNull(
          'editorGutter.foldingControlForeground',
        );
        expect(resolved, Color(entry.value));
        expect(_foldIcon(tester, 1).color, Color(entry.value));
        expect(_foldIcon(tester, 5).color, Color(entry.value));
      }
    },
  );

  testWidgets('fold control colour falls back to icon.foreground', (
    WidgetTester tester,
  ) async {
    final SemiCodeTheme base = MonacoThemes.vsDark.semiTheme;
    final Map<String, int> withoutFoldKey = Map<String, int>.of(
      base.themeColors,
    )..remove('editorGutter.foldingControlForeground');
    expect(withoutFoldKey['icon.foreground'], isNotNull);
    final SemiCodeTheme noFoldKey = SemiCodeTheme(
      colors: base.colors,
      themeColors: withoutFoldKey,
    );
    final _Harness harness = _Harness(tester, theme: noFoldKey);
    await harness.pump();
    expect(
      _foldIcon(tester, 1).color,
      Color(withoutFoldKey['icon.foreground']!),
      reason: 'the registered default of the colour is iconForeground',
    );
  });

  testWidgets('fold controls expose the upstream expand/collapse tooltips', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.always,
      ),
    );
    await harness.pump(overlay: true);

    // `linesDecorationsTooltip`: expanded ranges say "Click to collapse the
    // range.", collapsed ranges say "Click to expand the range.".
    expect(find.byTooltip('Click to collapse the range.'), findsOneWidget);
    expect(find.byTooltip('Click to expand the range.'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Click to collapse the range.'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Click to expand the range.'), findsOneWidget);

    // The string switches with the state, like the decoration tooltip.
    await tester.tap(_foldToggle(1));
    await tester.pump();
    expect(find.byTooltip('Click to expand the range.'), findsNWidgets(2));
    expect(find.byTooltip('Click to collapse the range.'), findsNothing);
    expect(
      find.bySemanticsLabel('Click to expand the range.'),
      findsNWidgets(2),
    );
    semantics.dispose();
  });
}
