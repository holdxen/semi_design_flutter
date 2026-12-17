# Upstream piece-tree / interval-tree reference

This directory freezes the behaviour of the **real Upstream runtime** so the Dart
port can be checked against something other than its own output.

Three frozen references live here:

* `upstream_piece_tree_reference.json` — piece tree, interval tree, and
  buffer-level slices of `textModel.test.ts` (captured by
  `capture_upstream_textbuffer.mts`).
* `upstream_text_model_reference.json` — the `TextModel` wrapper surface:
  validation, `setValue`, snapshots, search, indentation, and the other
  model-level cases (captured by `capture_upstream_text_model.mts`).
* `upstream_text_model_remaining_reference.json` — the remaining model surface:
  `getCustomLineHeightsDecorations*`, `getFontDecorationsInRange`,
  `LineInjectedText` / `getLineInjectedText`, decoration-options font /
  line-height normalisation, and the `trimAutoWhitespace` execution path of
  `pushEditOperations` (captured by
  `capture_upstream_text_model_remaining.mts`).

## Provenance

`upstream_piece_tree_reference.json` was captured by
`capture_upstream_textbuffer.mts` from the local VS Code checkout:

| Field | Value |
| --- | --- |
| Repo | `microsoft/vscode` |
| Commit | `bfbf12b35b9978b92b2d341e81ade49f2b18c68c` (1.148.0) |
| Upstream test source | `src/vs/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts` |
| Test source git hash | `cb60242c20b07e0eac9325731def6e967536c0f0` |
| Captured at | `2026-12-16T23:23:48.297Z` (UTC) |

The generator imports the Upstream TypeScript sources directly through `tsx`
(`src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.ts`,
`pieceTreeBase.ts`, `pieceTreeTextBufferBuilder.ts`, `core/position.ts`,
`core/range.ts`, `core/wordCharacterClassifier.ts` and `model.ts`). It does not
load the Dart port.

`upstream_text_model_reference.json` was captured by
`capture_upstream_text_model.mts` against the same checkout/commit
(`bfbf12b35b9`, VS Code `1.148.0`; see its `meta` block, which records the
commit and the test-file hashes for `textModel.test.ts`,
`textModelSearch.test.ts` and `modelDecorations.test.ts`). It loads the real
`src/vs/editor/common/model/textModel.ts` through the same `createTextModel`
helper the Upstream tests use (`src/vs/editor/test/common/testTextModel.ts`).
No expectation comes from the Dart implementation.

`upstream_text_model_remaining_reference.json` was captured by
`capture_upstream_text_model_remaining.mts` against the same checkout/commit
(`bfbf12b35b9`, VS Code `1.148.0`; its `meta` block records the commit and the
hashes of `textModel.test.ts`, `modelInjectedText.test.ts` and
`cursor.test.ts`). It loads the real `textModel.ts` through `createTextModel`
and records the runtime output for:

* custom line height decorations across add / edit / option change / removal /
  `setValue`, for owner 0 and owner 1;
* `getFontDecorationsInRange` and `ModelDecorationOptions` normalisation
  (`affectsFont` derived from the four font fields, `fontSize` retained,
  `lineHeight` ceiling 300, `lineHeight: 0` → null, overview-ruler decorations
  excluded from the font query);
* injected-text decorations, `getLineInjectedText` (owner filtering, `order`,
  `showIfCollapsed`, width-only injections, tie order), `fromDecorations`,
  `applyInjectedText`, `getFixedWidthInjectedTextRanges` and `withText`;
* `trimAutoWhitespace` at the model level: enter-twice trimming (with the trim
  edit inside the content event), all-whitespace lines, `trimAutoWhitespace:
  false`, the "edits near cursors" heuristic, conflict and newline exceptions,
  candidates recorded by `applyEdits`, option toggling, and undo/redo.

## Regenerating

From the repository root (requires the VS Code checkout at
`$HOME/Documents/Code/Html/vscode` and `tsx`, e.g. the one shipped with the local
Monaco checkout):

```bash
UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
  $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
  test/monaco/textbuffer/reference/capture_upstream_textbuffer.mts
```

For the model reference:

```bash
TSX_TSCONFIG_PATH=$HOME/Documents/Code/Html/vscode/src/tsconfig.json \
UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
  $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
  test/monaco/textbuffer/reference/capture_upstream_text_model.mts
```

For the remaining surface:

```bash
TSX_TSCONFIG_PATH=$HOME/Documents/Code/Html/vscode/src/tsconfig.json \
UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
  $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
  test/monaco/textbuffer/reference/capture_upstream_text_model_remaining.mts
```

`TSX_TSCONFIG_PATH` is required because `textModel.ts` uses parameter
decorators. The capture script installs a tiny resolver shim for `sinon` (a
dependency of the VS Code test helpers); the shim is only touched if a
sinon-only path executes, which the capture never does, so a source-only VS
Code checkout without `node_modules` is enough.

