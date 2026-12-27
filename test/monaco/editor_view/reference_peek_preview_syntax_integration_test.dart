// Upstream-derived integration tests for the reference peek preview syntax
// highlighting wired through `SemiCodeEditor` (MON-F-49 residual
// `preview 无语法高亮（纯文本+高亮行）`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts:573-605`
//     — `_revealReference` resolves the target document
//     (`ITextModelResolverService.createModelReference(reference.uri)`), calls
//     `_preview.setModel(model.textEditorModel)` and moves the preview to the
//     reference. The preview editor therefore tokenizes the target model with
//     the theme's colour table; the requesting editor's document is unrelated.
//   * `referencesWidget.ts:258,367,605` — a preview that cannot be resolved
//     (`_previewModelReference` missing) shows `_previewNotAvailableMessage`
//     (PLAINTEXT) / the tree's `basename:line:column` fallback.
//   * `referencesModel.ts` `FileReferences.resolve(textModelResolverService)` —
//     one preview per resource, unresolved resources ignored.
//   * `referencesTree.ts` `OneReferenceTemplate.set` — the preview value with
//     the match highlighted (`peekViewResult.matchHighlightBackground`).
//
// Dart target: `SemiCodeEditor` wires its own `widget.highlighter` and current
// language into `ReferencePeekOverlay`; same-document references preview the
// live model (like upstream's current-model reference) and foreign references
// go through the host's `resolveReferenceDocument` hook, matching
// `FileReferences.resolve`.
import 'dart:async' show FutureOr;
import 'dart:io';

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const String _jsonGrammarPath =
    'test/monaco/textmate/reference/test-cases/first-mate/fixtures/json.json';
const Color _matchHighlight = Color(0x4CEA5C00);
const Color _stringToken = Color(0xFF22AA33);
const Color _numberToken = Color(0xFFCC0000);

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

/// A two-colour test theme over the upstream JSON grammar: strings `#22aa33`,
/// numbers `#cc0000`, everything else default `#111111`.
SyntaxHighlighter _jsonHighlighter() {
  final File file = File(_jsonGrammarPath);
  final RawGrammar rawGrammar = parseRawGrammar(
    file.readAsStringSync(),
    file.path,
  );
  final RawTheme rawTheme = <String, Object?>{
    'settings': <Object?>[
      <String, Object?>{
        'settings': <String, Object?>{
          'foreground': '#111111',
          'background': '#ffffff',
        },
      },
      <String, Object?>{
        'scope': 'string',
        'settings': <String, Object?>{'foreground': '#22aa33'},
      },
      <String, Object?>{
        'scope': 'constant.numeric',
        'settings': <String, Object?>{'foreground': '#cc0000'},
      },
    ],
  };
  final Theme parsed = Theme.createFromRawTheme(rawTheme);
  final SyncRegistry registry = SyncRegistry(
    parsed,
    const OnigurumaDartOnigLib(),
  );
  registry.addGrammar(rawGrammar);
  final Grammar grammar = registry.grammarForScopeName('source.json', 1)!;
  return SyntaxHighlighter(
    grammar: grammar,
    colorMap: registry.getColorMap(),
    defaultForeground: 0xFF111111,
  );
}

/// Same-document references in `a.json`: a key string and a number.
class _SameDocumentReferencesProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(uri: 'file:///a.json', range: Range(2, 3, 2, 8)),
    MonacoLocation(uri: 'file:///a.json', range: Range(3, 3, 3, 8)),
    MonacoLocation(uri: 'file:///a.json', range: Range(3, 10, 3, 12)),
  ];
}

/// One reference in `a.json` plus one foreign (`b.json`) reference, so the
/// peek opens with at least two links.
class _MixedReferencesProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(uri: 'file:///a.json', range: Range(2, 3, 2, 8)),
    MonacoLocation(uri: 'file:///b.json', range: Range(1, 2, 1, 9)),
  ];
}

({MonacoEditorController controller, ReferenceService service}) _fixture({
  ReferenceProvider? provider,
}) {
  final ReferenceService service = ReferenceService();
  service.registry.register(
    selector: const LanguageSelector.language('json'),
    provider: provider ?? _SameDocumentReferencesProvider(),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: '{\n  "key": "value",\n  "num": 12\n}',
    languageId: 'json',
    documentName: 'a.json',
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(2, 4)),
  ]);
  return (controller: controller, service: service);
}

