// Rendered `SemiCodeView` consumes the standalone colour-map override
// (MON-F-59 residual: "SemiCodeView read-only viewer 无 MonacoThemeService
// listener（independent viewer highlighter won't consume override/repaint）").
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/standalone/browser/standaloneThemeService.ts:237,260`
//     (`_colorMapOverride: Color[] | null`), `:337-340`
//     (`setColorMapOverride` stores it and calls `_updateThemeOrColorMap`),
//     `:382-416` (`_updateThemeOrColorMap`):
//       `const colorMap = this._colorMapOverride || this._theme.tokenTheme.getColorMap();`
//       `ruleCollector.addRule(generateTokensCSSForColorMap(colorMap));`
//       `TokenizationRegistry.setColorMap(colorMap);`
//     so rendered token colours come from the override table while it is
//     active, a theme switch keeps it (`_colorMapOverride` is untouched by
//     `setTheme`), and clearing it falls back to the *current* theme's table.
//   * `editor/standalone/browser/standaloneLanguages.ts:370-386`
//     (`monaco.languages.setColorMap(colorMap: string[] | null)`): builds the
//     table via `Color.fromHex` and calls `setColorMapOverride`; `null` clears.
//
// The port's `SyntaxHighlighter` resolves each token's colour id against its
// own colour table (`syntax_highlighter.dart`), never through a tokenization
// registry. A read-only `SemiCodeView` renders from the caller-owned
// highlighter only (it owns no `Monaco` facade / registry, unlike
// `SemiCodeEditor`), so it has to install the override *on that highlighter*
// as a layer above its theme table — so a retheme / swap cannot drop it and
// clearing it restores the table underneath — and repaint whenever the
// standalone-global override changes.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';
import 'package:semi_design_flutter/src/monaco/theme/monaco_theme_service.dart';

Widget _host(Widget child, {double width = 400, double height = 200}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

/// A small TextMate grammar: `foo` is the only keyword scope, everything else
/// is default text.
const String _grammarJson = r'''
{
  "scopeName": "source.semi-code-view-override-test",
  "patterns": [
    {"match": "\\bfoo\\b", "name": "keyword.other.semi-code-view-override-test"}
  ]
}
''';

/// A theme whose default foreground is [defaultHex] and whose keyword colour is
/// [keywordHex]. Both differ from every built-in table, so a restored theme
/// table can be told apart from `vs` / `vs-dark`.
TextMateCodeTheme _textMateTheme({
  required String keywordHex,
  required String defaultHex,
  bool followGlobalTheme = false,
}) {
  return TextMateCodeTheme.fromGrammar(
    rawGrammar: parseRawGrammar(
      _grammarJson,
      'semi-code-view-override-test.json',
    ),
    rawTheme: <String, Object?>{
      'settings': <Object?>[
        <String, Object?>{
          'settings': <String, Object?>{
            'foreground': defaultHex,
            'background': '#ffffff',
          },
        },
        <String, Object?>{
          'scope': 'keyword',
          'settings': <String, Object?>{'foreground': keywordHex},
        },
      ],
    },
    followGlobalTheme: followGlobalTheme,
  );
}

/// Compiles a grammar + colour table directly, for the custom-highlighter
/// tests that do not go through `TextMateCodeTheme`.
({Grammar grammar, List<String?> colorMap, int defaultForeground}) _compile({
  required String keywordHex,
  required String defaultHex,
}) {
  final Theme theme = Theme.createFromRawTheme(<String, Object?>{
    'settings': <Object?>[
      <String, Object?>{
        'settings': <String, Object?>{
          'foreground': defaultHex,
          'background': '#ffffff',
        },
      },
      <String, Object?>{
        'scope': 'keyword',
        'settings': <String, Object?>{'foreground': keywordHex},
      },
    ],
  });
  final SyncRegistry registry = SyncRegistry(
    theme,
    const OnigurumaDartOnigLib(),
  );
  registry.addGrammar(
    parseRawGrammar(_grammarJson, 'semi-code-view-override-test.json'),
  );
  final Grammar grammar = registry.grammarForScopeName(
    'source.semi-code-view-override-test',
    1,
  )!;
  final List<String?> colorMap = registry.getColorMap();
  final int defaultForeground =
      0xFF000000 | int.parse(defaultHex.substring(1), radix: 16);
  return (
    grammar: grammar,
    colorMap: colorMap,
    defaultForeground: defaultForeground,
  );
}

/// Builds an override table aligned with [themeMap]'s colour ids: index 1
/// (`ColorId.DefaultForeground`) becomes [defaultForegroundHex], and the
/// keyword rule's slot (the only non-default colour in the fixture theme)
/// becomes [keywordToHex].
List<String?> _overrideTable(
  List<String?> themeMap, {
  required String keywordFromHex,
  required String keywordToHex,
  required String defaultForegroundHex,
}) {
  final List<String?> table = List<String?>.of(themeMap);
  table[1] = defaultForegroundHex.toUpperCase();
  bool replaced = false;
  for (int i = 3; i < table.length; i++) {
    if (table[i]?.toUpperCase() == keywordFromHex.toUpperCase()) {
      table[i] = keywordToHex.toUpperCase();
      replaced = true;
    }
  }
  expect(
    replaced,
    isTrue,
    reason: 'keyword colour $keywordFromHex in $themeMap',
  );
  return table;
}

/// A `SyntaxHighlighter` that records how often the viewer pushes the
/// standalone-global override (as a lazy follower) onto it. Used for the "no
/// duplicate listener" assertions.
class _RecordingHighlighter extends SyntaxHighlighter {
  _RecordingHighlighter({
    required super.grammar,
    required super.colorMap,
    super.defaultForeground,
  });

  int overrideCalls = 0;

  @override
  void followStandaloneColorMapOverride(List<String?>? Function()? provider) {
    overrideCalls++;
    super.followStandaloneColorMapOverride(provider);
  }
}

/// The painted foreground colour of the first row whose text is [text] at
/// [offset]. Reads `RenderEditorLine.debugTextSpan` — the render side of the
/// contract — not the highlighter's cache.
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

/// The painted foreground at [offset] for *every* row whose text is [text], in
/// tree order. Used when two viewers share one highlighter.
List<Color?> _paintedColorsForText(
  WidgetTester tester,
  String text,
  int offset,
) {
  final List<Color?> colors = <Color?>[];
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  )) {
    if (row.line.text != text) continue;
    final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
      find.byWidget(row),
    );
    colors.add(_colorAtInSpan(render.debugTextSpan, offset));
  }
  return colors;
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

/// `ChangeNotifier.hasListeners` is `@protected`; tests use it to observe
/// whether a highlighter's theme subscription was attached / detached.
// ignore: invalid_use_of_protected_member
bool _hasListeners(TextMateCodeTheme theme) => theme.hasListeners;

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
    'rendered rows paint the override table and clearing restores the '
    'highlighter table',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(tm.dispose);
      final SyntaxHighlighter highlighter = tm.highlighter;
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final int baseline = SemiCodeView.debugColorMapOverrideListenerCount;

      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: tm.semiTheme,
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();

      // Seed the highlighter cache explicitly so the flush below is observed.
      highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
      expect(highlighter.hasLine(1), isTrue);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      final List<String?> overrideMap = _overrideTable(
        ownMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      final int revision = highlighter.themeRevision;

      // `MonacoThemeService.setColorMapOverride` is the lower-level
      // `StandaloneThemeService.setColorMapOverride` counterpart
      // (`standaloneThemeService.ts:337-340`).
      MonacoThemeService.setColorMapOverride(overrideMap);

      // The highlighter's effective table is the override; its own theme table
      // is kept underneath and the cached spans were dropped.
      expect(highlighter.colorMap, overrideMap);
      expect(highlighter.colorMapOverride, overrideMap);
      expect(highlighter.themeColorMap, ownMap);
      expect(highlighter.themeRevision, revision + 1);
      expect(highlighter.hasLine(1), isFalse);

      await tester.pump();
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // `monaco.languages.setColorMap(null)` clears the override: the viewer
      // restores the highlighter's own table (the table it actually paints,
      // which differs from the global `vs` table) and repaints.
      MonacoThemeService.setColorMap(null);
      await tester.pump();

      expect(highlighter.colorMapOverride, isNull);
      expect(highlighter.colorMap, ownMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline);
    },
  );

  testWidgets(
    'mounting while an override is active paints it from the first frame; '
    'clearing restores the custom highlighter table',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(tm.dispose);
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final List<String?> overrideMap = _overrideTable(
        ownMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );

      // Override active before the viewer exists (`standaloneThemeService.ts:404`
      // prefers it over the theme table).
      MonacoThemeService.setColorMapOverride(overrideMap);
      expect(tm.highlighter.colorMapOverride, isNull);

      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: tm.semiTheme,
            highlighter: tm.highlighter,
          ),
        ),
      );

      // First frame, no extra pump: `initState` installs the override before
      // the build reads the highlighter.
      expect(tm.highlighter.colorMapOverride, overrideMap);
      expect(tm.highlighter.colorMap, overrideMap);
      expect(tm.highlighter.themeColorMap, ownMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      MonacoThemeService.setColorMapOverride(null);
      await tester.pump();
      expect(tm.highlighter.colorMapOverride, isNull);
      expect(tm.highlighter.colorMap, ownMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a global theme switch while an override is active keeps painting the '
    'override; clearing restores the non-following custom table',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
        followGlobalTheme: false,
      );
      addTearDown(tm.dispose);
      final List<String?> customMap = List<String?>.of(tm.colorMap);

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

      final List<String?> overrideMap = _overrideTable(
        customMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      MonacoThemeService.setColorMapOverride(overrideMap);
      await tester.pump();
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      final int revisionBefore = tm.highlighter.themeRevision;

      // `setTheme('vs-dark')` -> `_updateThemeOrColorMap`: the override is still
      // preferred, and the non-following highlighter is not rethemed. Re-applying
      // the same override is a no-op (no cache flush, no theme revision bump).
      MonacoThemes.setTheme('vs-dark');
      await tester.pump();

      expect(tm.highlighter.colorMapOverride, overrideMap);
      expect(tm.highlighter.colorMap, overrideMap);
      expect(tm.highlighter.themeColorMap, customMap);
      expect(tm.highlighter.themeRevision, revisionBefore);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // Clear: the highlighter's own table is restored, not the global
      // `vs-dark` table.
      MonacoThemeService.setColorMap(null);
      await tester.pump();
      expect(tm.highlighter.colorMapOverride, isNull);
      expect(tm.highlighter.colorMap, customMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));
      expect(
        tm.highlighter.colorMap,
        isNot(equals(MonacoThemeService.themeColorMapFor(MonacoThemes.vsDark))),
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a theme-following highlighter rethemes under an override but keeps '
      'painting the override until it is cleared', (WidgetTester tester) async {
    // `theme: tm.semiTheme` gives the viewer its own chrome palette, so
    // `_onGlobalThemeChanged` returns before rebuilding: the repaint has to
    // come from the highlighter's `themeListenable` notification.
    final TextMateCodeTheme tm = _textMateTheme(
      keywordHex: '#ff0000',
      defaultHex: '#111111',
      followGlobalTheme: true,
    );
    addTearDown(tm.dispose);
    final List<String?> ownMap = List<String?>.of(tm.colorMap);
    final List<String?> darkMap = MonacoThemeService.themeColorMapFor(
      MonacoThemes.vsDark,
    );
    final List<String?> vsMap = MonacoThemeService.themeColorMapFor(
      MonacoThemes.vs,
    );
    // The override table is index-aligned with the active theme's colour
    // ids. `vs-dark` interns more colours than the fixture theme and the
    // keyword rule lands at a later id after the retheme, so every non-default
    // slot carries the override keyword colour (the fixture grammar has only
    // the keyword and default scopes).
    final int tableLength = ownMap.length > darkMap.length
        ? ownMap.length
        : darkMap.length;
    final List<String?> overrideMap = <String?>[
      null,
      '#0000FF',
      '#FFFFFF',
      for (int i = 3; i < tableLength; i++) '#00FF00',
    ];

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

    // Without an override the theme-following `TextMateCodeTheme` rethemes
    // itself in place on the global switch (`_applyMonacoTheme` ->
    // `retheme`). The viewer has its own chrome theme, so `_onGlobalThemeChanged`
    // returns early: only the highlighter's `themeListenable` notification
    // rebuilds the rows.
    MonacoThemes.setTheme('vs-dark');
    await tester.pump();
    expect(tm.highlighter.themeRevision, greaterThan(0));
    expect(tm.highlighter.themeColorMap, darkMap);
    // vs-dark: keyword `#569CD6`, default foreground `#D4D4D4`.
    expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF569CD6));
    expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFFD4D4D4));

    // Install the override on the (now dark) highlighter.
    MonacoThemeService.setColorMapOverride(overrideMap);
    await tester.pump();
    expect(tm.highlighter.colorMapOverride, overrideMap);
    expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
    expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

    final int revisionBefore = tm.highlighter.themeRevision;

    // A second theme switch while the override is active: the highlighter
    // rethemes again, the override layer survives the retheme, and the rows
    // keep painting the override.
    MonacoThemes.setTheme('vs');
    await tester.pump();

    expect(tm.highlighter.themeRevision, greaterThan(revisionBefore));
    expect(tm.highlighter.themeColorMap, vsMap);
    expect(tm.highlighter.colorMapOverride, overrideMap);
    expect(tm.highlighter.colorMap, overrideMap);
    expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
    expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

    // Clearing restores the *new* (vs) theme table the retheme
    // installed, not the highlighter's original raw theme.
    MonacoThemeService.setColorMap(null);
    await tester.pump();
    expect(tm.highlighter.colorMapOverride, isNull);
    expect(tm.highlighter.colorMap, vsMap);
    // vs: keyword `#0000FF`, default foreground `#000000`.
    expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF0000FF));
    expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF000000));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'swapping the highlighter while an override is active keeps the override; '
    'clearing restores the new highlighter table',
    (WidgetTester tester) async {
      final TextMateCodeTheme first = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      final TextMateCodeTheme second = _textMateTheme(
        keywordHex: '#00aa00',
        defaultHex: '#222222',
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final List<String?> firstMap = List<String?>.of(first.colorMap);
      final List<String?> secondMap = List<String?>.of(second.colorMap);
      final List<String?> overrideMap = _overrideTable(
        firstMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      expect(secondMap, isNot(equals(overrideMap)));
      final int baseline = SemiCodeView.debugColorMapOverrideListenerCount;

      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: first.semiTheme,
            highlighter: first.highlighter,
          ),
        ),
      );
      await tester.pump();
      MonacoThemeService.setColorMapOverride(overrideMap);
      await tester.pump();
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_hasListeners(first), isTrue);

      // Swap the caller-owned highlighter while the override is active: the
      // new highlighter must be moved onto the override before it is first
      // painted, and its theme subscription must replace the old one.
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: second.semiTheme,
            highlighter: second.highlighter,
          ),
        ),
      );
      await tester.pump();

      expect(second.highlighter.colorMapOverride, overrideMap);
      expect(second.highlighter.colorMap, overrideMap);
      expect(second.highlighter.themeColorMap, secondMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));
      expect(_hasListeners(first), isFalse);
      expect(_hasListeners(second), isTrue);
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline + 1);

      // Clearing restores the *new* highlighter's own table, not the old one.
      MonacoThemeService.setColorMap(null);
      await tester.pump();
      expect(second.highlighter.colorMapOverride, isNull);
      expect(second.highlighter.colorMap, secondMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00AA00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF222222));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline);
    },
  );

  testWidgets(
    'a custom non-following highlighter without a theme notifier still takes '
    'the override and is not overwritten by a global theme switch',
    (WidgetTester tester) async {
      final ({Grammar grammar, List<String?> colorMap, int defaultForeground})
      compiled = _compile(keywordHex: '#ff0000', defaultHex: '#111111');
      final SyntaxHighlighter custom = SyntaxHighlighter(
        grammar: compiled.grammar,
        colorMap: compiled.colorMap,
        defaultForeground: compiled.defaultForeground,
      );
      expect(custom.themeListenable, isNull);
      final TextMateCodeTheme chrome = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(chrome.dispose);

      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: chrome.semiTheme,
            highlighter: custom,
          ),
        ),
      );
      await tester.pump();
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      final List<String?> overrideMap = _overrideTable(
        compiled.colorMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      MonacoThemeService.setColorMapOverride(overrideMap);
      await tester.pump();
      expect(custom.colorMapOverride, overrideMap);
      expect(custom.colorMap, overrideMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // The global theme switch does not retheme this custom highlighter (it
      // never followed the global theme), and must keep the active override
      // rather than overwrite it with the global `vs-dark` table.
      MonacoThemes.setTheme('vs-dark');
      await tester.pump();
      expect(custom.colorMapOverride, overrideMap);
      expect(custom.colorMap, overrideMap);
      expect(custom.themeColorMap, compiled.colorMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // Clearing restores the custom highlighter's own compiled table, which
      // still differs from the global `vs-dark` table.
      MonacoThemeService.setColorMap(null);
      await tester.pump();
      expect(custom.colorMapOverride, isNull);
      expect(custom.colorMap, compiled.colorMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));
      expect(
        custom.colorMap,
        isNot(equals(MonacoThemeService.themeColorMapFor(MonacoThemes.vsDark))),
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'two viewers sharing one highlighter both repaint on override and clear',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(tm.dispose);
      final int baseline = SemiCodeView.debugColorMapOverrideListenerCount;

      await tester.pumpWidget(
        _host(
          Column(
            children: <Widget>[
              Expanded(
                child: SemiCodeView(
                  text: 'foo x',
                  theme: tm.semiTheme,
                  highlighter: tm.highlighter,
                ),
              ),
              Expanded(
                child: SemiCodeView(
                  text: 'foo x',
                  theme: tm.semiTheme,
                  highlighter: tm.highlighter,
                ),
              ),
            ],
          ),
          height: 400,
        ),
      );
      await tester.pump();

      // Both viewers register their own subscription on the shared service.
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline + 2);
      expect(_paintedColorsForText(tester, 'foo x', 0), <Color?>[
        const Color(0xFFFF0000),
        const Color(0xFFFF0000),
      ]);

      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final List<String?> overrideMap = _overrideTable(
        ownMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      MonacoThemeService.setColorMapOverride(overrideMap);
      await tester.pump();

      // The first view's listener installs the override on the shared
      // highlighter; the second view must still rebuild its already-built rows
      // so both viewers paint the override.
      expect(_paintedColorsForText(tester, 'foo x', 0), <Color?>[
        const Color(0xFF00FF00),
        const Color(0xFF00FF00),
      ]);
      expect(_paintedColorsForText(tester, 'foo x', 4), <Color?>[
        const Color(0xFF0000FF),
        const Color(0xFF0000FF),
      ]);

      MonacoThemeService.setColorMap(null);
      await tester.pump();
      expect(_paintedColorsForText(tester, 'foo x', 0), <Color?>[
        const Color(0xFFFF0000),
        const Color(0xFFFF0000),
      ]);
      expect(tm.highlighter.colorMap, ownMap);
      expect(tm.highlighter.colorMapOverride, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline);
    },
  );

  testWidgets(
    'the override and highlighter-theme subscriptions are attached once and '
    'detached on dispose',
    (WidgetTester tester) async {
      final int baseline = SemiCodeView.debugColorMapOverrideListenerCount;
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(tm.dispose);
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      expect(_hasListeners(tm), isFalse);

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
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline + 1);
      expect(_hasListeners(tm), isTrue);

      // A parent rebuild with the same highlighter must neither add another
      // service listener nor another theme listener.
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo y',
            theme: tm.semiTheme,
            highlighter: tm.highlighter,
          ),
        ),
      );
      await tester.pump();
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline + 1);
      expect(_hasListeners(tm), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline);
      expect(_hasListeners(tm), isFalse);

      // A disposed viewer neither listens nor repaints and does not throw on a
      // notification (its service/theme subscriptions are gone). The shared
      // highlighter, however, now follows the standalone-global override
      // lazily: it reads the override provider on span reads even with no
      // viewer mounted, so a clear after detach restores the theme table
      // without waiting for a remount.
      final List<String?> detachedOverride = <String?>[null, '#123456'];
      MonacoThemeService.setColorMapOverride(detachedOverride);
      MonacoThemes.setTheme('vs-dark');
      await tester.pump();
      expect(tm.highlighter.colorMapOverride, detachedOverride);
      expect(tm.highlighter.colorMap, detachedOverride);
      expect(tm.highlighter.themeColorMap, ownMap);
      expect(tester.takeException(), isNull);
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline);

      // Clearing while detached is observed lazily (theme table restored, the
      // cached spans dropped) — no remount needed.
      MonacoThemeService.setColorMap(null);
      expect(tm.highlighter.colorMapOverride, isNull);
      expect(tm.highlighter.colorMap, ownMap);
      final List<SyntaxSpan> spans = tm.highlighter.spansFor(
        1,
        (_) => 'foo x',
        totalLines: 1,
      );
      expect(
        spans.firstWhere((SyntaxSpan span) => span.start == 0).foreground,
        0xFFFF0000,
      );
    },
  );

  testWidgets(
    'one viewer pushes an override change onto its highlighter through a '
    'single service subscription',
    (WidgetTester tester) async {
      final ({Grammar grammar, List<String?> colorMap, int defaultForeground})
      compiled = _compile(keywordHex: '#ff0000', defaultHex: '#111111');
      final _RecordingHighlighter highlighter = _RecordingHighlighter(
        grammar: compiled.grammar,
        colorMap: compiled.colorMap,
        defaultForeground: compiled.defaultForeground,
      );
      final TextMateCodeTheme chrome = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(chrome.dispose);
      final int baseline = SemiCodeView.debugColorMapOverrideListenerCount;

      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: chrome.semiTheme,
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();
      // `initState` installs the current (null) override before the first
      // build.
      expect(highlighter.overrideCalls, 1);
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline + 1);

      final List<String?> overrideMap = _overrideTable(
        compiled.colorMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      MonacoThemeService.setColorMapOverride(overrideMap);
      await tester.pump();
      expect(
        highlighter.overrideCalls,
        2,
        reason: 'exactly one subscription per mounted viewer',
      );
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // Clearing is one more notification, not a duplicate fold.
      MonacoThemeService.setColorMap(null);
      await tester.pump();
      expect(highlighter.overrideCalls, 3);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(SemiCodeView.debugColorMapOverrideListenerCount, baseline);
    },
  );

  testWidgets(
    'a view-only highlighter (never mounted by a SemiCodeEditor) observes a '
    'clear performed after the viewer is disposed: colorMapOverride/colorMap '
    'restore the theme table and the next spansFor re-tokenizes in theme '
    'colours, with no remount',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      addTearDown(tm.dispose);
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final List<String?> overrideMap = _overrideTable(
        ownMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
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
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(tm.highlighter.colorMapOverride, isNull);

      MonacoThemeService.setColorMapOverride(overrideMap);
      await tester.pump();
      expect(tm.highlighter.colorMapOverride, overrideMap);
      expect(tm.highlighter.colorMap, overrideMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // Detach the only viewer (no SemiCodeEditor ever mounted this
      // highlighter), then clear the standalone-global override.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      MonacoThemeService.setColorMap(null);
      expect(tm.highlighter.colorMapOverride, isNull);
      expect(tm.highlighter.colorMap, ownMap);
      expect(tm.highlighter.themeColorMap, ownMap);

      // The lazy follower notices the clear on the next span read: cached
      // override spans are dropped and the theme colours come back, without a
      // remount overwriting a stale layer.
      final List<SyntaxSpan> spans = tm.highlighter.spansFor(
        1,
        (_) => 'foo x',
        totalLines: 1,
      );
      SyntaxSpan spanAt(int offset) => spans.firstWhere(
        (SyntaxSpan span) => span.start <= offset && offset < span.end,
      );
      expect(spanAt(0).foreground, 0xFFFF0000);
      expect(spanAt(4).foreground, 0xFF111111);
    },
  );

  testWidgets(
    'changing the explicit theme prop refreshes the row base text style',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'foo x', theme: SemiCodeTheme.light)),
      );
      await tester.pump();
      EditorLineWidget row = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(row.style.color, SemiCodeTheme.light.colors.foreground);

      // The palette is rebuilt from the new `theme` prop, but the cached
      // `_textStyle` (which carries the foreground) must be re-measured too —
      // otherwise the base text keeps the old theme's colour.
      await tester.pumpWidget(
        _host(const SemiCodeView(text: 'foo x', theme: SemiCodeTheme.dark)),
      );
      await tester.pump();
      row = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(row.style.color, SemiCodeTheme.dark.colors.foreground);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
