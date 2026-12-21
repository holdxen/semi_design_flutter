// Theme-service -> tokenization-registry colour map wiring (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `standalone/browser/standaloneThemeService.ts:404,415`:
//       `const colorMap = this._colorMapOverride || this._theme.tokenTheme.getColorMap();`
//       ...
//       `TokenizationRegistry.setColorMap(colorMap);`
//     `_updateThemeOrColorMap` runs from the constructor and every `setTheme`
//     / color-map-override change.
//   * `workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:342-357`:
//     `_updateTheme` sets `TokenizationRegistry.setColorMap(toColorMap(tokenColorMap))`
//     after retheming the grammar factory.
//   * `editor/common/tokenizationRegistry.ts:95-101`: `setColorMap` stores the
//     table and fires `{ changedLanguages: all registered supports,
//     changedColorMap: true }` unconditionally.
//   * `editor/common/model/tokens/tokenizerSyntaxTokenBackend.ts:51-57`: the
//     model backend resets its token store when its language is in
//     `changedLanguages` (no separate `changedColorMap` check); `todo_resetTokenization`
//     flushes the store and fires a full-range token change.
//
// The port keeps `MonacoThemes` as the theme service and one
// `LanguageTokenizationRegistry` per `Monaco` facade. The facade therefore
// installs the active theme's `Theme.getColorMap()` table at construction and
// follows `MonacoThemes.current`; a mounted `SemiCodeEditor` mirrors a
// caller-owned TextMate highlighter's table (the table it actually paints with,
// which may differ from the global theme) and re-asserts it on retheme.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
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

List<String?> _tokenColorMap(MonacoTheme theme) =>
    Theme.createFromRawTheme(theme.tokenTheme).getColorMap();

/// A small TextMate theme with its own token colours: default foreground
/// `#111111`, keyword foreground `#ff0000` — neither is the built-in `vs`
/// table, so a registry that follows the highlighter can be told apart from
/// one that follows the global theme.
TextMateCodeTheme _customTextMateTheme({required bool followGlobalTheme}) {
  const String grammar = r'''
{
  "scopeName": "source.theme-colour-map-test",
  "patterns": [
    {"match": "\\bfoo\\b", "name": "keyword.other.theme-colour-map-test"}
  ]
}
''';
  return TextMateCodeTheme.fromGrammar(
    rawGrammar: parseRawGrammar(grammar, 'theme-colour-map-test.json'),
    rawTheme: <String, Object?>{
      'settings': <Object?>[
        <String, Object?>{
          'settings': <String, Object?>{
            'foreground': '#111111',
            'background': '#ffffff',
          },
        },
        <String, Object?>{
          'scope': 'keyword',
          'settings': <String, Object?>{'foreground': '#ff0000'},
        },
      ],
    },
    followGlobalTheme: followGlobalTheme,
  );
}

