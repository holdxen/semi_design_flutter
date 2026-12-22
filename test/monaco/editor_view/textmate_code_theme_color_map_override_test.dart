// The standalone colour-map override changes only token colour resolution (the
// registry table / rendered token colours). It does NOT change the theme's
// chrome palette, its own token theme table, or `TextMateCodeTheme`'s
// theme-derived colours (`semiTheme`, `colorMap`, `colorForScope`).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/standalone/browser/standaloneThemeService.ts:333-335`:
//     `getColorTheme(): IStandaloneTheme { return this._theme; }` — the
//     theme's chrome colours and its `tokenTheme` are the theme object's own.
//   * `:337-340`: `setColorMapOverride` stores `_colorMapOverride` and calls
//     `_updateThemeOrColorMap()`; it does not mutate `_theme`.
//   * `:382-416` (`_updateThemeOrColorMap`):
//       - `:396-402` build the `.monaco-editor` CSS colour variables from
//         `this._theme.getColor(item.id, true)` — the theme's own chrome
//         palette, never the override;
//       - `:404` `const colorMap = this._colorMapOverride ||
//         this._theme.tokenTheme.getColorMap();`
//       - `:404-405` `ruleCollector.addRule(generateTokensCSSForColorMap(colorMap))`
//         and `:415` `TokenizationRegistry.setColorMap(colorMap)` — the
//         override is used only to resolve token colour *ids*.
//   * `:342-359` `setTheme` calls `_updateActualTheme`, which replaces
//     `_theme` and reruns `_updateThemeOrColorMap`; `_colorMapOverride` is
//     kept, so a theme switch changes chrome/themes while tokens stay on the
//     override.
//   * `editor/standalone/common/standaloneTheme.ts:29-33`: `IStandaloneTheme`
//     is `IColorTheme` + `tokenTheme: TokenTheme` + `themeName`; there is no
//     override field. `getColorTheme().tokenTheme` is the theme's own table.
//
// The port's `TextMateCodeTheme` mirrors that theme object: `semiTheme` is
// derived from the TextMate theme's own foreground/background (or supplied by
// the host), `colorMap` is the theme's own `Theme.getColorMap()`, and
// `colorForScope` matches through the theme's own token trie/table. The
// override layer lives on the *render* side (`SyntaxHighlighter.colorMap` via
// `setColorMapOverride`), driven by the editor/view listeners and
// `MonacoThemeService`. So none of these theme-side members may change when an
// override is active; rendering must use the override. These tests pin that
// split and prove a global theme switch updates the theme-side palette while
// the rendered tokens keep the override until cleared.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show RawTheme, Theme, parseRawGrammar;
import 'package:semi_design_flutter/src/monaco/theme/monaco_theme_service.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

/// A small TextMate grammar: `foo` is the only keyword scope, everything else
/// is default text.
const String _grammarJson = r'''
{
  "scopeName": "source.theme-chrome-override-test",
  "patterns": [
    {"match": "\\bfoo\\b", "name": "keyword.other.theme-chrome-override-test"}
  ]
}
''';

const List<String> _keywordScope = <String>[
  'keyword.other.theme-chrome-override-test',
];

RawTheme _rawTheme({
  required String keywordHex,
  required String defaultHex,
  String backgroundHex = '#ffffff',
}) => <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': defaultHex,
        'background': backgroundHex,
      },
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': keywordHex},
    },
  ],
};

TextMateCodeTheme _textMateTheme({
  required String keywordHex,
  required String defaultHex,
  RawTheme? rawTheme,
  bool followGlobalTheme = false,
}) => TextMateCodeTheme.fromGrammar(
  rawGrammar: parseRawGrammar(_grammarJson, 'theme-chrome-override-test.json'),
  rawTheme:
      rawTheme ??
      _rawTheme(keywordHex: keywordHex, defaultHex: defaultHex),
  followGlobalTheme: followGlobalTheme,
);

/// Copies [themeMap] and replaces the tokens' colour slots *at their existing
/// ids*: DefaultForeground (1), DefaultBackground (2) and the keyword slot.
List<String?> _overrideTable(
  List<String?> themeMap, {
  required String keywordFromHex,
  required String keywordToHex,
  required String defaultForegroundHex,
  required String backgroundHex,
}) {
  final List<String?> table = List<String?>.of(themeMap);
  table[1] = defaultForegroundHex.toUpperCase();
  table[2] = backgroundHex.toUpperCase();
  bool replaced = false;
  for (int i = 3; i < table.length; i++) {
    if (table[i]?.toUpperCase() == keywordFromHex.toUpperCase()) {
      table[i] = keywordToHex.toUpperCase();
      replaced = true;
    }
  }
  expect(replaced, isTrue, reason: 'keyword colour $keywordFromHex in $themeMap');
  return table;
}

