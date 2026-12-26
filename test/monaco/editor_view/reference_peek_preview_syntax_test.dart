// Upstream-derived tests for reference peek preview syntax highlighting
// (MON-F-49 residual `preview 无语法高亮（纯文本+高亮行）`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts`:
//       - `_preview` is an `EmbeddedCodeEditorWidget` (`:257,365`);
//       - `_revealReference` resolves the target model reference and calls
//         `_preview.setModel(model.textEditorModel)` + `setSelection` +
//         `revealRangeInCenter` (`:573-605`), so the preview is tokenized with
//         the *target* model's language and the theme's colour table;
//       - a missing preview shows `_previewNotAvailableMessage`, created with
//         `PLAINTEXT_LANGUAGE_ID` (`:258,367,605`);
//       - `_applyTheme` applies the `peekView*` colours (`referencesWidget.ts`
//         `_applyTheme` -> `peekView.ts` `_applyTheme`).
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesTree.ts`:
//       - `OneReferenceTemplate.set` renders `FilePreview.preview(range)` with
//         the match highlighted; `.referenceMatch .highlight` uses
//         `peekViewResult.matchHighlightBackground`; a missing preview falls
//         back to `basename:line:column`.
//   * `src/vs/editor/common/model/tokenizationTextModelPart.ts` /
//     `tokenizationSupportWithLineLimit.ts:40`: a line at/above
//     `editor.maxTokenizationLineLength` uses the null tokenization (one
//     default token, incoming state kept).
//
// The port has no second editor: the reference row label *is* the preview, so
// the preview text (`FilePreview.preview(range).value`) is tokenized as
// standalone text with the editor's `SyntaxHighlighter` (`spansForText`) and
// the resulting token colours are painted on the label, keeping the match
// highlight on top. The theme is a real upstream JSON grammar fixture from this
// repo (`test/monaco/textmate/reference/test-cases/first-mate/fixtures/json.json`)
// so the tests do not skip when the external `/tmp/ref-vscode-textmate`
// checkout is absent.
import 'dart:io';

import 'package:flutter/foundation.dart'
    show ChangeNotifier, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/reference_peek_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const String _jsonGrammarPath =
    'test/monaco/textmate/reference/test-cases/first-mate/fixtures/json.json';

/// The `peekView*` colours from `referencesWidget.ts`/`peekView.ts`, as in
/// `reference_peek_widget_test.dart`.
final SemiCodeTheme _theme = SemiCodeTheme.fromThemeColors(const <String, int>{
  'editor.background': 0xFF1E1E1E,
  'editor.foreground': 0xFFD4D4D4,
  'peekView.border': 0xFF59A4F9,
  'peekViewTitle.background': 0xFF252526,
  'peekViewTitleLabel.foreground': 0xFFFFFFFF,
  'peekViewTitleDescription.foreground': 0xB2CCCCCC,
  'peekViewResult.background': 0xFF252526,
  'peekViewResult.fileForeground': 0xFFFFFFFF,
  'peekViewResult.lineForeground': 0xFFBBBBBB,
  'peekViewResult.selectionBackground': 0x333399FF,
  'peekViewResult.selectionForeground': 0xFFFFFFFF,
  'peekViewResult.matchHighlightBackground': 0x4CEA5C00,
  'peekViewEditor.background': 0xFF001F33,
});

const Color _matchHighlight = Color(0x4CEA5C00);
const Color _defaultToken = Color(0xFF111111);
const Color _stringToken = Color(0xFF22AA33);
const Color _numberToken = Color(0xFFCC0000);
const Color _keywordToken = Color(0xFF0000FF);

/// A TextMate theme giving strings/numbers/keywords distinct colours over the
/// default `#111111`.
RawTheme _rawTheme({
  String string = '#22aa33',
  String number = '#cc0000',
  String keyword = '#0000ff',
  String comment = '#008000',
}) => <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#111111',
        'background': '#ffffff',
      },
    },
    <String, Object?>{
      'scope': 'string',
      'settings': <String, Object?>{'foreground': string},
    },
    <String, Object?>{
      'scope': 'constant.numeric',
      'settings': <String, Object?>{'foreground': number},
    },
    <String, Object?>{
      'scope': 'constant.language',
      'settings': <String, Object?>{'foreground': keyword},
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': keyword},
    },
    <String, Object?>{
      'scope': 'comment',
      'settings': <String, Object?>{'foreground': comment},
    },
  ],
};

class _GrammarFixture {
  _GrammarFixture(this.grammar, this.registry);

