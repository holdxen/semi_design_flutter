// Theme-service token colour-map override (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/standalone/browser/standaloneThemeService.ts:237,260`
//     (`_colorMapOverride: Color[] | null = null`), `:337-340`
//     (`setColorMapOverride` stores it and calls `_updateThemeOrColorMap`),
//     `:382-416` (`_updateThemeOrColorMap`):
//       `const colorMap = this._colorMapOverride || this._theme.tokenTheme.getColorMap();`
//       `TokenizationRegistry.setColorMap(colorMap);`
//     It runs from the constructor, every theme switch and every
//     `setColorMapOverride`, with no equality check.
//   * `editor/standalone/browser/standaloneLanguages.ts:370-386` and
//     `src/vs/monaco.d.ts:6788`:
//       `monaco.languages.setColorMap(colorMap: string[] | null): void`
//     (the `languages` namespace, not `editor`): builds `[null, ...]` with
//     `Color.fromHex(colorMap[i])` for `i = 1..len-1`, or clears with
//     `setColorMapOverride(null)`. An empty array is truthy and installs
//     `[null]`.
//   * `base/common/color.ts:258-260` (`Color.fromHex` = `parseHex(hex) ||
//     Color.red`), `:862-911` (accepted shapes `#RGB`, `#RGBA`, `#RRGGBB`,
//     `#RRGGBBAA`; `_parseHexDigit` maps an unknown character to 0), `:594`
//     (`Color.red`), `:646-652` (`formatHexA(color, compact)`).
//   * `editor/common/tokenizationRegistry.ts:95-101`: `setColorMap` stores the
//     table and fires `{ changedLanguages: every registered support,
//     changedColorMap: true }` unconditionally.
//
// The port keeps one `LanguageTokenizationRegistry` per `Monaco` facade, and
// each facade follows the standalone-global theme (`MonacoThemes.current`,
// wave124). The override is standalone-global too (`MonacoThemeService`):
// every live facade recomputes `override ?? theme table`, and a facade
// constructed while an override is active starts from the override.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';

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

/// A theme whose token table differs from every built-in table, so a restored
/// theme map can be told apart from `vs` / `vs-dark`.
const Map<String, Object?> _customTokenTheme = <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#123456',
        'background': '#010203',
      },
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': '#abcdef'},
    },
  ],
};

/// The same theme shape with different colours (a redefinition of the active
/// theme while an override is active).
const Map<String, Object?> _redefinedTokenTheme = <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#654321',
        'background': '#020304',
      },
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': '#fedcba'},
    },
  ],
};

