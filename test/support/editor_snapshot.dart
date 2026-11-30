// P0 of docs/monaco_flutter_引擎接管方案.md §4 — the behaviour snapshot
// baseline.
//
// The dual-track migration (P1..P5) moves capabilities from the component
// layer (`lib/monaco_flutter/**`) to the ported engine (`lib/src/monaco/**`).
// Every stage must be provably behaviour-preserving, which needs a *before*
// picture. This file records that picture by driving the public controller API
// — the only surface both implementations share — and capturing the four state
// families the plan names: `{text, selections, scroll, decorations}`.
//
// There is no golden file: the expectations are written inline so a failure
// names the diverging field. `compat` mode is the reference; once P1 lands the
// same scenarios run under `hybrid`/`engine` and must match.
import 'dart:async' show FutureOr;
import 'dart:ui' show Color;

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

/// The observable state a snapshot records.
///
/// `scroll` is owned by the widget rather than the controller, so scenarios
/// that scroll record the controller-visible consequence instead (which line is
/// the first visible one). Keeping the record independent of the widget lets
/// the same scenario run headlessly in both modes.
class EditorSnapshot {
  const EditorSnapshot({
    required this.text,
    required this.selections,
    required this.visibleLines,
    required this.decorations,
    required this.lineCount,
    required this.canUndo,
    required this.canRedo,
    required this.version,
    this.foldingCollapsed = const <int>{},
    this.findMatchCount = 0,
    this.currentFindMatch = -1,
    this.suggestVisible = false,
  });

  /// Full document text (LF-normalized).
  final String text;

  /// Primary selection first, then the secondary ones.
  final List<MonacoSelection> selections;

  /// First visible line of each folding-hidden run is omitted; this is the
  /// viewport's line list as the controller reports it.
  final List<int> visibleLines;

  /// Decoration span summary, order-independent.
  final List<String> decorations;

  final int lineCount;
  final bool canUndo;
  final bool canRedo;

  /// Content version (bumped on every edit) — a proxy for "how many edits
  /// actually reached the buffer", which catches double-applied edits.
  final int version;

  final Set<int> foldingCollapsed;
  final int findMatchCount;
  final int currentFindMatch;
  final bool suggestVisible;

  /// Captures the live state of [controller].
  ///
  /// [withSuggest], [withFind] opt into the contribution state so scenarios
  /// that do not touch it do not accidentally freeze an unrelated field.
  static EditorSnapshot capture(
    MonacoEditorController controller, {
    bool withFind = false,
    bool withSuggest = false,
    bool withFolding = false,
  }) {
    return EditorSnapshot(
      text: controller.text,
      selections: controller.selections,
      visibleLines: controller.visibleLines,
      decorations: controller.decorations
          .map((MonacoDecoration d) =>
              '${d.startLine}:${d.startColumn}-${d.endLine}:${d.endColumn}'
              '${d.isWholeLine ? ':line' : ''}')
          .toList()
        ..sort(),
      lineCount: controller.lineCount,
      canUndo: controller.canUndo,
      canRedo: controller.canRedo,
      version: controller.version,
      foldingCollapsed:
          withFolding ? controller.collapsedFoldStarts : const <int>{},
      findMatchCount: withFind ? controller.searchMatches.length : 0,
      currentFindMatch: withFind ? controller.currentSearchMatch : -1,
      suggestVisible: withSuggest ? controller.suggestState != null : false,
    );
  }

  /// Human-readable diff for failure messages; empty when [other] is equal.
  List<String> diff(EditorSnapshot other) {
    final List<String> out = <String>[];
    void check(String field, Object? a, Object? b) {
      if ('$a' != '$b') out.add('$field: <$a> != <$b>');
    }

    check('text', text, other.text);
    check('selections', selections, other.selections);
    check('visibleLines', visibleLines, other.visibleLines);
    check('decorations', decorations, other.decorations);
    check('lineCount', lineCount, other.lineCount);
    check('canUndo', canUndo, other.canUndo);
    check('canRedo', canRedo, other.canRedo);
    check('version', version, other.version);
    check('foldingCollapsed', foldingCollapsed, other.foldingCollapsed);
    check('findMatchCount', findMatchCount, other.findMatchCount);
    check('currentFindMatch', currentFindMatch, other.currentFindMatch);
    check('suggestVisible', suggestVisible, other.suggestVisible);
    return out;
  }