Future<void> _mount(
  WidgetTester tester,
  MonacoEditorController controller,
  ReferenceService service, {
  SyntaxHighlighter? highlighter,
  Future<Document?> Function(String uri)? resolveReferenceDocument,
  FutureOr<String?> Function(String uri)? resolveReferenceLanguage,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 700,
          height: 400,
          child: SemiCodeEditor(
            controller: controller,
            referenceService: service,
            highlighter: highlighter,
            theme: _theme,
            resolveReferenceDocument: resolveReferenceDocument,
            resolveReferenceLanguage: resolveReferenceLanguage,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// All non-empty runs of the peek's preview labels (`Text.rich` spans inside
/// the peek panel). The editor rows are a custom RenderObject, so the only rich
/// `Text`s in the peek are the tokenized preview labels.
List<TextSpan> _previewRuns(WidgetTester tester) {
  final Finder peek = find.byKey(
    const ValueKey<String>('monaco-reference-peek'),
  );
  final List<TextSpan> out = <TextSpan>[];
  for (final Text text in tester.widgetList<Text>(
    find.descendant(of: peek, matching: find.byType(Text)),
  )) {
    final InlineSpan? root = text.textSpan;
    if (root == null) continue;
    void visit(InlineSpan span) {
      if (span is! TextSpan) return;
      if (span.text != null && span.text!.isNotEmpty) out.add(span);
      for (final InlineSpan child in span.children ?? const <InlineSpan>[]) {
        visit(child);
      }
    }

    visit(root);
  }
  return out;
}

TextSpan _run(List<TextSpan> runs, String text) {
  for (final TextSpan run in runs) {
    if (run.text == text) return run;
  }
  fail('no run "$text"; runs: ${runs.map((TextSpan r) => r.text).toList()}');
}

void main() {
  testWidgets(
    'SemiCodeEditor previews same-document references with its own highlighter '
    'and keeps the match highlight',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, ReferenceService service}) f =
          _fixture();
      addTearDown(f.controller.dispose);
      await _mount(
        tester,
        f.controller,
        f.service,
        highlighter: _jsonHighlighter(),
      );

      expect(
        f.controller.executeCommand('editor.action.goToReferences'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek')),
        findsOneWidget,
      );

      final List<TextSpan> runs = _previewRuns(tester);
      // Preview values from the live model: `"key": "value",` and `"num": 12`.
      final List<String> texts = runs.map((TextSpan r) => r.text!).toList();
      expect(texts, contains('"key"'));
      expect(texts, contains('"value"'));
      expect(texts, contains('12'));

      // Token colours from the editor's TextMate highlighter.
      expect(_run(runs, '"key"').style?.color, _stringToken);
      expect(_run(runs, '"value"').style?.color, _stringToken);
      expect(_run(runs, '12').style?.color, _numberToken);
      // `.referenceMatch .highlight` is painted on the matched text; the
      // number preview is matched on `12` for one reference and on `"num"` for
      // the other, so both a highlighted and an unhighlighted `12`/`"num"`
      // exist.
      expect(
        runs.where(
          (TextSpan r) =>
              r.text == '"key"' && r.style?.backgroundColor == _matchHighlight,
        ),
        isNotEmpty,
      );
      expect(
        runs.where(
          (TextSpan r) =>
              r.text == '12' &&
              r.style?.color == _numberToken &&
              r.style?.backgroundColor == _matchHighlight,
        ),
        isNotEmpty,
      );
      expect(
        runs.where(
          (TextSpan r) =>
              r.text == '"num"' &&
              r.style?.color == _stringToken &&
              r.style?.backgroundColor == _matchHighlight,
        ),
        isNotEmpty,
      );
      expect(
        runs.where(
          (TextSpan r) =>
              r.text == '"value"' && r.style?.backgroundColor == null,
        ),
        isNotEmpty,
      );
    },
  );

  testWidgets('SemiCodeEditor resolves a foreign preview through '
      'resolveReferenceDocument and colours it with the editor highlighter; a '
      'missing resolution keeps the fallback label', (
    WidgetTester tester,
  ) async {
    final List<String> requested = <String>[];
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _MixedReferencesProvider());
    addTearDown(f.controller.dispose);
    await _mount(
      tester,
      f.controller,
      f.service,
      highlighter: _jsonHighlighter(),
      resolveReferenceDocument: (String uri) async {
        requested.add(uri);
        if (uri == 'file:///b.json') {
          return Document.create('{"other": 7}');
        }
        return null;
      },
    );

    expect(f.controller.executeCommand('editor.action.goToReferences'), isTrue);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(requested, <String>['file:///b.json']);
    final List<TextSpan> runs = _previewRuns(tester);
    // Foreign preview: `{"other": 7}`, tokenized with the editor's JSON
    // grammar and colour table.
    expect(_run(runs, '"other"').style?.color, _stringToken);
    expect(_run(runs, '7').style?.color, _numberToken);
    // Same-document preview is coloured as well.
    expect(_run(runs, '"key"').style?.color, _stringToken);
  });

  testWidgets(
    'without a resolver a foreign reference keeps the basename:line:column '
    'fallback label (unresolved preview, plain text)',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, ReferenceService service}) f =
          _fixture(provider: _MixedReferencesProvider());
      addTearDown(f.controller.dispose);
      await _mount(
        tester,
        f.controller,
        f.service,
        highlighter: _jsonHighlighter(),
      );

      expect(
        f.controller.executeCommand('editor.action.goToReferences'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();

      final Finder peek = find.byKey(
        const ValueKey<String>('monaco-reference-peek'),
      );
      // `referencePeekFallbackLabel`: `b.json:<startLine+1>:<startColumn+1>`
      // = `b.json:2:3` for the range (1,2)-(1,8), rendered as plain `Text`.
      final Finder fallback = find.descendant(
        of: peek,
        matching: find.text('b.json:2:3'),
      );
      expect(fallback, findsOneWidget);
      final Text fallbackText = tester.widget<Text>(fallback);
      expect(fallbackText.data, 'b.json:2:3');
      // The same-document row is still coloured.
      final List<TextSpan> runs = _previewRuns(tester);
      expect(_run(runs, '"key"').style?.color, _stringToken);
    },
  );

  // Upstream tokenizes a preview with the resolved model's own language
  // (`referencesModel.ts` `FilePreview` holds the `createModelReference(uri)`
  // model and the peek's embedded editor reads its `getLanguageId()`); the
  // port's `Document` has no language, so the editor states its own for
  // same-document previews and the host answers for foreign ones through
  // `resolveReferenceLanguage`.
  testWidgets('same-document previews carry the editor language', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(
      tester,
      f.controller,
      f.service,
      highlighter: _jsonHighlighter(),
    );
    final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
      find.byType(SemiCodeEditor),
    );

    expect(f.controller.executeCommand('editor.action.goToReferences'), isTrue);
    await tester.pump();
    await tester.pump();

    expect(
      state.referencePeekPreviewLanguagesForTest(),
      <({String uri, String? languageId})>[
        (uri: 'file:///a.json', languageId: 'json'),
      ],
    );
    expect(_run(_previewRuns(tester), '"key"').style?.color, _stringToken);
  });

  testWidgets(
    'a foreign target of another language previews plain instead of with '
    'the editor grammar',
    (WidgetTester tester) async {
      final List<String> asked = <String>[];
      final ({MonacoEditorController controller, ReferenceService service}) f =
          _fixture(provider: _MixedReferencesProvider());
      addTearDown(f.controller.dispose);
      await _mount(
        tester,
        f.controller,
        f.service,
        highlighter: _jsonHighlighter(),
        resolveReferenceDocument: (String uri) async =>
            uri == 'file:///b.json' ? Document.create('{"other": 7}') : null,
        resolveReferenceLanguage: (String uri) async {
          asked.add(uri);
          return 'python';
        },
      );
      final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
        find.byType(SemiCodeEditor),
      );

      expect(
        f.controller.executeCommand('editor.action.goToReferences'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // Once per resolved resource, after its document resolved.
      expect(asked, <String>['file:///b.json']);
      expect(
        state.referencePeekPreviewLanguagesForTest(),
        <({String uri, String? languageId})>[
          (uri: 'file:///a.json', languageId: 'json'),
          (uri: 'file:///b.json', languageId: 'python'),
        ],
      );
      final List<TextSpan> runs = _previewRuns(tester);
      // The foreign preview text is attached ...
      final List<TextSpan> foreign = <TextSpan>[
        for (final TextSpan run in runs)
          if (run.text != null &&
              (run.text!.contains('other') ||
                  run.text == '7' ||
                  run.text == 'r"'))
            run,
      ];
      expect(foreign, isNotEmpty);
      // ... but the JSON grammar does not colour it.
      expect(foreign.every((TextSpan run) => run.style?.color == null), isTrue);
      // The same-document preview keeps the editor's colours.
      expect(_run(runs, '"key"').style?.color, _stringToken);
    },
  );

  testWidgets(
    'a null, empty or throwing language answer keeps the foreign preview on '
    'the editor language',
    (WidgetTester tester) async {
      for (final FutureOr<String?> Function(String uri) answer
          in <FutureOr<String?> Function(String uri)>[
            (String uri) => null,
            (String uri) => '',
            (String uri) => throw StateError('no language'),
          ]) {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _fixture(provider: _MixedReferencesProvider());
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          f.controller,
          f.service,
          highlighter: _jsonHighlighter(),
          resolveReferenceDocument: (String uri) async =>
              uri == 'file:///b.json' ? Document.create('{"other": 7}') : null,
          resolveReferenceLanguage: answer,
        );
        final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
          find.byType(SemiCodeEditor),
        );

        expect(
          f.controller.executeCommand('editor.action.goToReferences'),
          isTrue,
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();

        expect(
          state.referencePeekPreviewLanguagesForTest(),
          <({String uri, String? languageId})>[
            (uri: 'file:///a.json', languageId: 'json'),
            (uri: 'file:///b.json', languageId: null),
          ],
        );
        final List<TextSpan> runs = _previewRuns(tester);
        expect(_run(runs, '"other"').style?.color, _stringToken);
        expect(_run(runs, '7').style?.color, _numberToken);
      }
    },
  );
}
