# Upstream piece-tree / interval-tree reference

This directory freezes the behaviour of the **real Upstream runtime** so the Dart
port can be checked against something other than its own output.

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

## Regenerating

From the repository root (requires the VS Code checkout at
`$HOME/Documents/Code/Html/vscode` and `tsx`, e.g. the one shipped with the local
Monaco checkout):

```bash
UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
  $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
  test/monaco/textbuffer/reference/capture_upstream_textbuffer.mts
```

The script parses the deterministic `test('...')` scenarios out of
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
  `TextModel` wrapper's `getValueLengthInRange`/`getValueInRange` against the
  same frozen expectations.

## Coverage mapping

* `pieceTreeTextBuffer.test.ts`: 87/87 tests covered (77 deterministic
  scenarios frozen from the Upstream runtime, 3 randomized cases re-run with a
  fixed seed against the Upstream oracle, 4 snapshot cases at buffer level,
  3 chunk-based-search cases).
* `intervalTree.test.ts`: 25/25 tests covered (`gen01`–`gen18`,
  `force delta overflow`, 5 Cormen searches, `nodeAcceptEdit`).
* `textModel.test.ts`: selected buffer/model-level cases covered (see
  `upstream_text_model_test.dart` header for the remaining MON-CORE-03 gaps:
  `validatePosition`/`validateRange`/`modifyPosition`, `setValue`,
  `mightContainRTL`, `createSnapshot`, tokenization/model services, ...).

## Notes

* `PieceTreeTextBuffer.createSnapshot` yields one raw piece per `read()` and is
  not re-readable (same as Upstream `PieceTreeSnapshot`). Upstream
  `TextModelSnapshot` adds chunk coalescing and suppresses the empty first
  chunk; the Dart `TextModel` wrapper has no `createSnapshot` yet, so the
  snapshot group exercises the raw buffer snapshot and records the difference.
* The Upstream `TextModel.applyEdits` snapshot scenarios issue one
  `model.applyEdits` call per edit; the capture and Dart test do the same, so
  touching ranges in a single multi-operation batch are exercised by the
  separate piece-tree scenarios (`inserts and deletes` / CRLF), not silently
  combined.