  final Grammar grammar;
  final SyncRegistry registry;

  /// The theme's default foreground (`#111111`).
  static const int foreground = 0xFF111111;

  SyntaxHighlighter highlighter({int maxTokenizationLineLength = 20000}) =>
      SyntaxHighlighter(
        grammar: grammar,
        colorMap: registry.getColorMap(),
        defaultForeground: foreground,
        maxTokenizationLineLength: maxTokenizationLineLength,
      );
}

_GrammarFixture _jsonFixture({RawTheme? theme}) {
  final File file = File(_jsonGrammarPath);
  final RawGrammar rawGrammar = parseRawGrammar(
    file.readAsStringSync(),
    file.path,
  );
  final Theme parsed = Theme.createFromRawTheme(theme ?? _rawTheme());
  final SyncRegistry registry = SyncRegistry(
    parsed,
    const OnigurumaDartOnigLib(),
  );
  registry.addGrammar(rawGrammar);
  final Grammar grammar = registry.grammarForScopeName('source.json', 1)!;
  return _GrammarFixture(grammar, registry);
}

ReferenceLocation _ref(String uri, int line, int column, int endColumn) =>
    ReferenceLocation(uri: uri, range: Range(line, column, line, endColumn));

/// Attaches [document] as the resolved preview for every reference in [model].
void _attachPreview(
  ReferencesModel model,
  Document document, {
  String? languageId,
}) {
  for (final FileReferences group in model.groups) {
    for (final OneReference child in group.children) {
      group.setPreview(
        child.uri,
        FilePreview(document, languageId: languageId),
      );
    }
  }
}

const ReferencePeekGeometry _geometry = ReferencePeekGeometry(
  anchorRowTop: 100,
  anchorLineHeight: 18,
  viewportWidth: 800,
  viewportHeight: 400,
);

