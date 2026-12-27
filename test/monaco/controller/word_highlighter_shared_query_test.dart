// Shared query ownership and multiFile special cases in the word highlighter.
//
// Reference (VS Code @ bfbf12b35b9,
// `src/vs/editor/contrib/wordHighlighter/browser/wordHighlighter.ts`):
//   * `private static query: IWordHighlighterQuery | null = null` (`:266`);
//     `_run` publishes `{ modelInfo: { modelURI, selection } }` from the focused
//     editor (`:684-711`), a non-focused notebook cell reuses that query owner
//     through `createModelReference` and highlights itself against `[this.model]`
//     (`:678-682`, `:763-788`), and a focused editor only starts worker requests
//     for the query model (`:717-749`);
//   * `_run` clears the static query for a multi-line or outside-word selection
//     (`:687-704`);
//   * `getOtherModelsToHighlight` (`:615-673`): notebook-cell models collect
//     only other `vscode-notebook-cell` models (`:620-632`); the inline-diff
//     case collects `diffModel.modified` when `model === diffModel.modified`
//     (`:634-655`); `singleFile` returns no other models (`:657-660`); otherwise
//     `multiFile` collects the other editors' models (`:662-672`);
//   * `onDidChangeConfiguration` case `singleFile` stops with
//     `_stopAll(query?.modelInfo?.modelURI)` (`:338-339`), preserving the query
//     model's decorations and clearing the other models.
//
// Port additions pinned here: `MonacoEditorController` derives `uriScheme` from
// `documentUri` (`wordHighlighter.ts:621,528,763` reads `model.uri.scheme`);
// `WordHighlighter.hasTextFocus`/`blur()`/`focus()` stand in for
// `editor.hasTextFocus()`/`onDidBlurEditorWidget`/`onDidFocusEditorText`
// (`:308-317,367-379,677`); `WordHighlighterRegistry.registerInlineDiffModified`
// stands in for `listDiffEditors()`'s modified model (`:641-651`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/word_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _RecordingProvider implements DocumentHighlightProvider {
  _RecordingProvider(this.result);

  final List<DocumentHighlight> result;
  final List<({Document model, Position position})> calls =
      <({Document model, Position position})>[];

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls.add((model: model, position: position));
    return result;
  }
}

class _RecordingMultiProvider implements MultiDocumentHighlightProvider {
  final List<({Document primary, Position position, List<Document> others})>
  calls = <({Document primary, Position position, List<Document> others})>[];

  @override
  Future<Map<Document, List<DocumentHighlight>>?>
  provideMultiDocumentHighlights(
    Document primaryModel,
    Position position,
    List<Document> otherModels,
    CancellationToken token,
  ) async {
    calls.add((
      primary: primaryModel,
      position: position,
      others: List<Document>.of(otherModels),
    ));
    // Returning null falls through to the built-in textual multi-document
    // provider (`getOccurrencesAcrossMultipleModels` first-non-null search,
    // `wordHighlighter.ts:91-107`), so the call log is the only difference.
    return null;
  }
}

MonacoEditorOptions _occurrences(String value) => MonacoEditorOptions(
  extraOptions: <String, Object?>{'occurrencesHighlight': value},
);

MonacoEditorController _file({String text = 'foo bar foo'}) =>
    MonacoEditorController(text: text, languageId: 'dart');

MonacoEditorController _cell(
  String text, {
  String uri = 'vscode-notebook-cell:/repo/notebook.ipynb#cell-1',
}) => MonacoEditorController(text: text, languageId: 'dart', documentUri: uri);

List<Range> _ranges(List<DocumentHighlight> highlights) => <Range>[
  for (final DocumentHighlight highlight in highlights) highlight.range,
];

