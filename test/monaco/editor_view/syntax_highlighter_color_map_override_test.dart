// Rendered SyntaxHighlighter consumes the standalone colour-map override
// (MON-F-59 residual: "rendered highlighter 不消费 override 且
// mount/swap/retheme 可覆盖（last-synced-wins）").
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/standalone/browser/standaloneThemeService.ts:237,260`
//     (`_colorMapOverride: Color[] | null`), `:337-340`
//     (`setColorMapOverride` stores it and calls `_updateThemeOrColorMap`),
//     `:382-416` (`_updateThemeOrColorMap`):
//       `const colorMap = this._colorMapOverride || this._theme.tokenTheme.getColorMap();`
//       `ruleCollector.addRule(generateTokensCSSForColorMap(colorMap));`
//       `TokenizationRegistry.setColorMap(colorMap);`
//     so the rendered token colours come from the override table while it is
//     active, a theme switch keeps it (`_colorMapOverride` is untouched by
//     `setTheme`), and clearing it falls back to the *current* theme's table.
//   * `editor/standalone/browser/standaloneLanguages.ts:370-386`
//     (`monaco.languages.setColorMap(colorMap: string[] | null)`): builds the
//     table via `Color.fromHex` and calls `setColorMapOverride`; `null` clears.
//   * `editor/common/tokenizationRegistry.ts:95-101`: `setColorMap` fires
//     `{ changedLanguages: every support, changedColorMap: true }`
//     unconditionally; `tokenizerSyntaxTokenBackend.ts:51-57` drops the model's
//     token store on that event.
//
// The port's `SyntaxHighlighter` resolves each token's colour id against its
// own `_colorMap` (`syntax_highlighter.dart`), never through the registry's
// `getColorMap()`. The view therefore has to install the override *on the
// highlighter* as a layer above its theme table (so `retheme` / a swap cannot
// drop it, and clearing it restores that table), mirror the effective table
// into the registry, and repaint.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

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
  "scopeName": "source.colour-map-override-render-test",
  "patterns": [
    {"match": "\\bfoo\\b", "name": "keyword.other.colour-map-override-render-test"}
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
      'colour-map-override-render-test.json',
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

/// Compiles a highlighter directly, for the pure `SyntaxHighlighter` layer
/// tests. Returns the grammar and default foreground too so a test can build a
/// second theme and call `retheme` with it.
({
  SyntaxHighlighter highlighter,
  Grammar grammar,
  List<String?> colorMap,
  int defaultForeground,
})
_compileHighlighter({required String keywordHex, required String defaultHex}) {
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
    parseRawGrammar(_grammarJson, 'colour-map-override-render-test.json'),
  );
  final Grammar grammar = registry.grammarForScopeName(
    'source.colour-map-override-render-test',
    1,
  )!;
  final List<String?> colorMap = registry.getColorMap();
  final int defaultForeground =
      0xFF000000 | int.parse(defaultHex.substring(1), radix: 16);
  return (
    highlighter: SyntaxHighlighter(
      grammar: grammar,
      colorMap: colorMap,
      defaultForeground: defaultForeground,
    ),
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

/// The span whose `[start, end)` contains [offset].
SyntaxSpan _spanAt(List<SyntaxSpan> spans, int offset) => spans.firstWhere(
  (SyntaxSpan span) => span.start <= offset && offset < span.end,
  orElse: () => fail('no span covering offset $offset in $spans'),
);

EditorLineWidget _rowWithText(WidgetTester tester, String text) {
  final Iterable<EditorLineWidget> rows = tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  );
  return rows.firstWhere(
    (EditorLineWidget row) => row.line.text == text,
    orElse: () => fail(
      'no EditorLineWidget with text "$text" among '
      '${rows.map((EditorLineWidget row) => row.line.text).toList()}',
    ),
  );
}

/// The foreground colour the painted `TextSpan` tree uses at [offset] of the
/// row whose text is [text]. This is the render side of the contract: it comes
/// from `RenderEditorLine.debugTextSpan`, not from the highlighter's cache.
Color? _paintedColorAt(WidgetTester tester, String text, int offset) {
  final EditorLineWidget row = _rowWithText(tester, text);
  final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
    find.byWidget(row),
  );
  return _colorAtInSpan(render.debugTextSpan, offset);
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

/// The painted foreground at [offset] for *every* row whose text is [text], in
/// tree order. Used when two editors share one highlighter.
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

  group('SyntaxHighlighter override layer', () {
    test('spans resolve through the override table; an identical re-apply is a '
        'no-op and clearing restores the theme table', () {
      final SyntaxHighlighter highlighter = _compileHighlighter(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      ).highlighter;
      const String line = 'foo x';
      List<SyntaxSpan> spans = highlighter.spansFor(
        1,
        (_) => line,
        totalLines: 1,
      );
      expect(_spanAt(spans, 0).foreground, 0xFFFF0000);
      expect(_spanAt(spans, 4).foreground, 0xFF111111);
      expect(highlighter.hasLine(1), isTrue);
      final int revision = highlighter.themeRevision;
      final List<String?> ownMap = List<String?>.of(highlighter.colorMap);
      final List<String?> overrideMap = _overrideTable(
        ownMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      expect(overrideMap, isNot(equals(ownMap)));

      // Equivalent to `monaco.languages.setColorMap(overrideMap)` reaching
      // the highlighter: spans look colour ids up in the override table,
      // which is the table the CSS classes are generated from upstream
      // (`standaloneThemeService.ts:407-410`).
      expect(highlighter.setColorMapOverride(overrideMap), isTrue);
      expect(highlighter.colorMap, overrideMap);
      expect(highlighter.colorMapOverride, overrideMap);
      expect(highlighter.themeColorMap, ownMap);
      expect(highlighter.themeRevision, revision + 1);
      expect(highlighter.hasLine(1), isFalse);
      // The stored override is a snapshot, like `MonacoThemeService`'s.
      expect(
        () => highlighter.colorMapOverride!.add('#000000'),
        throwsUnsupportedError,
      );

      spans = highlighter.spansFor(1, (_) => line, totalLines: 1);
      expect(_spanAt(spans, 0).foreground, 0xFF00FF00);
      expect(_spanAt(spans, 4).foreground, 0xFF0000FF);
      // The font style still comes from the token metadata, not the table.
      expect(_spanAt(spans, 0).fontStyle, 0);

      // Re-applying the same effective table is a no-op: a theme switch that
      // re-asserts the override must not drop the cache a second time.
      expect(
        highlighter.setColorMapOverride(List<String?>.of(overrideMap)),
        isFalse,
      );
      expect(highlighter.themeRevision, revision + 1);
      expect(highlighter.hasLine(1), isTrue);

      // Clearing returns to the highlighter's own theme table.
      expect(highlighter.setColorMapOverride(null), isTrue);
      expect(highlighter.colorMap, ownMap);
      expect(highlighter.colorMapOverride, isNull);
      expect(highlighter.hasLine(1), isFalse);
      expect(highlighter.setColorMapOverride(null), isFalse);
      spans = highlighter.spansFor(1, (_) => line, totalLines: 1);
      expect(_spanAt(spans, 0).foreground, 0xFFFF0000);
      expect(_spanAt(spans, 4).foreground, 0xFF111111);
    });

    test('a retheme while the override is active keeps the override; clearing '
        'uses the table swapped in by the retheme', () {
      final first = _compileHighlighter(
        keywordHex: '#ff0000',
        defaultHex: '#111111',
      );
      final SyntaxHighlighter highlighter = first.highlighter;
      final List<String?> overrideMap = _overrideTable(
        first.colorMap,
        keywordFromHex: '#ff0000',
        keywordToHex: '#00ff00',
        defaultForegroundHex: '#0000ff',
      );
      highlighter.setColorMapOverride(overrideMap);

      // The owner rethemes in place (`TextMateCodeTheme._applyMonacoTheme`
      // -> `SyntaxHighlighter.retheme`) to a new theme table. `retheme` must
      // not clobber `_colorMapOverride`; upstream's `_updateThemeOrColorMap`
      // keeps preferring `_colorMapOverride` across `setTheme`.
      final second = _compileHighlighter(
        keywordHex: '#aa5500',
        defaultHex: '#222222',
      );
      highlighter.retheme(
        grammar: second.grammar,
        colorMap: second.colorMap,
        defaultForeground: second.defaultForeground,
      );
      expect(highlighter.colorMap, overrideMap);
      expect(highlighter.colorMapOverride, overrideMap);
      expect(highlighter.themeColorMap, second.colorMap);
      List<SyntaxSpan> spans = highlighter.spansFor(
        1,
        (_) => 'foo x',
        totalLines: 1,
      );
      expect(_spanAt(spans, 0).foreground, 0xFF00FF00);
      expect(_spanAt(spans, 4).foreground, 0xFF0000FF);

      highlighter.setColorMapOverride(null);
      expect(highlighter.colorMap, second.colorMap);
      spans = highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
      expect(_spanAt(spans, 0).foreground, 0xFFAA5500);
      expect(_spanAt(spans, 4).foreground, 0xFF222222);
    });

    test(
      'a [null] override still shadows the theme table; the default foreground '
      'falls back to the theme when the override has no index 1',
      () {
        final SyntaxHighlighter highlighter = _compileHighlighter(
          keywordHex: '#ff0000',
          defaultHex: '#111111',
        ).highlighter;
        expect(highlighter.setColorMapOverride(<String?>[null]), isTrue);
        expect(highlighter.colorMap, <String?>[null]);
        final List<SyntaxSpan> spans = highlighter.spansFor(
          1,
          (_) => 'foo x',
          totalLines: 1,
        );
        // `ColorId.DefaultForeground` (index 1) is outside the one-slot
        // override, so the theme's default foreground is the documented
        // fallback (upstream there is no `.mtk1` rule and the editor default
        // shows through).
        expect(_spanAt(spans, 0).foreground, 0xFF111111);
        expect(_spanAt(spans, 4).foreground, 0xFF111111);
      },
    );

    test(
      'following the standalone-global override provider adopts a clear while '
      'detached lazily (table, cache, revision); an explicit override takes '
      'precedence and stops following',
      () {
        final SyntaxHighlighter highlighter = _compileHighlighter(
          keywordHex: '#ff0000',
          defaultHex: '#111111',
        ).highlighter;
        final List<String?> ownMap = List<String?>.of(highlighter.colorMap);
        final List<String?> overrideMap = _overrideTable(
          ownMap,
          keywordFromHex: '#ff0000',
          keywordToHex: '#00ff00',
          defaultForegroundHex: '#0000ff',
        );

        // The provider is standalone-global state (an editor installs the
        // static reader in `followStandaloneColorMapOverride`); a test local
        // stands in for `MonacoThemeService.colorMapOverride`.
        List<String?>? global = overrideMap;
        highlighter.followStandaloneColorMapOverride(() => global);
        expect(highlighter.colorMapOverride, overrideMap);
        expect(highlighter.colorMap, overrideMap);
        List<SyntaxSpan> spans = highlighter.spansFor(
          1,
          (_) => 'foo x',
          totalLines: 1,
        );
        expect(_spanAt(spans, 0).foreground, 0xFF00FF00);
        expect(_spanAt(spans, 4).foreground, 0xFF0000FF);
        final int revision = highlighter.themeRevision;
        expect(highlighter.hasLine(1), isTrue);

        // Clear while no host is attached: no setter, no listener. The getter
        // already reflects the cleared provider, and the next span read
        // re-syncs the layer, bumps the revision and invalidates the cache.
        global = null;
        expect(highlighter.colorMapOverride, isNull);
        expect(highlighter.colorMap, ownMap);
        expect(highlighter.themeColorMap, ownMap);
        spans = highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
        expect(highlighter.colorMapOverride, isNull);
        expect(highlighter.themeRevision, revision + 1);
        expect(_spanAt(spans, 0).foreground, 0xFFFF0000);
        expect(_spanAt(spans, 4).foreground, 0xFF111111);

        // Re-activating the global override is adopted on the next read too.
        global = overrideMap;
        spans = highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
        expect(highlighter.colorMapOverride, overrideMap);
        expect(_spanAt(spans, 0).foreground, 0xFF00FF00);
        expect(highlighter.themeRevision, revision + 2);

        // An explicitly installed table that differs from the followed value
        // is the caller's deliberate layer: it takes precedence and stops
        // following (a later provider change no longer affects this object).
        final List<String?> explicit = List<String?>.of(overrideMap);
        explicit[1] = '#123456';
        expect(highlighter.setColorMapOverride(explicit), isTrue);
        expect(highlighter.colorMapOverride, explicit);
        expect(highlighter.colorMap, explicit);
        global = null;
        expect(highlighter.colorMapOverride, explicit);
        expect(highlighter.colorMap, explicit);

        // Stopping following with `null` keeps that explicit layer.
        highlighter.followStandaloneColorMapOverride(null);
        expect(highlighter.colorMapOverride, explicit);
        expect(highlighter.colorMap, explicit);
        expect(highlighter.themeColorMap, ownMap);
      },
    );
  });

  group('SemiCodeEditor rendered override', () {
    testWidgets(
      'rendered rows paint the override table, the registry mirrors it, and '
      'clearing restores the highlighter table and repaints',
      (WidgetTester tester) async {
        final TextMateCodeTheme tm = _textMateTheme(
          keywordHex: '#ff0000',
          defaultHex: '#111111',
        );
        addTearDown(tm.dispose);
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo x',
          languageId: 'json',
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: controller,
              monaco: monaco,
              theme: tm.semiTheme,
              highlighter: tm.highlighter,
            ),
          ),
        );
        await tester.pump();

        final SyntaxHighlighter highlighter = tm.highlighter;
        // Seed the highlighter cache explicitly so the flush below is observed.
        highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
        expect(highlighter.hasLine(1), isTrue);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

        final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
          find.byType(SemiCodeEditor),
        );
        final TextModelTokenization tokenization =
            state.textModelForTest.tokenization;
        tokenization.getLineTokens(1);
        expect(tokenization.hasAccurateTokensForLine(1), isTrue);

        final List<String?> ownMap = List<String?>.of(highlighter.colorMap);
        final List<String?> overrideMap = _overrideTable(
          ownMap,
          keywordFromHex: '#ff0000',
          keywordToHex: '#00ff00',
          defaultForegroundHex: '#0000ff',
        );
        final int revision = highlighter.themeRevision;
        final List<TokenizationSupportChangedEvent> registryEvents =
            <TokenizationSupportChangedEvent>[];
        monaco.tokenizers.addChangeListener(registryEvents.add);
        final List<ModelTokensChangedEvent> tokenEvents =
            <ModelTokensChangedEvent>[];
        tokenization.addTokenChangeListener(tokenEvents.add);

        // `monaco.languages.setColorMap` -> standalone-global override.
        monaco.languages.setColorMap(overrideMap);

        // The highlighter's effective table is the override; its own theme
        // table is kept underneath, and the cached spans were dropped.
        expect(highlighter.colorMap, overrideMap);
        expect(highlighter.colorMapOverride, overrideMap);
        expect(highlighter.themeColorMap, ownMap);
        expect(highlighter.themeRevision, revision + 1);
        expect(highlighter.hasLine(1), isFalse);
        // Registry matches the override (`standaloneThemeService.ts:415`).
        expect(monaco.tokenizers.getColorMap(), overrideMap);
        // One registry colour-map event: the facade pushed the override and the
        // view's mirror was a no-op.
        expect(registryEvents, hasLength(1));
        expect(registryEvents.single.changedColorMap, isTrue);
        expect(registryEvents.single.changedLanguages, contains('json'));
        // The model token store flushed and announced a full-range change
        // (`tokenizerSyntaxTokenBackend.ts:51-57`).
        expect(tokenEvents, hasLength(1));
        expect(tokenEvents.single.ranges.single.startLineNumber, 1);
        expect(tokenEvents.single.ranges.single.endLineNumber, 1);
        expect(tokenization.hasAccurateTokensForLine(1), isFalse);

        await tester.pump();

        // The painted span tree uses the override colours, including the
        // override's `ColorId.DefaultForeground` for plain text.
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

        // Clear: the facade pushes the current theme table, then the view
        // re-asserts the highlighter's own table (the table actually painted,
        // which differs from `vs`), and repaints back to the custom colours.
        // So the override push above plus these two are three colour-map
        // changes in total, matching a theme switch without an override.
        monaco.languages.setColorMap(null);
        await tester.pump();

        expect(highlighter.colorMapOverride, isNull);
        expect(highlighter.colorMap, ownMap);
        expect(monaco.tokenizers.getColorMap(), ownMap);
        expect(registryEvents, hasLength(3));
        expect(registryEvents.last.changedColorMap, isTrue);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a global theme switch while an override is active keeps painting the '
      'override; clearing restores a non-following custom table',
      (WidgetTester tester) async {
        final TextMateCodeTheme tm = _textMateTheme(
          keywordHex: '#ff0000',
          defaultHex: '#111111',
          followGlobalTheme: false,
        );
        addTearDown(tm.dispose);
        final List<String?> customMap = List<String?>.of(tm.colorMap);
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo x',
          languageId: 'json',
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: controller,
              monaco: monaco,
              theme: tm.semiTheme,
              highlighter: tm.highlighter,
            ),
          ),
        );
        await tester.pump();
        final SyntaxHighlighter highlighter = tm.highlighter;
        expect(monaco.tokenizers.getColorMap(), customMap);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));

        final List<String?> overrideMap = _overrideTable(
          customMap,
          keywordFromHex: '#ff0000',
          keywordToHex: '#00ff00',
          defaultForegroundHex: '#0000ff',
        );
        // The lower-level service setter also drives the rendered highlighter.
        MonacoThemeService.setColorMapOverride(overrideMap);
        await tester.pump();
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
        expect(monaco.tokenizers.getColorMap(), overrideMap);

        final List<TokenizationSupportChangedEvent> registryEvents =
            <TokenizationSupportChangedEvent>[];
        monaco.tokenizers.addChangeListener(registryEvents.add);
        final int revisionBefore = highlighter.themeRevision;

        // `setTheme('vs-dark')` -> `_updateThemeOrColorMap`: the override is
        // still preferred, the non-following highlighter is not rethemed.
        MonacoThemes.setTheme('vs-dark');
        await tester.pump();

        expect(highlighter.colorMapOverride, overrideMap);
        expect(highlighter.colorMap, overrideMap);
        expect(highlighter.themeColorMap, customMap);
        expect(highlighter.themeRevision, revisionBefore);
        expect(monaco.tokenizers.getColorMap(), overrideMap);
        expect(monaco.tokenizers.getDefaultBackground(), '#FFFFFF');
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));
        // Only the facade's push: the view did not overwrite the override with
        // the highlighter's own table.
        expect(registryEvents, hasLength(1));

        // Clear: the highlighter's own table is restored, not the global
        // `vs-dark` table.
        monaco.languages.setColorMap(null);
        await tester.pump();
        expect(highlighter.colorMapOverride, isNull);
        expect(highlighter.colorMap, customMap);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));
        expect(monaco.tokenizers.getColorMap(), customMap);
        expect(
          monaco.tokenizers.getColorMap(),
          isNot(
            equals(MonacoThemeService.themeColorMapFor(MonacoThemes.vsDark)),
          ),
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a theme-following highlighter rethemes under an override but keeps '
      'painting the override until it is cleared',
      (WidgetTester tester) async {
        final TextMateCodeTheme tm = _textMateTheme(
          keywordHex: '#ff0000',
          defaultHex: '#111111',
          followGlobalTheme: true,
        );
        addTearDown(tm.dispose);
        final List<String?> darkMap = MonacoThemeService.themeColorMapFor(
          MonacoThemes.vsDark,
        );
        // The override table is index-aligned with the active theme's colour
        // ids. `vs-dark` interns more colours than the fixture theme and the
        // keyword rule may land at a later id after the retheme, so every
        // non-default slot carries the override keyword colour (the fixture
        // grammar has only the keyword and default scopes).
        final int tableLength = tm.colorMap.length > darkMap.length
            ? tm.colorMap.length
            : darkMap.length;
        final List<String?> overrideMap = <String?>[
          null,
          '#0000FF',
          '#FFFFFF',
          for (int i = 3; i < tableLength; i++) '#00FF00',
        ];
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo x',
          languageId: 'json',
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: controller,
              monaco: monaco,
              theme: tm.semiTheme,
              highlighter: tm.highlighter,
            ),
          ),
        );
        await tester.pump();
        monaco.languages.setColorMap(overrideMap);
        await tester.pump();
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));

        final List<TokenizationSupportChangedEvent> registryEvents =
            <TokenizationSupportChangedEvent>[];
        monaco.tokenizers.addChangeListener(registryEvents.add);

        // The theme-following `TextMateCodeTheme` rethemes itself in place on
        // the global switch (`_applyMonacoTheme` -> `retheme`); the override
        // layer survives the retheme, so the rendered colours are still the
        // override's.
        final int revisionBefore = tm.highlighter.themeRevision;
        MonacoThemes.setTheme('vs-dark');
        await tester.pump();

        expect(tm.highlighter.themeRevision, greaterThan(revisionBefore));
        expect(tm.highlighter.themeColorMap, darkMap);
        expect(tm.colorMap, darkMap);
        expect(tm.highlighter.colorMapOverride, overrideMap);
        expect(tm.highlighter.colorMap, overrideMap);
        expect(monaco.tokenizers.getColorMap(), overrideMap);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));
        // One colour-map event: the facade pushed the override; the view's
        // retheme handling compared tables and did not push a duplicate.
        expect(registryEvents, hasLength(1));

        // Clearing restores the *new* (vs-dark) theme table the retheme
        // installed, not the highlighter's original raw theme.
        monaco.languages.setColorMap(null);
        await tester.pump();
        expect(tm.highlighter.colorMapOverride, isNull);
        expect(tm.highlighter.colorMap, darkMap);
        expect(monaco.tokenizers.getColorMap(), darkMap);
        expect(monaco.tokenizers.getDefaultBackground(), '#1E1E1E');
        // vs-dark `keyword` is `#569CD6`.
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF569CD6));

        await tester.pumpWidget(const SizedBox.shrink());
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
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo x',
          languageId: 'json',
        );
        addTearDown(controller.dispose);
        final List<String?> ownMap = List<String?>.of(tm.colorMap);
        final List<String?> overrideMap = _overrideTable(
          ownMap,
          keywordFromHex: '#ff0000',
          keywordToHex: '#00ff00',
          defaultForegroundHex: '#0000ff',
        );

        // Override active before the editor exists; the facade starts on it
        // (`Monaco()` constructor + `_applyThemeTokenColorMap`).
        MonacoThemeService.setColorMapOverride(overrideMap);
        expect(monaco.tokenizers.getColorMap(), overrideMap);

        final List<TokenizationSupportChangedEvent> registryEvents =
            <TokenizationSupportChangedEvent>[];
        monaco.tokenizers.addChangeListener(registryEvents.add);

        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: controller,
              monaco: monaco,
              theme: tm.semiTheme,
              highlighter: tm.highlighter,
            ),
          ),
        );
        await tester.pump();

        expect(tm.highlighter.colorMapOverride, overrideMap);
        expect(tm.highlighter.colorMap, overrideMap);
        expect(tm.highlighter.themeColorMap, ownMap);
        expect(monaco.tokenizers.getColorMap(), overrideMap);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));
        // Mounting on an active override does not fire another colour-map
        // change: the facade's registry and the highlighter's effective table
        // already agree.
        expect(registryEvents, isEmpty);

        MonacoThemeService.setColorMapOverride(null);
        await tester.pump();
        expect(tm.highlighter.colorMapOverride, isNull);
        expect(tm.highlighter.colorMap, ownMap);
        expect(monaco.tokenizers.getColorMap(), ownMap);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'swapping the highlighter while an override is active keeps the '
      'override; clearing restores the new highlighter table',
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
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo x',
          languageId: 'json',
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: controller,
              monaco: monaco,
              theme: first.semiTheme,
              highlighter: first.highlighter,
            ),
          ),
        );
        await tester.pump();
        monaco.languages.setColorMap(overrideMap);
        await tester.pump();
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));

        final List<TokenizationSupportChangedEvent> registryEvents =
            <TokenizationSupportChangedEvent>[];
        monaco.tokenizers.addChangeListener(registryEvents.add);

        // Swap the caller-owned highlighter while the override is active: the
        // new highlighter must be moved onto the override before its own table
        // is mirrored, and the registry must not end on `second`'s table.
        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: controller,
              monaco: monaco,
              theme: second.semiTheme,
              highlighter: second.highlighter,
            ),
          ),
        );
        await tester.pump();

        expect(second.highlighter.colorMapOverride, overrideMap);
        expect(second.highlighter.colorMap, overrideMap);
        expect(second.highlighter.themeColorMap, secondMap);
        expect(monaco.tokenizers.getColorMap(), overrideMap);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));
        // The swap re-applied the override without an extra registry event:
        // the registry already held the override table.
        expect(registryEvents, isEmpty);

        // Clearing restores the *new* highlighter's own table, not the old one.
        monaco.languages.setColorMap(null);
        await tester.pump();
        expect(second.highlighter.colorMapOverride, isNull);
        expect(second.highlighter.colorMap, secondMap);
        expect(monaco.tokenizers.getColorMap(), secondMap);
        expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00AA00));
        expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF222222));
        expect(registryEvents.last.changedColorMap, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'two editors sharing one highlighter both repaint on override and clear',
      (WidgetTester tester) async {
        final TextMateCodeTheme tm = _textMateTheme(
          keywordHex: '#ff0000',
          defaultHex: '#111111',
        );
        addTearDown(tm.dispose);
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorController first = MonacoEditorController(
          text: 'foo x',
          languageId: 'json',
        );
        final MonacoEditorController second = MonacoEditorController(
          text: 'foo x',
          languageId: 'json',
        );
        addTearDown(first.dispose);
        addTearDown(second.dispose);

        await tester.pumpWidget(
          _host(
            Column(
              children: <Widget>[
                Expanded(
                  child: SemiCodeEditor(
                    controller: first,
                    monaco: monaco,
                    theme: tm.semiTheme,
                    highlighter: tm.highlighter,
                  ),
                ),
                Expanded(
                  child: SemiCodeEditor(
                    controller: second,
                    monaco: monaco,
                    theme: tm.semiTheme,
                    highlighter: tm.highlighter,
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pump();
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
        monaco.languages.setColorMap(overrideMap);
        await tester.pump();

        // The first view's listener installs the override on the shared
        // highlighter; the second view must still rebuild its already-built
        // rows so both editors paint the override.
        expect(_paintedColorsForText(tester, 'foo x', 0), <Color?>[
          const Color(0xFF00FF00),
          const Color(0xFF00FF00),
        ]);
        expect(_paintedColorsForText(tester, 'foo x', 4), <Color?>[
          const Color(0xFF0000FF),
          const Color(0xFF0000FF),
        ]);
        expect(monaco.tokenizers.getColorMap(), overrideMap);

        monaco.languages.setColorMap(null);
        await tester.pump();
        expect(_paintedColorsForText(tester, 'foo x', 0), <Color?>[
          const Color(0xFFFF0000),
          const Color(0xFFFF0000),
        ]);
        expect(tm.highlighter.colorMap, ownMap);
        expect(monaco.tokenizers.getColorMap(), ownMap);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