  @override
  String toString() => 'EditorSnapshot(text: ${text.replaceAll('\n', r'\n')}, '
      'selections: $selections, visibleLines: $visibleLines, '
      'decorations: $decorations, lineCount: $lineCount, '
      'canUndo: $canUndo, canRedo: $canRedo, version: $version, '
      'folding: $foldingCollapsed, find: $findMatchCount/$currentFindMatch, '
      'suggest: $suggestVisible)';
}

/// A named scenario: drives a controller and yields its snapshot.
class EditorScenario {
  const EditorScenario(this.name, this.run, {this.withFind = false,
      this.withSuggest = false, this.withFolding = false});

  final String name;

  /// Drives the controller. May be async: history operations complete on a
  /// later microtask under the engine, so a scenario that undoes and redoes
  /// must await each move rather than assume it landed synchronously.
  final FutureOr<void> Function(MonacoEditorController controller) run;

  final bool withFind;
  final bool withSuggest;
  final bool withFolding;

  /// Builds a fresh controller, applies the scenario, and captures the state.
  Future<EditorSnapshot> execute({
    EngineAdoptionConfig adoption = EngineAdoptionConfig.compat,
  }) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: scenarioInitialText(name),
      adoption: adoption,
    );
    try {
      await run(controller);
      return EditorSnapshot.capture(
        controller,
        withFind: withFind,
        withSuggest: withSuggest,
        withFolding: withFolding,
      );
    } finally {
      controller.dispose();
    }
  }
}

/// Initial document per scenario, so the driver in [run] reads linearly.
String scenarioInitialText(String name) {
  switch (name) {
    case 'typing-sequential':
      return '';
    case 'typing-newline':
      return 'abc';
    case 'delete-backward':
      return 'hello';
    case 'delete-forward':
      return 'hello';
    case 'undo-redo':
      return 'start';
    case 'selection-set':
      return 'abcdef\nghijkl';
    case 'select-all':
      return 'aaa\nbbb\nccc';
    case 'multicursor-above':
      return 'line one\nline two\nline three';
    case 'multicursor-insert':
      return 'aaa\nbbb\nccc';
    case 'replace-range':
      return 'the quick brown fox';
    case 'replace-selection':
      return 'hello world';
    case 'find-highlight':
      return 'foo bar\nfoo baz\nqux foo';
    case 'find-next':
      return 'foo bar\nfoo baz\nqux foo';
    case 'fold-region':
      return 'head\nbody1\nbody2\ntail';
    case 'fold-two-regions':
      return 'a\nb\nc\nd\ne\nf';
    case 'decorations-set':
      return 'alpha\nbeta\ngamma\ndelta';
    case 'empty-to-multi':
      return '';
    case 'eol-crlf-normalize':
      return '';
    case 'cursor-moves':
      return 'short\nlonger line here\ntiny';
    case 'composition-ime':
      return '';
    case 'suggest-visible':
      return '';
    default:
      throw ArgumentError.value(name, 'name', 'unknown scenario');
  }
}