Future<void> _pump(
  WidgetTester tester,
  ReferencePeekController controller, {
  SyntaxHighlighter? previewHighlighter,
  String? previewLanguageId,
  ReferencePeekPreviewLanguageResolver? previewLanguageResolver,
  ReferencePeekGeometry geometry = _geometry,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 800,
          height: 400,
          child: Stack(
            children: <Widget>[
              ReferencePeekWidget(
                controller: controller,
                theme: _theme,
                geometry: geometry,
                previewHighlighter: previewHighlighter,
                previewLanguageId: previewLanguageId,
                previewLanguageResolver: previewLanguageResolver,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The preview-label `Text` of the row for [reference].
Text _labelOf(WidgetTester tester, OneReference reference) {
  final Finder row = find.byKey(
    ValueKey<String>('monaco-reference-peek-ref-${reference.id}'),
  );
  return tester.widget<Text>(
    find.descendant(of: row, matching: find.byType(Text)),
  );
}

/// Flattens a `Text.rich` span tree into its non-empty text runs.
List<TextSpan> _runs(WidgetTester tester, OneReference reference) {
  final Text label = _labelOf(tester, reference);
  final List<TextSpan> out = <TextSpan>[];
  void visit(InlineSpan span) {
    if (span is! TextSpan) return;
    if (span.text != null && span.text!.isNotEmpty) out.add(span);
    for (final InlineSpan child in span.children ?? const <InlineSpan>[]) {
      visit(child);
    }
  }

  visit(label.textSpan!);
  return out;
}

TextSpan _run(WidgetTester tester, OneReference reference, String text) {
  final List<TextSpan> runs = _runs(tester, reference);
  for (final TextSpan run in runs) {
    if (run.text == text) return run;
  }
  fail(
    'no run "$text" in preview label; runs: '
    '${runs.map((TextSpan r) => r.text).toList()}',
  );
}

/// Joins every run back into the rendered text (line breaks included).
String _labelText(WidgetTester tester, OneReference reference) =>
    _runs(tester, reference).map((TextSpan r) => r.text!).join();

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('a coloured preview paints keyword/string/number tokens and keeps the match '
      'highlight and the head', (WidgetTester tester) async {
    final _GrammarFixture fixture = _jsonFixture();
    final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
      _ref('file:///a.json', 1, 2, 7),
    ], 'References');
    addTearDown(model.dispose);
    // Columns 2..6 are `"key"`; the preview window covers the whole line.
    _attachPreview(
      model,
      Document.create('{"key": "value", "num": 12, "flag": true}'),
    );
    final OneReference reference = model.references.single;
    final ReferencePreview preview = referencePeekPreview(reference)!;
    expect(preview.value, '{"key": "value", "num": 12, "flag": true}');
    expect(
      preview.value.substring(preview.highlightStart, preview.highlightEnd),
      '"key"',
    );
    final ReferencePeekController controller = ReferencePeekController(
      model: model,
      selected: reference,
    );
    addTearDown(controller.dispose);
    await _pump(
      tester,
      controller,
      previewHighlighter: fixture.highlighter(),
      previewLanguageId: 'json',
    );

    // Token colours from the highlighter's TextMate colour table.
    expect(_run(tester, reference, '"value"').style?.color, _stringToken);
    expect(_run(tester, reference, '12').style?.color, _numberToken);
    expect(_run(tester, reference, 'true').style?.color, _keywordToken);
    expect(_run(tester, reference, '{').style?.color, _defaultToken);
    // `.referenceMatch .highlight` still marks the matched text, on top of
    // the token colour.
    expect(_run(tester, reference, '"key"').style?.color, _stringToken);
    expect(
      _run(tester, reference, '"key"').style?.backgroundColor,
      _matchHighlight,
    );
    expect(_run(tester, reference, '"value"').style?.backgroundColor, isNull);
    // The head/meta and fallback-free label shape are untouched.
    expect(_textOf(tester, 'monaco-reference-peek-title'), 'a.json');
    expect(_textOf(tester, 'monaco-reference-peek-meta'), 'References (1)');
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek-close')),
      findsOneWidget,
    );
    expect(_labelText(tester, reference), preview.value);
  });

  testWidgets(
    'retheme (with the owner notification or by direct retheme) repaints the '
    'preview with the new token colours',
    (WidgetTester tester) async {
      final _GrammarFixture themeA = _jsonFixture();
      final _GrammarFixture themeB = _jsonFixture(
        theme: _rawTheme(string: '#aa22cc', keyword: '#ff00ff'),
      );
      final SyntaxHighlighter highlighter = themeA.highlighter();
      final ChangeNotifier owner = ChangeNotifier();
      addTearDown(owner.dispose);
      // Mirrors `TextMateCodeTheme`: `retheme(...)` then `notifyListeners()`.
      highlighter.themeListenable = owner;

      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.json', 1, 2, 7),
      ], 'References');
      addTearDown(model.dispose);
      _attachPreview(
        model,
        Document.create('{"key": "value", "num": 12, "flag": true}'),
      );
      final OneReference reference = model.references.single;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: reference,
      );
      addTearDown(controller.dispose);
      await _pump(
        tester,
        controller,
        previewHighlighter: highlighter,
        previewLanguageId: 'json',
      );
      expect(_run(tester, reference, '"value"').style?.color, _stringToken);
      expect(_run(tester, reference, 'true').style?.color, _keywordToken);

      final int revisionA = highlighter.themeRevision;
      highlighter.retheme(
        grammar: themeB.grammar,
        colorMap: themeB.registry.getColorMap(),
        defaultForeground: _GrammarFixture.foreground,
      );
      expect(highlighter.themeRevision, greaterThan(revisionA));
      owner.notifyListeners();
      await tester.pump();

      expect(
        _run(tester, reference, '"value"').style?.color,
        const Color(0xFFAA22CC),
      );
      expect(
        _run(tester, reference, 'true').style?.color,
        const Color(0xFFFF00FF),
      );
      // Match highlight survives the retheme.
      expect(
        _run(tester, reference, '"key"').style?.backgroundColor,
        _matchHighlight,
      );

      // A direct `retheme` without any owner notification is still noticed: the
      // preview cache is keyed on the highlighter's theme revision.
      highlighter.retheme(
        grammar: themeA.grammar,
        colorMap: themeA.registry.getColorMap(),
        defaultForeground: _GrammarFixture.foreground,
      );
      await _pump(
        tester,
        controller,
        previewHighlighter: highlighter,
        previewLanguageId: 'json',
      );
      expect(_run(tester, reference, '"value"').style?.color, _stringToken);
    },
  );

  testWidgets(
    'a multi-line preview tokenizes each line and keeps the highlight across '
    'the line break',
    (WidgetTester tester) async {
      final _GrammarFixture fixture = _jsonFixture();
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ReferenceLocation(uri: 'file:///a.json', range: Range(2, 3, 3, 9)),
      ], 'References');
      addTearDown(model.dispose);
      _attachPreview(model, Document.create('{\n  "a": 1,\n  "b": 2\n}'));
      final OneReference reference = model.references.single;
      final ReferencePreview preview = referencePeekPreview(reference)!;
      expect(preview.value, contains('\n'));
      expect(preview.value, '"a": 1,\n  "b": 2');
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: reference,
      );
      addTearDown(controller.dispose);
      await _pump(
        tester,
        controller,
        previewHighlighter: fixture.highlighter(),
        previewLanguageId: 'json',
      );

      final List<TextSpan> runs = _runs(tester, reference);
      // Runs reconstruct the whole preview including the line break.
      expect(runs.map((TextSpan r) => r.text!).join(), preview.value);
      expect(
        runs.where((TextSpan r) => r.text == '\n'),
        isNotEmpty,
        reason: 'the newline must remain in the span tree',
      );
      // Both lines are tokenized: `1` on line 1 and `2` on line 2.
      expect(
        runs.where(
          (TextSpan r) => r.text == '1' && r.style?.color == _numberToken,
        ),
        isNotEmpty,
      );
      expect(
        runs.where(
          (TextSpan r) => r.text == '2' && r.style?.color == _numberToken,
        ),
        isNotEmpty,
      );
      expect(
        runs.where(
          (TextSpan r) => r.text == '"a"' && r.style?.color == _stringToken,
        ),
        isNotEmpty,
      );
      expect(
        runs.where(
          (TextSpan r) => r.text == '"b"' && r.style?.color == _stringToken,
        ),
        isNotEmpty,
      );
      // The whole reference range is highlighted, including the newline run.
      expect(
        runs.where((TextSpan r) => r.style?.backgroundColor != _matchHighlight),
        isEmpty,
      );
    },
  );

  testWidgets(
    'a preview whose target language is unknown/plaintext falls back to the '
    'plain label; an empty target language falls back to the current one',
    (WidgetTester tester) async {
      final _GrammarFixture fixture = _jsonFixture();
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.json', 1, 2, 7),
      ], 'References');
      addTearDown(model.dispose);
      _attachPreview(
        model,
        Document.create('{"key": "value", "num": 12, "flag": true}'),
      );
      final OneReference reference = model.references.single;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: reference,
      );
      addTearDown(controller.dispose);

      // The target document is in a language the highlighter's JSON grammar
      // does not match (`reference language != current language`).
      await _pump(
        tester,
        controller,
        previewHighlighter: fixture.highlighter(),
        previewLanguageId: 'json',
        previewLanguageResolver: (OneReference _) => 'markdown',
      );
      List<TextSpan> runs = _runs(tester, reference);
      expect(
        runs.where((TextSpan r) => r.style?.color != null),
        isEmpty,
        reason: 'unknown language must stay plain text',
      );
      final TextSpan match = _run(tester, reference, '"key"');
      expect(match.style?.color, isNull);
      expect(match.style?.backgroundColor, _matchHighlight);
      expect(runs.length, 3, reason: 'plain label splits only at the match');

      // A `plaintext` target is the upstream null-tokenization fallback.
      await _pump(
        tester,
        controller,
        previewHighlighter: fixture.highlighter(),
        previewLanguageId: 'json',
        previewLanguageResolver: (OneReference _) => 'plaintext',
      );
      runs = _runs(tester, reference);
      expect(runs.where((TextSpan r) => r.style?.color != null), isEmpty);

      // No target language known → fall back to the current editor language.
      await _pump(
        tester,
        controller,
        previewHighlighter: fixture.highlighter(),
        previewLanguageId: 'json',
        previewLanguageResolver: (OneReference _) => '',
      );
      expect(_run(tester, reference, '"value"').style?.color, _stringToken);

      // No highlighter at all keeps the pre-existing plain label.
      await _pump(tester, controller);
      runs = _runs(tester, reference);
      expect(runs.where((TextSpan r) => r.style?.color != null), isEmpty);
      expect(
        _run(tester, reference, '"key"').style?.backgroundColor,
        _matchHighlight,
      );
    },
  );

  testWidgets(
    'the resolved FilePreview.languageId carries the target document language '
    'and takes precedence over the resolver and the current language',
    (WidgetTester tester) async {
      final _GrammarFixture fixture = _jsonFixture();
      final Document document = Document.create(
        '{"key": "value", "num": 12, "flag": true}',
      );
      ReferencesModel newModel(String? languageId) {
        final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
          _ref('file:///a.json', 1, 2, 7),
        ], 'References');
        addTearDown(model.dispose);
        _attachPreview(model, document, languageId: languageId);
        return model;
      }

      Future<OneReference> mount(
        ReferencesModel model, {
        String? previewLanguageId,
        ReferencePeekPreviewLanguageResolver? resolver,
      }) async {
        final OneReference reference = model.references.single;
        final ReferencePeekController controller = ReferencePeekController(
          model: model,
          selected: reference,
        );
        addTearDown(controller.dispose);
        await _pump(
          tester,
          controller,
          previewHighlighter: fixture.highlighter(),
          previewLanguageId: previewLanguageId,
          previewLanguageResolver: resolver,
        );
        return reference;
      }

      // Target language attached to the FilePreview (`FilePreview.languageId`
      // / `ReferencePreview.languageId`, port additions mirroring upstream's
      // `model.getLanguageId()` on the previewed `ITextModel`).
      final ReferencesModel plaintext = newModel('plaintext');
      OneReference reference = await mount(
        plaintext,
        previewLanguageId: 'json',
      );
      expect(
        _runs(tester, reference).where((TextSpan r) => r.style?.color != null),
        isEmpty,
        reason: 'the target document is plaintext: no token colours',
      );
      // Without a target language the renderer falls back to the current
      // editor language (the pre-existing resolver-less behaviour).
      final ReferencesModel unknown = newModel(null);
      reference = await mount(unknown, previewLanguageId: 'json');
      expect(_run(tester, reference, '"value"').style?.color, _stringToken);

      // FilePreview.languageId wins over previewLanguageResolver, in both
      // directions: a markdown target stays plain even if the resolver claims
      // json, and a json target is coloured even if the resolver claims
      // markdown.
      final ReferencesModel markdown = newModel('markdown');
      reference = await mount(
        markdown,
        previewLanguageId: 'json',
        resolver: (OneReference _) => 'json',
      );
      expect(
        _runs(tester, reference).where((TextSpan r) => r.style?.color != null),
        isEmpty,
      );
      final ReferencesModel typedJson = newModel('json');
      reference = await mount(
        typedJson,
        previewLanguageId: 'json',
        resolver: (OneReference _) => 'markdown',
      );
      expect(_run(tester, reference, '"value"').style?.color, _stringToken);

      // An empty FilePreview.languageId is "unknown": it falls through to the
      // resolver, and when that is unknown too, to the current language.
      final ReferencesModel empty = newModel('');
      reference = await mount(
        empty,
        previewLanguageId: 'json',
        resolver: (OneReference _) => 'markdown',
      );
      expect(
        _runs(tester, reference).where((TextSpan r) => r.style?.color != null),
        isEmpty,
      );
      final ReferencesModel emptyAgain = newModel('');
      reference = await mount(
        emptyAgain,
        previewLanguageId: 'json',
        resolver: (OneReference _) => '',
      );
      expect(_run(tester, reference, '"value"').style?.color, _stringToken);

      // A highlighter without a declared grammar language (`previewLanguageId`
      // null) is applied to any non-plaintext target: the FilePreview language
      // is what keeps plaintext previews plain.
      final ReferencesModel noDeclaredGrammar = newModel('json');
      reference = await mount(noDeclaredGrammar);
      expect(_run(tester, reference, '"value"').style?.color, _stringToken);
      final ReferencesModel noDeclaredGrammarPlain = newModel('plaintext');
      reference = await mount(noDeclaredGrammarPlain);
      expect(
        _runs(tester, reference).where((TextSpan r) => r.style?.color != null),
        isEmpty,
      );
    },
  );

  testWidgets(
    'a preview line at/above maxTokenizationLineLength uses the default '
    'tokenization, and a changed limit re-tokenizes',
    (WidgetTester tester) async {
      final _GrammarFixture fixture = _jsonFixture();
      final SyntaxHighlighter highlighter = fixture.highlighter(
        maxTokenizationLineLength: 20,
      );
      final String shortLine = '{"k": 1}';
      final String longLine =
          '{"name": "a very long string value", "n": 123456}';
      expect(shortLine.length, lessThan(20));
      expect(longLine.length, greaterThanOrEqualTo(20));
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.json', 1, 2, 4),
        _ref('file:///a.json', 2, 2, 8),
      ], 'References');
      addTearDown(model.dispose);
      _attachPreview(model, Document.create('$shortLine\n$longLine'));
      final OneReference shortRef = model.references.first;
      final OneReference longRef = model.references.last;
      expect(referencePeekPreview(shortRef)!.value, shortLine);
      expect(referencePeekPreview(longRef)!.value, longLine);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: shortRef,
      );
      addTearDown(controller.dispose);
      await _pump(
        tester,
        controller,
        previewHighlighter: highlighter,
        previewLanguageId: 'json',
      );

      // The short preview is tokenized normally.
      expect(_run(tester, shortRef, '1').style?.color, _numberToken);
      // The over-long line is one default-foreground span: no string/number
      // colours, but the match highlight is still painted.
      List<TextSpan> longRuns = _runs(tester, longRef);
      expect(
        longRuns.where(
          (TextSpan r) =>
              r.style?.color == _stringToken ||
              r.style?.color == _numberToken ||
              r.style?.color == _keywordToken,
        ),
        isEmpty,
      );
      expect(
        longRuns.where(
          (TextSpan r) =>
              r.style?.color != null && r.style?.color != _defaultToken,
        ),
        isEmpty,
      );
      expect(_run(tester, longRef, '"name"').style?.color, _defaultToken);
      expect(
        _run(tester, longRef, '"name"').style?.backgroundColor,
        _matchHighlight,
      );

      // Raising the limit invalidates the preview cache (theme revision) and
      // the long preview becomes coloured.
      final int revision = highlighter.themeRevision;
      highlighter.maxTokenizationLineLength = 20000;
      expect(highlighter.themeRevision, greaterThan(revision));
      await _pump(
        tester,
        controller,
        previewHighlighter: highlighter,
        previewLanguageId: 'json',
      );
      expect(_run(tester, longRef, '"name"').style?.color, _stringToken);
      expect(_run(tester, longRef, '123456').style?.color, _numberToken);
    },
  );

  testWidgets(
    'preview tokenization is lazy per visible row and cached across rebuilds '
    'and scrolling (no retokenize every frame)',
    (WidgetTester tester) async {
      final _GrammarFixture fixture = _jsonFixture();
      final SyntaxHighlighter highlighter = fixture.highlighter();
      final int rowCount = 100;
      final StringBuffer text = StringBuffer();
      final List<ReferenceLocation> links = <ReferenceLocation>[];
      for (int i = 0; i < rowCount; i++) {
        if (i > 0) text.write('\n');
        text.write('"key$i": "value$i",');
        links.add(_ref('file:///a.json', i + 1, 1, 7));
      }
      final ReferencesModel model = ReferencesModel(links, 'References');
      addTearDown(model.dispose);
      _attachPreview(model, Document.create(text.toString()));
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      final ReferencePeekGeometry geometry = const ReferencePeekGeometry(
        anchorRowTop: 0,
        anchorLineHeight: 18,
        viewportWidth: 800,
        viewportHeight: 700,
      );
      await _pump(
        tester,
        controller,
        previewHighlighter: highlighter,
        previewLanguageId: 'json',
        geometry: geometry,
      );

      // Only the lazily built visible rows (+ cache extent) were tokenized.
      final int initial = highlighter.textTokenizedLineCount;
      expect(initial, greaterThan(0));
      expect(
        initial,
        lessThan(rowCount),
        reason: 'ListView.builder must not tokenize the whole model up front',
      );

      // Repainting the same rows does not retokenize.
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 800,
              height: 400,
              child: Stack(
                children: <Widget>[
                  ReferencePeekWidget(
                    controller: controller,
                    theme: _theme,
                    geometry: geometry,
                    previewHighlighter: highlighter,
                    previewLanguageId: 'json',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(highlighter.textTokenizedLineCount, initial);

      // A selection change rebuilds the peek but hits the preview cache.
      controller.select(model.references[1]);
      await tester.pump();
      expect(highlighter.textTokenizedLineCount, initial);

      // Scrolling materializes further rows, each tokenized once.
      final Finder tree = find.byKey(
        const ValueKey<String>('monaco-reference-peek-tree'),
      );
      await tester.drag(tree, const Offset(0, -900));
      await tester.pump();
      final int afterScroll = highlighter.textTokenizedLineCount;
      expect(afterScroll, greaterThan(initial));
      expect(afterScroll, lessThanOrEqualTo(rowCount));

      // Scrolling back to already-seen rows reuses their cached spans.
      await tester.drag(tree, const Offset(0, 900));
      await tester.pump();
      expect(highlighter.textTokenizedLineCount, afterScroll);

      // The scrolled-back first row is still coloured.
      expect(
        _run(tester, model.references.first, '"key0"').style?.color,
        _stringToken,
      );
      // Let the row's double-tap recognizer timer expire before the tree is
      // torn down.
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