void main() {
  setUp(() {
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });
  tearDown(() {
    MonacoThemeService.resetForTesting();
    MonacoThemes.resetForTesting();
  });

  test('languages.setColorMap mirrors Color.fromHex for #RGB/#RGBA/#RRGGBB/'
      '#RRGGBBAA and falls back to Color.red for invalid input', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final List<TokenizationSupportChangedEvent> events =
        <TokenizationSupportChangedEvent>[];
    monaco.tokenizers.addChangeListener(events.add);

    monaco.languages.setColorMap(<String?>[
      '#000000', // index 0 is ignored: the result always has a null there
      '#abc', // #RGB expands each digit -> #AABBCC
      '#abcd', // #RGBA -> #AABBCCDD
      '#aabbcc', // #RRGGBB -> #AABBCC
      '#11223380', // #RRGGBBAA keeps the alpha pair
      '#123456ff', // opaque #RRGGBBAA drops the alpha pair like formatHexA
      'red', // wrong shape: Color.fromHex -> Color.red
      '#gggggg', // supported shape, non-hex digits read as 0
      '#1234', // #RGBA -> #11223344
      '#123456789', // length 10 -> Color.red
      '', // empty -> Color.red
      ' #112233', // length 8 with leading space -> Color.red
    ]);

    expect(monaco.tokenizers.getColorMap(), <String?>[
      null,
      '#AABBCC',
      '#AABBCCDD',
      '#AABBCC',
      '#11223380',
      '#123456',
      '#FF0000',
      '#000000',
      '#11223344',
      '#FF0000',
      '#FF0000',
      '#FF0000',
    ]);
    // ColorId.DefaultBackground is index 2 of the override table.
    expect(monaco.tokenizers.getDefaultBackground(), '#AABBCCDD');
    // One `TokenizationRegistry.setColorMap` call with changedColorMap true
    // and every registered language, in registration order.
    expect(events, hasLength(1));
    expect(events.single.changedColorMap, isTrue);
    expect(events.single.changedLanguages, builtinTokenizerLanguages);
  });

  test('the override is standalone-global: every live facade follows it and a '
      'disposed facade does not', () {
    final Monaco first = Monaco();
    final Monaco second = Monaco();
    final Monaco disposed = Monaco();
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    final List<String?> themeMap = List<String?>.of(
      first.tokenizers.getColorMap()!,
    );
    final List<TokenizationSupportChangedEvent> firstEvents =
        <TokenizationSupportChangedEvent>[];
    final List<TokenizationSupportChangedEvent> secondEvents =
        <TokenizationSupportChangedEvent>[];
    final List<TokenizationSupportChangedEvent> disposedEvents =
        <TokenizationSupportChangedEvent>[];
    first.tokenizers.addChangeListener(firstEvents.add);
    second.tokenizers.addChangeListener(secondEvents.add);
    disposed.tokenizers.addChangeListener(disposedEvents.add);

    // Upstream `StandaloneThemeService.dispose` drops its listeners; a
    // disposed facade no longer mirrors `_colorMapOverride` changes.
    disposed.dispose();

    final List<String?> input = <String?>[null, '#112233', '#44556680'];
    first.languages.setColorMap(input);

    expect(first.tokenizers.getColorMap(), input);
    expect(second.tokenizers.getColorMap(), input);
    expect(disposed.tokenizers.getColorMap(), themeMap);
    expect(MonacoThemeService.colorMapOverride, <String?>[
      null,
      '#112233',
      '#44556680',
    ]);
    for (final List<TokenizationSupportChangedEvent> events
        in <List<TokenizationSupportChangedEvent>>[firstEvents, secondEvents]) {
      expect(events, hasLength(1));
      expect(events.single.changedColorMap, isTrue);
      expect(events.single.changedLanguages, builtinTokenizerLanguages);
    }
    expect(disposedEvents, isEmpty);

    // Snapshot: mutating the caller's list after the call cannot change the
    // registry table or the stored override.
    input.add('#778899');
    expect(first.tokenizers.getColorMap(), hasLength(3));
    expect(MonacoThemeService.colorMapOverride, hasLength(3));
    expect(
      () => MonacoThemeService.colorMapOverride!.add('#000000'),
      throwsUnsupportedError,
    );
  });

  test(
    'a theme switch while an override is active keeps the override; clearing '
    'restores the current theme table',
    () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final List<String?> themeMap = List<String?>.of(
        monaco.tokenizers.getColorMap()!,
      );
      final List<TokenizationSupportChangedEvent> events =
          <TokenizationSupportChangedEvent>[];
      monaco.tokenizers.addChangeListener(events.add);

      monaco.languages.setColorMap(<String?>[null, '#112233', '#AABBCC']);
      expect(events, hasLength(1));

      // `setTheme` -> `_updateActualTheme` -> `_updateThemeOrColorMap`:
      // `colorMap = _colorMapOverride || theme.getColorMap()` is still the
      // override, and `TokenizationRegistry.setColorMap` still fires.
      monaco.setTheme('vs-dark');
      expect(monaco.tokenizers.getColorMap(), <String?>[
        null,
        '#112233',
        '#AABBCC',
      ]);
      expect(monaco.tokenizers.getDefaultBackground(), '#AABBCC');
      expect(events, hasLength(2));
      expect(events.last.changedColorMap, isTrue);
      expect(events.last.changedLanguages, builtinTokenizerLanguages);

      // Clearing the override re-runs the update and falls back to the now
      // active theme's table (`vs-dark`, background `#1E1E1E`), not `vs`.
      monaco.languages.setColorMap(null);
      expect(events, hasLength(3));
      expect(events.last.changedColorMap, isTrue);
      expect(monaco.tokenizers.getDefaultBackground(), '#1E1E1E');
      expect(monaco.tokenizers.getColorMap(), isNot(equals(themeMap)));

      // With no override, a theme switch pushes the new theme's table.
      monaco.setTheme('vs');
      expect(monaco.tokenizers.getColorMap(), themeMap);
      expect(events, hasLength(4));
    },
  );

  test('clearing the override restores an active custom theme table; '
      'defineTheme of the active theme also keeps the override', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    MonacoThemes.defineTheme(
      id: 'wave125-theme-colour-map',
      base: 'vs',
      tokenTheme: _customTokenTheme,
      inherit: false,
    );
    monaco.setTheme('wave125-theme-colour-map');
    final List<String?> customMap = List<String?>.of(
      monaco.tokenizers.getColorMap()!,
    );
    expect(customMap, contains('#123456'));
    expect(customMap, contains('#ABCDEF'));
    expect(monaco.tokenizers.getDefaultBackground(), '#010203');

    final List<TokenizationSupportChangedEvent> events =
        <TokenizationSupportChangedEvent>[];
    monaco.tokenizers.addChangeListener(events.add);
    monaco.languages.setColorMap(<String?>[null, '#112233']);
    expect(events, hasLength(1));

    // `defineTheme` on the active theme calls `setTheme(themeName)` to
    // refresh it (`standaloneThemeService.ts:330-334`): `_updateActualTheme`
    // sees a new object and runs `_updateThemeOrColorMap`, which still
    // prefers the override.
    MonacoThemes.defineTheme(
      id: 'wave125-theme-colour-map',
      base: 'vs',
      tokenTheme: _redefinedTokenTheme,
      inherit: false,
    );
    expect(events, hasLength(2));
    expect(monaco.tokenizers.getColorMap(), <String?>[null, '#112233']);

    // Clearing now restores the *redefined* theme's table.
    monaco.languages.setColorMap(null);
    expect(events, hasLength(3));
    expect(monaco.tokenizers.getDefaultBackground(), '#020304');
    expect(monaco.tokenizers.getColorMap(), contains('#654321'));
    expect(monaco.tokenizers.getColorMap(), contains('#FEDCBA'));
    expect(monaco.tokenizers.getColorMap(), isNot(equals(customMap)));
  });

  test('setColorMap(null) with no override still re-runs the theme update and '
      'fires changedColorMap (no equality check)', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final List<String?> themeMap = List<String?>.of(
      monaco.tokenizers.getColorMap()!,
    );
    final List<TokenizationSupportChangedEvent> events =
        <TokenizationSupportChangedEvent>[];
    monaco.tokenizers.addChangeListener(events.add);

    monaco.languages.setColorMap(null);
    expect(monaco.tokenizers.getColorMap(), themeMap);
    expect(events, hasLength(1));
    expect(events.single.changedColorMap, isTrue);
    expect(events.single.changedLanguages, builtinTokenizerLanguages);

    monaco.languages.setColorMap(<String?>[null, '#112233']);
    expect(events, hasLength(2));
    monaco.languages.setColorMap(null);
    expect(monaco.tokenizers.getColorMap(), themeMap);
    expect(events, hasLength(3));
    expect(events.last.changedColorMap, isTrue);
  });

  test(
    'an empty or one-entry string map installs a [null] override rather than '
    'clearing; setColorMapOverride stores its table verbatim',
    () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);

      // `const result: Color[] = [null!]` even for an empty input, and the
      // empty array is truthy: the override is `[null]`, not a clear.
      monaco.languages.setColorMap(<String?>[]);
      expect(monaco.tokenizers.getColorMap(), <String?>[null]);
      expect(monaco.tokenizers.getDefaultBackground(), isNull);

      monaco.languages.setColorMap(<String?>['#000000']);
      expect(monaco.tokenizers.getColorMap(), <String?>[null]);

      // `setColorMapOverride(colorMapOverride: Color[] | null)` is the
      // lower-level service setter: it stores the caller's table as given
      // (no `Color.fromHex` conversion; that belongs to setColorMap).
      MonacoThemeService.setColorMapOverride(<String?>[null, '#ABCDEF']);
      expect(monaco.tokenizers.getColorMap(), <String?>[null, '#ABCDEF']);
      expect(MonacoThemeService.colorMapOverride, <String?>[null, '#ABCDEF']);

      MonacoThemeService.setColorMapOverride(null);
      expect(monaco.tokenizers.getColorMap(), isNot(equals(<String?>[null])));
      expect(monaco.tokenizers.getDefaultBackground(), '#FFFFFE');
    },
  );

  test('a facade constructed while an override is active starts from the '
      'override table', () {
    MonacoThemeService.setColorMap(<String?>[null, '#112233', '#445566']);
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    expect(monaco.tokenizers.getColorMap(), <String?>[
      null,
      '#112233',
      '#445566',
    ]);
    expect(monaco.tokenizers.getDefaultBackground(), '#445566');
  });

  test(
    'setColorMapOverride notifies on every call, even when the same table is '
    'stored again',
    () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final List<TokenizationSupportChangedEvent> events =
          <TokenizationSupportChangedEvent>[];
      monaco.tokenizers.addChangeListener(events.add);

      final List<String?> table = <String?>[null, '#112233'];
      MonacoThemeService.setColorMapOverride(table);
      MonacoThemeService.setColorMapOverride(table);

      // Both calls ran `_updateThemeOrColorMap` -> `setColorMap`: the port
      // registry, like upstream, has no equality check.
      expect(events, hasLength(2));
      expect(events.every((e) => e.changedColorMap), isTrue);
      expect(
        events.every(
          (e) => e.changedLanguages.length == builtinTokenizerLanguages.length,
        ),
        isTrue,
      );

      table.add('#445566');
      expect(monaco.tokenizers.getColorMap(), <String?>[null, '#112233']);
    },
  );

  test('Monaco.setColorMap and MonacoEditorAPI.setColorMap are aliases for the '
      'standalone languages.setColorMap override', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final MonacoEditorAPI api = monaco.createMonacoEditorAPI();

    monaco.setColorMap(<String?>[null, '#112233']);
    expect(monaco.tokenizers.getColorMap(), <String?>[null, '#112233']);

    api.setColorMap(<String?>[null, '#445566']);
    expect(monaco.tokenizers.getColorMap(), <String?>[null, '#445566']);

    api.setColorMap(null);
    expect(monaco.tokenizers.getColorMap(), isNot(equals(<String?>[null])));
    expect(monaco.tokenizers.getDefaultBackground(), '#FFFFFE');
    expect(MonacoThemeService.colorMapOverride, isNull);
  });

  testWidgets(
    'an override change flushes the cached tokens of a mounted editor and '
    'fires a full-range token change',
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

      final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
        find.byType(SemiCodeEditor),
      );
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

      monaco.languages.setColorMap(<String?>[null, '#112233', '#445566']);
      await tester.pump();

      expect(monaco.tokenizers.getColorMap(), <String?>[
        null,
        '#112233',
        '#445566',
      ]);
      // `changedLanguages` includes the model's language (`json`), so
      // `TokenizerSyntaxTokenBackend.todo_resetTokenization` (the port's
      // `_handleRegistryChanged`) drops the store and fires the full range.
      expect(registryEvents, hasLength(1));
      expect(registryEvents.single.changedColorMap, isTrue);
      expect(registryEvents.single.changedLanguages, contains('json'));
      expect(tokenEvents, hasLength(1));
      final Range range = tokenEvents.single.ranges.single;
      expect(range.startLineNumber, 1);
      expect(range.endLineNumber, 2);
      expect(tokenization.hasAccurateTokensForLine(1), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