void main() {
  setUp(MonacoThemes.resetForTesting);
  tearDown(MonacoThemes.resetForTesting);

  test('a Monaco facade installs the default theme token colour map', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    // `standaloneThemeService._updateThemeOrColorMap` runs at startup:
    // `colorMap = theme.tokenTheme.getColorMap()` -> `setColorMap`.
    expect(monaco.tokenizers.getColorMap(), _tokenColorMap(MonacoThemes.vs));
    // `getDefaultBackground` -> `ColorId.DefaultBackground` (index 2) of the
    // same table (`tokenizationRegistry.ts:107-112`), `#fffffe` for `vs`.
    expect(monaco.tokenizers.getDefaultBackground(), '#FFFFFE');
  });

  test('setTheme pushes the new theme map to every live facade and notifies', () {
    final Monaco first = Monaco();
    final Monaco second = Monaco();
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    final List<String?> vsMap = _tokenColorMap(MonacoThemes.vs);
    final List<String?> darkMap = _tokenColorMap(MonacoThemes.vsDark);
    expect(vsMap, isNot(equals(darkMap)));

    final List<TokenizationSupportChangedEvent> events =
        <TokenizationSupportChangedEvent>[];
    first.tokenizers.addChangeListener(events.add);

    MonacoThemes.setTheme('vs-dark');

    expect(first.tokenizers.getColorMap(), darkMap);
    expect(second.tokenizers.getColorMap(), darkMap);
    expect(events, hasLength(1));
    expect(events.single.changedColorMap, isTrue);
    expect(
      events.single.changedLanguages,
      containsAll(<String>['json', 'jsonc', 'plaintext', 'typescript']),
    );

    MonacoThemes.setTheme('vs');
    expect(first.tokenizers.getColorMap(), vsMap);
    expect(events, hasLength(2));
  });

  test('a disposed facade stops following theme changes', () {
    final Monaco live = Monaco();
    addTearDown(live.dispose);
    final Monaco disposed = Monaco();
    final List<String?> before = _tokenColorMap(MonacoThemes.vs);
    final List<TokenizationSupportChangedEvent> events =
        <TokenizationSupportChangedEvent>[];
    disposed.tokenizers.addChangeListener(events.add);

    disposed.dispose();
    MonacoThemes.setTheme('vs-dark');

    expect(disposed.tokenizers.getColorMap(), before);
    expect(events, isEmpty);
    // The other live facade still receives the map.
    expect(live.tokenizers.getColorMap(), _tokenColorMap(MonacoThemes.vsDark));
  });

  testWidgets(
    'a theme switch flushes the model token store and fires a full-range change',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a": 1}\n{"b": 2}',
        languageId: 'json',
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, monaco: monaco)),
      );
      await tester.pump();

      final List<String?> vsMap = _tokenColorMap(MonacoThemes.vs);
      final List<String?> darkMap = _tokenColorMap(MonacoThemes.vsDark);
      // Default theme initial map: the editor mounted with no highlighter
      // finds the facade's `vs` table already installed.
      expect(monaco.tokenizers.getColorMap(), vsMap);

      final SemiCodeEditorStateOf state = tester
          .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
      final TextModelTokenization tokenization =
          state.textModelForTest.tokenization;
      tokenization.getLineTokens(1);
      expect(tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(tokenization.hasAccurateTokensForLine(2), isFalse);

      final List<TokenizationSupportChangedEvent> registryEvents =
          <TokenizationSupportChangedEvent>[];
      monaco.tokenizers.addChangeListener(registryEvents.add);
      final List<ModelTokensChangedEvent> tokenEvents =
          <ModelTokensChangedEvent>[];
      tokenization.addTokenChangeListener(tokenEvents.add);

      MonacoThemes.setTheme('vs-dark');
      await tester.pump();

      expect(monaco.tokenizers.getColorMap(), darkMap);
      expect(monaco.tokenizers.getDefaultBackground(), '#1E1E1E');
      // Exactly one colour-map change: the facade pushed the global table and
      // no caller-owned highlighter exists to override it.
      expect(registryEvents, hasLength(1));
      expect(registryEvents.single.changedColorMap, isTrue);
      expect(registryEvents.single.changedLanguages, contains('json'));

      // `TokenizerSyntaxTokenBackend.todo_resetTokenization()`: cached lines
      // dropped and a full-document `onDidChangeTokens` range fired.
      expect(tokenEvents, hasLength(1));
      final Range range = tokenEvents.single.ranges.single;
      expect(range.startLineNumber, 1);
      expect(range.endLineNumber, 2);
      expect(tokenization.hasAccurateTokensForLine(1), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a theme-following TextMate highlighter matches the global table with one event',
    (WidgetTester tester) async {
      final List<String?> vsMap = _tokenColorMap(MonacoThemes.vs);
      final List<String?> darkMap = _tokenColorMap(MonacoThemes.vsDark);
      final TextMateCodeTheme tm = _customTextMateTheme(
        followGlobalTheme: true,
      );
      addTearDown(tm.dispose);
      // `followGlobalTheme` only subscribes: the highlighter starts with its
      // own raw theme's table and adopts the global one on the next switch.
      expect(tm.colorMap, isNot(equals(vsMap)));

      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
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

      // The highlighter's own table (the one it paints with) is the registry's
      // table; before the first switch that is the raw theme it was built
      // from, not the global `vs` table.
      expect(monaco.tokenizers.getColorMap(), tm.highlighter.colorMap);
      expect(monaco.tokenizers.getColorMap(), isNot(equals(vsMap)));

      final List<TokenizationSupportChangedEvent> registryEvents =
          <TokenizationSupportChangedEvent>[];
      monaco.tokenizers.addChangeListener(registryEvents.add);

      MonacoThemes.setTheme('vs-dark');
      await tester.pump();

      // The highlighter followed the global theme (`TextMateCodeTheme.
      // _applyMonacoTheme` -> `SyntaxHighlighter.retheme`): its table is the
      // dark map and the registry mirrors it.
      expect(tm.highlighter.colorMap, equals(darkMap));
      expect(tm.colorMap, equals(darkMap));
      expect(monaco.tokenizers.getColorMap(), darkMap);
      // The facade pushed the global table; the view did not push the same
      // table again (the registry's own `setColorMap` has no equality check).
      expect(registryEvents, hasLength(1));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a non-following TextMate highlighter keeps its own table across a global theme switch',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _customTextMateTheme(
        followGlobalTheme: false,
      );
      addTearDown(tm.dispose);
      final List<String?> customMap = tm.colorMap;
      expect(customMap, isNot(equals(_tokenColorMap(MonacoThemes.vs))));

      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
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

      // `SyntaxHighlighter.retheme` keeps the TextMate table it was built
      // with; the registry mirrors that table, so `getColorMap()` describes the
      // colours actually painted (`#111111` / `#ff0000`), not `vs`.
      expect(monaco.tokenizers.getColorMap(), customMap);
      expect(monaco.tokenizers.getColorMap()!.contains('#FF0000'), isTrue);

      final List<TokenizationSupportChangedEvent> registryEvents =
          <TokenizationSupportChangedEvent>[];
      monaco.tokenizers.addChangeListener(registryEvents.add);

      MonacoThemes.setTheme('vs-dark');
      await tester.pump();

      // The facade first pushed the global dark table, then the view
      // re-asserted the highlighter's own table: the registry ends on the table
      // the editor paints with.
      expect(tm.colorMap, equals(customMap));
      expect(monaco.tokenizers.getColorMap(), customMap);
      expect(
        monaco.tokenizers.getColorMap(),
        isNot(equals(_tokenColorMap(MonacoThemes.vsDark))),
      );
      expect(registryEvents, hasLength(2));
      expect(
        registryEvents.every(
          (TokenizationSupportChangedEvent event) => event.changedColorMap,
        ),
        isTrue,
      );

      // The rendered code still uses the highlighter's custom keyword colour.
      final SyntaxHighlighter highlighter = tm.highlighter;
      final List<SyntaxSpan> spans = highlighter.spansFor(
        1,
        (_) => 'foo',
        totalLines: 1,
      );
      expect(
        spans.any((SyntaxSpan span) => span.foreground == 0xFFFF0000),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