Color? _colorAtInSpan(TextSpan span, int offset) {
  final List<InlineSpan>? children = span.children;
  if (children == null) return span.style?.color;
  int cursor = 0;
  for (final InlineSpan child in children) {
    final TextSpan run = child as TextSpan;
    final int end = cursor + (run.text?.length ?? 0);
    if (offset >= cursor && offset < end) return run.style?.color;
    cursor = end;
  }
  return null;
}

/// The painted foreground at [offset] of the row whose text is [text], read
/// from `RenderEditorLine.debugTextSpan` (the render side, not the cache).
Color? _paintedColorAt(WidgetTester tester, String text, int offset) {
  final Iterable<EditorLineWidget> rows = tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  );
  final EditorLineWidget row = rows.firstWhere(
    (EditorLineWidget row) => row.line.text == text,
    orElse: () => fail(
      'no EditorLineWidget with text "$text" among '
      '${rows.map((EditorLineWidget row) => row.line.text).toList()}',
    ),
  );
  final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
    find.byWidget(row),
  );
  return _colorAtInSpan(render.debugTextSpan, offset);
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });
  tearDown(() {
    MonacoThemeService.resetForTesting();
    MonacoThemes.resetForTesting();
    clearFontMeasurementCache();
  });

  testWidgets(
    'the override changes only rendered token colours: theme table, chrome '
    'palette and colorForScope stay the theme\'s own',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(tm.dispose);
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final List<String?> override = _overrideTable(
        ownMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
        backgroundHex: '#101010',
      );
      expect(override, isNot(equals(ownMap)));

      // Theme-side state before the override.
      final SemiCodeTheme chromeBefore = tm.semiTheme;
      expect(tm.semiTheme.colors.background.toARGB32(), 0xFFFFFFFF);
      expect(tm.semiTheme.colors.foreground.toARGB32(), 0xFF111111);
      expect(tm.semiTheme.colors.selection.toARGB32(), 0xFFADD6FF);
      expect(tm.semiTheme.colors.buttonForeground!.toARGB32(), 0xFF111111);
      expect(tm.colorForScope(_keywordScope), const Color(0xFFFF0000));
      expect(tm.highlighter.themeColorMap, ownMap);
      expect(tm.highlighter.colorMap, ownMap);
      final RawTheme globalThemeBefore = MonacoThemes.currentTheme.tokenTheme;

      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: tm.semiTheme,
            highlighter: tm.highlighter,
          ),
        ),
      );
      await tester.pump();
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      MonacoThemeService.setColorMap(override);
      await tester.pump();

      // Effective registry table (`override ?? theme table`).
      expect(MonacoThemeService.colorMapOverride, override);
      expect(MonacoThemeService.colorMapFor(MonacoThemes.vs), override);

      // The render side (host-pushed override layer) paints the override.
      final SyntaxHighlighter highlighter = tm.highlighter;
      expect(highlighter.colorMap, override);
      expect(highlighter.colorMapOverride, override);
      expect(highlighter.themeColorMap, ownMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // Upstream truth: `getColorTheme()` returns `_theme`, whose chrome
      // colours (`_theme.getColor`) and own tokenTheme are untouched by the
      // override. The port's theme-side members must stay exactly the same.
      expect(identical(tm.semiTheme, chromeBefore), isTrue);
      expect(tm.semiTheme.colors.background.toARGB32(), 0xFFFFFFFF);
      expect(tm.semiTheme.colors.foreground.toARGB32(), 0xFF111111);
      expect(tm.semiTheme.colors.selection.toARGB32(), 0xFFADD6FF);
      expect(tm.semiTheme.colors.currentLineBorder!.toARGB32(), 0xFFEEEEEE);
      expect(tm.semiTheme.colors.buttonForeground!.toARGB32(), 0xFF111111);
      expect(tm.colorMap, ownMap);
      expect(tm.colorForScope(_keywordScope), const Color(0xFFFF0000));
      expect(identical(MonacoThemes.currentTheme.tokenTheme, globalThemeBefore),
          isTrue);
      expect(
        MonacoThemes.vs.semiTheme.colors.background.toARGB32(),
        0xFFFFFFFE,
      );
      expect(MonacoThemeService.themeColorMapFor(MonacoThemes.vs), isNot(override));

      // Clearing the override restores the highlighter's own table; the theme
      // side never moved.
      MonacoThemeService.setColorMap(null);
      await tester.pump();
      expect(MonacoThemeService.colorMapOverride, isNull);
      expect(highlighter.colorMap, ownMap);
      expect(highlighter.colorMapOverride, isNull);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));
      expect(identical(tm.semiTheme, chromeBefore), isTrue);
      expect(tm.colorForScope(_keywordScope), const Color(0xFFFF0000));
      expect(tm.colorMap, ownMap);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a global theme switch under an active override: chrome palette and '
    'colorForScope follow the new theme while rendered tokens keep the '
    'override until cleared',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#0000FF',
        defaultHex: '#000000',
        rawTheme: MonacoThemes.vs.tokenTheme,
        followGlobalTheme: true,
      );
      addTearDown(tm.dispose);
      final List<String?> vsMap = Theme.createFromRawTheme(
        MonacoThemes.vs.tokenTheme,
      ).getColorMap();
      final List<String?> override = _overrideTable(
        vsMap,
        keywordFromHex: '#0000FF',
        keywordToHex: '#00FF00',
        defaultForegroundHex: '#0A0B0C',
        backgroundHex: '#101010',
      );

      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: tm.semiTheme,
            highlighter: tm.highlighter,
          ),
        ),
      );
      await tester.pump();
      expect(tm.colorForScope(_keywordScope), const Color(0xFF0000FF));
      expect(tm.semiTheme.colors.background.toARGB32(),
          SemiCodeTheme.vs.colors.background.toARGB32());
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF0000FF));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF000000));

      MonacoThemeService.setColorMap(override);
      await tester.pump();
      expect(tm.highlighter.colorMap, override);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0A0B0C));
      // Still the vs chrome palette / vs own `colorForScope`.
      expect(tm.semiTheme.colors.background.toARGB32(),
          SemiCodeTheme.vs.colors.background.toARGB32());
      expect(tm.colorForScope(_keywordScope), const Color(0xFF0000FF));

      // `setTheme` -> the theme-side palette and own token table change (the
      // TextMate theme rebuilt for `vs-dark`), while `_colorMapOverride` is
      // kept (`standaloneThemeService.ts:342-359,404`).
      MonacoThemes.setTheme('vs-dark');
      await tester.pump();

      final List<String?> vsDarkMap = Theme.createFromRawTheme(
        MonacoThemes.vsDark.tokenTheme,
      ).getColorMap();
      expect(tm.semiTheme.colors.background.toARGB32(),
          SemiCodeTheme.vsDark.colors.background.toARGB32());
      expect(tm.semiTheme.colors.foreground.toARGB32(),
          SemiCodeTheme.vsDark.colors.foreground.toARGB32());
      expect(tm.colorMap, vsDarkMap);
      // The theme's own `colorForScope` follows the new theme: vs-dark
      // keyword #569CD6, not the override's #00FF00.
      expect(tm.colorForScope(_keywordScope), const Color(0xFF569CD6));
      expect(tm.colorForScope(_keywordScope), isNot(const Color(0xFF00FF00)));
      // Rendering still uses the override *table*: the rethemed tokenizer now
      // packs vs-dark's colour ids (keyword #569CD6 is a different id than in
      // vs), and those ids index the unchanged override table — upstream
      // `_colorMapOverride || this._theme.tokenTheme.getColorMap()`
      // (`standaloneThemeService.ts:404`) likewise keeps the old override
      // table across a theme switch rather than re-mapping slots.
      expect(MonacoThemeService.colorMapOverride, override);
      expect(tm.highlighter.colorMap, override);
      expect(tm.highlighter.themeColorMap, vsDarkMap);
      final int darkKeywordId = vsDarkMap.indexOf('#569CD6');
      expect(darkKeywordId, greaterThan(2));
      expect(
        _paintedColorAt(tester, 'foo x', 0),
        Color(
          0xFF000000 |
              int.parse(override[darkKeywordId]!.substring(1), radix: 16),
        ),
      );
      expect(_paintedColorAt(tester, 'foo x', 0), isNot(const Color(0xFF569CD6)));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0A0B0C));

      // Clear: rendered tokens fall back to the *current* (vs-dark) theme's
      // table; the theme-side palette was already vs-dark.
      MonacoThemeService.setColorMap(null);
      await tester.pump();
      expect(tm.highlighter.colorMap, vsDarkMap);
      expect(tm.colorMap, vsDarkMap);
      expect(tm.colorForScope(_keywordScope), const Color(0xFF569CD6));
      expect(tm.semiTheme.colors.background.toARGB32(),
          SemiCodeTheme.vsDark.colors.background.toARGB32());
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF569CD6));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFFD4D4D4));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
