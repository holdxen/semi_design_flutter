# VS Code base utility portability (`MON-CORE-18`)

This directory pins what the Dart port of `src/vs/base` actually reproduces and
what it does **not**. It is not a claim that the whole base layer is equivalent:
VS Code's `src/vs/base` holds 576 files (see
[`docs/porting_audit/monaco_summary.md`](../../../../docs/porting_audit/monaco_summary.md)),
and this port only mirrors the small dependency subset its own code reads.

## Method

1. Inventory what the editor half of Upstream actually imports:
   `grep -rhoE "from '[^']*base/<layer>/[^']+'" src/vs/editor --include=*.ts`
   yields **70 distinct `base/common` import specifiers** (68 module paths once
   the legacy `uri`/`observable` spellings without `.js` are normalised) and
   **51 distinct `base/browser` modules** at VS Code commit `bfbf12b35b9` (1.148.0). `base/parts` and
   `base/node` are not imported by `src/vs/editor`.
2. For each module that the Dart port mirrors, capture the **real runtime**
   behaviour of the Upstream TypeScript source with `tsx`, not the port's
   behaviour (`reference/capture_upstream_base.mts`).
3. Compare the Dart implementation against those captured values
   (`strings_portability_test.dart`, `arrays_portability_test.dart`) and record
   every divergence explicitly; module-level gaps go in the tables below.

`upstream_module_scan_test.dart` re-runs step 1 against the local checkout and
skips (rather than fails) when the checkout is absent or at a different commit.

## Reference provenance

| Field | Value |
| --- | --- |
| Repo | `microsoft/vscode` |
| Commit | `bfbf12b35b9978b92b2d341e81ade49f2b18c68c` (1.148.0) |
| Sources captured | `strings.ts`, `arrays.ts`, `arraysFind.ts`, `map.ts`, `assert.ts`, `charCode.ts`, `cancellation.ts` under `src/vs/base/common/` |
| Capture script | `reference/capture_upstream_base.mts` (imports the TS sources through `tsx`) |
| Reference file | `reference/upstream_base_reference.json` (includes per-file SHA-256) |
| Captured at | `2026-12-17T07:53:40.297Z` (UTC), Node `v26.11.1` |

Regenerating (from the repo root):

```bash
UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
  $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
  test/monaco/base/reference/capture_upstream_base.mts
```

## Verified 1:1 (tested here)

| Upstream module | Dart port | Coverage |
| --- | --- | --- |
| `charCode.ts` | `textbuffer/char_code.dart` + `diff/diff_support.dart` | 12 constants compared exactly; `UTF8_BOM` missing from `diff_support`'s subset (gap below) |
| `strings.ts` (subset) | `textbuffer/strings.dart`, `textbuffer/model_types.dart`, `language/unicode_highlighter.dart` | 16 tests over surrogate helpers, code-point stepping, whitespace/RTL/BOM helpers, `isBasicASCII`, `escapeRegExpCharacters` |
| `arrays.ts` | `diff/diff_support.dart` | `forEachAdjacent`, `forEachWithNeighbors`, `groupAdjacentBy`, `pushMany`, `equals`, `compareBy`, `reverseOrder`, `numberComparator` matched against runtime output |
| `arraysFind.ts` | `diff/diff_support.dart` (`MonotonousArray` helpers) | `findLastIdxMonotonous`, `findFirstIdxMonotonousOrArrLen`, `findLastMonotonous`, `findFirstMonotonous`, incl. `startIdx`/`endIdxEx` variants |
| `map.ts` (`SetMap` only) | `diff/diff_support.dart` | `add` / `delete` / `forEach` / `get` state after a mutation sequence |
| `assert.ts` (partial) | `diff/diff_support.dart` | `checkAdjacentItems` matches; `assertFn` diverges (below) |
| `cancellation.ts` (subset) | `language/language_features.dart` | source/token state transitions, `throwIfCancelled` |
| `buffer.ts` (subset) | `textbuffer/text_change.dart`, `textbuffer/edit_stack.dart` | **not directly tested** — the endian helpers are library-private and only exercised through edit-stack serialization tests (gap below) |
| `diff/diff.ts` | `diff/lcs_diff.dart` | ported, covered by existing diff tests, not by these files |

## Substituted by Dart/Flutter, no equivalence proof (residual risk)