/// The twenty-plus scenarios that form the P0 baseline.
///
/// Shared so the P1..P5 acceptance tests can replay the *same* scenarios under
/// a `hybrid`/`engine` configuration and compare against `compat`.
final List<EditorScenario> scenarios = <EditorScenario>[
  // --- input ---------------------------------------------------------------
  EditorScenario('typing-sequential', (MonacoEditorController c) {
    c.insertText('h');
    c.insertText('i');
  }),
  EditorScenario('typing-newline', (MonacoEditorController c) {
    c.setCursor(const MonacoPosition(1, 4));
    c.insertText('\nnext');
  }),
  EditorScenario('delete-backward', (MonacoEditorController c) {
    c.setCursor(const MonacoPosition(1, 6));
    c.deleteBackward();
    c.deleteBackward();
  }),
  EditorScenario('delete-forward', (MonacoEditorController c) {
    c.setCursor(const MonacoPosition(1, 1));
    c.deleteForward();
  }),
  EditorScenario('composition-ime', (MonacoEditorController c) {
    c.beginComposition();
    c.insertText('に');
    c.insertText('ほ');
    c.endComposition();
  }),

  // --- undo ----------------------------------------------------------------
  EditorScenario('undo-redo', (MonacoEditorController c) async {
    c.setCursor(const MonacoPosition(1, 6));
    c.insertText(' x');
    c.insertText(' y');
    await c.undo();
    await c.redo();
  }),

  // --- selection / multi-cursor -------------------------------------------
  EditorScenario('selection-set', (MonacoEditorController c) {
    c.setSelection(
        const MonacoSelection(MonacoPosition(1, 2), MonacoPosition(1, 5)));
  }),
  EditorScenario('select-all', (MonacoEditorController c) {
    c.selectAll();
  }),
  EditorScenario('multicursor-above', (MonacoEditorController c) {
    c.setCursor(const MonacoPosition(2, 1));
    c.addCursorAbove();
  }),
  EditorScenario('multicursor-insert', (MonacoEditorController c) {
    c.setCursor(const MonacoPosition(1, 1));
    c.addCursorBelow();
    c.addCursorBelow();
    c.insertText('#');
  }),

  // --- edits ---------------------------------------------------------------
  EditorScenario('replace-range', (MonacoEditorController c) {
    c.replaceRange(4, 9, 'slow');
  }),
  EditorScenario('replace-selection', (MonacoEditorController c) {
    c.setSelection(
        const MonacoSelection(MonacoPosition(1, 7), MonacoPosition(1, 12)));
    c.replaceSelection('there');
  }),
  EditorScenario('empty-to-multi', (MonacoEditorController c) {
    c.insertText('a\nb\nc');
  }),
  EditorScenario('eol-crlf-normalize', (MonacoEditorController c) {
    c.insertText('one\r\ntwo');
  }),

  // --- find ---------------------------------------------------------------
  EditorScenario('find-highlight', (MonacoEditorController c) {
    c.setSearchHighlights(<SearchMatch>[
      SearchMatch(
          startOffset: 0, endOffset: 3, startLine: 1, startColumn: 1,
          endLine: 1, endColumn: 4),
      SearchMatch(
          startOffset: 8, endOffset: 11, startLine: 2, startColumn: 1,
          endLine: 2, endColumn: 4),
      SearchMatch(
          startOffset: 20, endOffset: 23, startLine: 3, startColumn: 5,
          endLine: 3, endColumn: 8),
    ], current: 1);
  }, withFind: true),
  EditorScenario('find-next', (MonacoEditorController c) {
    c.setSearchHighlights(<SearchMatch>[
      SearchMatch(
          startOffset: 0, endOffset: 3, startLine: 1, startColumn: 1,
          endLine: 1, endColumn: 4),
      SearchMatch(
          startOffset: 8, endOffset: 11, startLine: 2, startColumn: 1,
          endLine: 2, endColumn: 4),
    ], current: 0);
    c.setFindVisible(true);
  }, withFind: true),

  // --- folding -------------------------------------------------------------
  EditorScenario('fold-region', (MonacoEditorController c) {
    c.setFoldingRegions(<FoldingRegion>[
      const FoldingRegion(startLine: 2, endLine: 3),
    ]);
    c.collapse(2);
  }, withFolding: true),
  EditorScenario('fold-two-regions', (MonacoEditorController c) {
    c.setFoldingRegions(<FoldingRegion>[
      const FoldingRegion(startLine: 1, endLine: 2),
      const FoldingRegion(startLine: 4, endLine: 5),
    ]);
    c.collapse(1);
    c.collapse(4);
  }, withFolding: true),

  // --- decorations ---------------------------------------------------------
  EditorScenario('decorations-set', (MonacoEditorController c) {
    c.setDecorations(<MonacoDecoration>[
      const MonacoDecoration(
        startLine: 2,
        startColumn: 1,
        endLine: 2,
        endColumn: 5,
        inlineBackground: Color(0x330000FF),
      ),
      const MonacoDecoration(
        startLine: 3,
        startColumn: 1,
        endLine: 4,
        endColumn: 1,
        wholeLineBackground: Color(0x22FF0000),
      ),
    ]);
  }),

  // --- scroll / cursor -----------------------------------------------------
  EditorScenario('cursor-moves', (MonacoEditorController c) {
    c.setCursor(const MonacoPosition(1, 1));
    c.moveCursor(1, 0);
    c.moveCursor(0, 4);
  }),

  // --- suggestions (contribs) ---------------------------------------------
  EditorScenario('suggest-visible', (MonacoEditorController c) {
    c.showSuggestions(<SuggestItem>[
      const SuggestItem(label: 'alpha', insertText: 'alpha'),
      const SuggestItem(label: 'beta', insertText: 'beta'),
    ], line: 1, column: 1);
  }, withSuggest: true),
];