The buffer script parses the deterministic `test('...')` scenarios out of
`pieceTreeTextBuffer.test.ts`, replays the same `insert`/`delete` sequence on
the Upstream `PieceTreeBase`, and records the runtime results (raw content, EOL,
line starts, line contents, offset/position round-trips, range values/lengths,
character counts, flags). It also captures the custom Upstream cases: `buffer
api` (`equal`, `getLineCharCode`, `getNearestChunk`, `getFirstLineText`),
`snapshot`, `chunk based search`, and the `textModel.test.ts` buffer-level
slices (`getValueLengthInRange` across EOL preferences,
`getLineFirst/LastNonWhitespaceColumn`, `TextModelData.fromString`).

Upstream randomized tests cannot be frozen deterministically; the Dart test
file ports them with a fixed seed and checks them against the Upstream test's
own string/line-splitter oracle.

## What the Dart tests use

* `test/monaco/textbuffer/upstream_piece_tree_reference_test.dart` replays the
  frozen scenarios against `PieceTreeTextBuffer`/`PieceTreeBase`, additionally
  asserting the Upstream red-black tree invariants after every step.
* `test/monaco/textbuffer/upstream_interval_tree_test.dart` ports
  `intervalTree.test.ts` directly: generated cases use the Upstream oracle,
  the Cormen search expectations and the 208-row `nodeAcceptEdit` matrix are
  copied from the Upstream test source.
* `test/monaco/textbuffer/upstream_text_model_test.dart` checks the
  `TextModel` wrapper against `upstream_text_model_reference.json`:
  `TextModelData.fromString`, `getValueInRange`/`getValueLengthInRange`/
  `getCharacterCountInRange` (incl. out-of-range and surrogate-splitting
  ranges), first/last non-whitespace columns, `validatePosition`/
  `validateRange`/`isValidRange`/`modifyPosition`, `normalizeIndentation`,
  `mightContainRTL`, `setValue` (EOL/BOM re-detection, flush event, decoration
  and history reset, snapshot input), `createSnapshot` (empty/BOM/regular/
  large/multi-piece), `findMatches` (full model, scopes, regex/multiline/
  captures), and `findNextMatch`/`findPreviousMatch`.
* `test/monaco/textbuffer/upstream_text_model_eol_options_test.dart` covers the
  second slice of the same reference: `setEOL` / `getEndOfLineSequence` and
  the `isEolChange` content event, EOL restoration through `pushEOL` /
  undo / redo (including Upstream's deferred-event merge of the content edit
  and the EOL step), `getAlternativeVersionId`, `getOptions` /
  `updateOptions` / `detectIndentation` / `getFormattingOptions` /
  `onDidChangeOptions`, and the Upstream `guessIndentation` matrix
  (`textModel.test.ts` `guess indentation 1`, `#168836`, `#44991`, `#55818`,
  `#70832`, `#62143`, `#84217`, `#65668`, `#249040`).
