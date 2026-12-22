// Detached highlighter + colour-map override lifecycle (MON-F-59 residual:
// "highlighter detached from SemiCodeEditor while override active keeps layer
// until re-mounted").
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/standalone/browser/standaloneThemeService.ts:237,260,337-340`:
//     `_colorMapOverride` is standalone-global state on the theme service,
//     not owned by any editor/view. It stays installed until
//     `setColorMapOverride(null)` (`:337-340`) and is untouched by
//     `setTheme` (`:342-359`) and by disposing an editor.
//   * `:382-416` (`_updateThemeOrColorMap`): the effective table is
//     `this._colorMapOverride || this._theme.tokenTheme.getColorMap()`
//     (`:404`); it feeds the token CSS rules (`:404-405`) and
//     `TokenizationRegistry.setColorMap` (`:415`).
//   * Consumers resolve token colour ids against that global map, not a
//     per-editor layer: `browser/viewParts/minimap/minimap.ts:2359-2360`
//     (`tokens.getForeground(tokenIndex)` -> `colorTracker.getColor(id)`),
//     `common/viewModel/viewModelImpl.ts:1080,1103-1104,1144`
//     (`TokenizationRegistry.getColorMap()` for clipboard HTML).
//     Disposing a viewer does not restore/clear anything: the override is
//     global state and outlives the viewer until explicitly cleared.
//
// Port specifics:
//   * `SyntaxHighlighter` carries its own colour table and resolves spans to
//     ARGB itself (`syntax_highlighter.dart` `_resolveColor`), so wave133
//     added an override *layer* on it (`_colorMapOverride` /
//     `setColorMapOverride`); `themeColorMap` stays underneath and clearing
//     restores it.
//   * A mounted `SemiCodeEditor` / `SemiCodeView` installs the current
//     standalone-global override on the highlighter and removes its
//     `MonacoThemeService` listener on dispose. The highlighter is
//     caller-owned and may be shared/previewed after the view is disposed,
//     so the disposing view must not clear the active override (upstream's
//     `_colorMapOverride` outlives the viewer).
//   * Fixed residual (`StandaloneColorMapOverrideFollower`,
//     `syntax_highlighter.dart`): the editor does not just copy the override
//     into a snapshot layer. A real `SyntaxHighlighter` follows the
//     standalone-global override lazily (`followStandaloneColorMapOverride`
//     with the static reader `_readStandaloneColorMapOverride` in both
//     `SemiCodeEditor` and `SemiCodeView`),
//     and its span/read paths resync the layer and drop stale caches when the
//     provider's table changed. So clearing the global override *while the
//     editor is detached* is observed by the shared highlighter immediately:
//     `colorMapOverride` becomes null, `colorMap` falls back to the theme
//     table, and the next `spansFor` re-tokenizes in the theme colours —
//     without waiting for a remount. The provider closure captures only
//     standalone-global state, never the editor/view/controller, so leaving
//     it installed on the detached highlighter does not leak the view; and a
//     remount still mirrors the highlighter's after-clear table into its own
//     registry (`TokenizationRegistry.getColorMap()` is per-facade upstream).
//     The view-only detached clear is also covered in
//     `semi_code_view_color_map_override_test.dart`.
//   * A detached highlighter with the override still active keeps painting
//     the override table (the provider returns it), matching upstream's
//     "global override outlives the viewer".

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show parseRawGrammar;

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

const String _grammarJson = r'''
{
  "scopeName": "source.detached-highlighter-override-test",
  "patterns": [
    {"match": "\\bfoo\\b", "name": "keyword.other.detached-highlighter-override-test"}
  ]
}
''';

TextMateCodeTheme _textMateTheme() => TextMateCodeTheme.fromGrammar(
  rawGrammar: parseRawGrammar(
    _grammarJson,
    'detached-highlighter-override-test.json',
  ),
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
);

/// The theme's own table with the keyword/default-foreground/default-background
/// slots replaced *at their existing ids* (an override, not a retheme).
List<String?> _overrideTable(List<String?> ownMap) {
  final List<String?> table = List<String?>.of(ownMap);
  table[1] = '#0000FF';
  table[2] = '#101010';
  bool replaced = false;
  for (int i = 3; i < table.length; i++) {
    if (table[i]?.toUpperCase() == '#FF0000') {
      table[i] = '#00FF00';
      replaced = true;
    }
  }
  expect(replaced, isTrue, reason: 'keyword #FF0000 in $ownMap');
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

SyntaxSpan _spanAt(List<SyntaxSpan> spans, int offset) => spans.firstWhere(
  (SyntaxSpan span) => span.start <= offset && offset < span.end,
  orElse: () => fail('no span covering offset $offset in $spans'),
);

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
    'disposing the editor while an override is active leaves the shared '
    'highlighter on the global override layer; remounting while it is still '
    'active paints it on the first frame',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme();
      addTearDown(tm.dispose);
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final SyntaxHighlighter highlighter = tm.highlighter;
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final List<String?> override = _overrideTable(ownMap);

      final MonacoEditorController first = MonacoEditorController(
        text: 'foo x',
        languageId: 'json',
      );
      addTearDown(first.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: first,
            monaco: monaco,
            theme: tm.semiTheme,
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();
      highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      monaco.languages.setColorMap(override);
      await tester.pump();
      expect(highlighter.colorMapOverride, override);
      expect(highlighter.colorMap, override);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // Dispose the editor while the override is active.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // Upstream: the override is global and outlives the viewer. The
      // caller-owned highlighter keeps the layer (it can still be used as a
      // detached highlighter/preview with the currently-active global map).
      expect(MonacoThemeService.colorMapOverride, override);
      expect(highlighter.colorMapOverride, override);
      expect(highlighter.colorMap, override);
      expect(highlighter.themeColorMap, ownMap);
      List<SyntaxSpan> spans = highlighter.spansFor(
        1,
        (_) => 'foo x',
        totalLines: 1,
      );
      expect(_spanAt(spans, 0).foreground, 0xFF00FF00);
      expect(_spanAt(spans, 4).foreground, 0xFF0000FF);

      // Remount a new editor with the same (shared) highlighter while the
      // global override is still active: the layer must be there from the
      // first frame (`_applyColorMapOverrideToHighlighter` before registry
      // sync), not only after some later notification.
      final MonacoEditorController second = MonacoEditorController(
        text: 'foo x',
        languageId: 'json',
      );
      addTearDown(second.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: second,
            monaco: monaco,
            theme: tm.semiTheme,
            highlighter: highlighter,
          ),
        ),
      );
      expect(highlighter.colorMapOverride, override);
      expect(highlighter.colorMap, override);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF0000FF));

      // Clearing the global override while mounted restores the theme table
      // and repaints.
      monaco.languages.setColorMap(null);
      await tester.pump();
      expect(highlighter.colorMapOverride, isNull);
      expect(highlighter.colorMap, ownMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'clearing the global override while the editor is detached is seen lazily '
    'by the highlighter (provider-following): colorMap/colorMapOverride/spans '
    'restore the theme table, and a remount mirrors that table into its '
    'registry',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme();
      addTearDown(tm.dispose);
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final SyntaxHighlighter highlighter = tm.highlighter;
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final List<String?> override = _overrideTable(ownMap);

      final MonacoEditorController first = MonacoEditorController(
        text: 'foo x',
        languageId: 'json',
      );
      addTearDown(first.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: first,
            monaco: monaco,
            theme: tm.semiTheme,
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();
      highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
      monaco.languages.setColorMap(override);
      await tester.pump();
      expect(highlighter.colorMap, override);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFF00FF00));

      // Detach the editor (disposes its MonacoThemeService listener), then
      // clear the global override. The highlighter stays on the global state
      // through its provider: the clear is observed without any listener or
      // remount (upstream reads `TokenizationRegistry.getColorMap()` on every
      // tokenization, so a detached tokenizer never carries a stale table).
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      monaco.languages.setColorMap(null);
      expect(MonacoThemeService.colorMapOverride, isNull);
      expect(highlighter.colorMapOverride, isNull);
      expect(highlighter.colorMap, ownMap);
      expect(highlighter.themeColorMap, ownMap);
      List<SyntaxSpan> spans = highlighter.spansFor(
        1,
        (_) => 'foo x',
        totalLines: 1,
      );
      expect(_spanAt(spans, 0).foreground, 0xFFFF0000);
      expect(_spanAt(spans, 4).foreground, 0xFF111111);

      // Remount: `SemiCodeEditor._attachHighlighterTokenListener` applies the
      // *current* global override (null) before mirroring the highlighter's
      // own table into the registry, so the registry (already reverted to the
      // global theme by the facade's clear) follows this custom highlighter's
      // table and the theme colours are painted from the first frame.
      final MonacoEditorController second = MonacoEditorController(
        text: 'foo x',
        languageId: 'json',
      );
      addTearDown(second.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: second,
            monaco: monaco,
            theme: tm.semiTheme,
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();
      expect(highlighter.colorMapOverride, isNull);
      expect(highlighter.colorMap, ownMap);
      expect(highlighter.themeColorMap, ownMap);
      expect(monaco.tokenizers.getColorMap(), ownMap);
      spans = highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
      expect(_spanAt(spans, 0).foreground, 0xFFFF0000);
      expect(_spanAt(spans, 4).foreground, 0xFF111111);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a read-only SemiCodeView mounted after an editor detached and the '
    'override was cleared already sees the restored theme table (the lazy '
    'follower, not initState, clears the layer)',
    (WidgetTester tester) async {
      final TextMateCodeTheme tm = _textMateTheme();
      addTearDown(tm.dispose);
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final SyntaxHighlighter highlighter = tm.highlighter;
      final List<String?> ownMap = List<String?>.of(tm.colorMap);
      final List<String?> override = _overrideTable(ownMap);

      // Mount an editor, activate the override, then detach.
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
            highlighter: highlighter,
          ),
        ),
      );
      await tester.pump();
      highlighter.spansFor(1, (_) => 'foo x', totalLines: 1);
      monaco.languages.setColorMap(override);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      monaco.languages.setColorMap(null);
      // The lazy follower observes the detached clear: no stale override layer
      // is left waiting for `SemiCodeView.initState` to overwrite it.
      expect(highlighter.colorMapOverride, isNull);
      expect(highlighter.colorMap, ownMap);
      expect(
        _spanAt(
          highlighter.spansFor(1, (_) => 'foo x', totalLines: 1),
          0,
        ).foreground,
        0xFFFF0000,
      );

      // Mounting the viewer with the same highlighter keeps the restored
      // table: its initState re-applies the current (null) override, matches
      // the followed value, and paints the theme colours.
      await tester.pumpWidget(
        _host(
          SemiCodeView(
            text: 'foo x',
            theme: tm.semiTheme,
            highlighter: highlighter,
          ),
        ),
      );
      expect(highlighter.colorMapOverride, isNull);
      expect(highlighter.colorMap, ownMap);
      expect(_paintedColorAt(tester, 'foo x', 0), const Color(0xFFFF0000));
      expect(_paintedColorAt(tester, 'foo x', 4), const Color(0xFF111111));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