void main() {
  setUp(WordHighlighterRegistry.resetForTesting);
  tearDown(WordHighlighterRegistry.resetForTesting);

  group('shared query owner', () {
    test(
      'a focused editor publishes the shared query (model + selection)',
      () async {
        final MonacoEditorController controller = _file();
        addTearDown(controller.dispose);
        expect(WordHighlighter.sharedQuery, isNull);

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;

        final WordHighlighterQuery? query = WordHighlighter.sharedQuery;
        expect(query, isNotNull);
        expect(query!.model, same(controller.model));
        expect(query.controller, same(controller));
        expect(query.selection, Selection.collapsed(const Position(1, 2)));
        expect(query.word, 'foo');
        expect(query.wordRange, Range(1, 1, 1, 4));
        expect(query.modelUriScheme, 'file');
      },
    );

    test(
      'a non-focused editor on the same model reuses the query owner selection',
      () async {
        final Document shared = Document.create('foo bar foo');
        addTearDown(shared.dispose);
        final MonacoEditorController primary = MonacoEditorController(
          model: shared,
          languageId: 'dart',
        );
        final MonacoEditorController secondary = MonacoEditorController(
          model: shared,
          languageId: 'dart',
        );
        addTearDown(primary.dispose);
        addTearDown(secondary.dispose);

        // Non-focused editor has no query of its own and starts no request.
        secondary.wordHighlighter.hasTextFocus = false;
        secondary.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 10)),
        ]);
        await secondary.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery, isNull);

        // The focused primary editor publishes a 'bar' query at column 6.
        final _RecordingProvider recorder = _RecordingProvider(
          <DocumentHighlight>[DocumentHighlight(range: Range(1, 5, 1, 8))],
        );
        secondary.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: recorder,
          priority: 10,
        );
        primary.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)),
        ]);
        await primary.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery!.controller, same(primary));
        // `renderDecorations` applies the per-model result to every editor with
        // that model (`wordHighlighter.ts:820-855`).
        expect(_ranges(primary.wordHighlights), <Range>[Range(1, 5, 1, 8)]);
        expect(_ranges(secondary.wordHighlights), <Range>[Range(1, 5, 1, 8)]);
        expect(recorder.calls, isEmpty);

        // Triggering from the non-focused editor runs against the query
        // owner's model + selection (`wordHighlighter.ts:717-749`), not its own
        // cursor at column 10.
        await secondary.wordHighlighter.trigger();
        expect(recorder.calls, hasLength(1));
        expect(recorder.calls.single.model, same(shared));
        expect(recorder.calls.single.position, const Position(1, 6));
        expect(_ranges(secondary.wordHighlights), <Range>[Range(1, 5, 1, 8)]);
        expect(secondary.wordHighlighter.currentWord, 'bar');
        // The query owner is unchanged.
        expect(WordHighlighter.sharedQuery!.controller, same(primary));
        expect(
          WordHighlighter.sharedQuery!.selection,
          Selection.collapsed(const Position(1, 6)),
        );
      },
    );

    test(
      'multi-line and outside-word selections clear the shared query',
      () async {
        final MonacoEditorController controller = _file(text: 'foo  bar\nfoo');
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery, isNotNull);

        // `wordHighlighter.ts:687-690` (`WordHighlighter.query = null`).
        controller.setSelections(<Selection>[Selection(1, 2, 2, 2)]);
        await controller.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery, isNull);
        expect(controller.wordHighlights, isEmpty);

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery, isNotNull);

        // Column 5 sits between the two spaces: no word touches it
        // (`wordHighlighter.ts:699-703`).
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 5)),
        ]);
        await controller.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery, isNull);
        expect(controller.wordHighlights, isEmpty);
      },
    );

    test(
      'blur and stop clear the shared query; focus republishes it',
      () async {
        final MonacoEditorController controller = _file(text: 'foo bar foo');
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await controller.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery, isNotNull);

        controller.wordHighlighter.blur();
        expect(controller.wordHighlighter.hasTextFocus, isFalse);
        expect(WordHighlighter.sharedQuery, isNull);
        expect(controller.hasWordHighlights, isFalse);

        // While not focused, moving the selection does not publish a query.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)),
        ]);
        await controller.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery, isNull);

        await controller.wordHighlighter.focus();
        expect(controller.wordHighlighter.hasTextFocus, isTrue);
        expect(WordHighlighter.sharedQuery, isNotNull);
        expect(WordHighlighter.sharedQuery!.word, 'bar');
        expect(
          WordHighlighter.sharedQuery!.selection,
          Selection.collapsed(const Position(1, 6)),
        );
        expect(controller.wordHighlighter.currentWord, 'bar');

        controller.stopWordHighlighting();
        expect(WordHighlighter.sharedQuery, isNull);
        expect(controller.hasWordHighlights, isFalse);
      },
    );

    test('disposing the query owner clears the shared query', () async {
      final Document shared = Document.create('foo bar foo');
      addTearDown(shared.dispose);
      final MonacoEditorController owner = MonacoEditorController(
        model: shared,
        languageId: 'dart',
      );
      final MonacoEditorController other = MonacoEditorController(
        model: shared,
        languageId: 'dart',
      );
      addTearDown(owner.dispose);
      addTearDown(other.dispose);
      other.wordHighlighter.hasTextFocus = false;

      owner.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await owner.wordHighlighter.settled;
      expect(WordHighlighter.sharedQuery, isNotNull);
      expect(_ranges(other.wordHighlights), <Range>[
        Range(1, 1, 1, 4),
        Range(1, 9, 1, 12),
      ]);

      owner.dispose();
      expect(WordHighlighter.sharedQuery, isNull);
      // The other editor keeps the decorations it already rendered until it
      // runs again (`_stopSingular` / `_removeSingleDecorations` only remove
      // the leaving model's decorations, `wordHighlighter.ts:466-487,523-536`).
      expect(other.hasWordHighlights, isTrue);

      final _RecordingProvider recorder = _RecordingProvider(
        <DocumentHighlight>[DocumentHighlight(range: Range(1, 1, 1, 4))],
      );
      other.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: recorder,
        priority: 10,
      );
      await other.wordHighlighter.trigger();
      expect(
        recorder.calls,
        isEmpty,
        reason: 'no shared query => non-focused editor has nothing to query',
      );
      expect(other.wordHighlights, isEmpty);
    });

    test('a focused non-notebook editor replaces a notebook-cell query', () async {
      final MonacoEditorController cell = _cell('foo bar');
      final MonacoEditorController file = _file(text: 'foo baz');
      addTearDown(cell.dispose);
      addTearDown(file.dispose);

      cell.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await cell.wordHighlighter.settled;
      expect(WordHighlighter.sharedQuery!.model, same(cell.model));
      expect(WordHighlighter.sharedQuery!.controller, same(cell));
      expect(
        WordHighlighter.sharedQuery!.modelUriScheme,
        WordHighlighter.notebookCellUriScheme,
      );
      expect(cell.hasWordHighlights, isTrue);
      expect(file.wordHighlights, isEmpty);

      // `wordHighlighter.ts:527-535`: a focused non-notebook editor clears the
      // notebook-cell query; `_run` then publishes its own query (`:706-711`).
      file.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await file.wordHighlighter.settled;
      expect(WordHighlighter.sharedQuery!.model, same(file.model));
      expect(WordHighlighter.sharedQuery!.controller, same(file));
      expect(WordHighlighter.sharedQuery!.modelUriScheme, 'file');
      // `_removeAllDecorations` cleared the old query model's decorations.
      expect(cell.wordHighlights, isEmpty);
      expect(file.hasWordHighlights, isTrue);
    });
  });

  group('notebook-cell and inline-diff special cases', () {
    test('notebook-cell highlighting collects only other notebook-cell models '
        '(even in singleFile)', () async {
      final MonacoEditorController file = _file(text: 'foo file');
      final MonacoEditorController cell1 = _cell(
        'foo one',
        uri: 'vscode-notebook-cell:/repo/nb.ipynb#cell-1',
      );
      final MonacoEditorController cell2 = _cell(
        'foo two foo',
        uri: 'vscode-notebook-cell:/repo/nb.ipynb#cell-2',
      );
      addTearDown(file.dispose);
      addTearDown(cell1.dispose);
      addTearDown(cell2.dispose);

      // Default `occurrencesHighlight` is singleFile; the notebook case
      // returns other notebook-cell models before the singleFile gate
      // (`wordHighlighter.ts:620-632` returns before `:657-660`).
      cell1.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await cell1.wordHighlighter.settled;
      expect(_ranges(cell1.wordHighlights), <Range>[Range(1, 1, 1, 4)]);
      expect(_ranges(cell2.wordHighlights), <Range>[
        Range(1, 1, 1, 4),
        Range(1, 9, 1, 12),
      ]);
      expect(file.wordHighlights, isEmpty);

      final _RecordingMultiProvider recorder = _RecordingMultiProvider();
      cell1.documentHighlightService.multiDocumentRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: recorder,
        priority: 10,
      );
      await cell1.wordHighlighter.trigger();
      expect(recorder.calls, hasLength(1));
      expect(recorder.calls.single.primary, same(cell1.model));
      expect(recorder.calls.single.others, hasLength(1));
      expect(recorder.calls.single.others.single, same(cell2.model));
    });

    test(
      'a non-focused notebook cell highlights itself from the shared query',
      () async {
        final MonacoEditorController primary = _file(text: 'foo bar foo');
        final MonacoEditorController cell = _cell('bar foo');
        addTearDown(primary.dispose);
        addTearDown(cell.dispose);
        cell.wordHighlighter.hasTextFocus = false;

        // `wordHighlighter.ts:763-788`: the non-query-model notebook cell uses
        // its own providers with the query owner's model + selection and
        // `[this.model]` as the only other model.
        final _RecordingMultiProvider recorder = _RecordingMultiProvider();
        cell.documentHighlightService.multiDocumentRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: recorder,
          priority: 10,
        );
        primary.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await primary.wordHighlighter.settled;
        expect(WordHighlighter.sharedQuery!.controller, same(primary));
        expect(cell.wordHighlights, isEmpty);

        await cell.wordHighlighter.trigger();
        expect(recorder.calls, hasLength(1));
        expect(recorder.calls.single.primary, same(primary.model));
        expect(recorder.calls.single.position, const Position(1, 2));
        expect(recorder.calls.single.others, hasLength(1));
        expect(recorder.calls.single.others.single, same(cell.model));
        expect(_ranges(cell.wordHighlights), <Range>[Range(1, 5, 1, 8)]);
        expect(cell.wordHighlighter.currentWord, 'foo');
        expect(_ranges(primary.wordHighlights), <Range>[
          Range(1, 1, 1, 4),
          Range(1, 9, 1, 12),
        ]);
        // The non-focused cell reused the query without taking ownership.
        expect(WordHighlighter.sharedQuery!.controller, same(primary));
      },
    );

    test('an inline-diff modified model queries multi-document providers in '
        'singleFile', () async {
      final MonacoEditorController modified = _file(text: 'foo bar foo');
      addTearDown(modified.dispose);
      // Stand-in for `isDiffEditor(editor) && model === diffModel.modified`
      // (`wordHighlighter.ts:641-651`); SemiDiffEditor registers its modified
      // inner controller the same way.
      WordHighlighterRegistry.registerInlineDiffModified(modified);
      expect(WordHighlighterRegistry.isInlineDiffModified(modified), isTrue);

      final _RecordingProvider single = _RecordingProvider(<DocumentHighlight>[
        DocumentHighlight(range: Range(1, 1, 1, 4)),
      ]);
      final _RecordingMultiProvider multi = _RecordingMultiProvider();
      modified.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: single,
        priority: 10,
      );
      modified.documentHighlightService.multiDocumentRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: multi,
        priority: 10,
      );
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await modified.wordHighlighter.settled;

      // `currentModels.push(diffModel.modified)` (`:650`) makes
      // `computeWithModel` (`:791-797`) take the multi-document path even
      // though the editor is singleFile.
      expect(multi.calls, hasLength(1));
      expect(multi.calls.single.primary, same(modified.model));
      expect(multi.calls.single.others, hasLength(1));
      expect(multi.calls.single.others.single, same(modified.model));
      expect(single.calls, isEmpty);
      expect(_ranges(modified.wordHighlights), <Range>[
        Range(1, 1, 1, 4),
        Range(1, 9, 1, 12),
      ]);
    });

    test(
      'multiFile collects other editors; singleFile queries the primary model '
      'and preserves it when leaving multiFile',
      () async {
        final MonacoEditorController primary = _file(text: 'foo bar');
        primary.options = _occurrences('multiFile');
        final MonacoEditorController other = _file(text: 'foo baz');
        other.options = _occurrences('multiFile');
        addTearDown(primary.dispose);
        addTearDown(other.dispose);

        final _RecordingProvider single = _RecordingProvider(
          <DocumentHighlight>[DocumentHighlight(range: Range(1, 1, 1, 4))],
        );
        final _RecordingMultiProvider multi = _RecordingMultiProvider();
        primary.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: single,
          priority: 10,
        );
        primary.documentHighlightService.multiDocumentRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: multi,
          priority: 10,
        );

        primary.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await primary.wordHighlighter.settled;
        // `multiFile` branch (`wordHighlighter.ts:662-672`): all other editor
        // models; `computeWithModel` takes the multi-document path.
        expect(multi.calls, hasLength(1));
        expect(multi.calls.single.primary, same(primary.model));
        expect(multi.calls.single.others, hasLength(1));
        expect(multi.calls.single.others.single, same(other.model));
        expect(single.calls, isEmpty);
        expect(_ranges(other.wordHighlights), <Range>[Range(1, 1, 1, 4)]);

        // Case 'singleFile' (`wordHighlighter.ts:338-339`):
        // `_stopAll(WordHighlighter.query?.modelInfo?.modelURI)` preserves the
        // query model's decorations, clears every other editor and starts no
        // new request.
        primary.options = _occurrences('singleFile');
        await primary.wordHighlighter.settled;
        expect(primary.hasWordHighlights, isTrue);
        expect(_ranges(primary.wordHighlights), <Range>[Range(1, 1, 1, 4)]);
        expect(other.wordHighlights, isEmpty);
        expect(other.hasWordHighlights, isFalse);
        expect(multi.calls, hasLength(1));
        expect(single.calls, isEmpty);
        expect(WordHighlighter.sharedQuery, isNotNull);

        // A fresh singleFile editor with an unrelated editor registered queries
        // only the primary model through the single-document providers
        // (`getOtherModelsToHighlight` `:657-660`).
        final MonacoEditorController alone = _file(text: 'foo bar');
        alone.options = _occurrences('singleFile');
        final MonacoEditorController otherAlone = _file(text: 'foo baz');
        otherAlone.options = _occurrences('singleFile');
        addTearDown(alone.dispose);
        addTearDown(otherAlone.dispose);
        final _RecordingProvider singleAlone = _RecordingProvider(
          <DocumentHighlight>[DocumentHighlight(range: Range(1, 1, 1, 4))],
        );
        final _RecordingMultiProvider multiAlone = _RecordingMultiProvider();
        alone.documentHighlightService.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: singleAlone,
          priority: 10,
        );
        alone.documentHighlightService.multiDocumentRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: multiAlone,
          priority: 10,
        );

        alone.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await alone.wordHighlighter.settled;
        expect(singleAlone.calls, hasLength(1));
        expect(singleAlone.calls.single.model, same(alone.model));
        expect(singleAlone.calls.single.position, const Position(1, 2));
        expect(multiAlone.calls, isEmpty);
        expect(otherAlone.wordHighlights, isEmpty);
        // `_run`'s `_stopAll` cleared the previous query owner's decorations
        // when the new focused editor took over (`wordHighlighter.ts:730-732`).
        expect(primary.wordHighlights, isEmpty);
        expect(other.wordHighlights, isEmpty);
        expect(WordHighlighter.sharedQuery!.controller, same(alone));
      },
    );
  });
}