* `test/monaco/textbuffer/upstream_text_model_decorations_test.dart` covers the
  model-level decoration API against the same reference:
  `deltaDecorations` (positional reuse/shrink/delete and the `deltaDecorations
  1/2/3` matrices), `changeDecorations` accessor (batched event, invalid
  accessor after the callback, out-of-range clamping, owner ids),
  `getAllDecorations` / `getLineDecorations` / `getLinesDecorations` /
  `getDecorationsInRange` / `getDecorationOptions` / `getDecorationRange` /
  `getOverviewRulerDecorations` / `getAllMarginDecorations` /
  `getInjectedTextDecorations`, the `onDidChangeDecorations` affected flags
  (including the sticky `affectsLineNumber` quirk and the absence of an event
  on `setEOL` / `setValue` / `removeAllDecorationsWithOwnerId`), the 14-case
  editing matrix, `collapseOnReplaceEdit` (#41492), hover updates (#4317) and
  injected-text routing.
* `test/monaco/textbuffer/upstream_text_model_remaining_test.dart` checks the
  remaining surface against `upstream_text_model_remaining_reference.json`:
  custom line heights (all / in range / owner filtering / edits / option
  changes / removal / `setValue`), font decorations and options normalisation,
  `LineInjectedText` / `getLineInjectedText`, and the `trimAutoWhitespace`
  execution path. It also tests the `DecorationProvider` seam (bracket-pair and
  font-token providers merged into model queries) from Upstream source
  semantics, since those providers are bound to model parts that are not
  ported yet.

## Coverage mapping

* `pieceTreeTextBuffer.test.ts`: 87/87 tests covered (77 deterministic
  scenarios frozen from the Upstream runtime, 3 randomized cases re-run with a
  fixed seed against the Upstream oracle, 4 snapshot cases at buffer level,
  3 chunk-based-search cases).
* `intervalTree.test.ts`: 25/25 tests covered (`gen01`–`gen18`,
  `force delta overflow`, 5 Cormen searches, `nodeAcceptEdit`).
* `textModel.test.ts`: model-level cases covered in
  `upstream_text_model_test.dart` (see its header for the mapping); selected
  `textModelSearch.test.ts` full-range and scoped cases are replayed through
  `TextModel`; `guess indentation 1` and the related indentation issues are
  covered in `upstream_text_model_eol_options_test.dart`.
* `modelDecorations.test.ts`: model-decoration behavior is covered in
  `upstream_text_model_decorations_test.dart` (creation/queries, the editing
  matrix, `deltaDecorations`, hover/copy content, `getDecorationsInRange`
  issue #16922, `removeAllDecorationsWithOwnerId`). The EOL decoration
  scenario is in `upstream_text_model_eol_options_test.dart`.
* Still outside the current `TextModel` wrapper and recorded as MON-CORE-03
  gaps: tokenization (`textModelTokens.ts` / `ITokenizationTextModelPart` /
  `onDidChangeTokens`), language switching, the `ModelService` /
  `TextModelResolverService` registry, the bracket-pairs model part that would
  feed `ColorizedBracketPairsDecorationProvider`, the tokenization font-token
  pipeline that would feed `TokenizationFontDecorationProvider` (the providers
  themselves and their query seam are ported), `onDidChangeLineHeight` /
  `onDidChangeFont` events, and the Upstream `findMatches` non-regex
  mid-line-scope fast-path quirk noted below.

## Notes

* **`Range.compareRangesUsingEnds` tie-break (fixed).** The port originally
  compared only the end positions. Upstream falls back to the start position
  when the ends are equal, and the buffer's operation sort relies on that: an
  auto-whitespace trim range `[2,1 -> 2,5]` must sort before an insertion at
  the same end `[2,5 -> 2,5]` so the two ranges touch instead of being reported
  as overlapping. The comparator now matches Upstream; the
  `trimAutoWhitespace` captured scenarios exercise it.

* `PieceTreeTextBuffer.createSnapshot` yields one raw piece per `read()` and is
  not re-readable (same as Upstream `PieceTreeSnapshot`). Upstream
  `TextModelSnapshot` adds chunk coalescing and suppresses the empty first
  chunk; the Dart `TextModel.createSnapshot` mirrors that (64K coalescing,
  empty model reads `null`) and is tested against the real Upstream model
  snapshot in `upstream_text_model_test.dart`. The buffer-level snapshot group
  in `upstream_piece_tree_reference_test.dart` still exercises the raw
  `PieceTreeBuffer` snapshot.
* The Upstream `TextModel.applyEdits` snapshot scenarios issue one
  `model.applyEdits` call per edit; the capture and Dart test do the same, so
  touching ranges in a single multi-operation batch are exercised by the
  separate piece-tree scenarios (`inserts and deletes` / CRLF), not silently
  combined.
* **Dart type limits (NaN / fractional inputs).** Upstream `Position`/`Range`
  accept JS numbers, so `textModel.test.ts` covers `NaN`, `Number.MIN_VALUE`,
  `123.23` and similar. Dart's `Position`/`Range` store `int`; those inputs
  cannot be constructed. The model capture records the Upstream results under
  `validatePositionCases.unrepresentable` and
  `validateRangeCases.unrepresentable` (and the test asserts they stay
  documented) instead of silently dropping them. Integer clamping, negative
  values, out-of-range lines and surrogate-pair handling are all covered.
* **`TextModel` version ids** start at 1 Upstream (first edit → 2). `Document`'s
  internal counter starts at 0, so the `TextModel` wrapper presents
  `document.getVersionId() + 1` and shifts event versions the same way.
* **`findMatches` fast path.** Upstream's non-regex single-line `findMatches`
  calls the piece-tree buffer's `findMatchesLineByLine`; the Dart port routes
  all searches through `TextModelSearch` (the same engine as the find
  controller). They agree for full-model and line-aligned scoped searches.
  They can differ when a non-regex scope ends in the middle of a line: the
  Upstream fast path checks only the match start against the scope end, so a
  match that starts before the end but finishes after it is still returned
  (e.g. on `'abc abc'`, scope `1:1–1:7`, `'abc'` yields matches at `1:1` and
  `1:5` upstream). The Dart port returns only matches fully inside the scope.
  This is an Upstream fast-path quirk, not a covered case in the capture.
* **Search anchors.** Dart's `RegExp` has no mutable `lastIndex`, so `Searcher`
  scans with `allMatches(text, cursor)` on the whole text rather than
  `firstMatch` on a substring; otherwise `^` would match at every scanned
  position. The capture includes `/^/`, `/^$/`, `^if\nelse` and multiline
  cases to pin this behaviour.