| Upstream module(s) | Dart replacement | Why it is not "equivalent" |
| --- | --- | --- |
| `event.ts` | `standalone/monaco.dart` `MonacoEvent`, plain callbacks | Upstream `Emitter` has a delivery queue, listener-error isolation, `once`, `pause`/`resume`, leak tracking; the Dart event only stores/removes listeners and emits synchronously |
| `lifecycle.ts` | inline dispose closures, `MonacoSubscription` | `DisposableStore`, `MutableDisposable`, `DisposableTracker` leak diagnostics are not ported |
| `uri.ts` | `dart:core Uri` (e.g. `editor_view/drop_into_editor.dart`) | VS Code URI normalisation, `fsPath`, query/fragment and percent-encoding rules are not reproduced; only simple `file://` drop paths are used |
| `platform.ts` | `commands/keybinding.dart` `MonacoOperatingSystem`, `input/flutter_keymap.dart` | Only mac/windows/linux families derived from `TargetPlatform`; no iOS/Android distinctions, no browser/node platform probes |
| `async.ts` | Dart `Future`/`Timer` inside services | `Delayer`, `Throttler`, `Sequencer`, `RunOnceScheduler` counting/cancel semantics are not ported |
| `observable.ts` | Flutter `ChangeNotifier` / `ValueListenable` (`editor_view/*`) | No `derived`/`autorun`/transaction semantics |
| `keyCodes.ts`, `keybindings.ts` | `input/flutter_keymap.dart`, `commands/keybinding.dart` | Flutter `LogicalKeyboardKey` table, not VS Code's `KeyCode`/`Keybinding` model |
| `errors.ts`, `errorMessage.ts` | Dart exceptions / `StateError` | `onUnexpectedError` reporting contract not reproduced (see `assertFn` below) |
| `filters.ts`, `fuzzyScorer.ts` | `language/fuzzy_scorer.dart`, `language/fuzzy_scorer2.dart`, `language/fuzzy_match.dart` | `filters.ts` `fuzzyScore`/`fuzzyScoreGraceful*`/`anyScore`/`createMatches` ported wave171 in `fuzzy_scorer.dart`; `fuzzyScorer.ts` `prepareQuery`/`pieceToQuery`/`scoreFuzzy2` (+`normalizeMatches`) ported wave172 in `fuzzy_scorer2.dart`; `quickOutlineMatchScore` delegates to `scoreFuzzy2`; `scoreFuzzy`/`scoreItemFuzzy`/`compareItemsByFuzzyScore`/`FuzzyScorerCache` not yet ported |
| `types.ts`, `numbers.ts`, `uint.ts`, `iterator.ts`, `lazy.ts`, `functional.ts`, `collections.ts`, `linkedList.ts`, `equals.ts`, `severity.ts`, `range.ts`, `objects.ts`, `date.ts` | Dart core types/collections/idioms | No dedicated port; only ad-hoc helpers where a feature needed them |
| `ime.ts`, `canIUse`/browser capabilities | Flutter text input + gesture system | Platform-managed, not ported as base code |

## Not ported (used by editor paths outside this port)

`actions`, `cache`, `codicons`, `dataTransfer`, `decorators`, `defaultAccount`,
`glob`, `hash`, `hierarchicalKind`, `history`, `hotReloadHelpers`, `htmlContent`,
`iconLabels`, `idGenerator`, `jsonSchema`, `labels`, `marshalling`, `mime`,
`network`, `path`, `resources`, `scrollable`, `search`, `stopwatch`, `stream`,
`ternarySearchTree`, `themables`, `uuid`, `validation`, `worker/*`.

These appear in the 70-module import inventory but have no dedicated Dart port.
Their absence is acceptable only where the corresponding editor feature is also
not ported; it is recorded here rather than claimed as "platform-difference
auto-not-applicable".

`base/browser/*` (51 modules: `dom`, `contextmenu`, `dnd`, `domStylesheets`,
`event`, `fastDomNode`, `iframe`, `mouseEvent`, `touch`, …) is DOM/browser
infrastructure. The Flutter port deliberately replaces that layer with widgets,
render objects and gesture recognisers; none of it is ported or behaviourally
compared here.

## Known divergences found by these tests

All values below are captured Upstream output vs observed Dart output. The first
four were **fixed in wave 17** (see the lib changes) and their tests now assert
strict parity; the remaining ones are still pinned as documented gaps.

1. ~~**`escapeRegExpCharacters` was broken for metacharacters.**~~
   **Fixed**: `textbuffer/strings.dart` now uses `replaceAllMapped` (Dart's
   `replaceAll` does not substitute `$&`), so `a+b*c?` → `a\+b\*c\?` exactly
   like upstream. All 22 captured inputs match.
2. ~~**`containsRTL` used block ranges.**~~ **Fixed**: `textbuffer/model_types.dart`
   now carries the code-point table generated from upstream `makeContainsRtl()`,
   so `\u0591`/`\uFEFF` are false and `\u200F`/`\uFB1D` are true like
   upstream; all 30 captured inputs match.
3. ~~**`getLeadingWhitespace(start)` past the end threw.**~~ **Fixed**: the Dart
   helper clamps `start`/`end` like JS `substring`; every captured variant
   (including `start > length`) now matches.
4. ~~**Grapheme stepping at boundaries returned 0.**~~ **Fixed**:
   `nextCharLength(str, str.length)` / `prevCharLength(str, 0)` return 1 like
   upstream; every captured boundary offset matches.
5. **Grapheme stepping inside a cluster (still diverges).** Starting inside a
   multi-code-unit cluster (emoji surrogate pairs, ZWJ components) Upstream
   continues the cluster (`👍🏽`@1 → 3, `👨‍👩‍👧‍👦`@2/5/8 → 9/6/3); Dart
   re-segments the suffix and returns 1 (UAX #29 GB11 needs the preceding
   context that upstream's context-free break tree does not require).
6. **`getNextCodePoint` out of range.** Upstream returns `NaN`; Dart's `int`
   API returns 0 (documented, cannot represent `NaN`).
7. **`numberComparator` exact value.** Upstream subtracts (`1 - 3 = -2`);
   Dart's `compareTo` normalises to `-1`. Ordering is identical, the numeric
   value is not.
8. **`assertFn`.** Upstream reports through `onUnexpectedError` and returns;
   Dart throws `BugIndicatingError`. Source-level difference, not runtime-
   captured (calling it would emit an unhandled error).
9. **`CancellationToken` surface.** No `CancellationToken.None`,
   `CancellationToken.Cancelled`, `onCancellationRequested` event, linked
   tokens, or disposal-handler propagation in the Dart token.
10. **Not ported at all:** `strings.charCount`, `strings.getCharContainingOffset`,
    `charCode.UTF8_BOM` inside `diff_support`, and the `buffer.ts` endian
    helpers as a public API.

## Running the tests

```bash
flutter test test/monaco/base
```

Current inventory: **35 tests** — `strings_portability_test.dart` (19),
`arrays_portability_test.dart` (14), `upstream_module_scan_test.dart` (2).

The reference JSON is committed, so the tests run offline; only
`upstream_module_scan_test.dart` needs the VS Code checkout and skips without it.
