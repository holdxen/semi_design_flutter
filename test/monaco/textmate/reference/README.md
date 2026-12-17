# Upstream vscode-textmate reference

This directory freezes the token stream of the **real Upstream TextMate runtime**
so the Dart port is checked against something other than its own output.

Two files matter:

* `tokenize_golden.json` (one level up, next to the test) — the oracle token
  stream for the upstream repository's whole tokenization corpus: 86 cases,
  148 lines, 657 tokens across `test-cases/first-mate/tests.json` (64 cases) and
  `test-cases/suite1/tests.json` (22 cases).
* `oracle_meta.json` — the recorded provenance (package version, upstream
  commit, suite list, fixture hash). Regenerating rewrites it.

`test-cases/` holds the upstream fixtures themselves (grammar files, `tests.json`
and `whileTests.json`), vendored byte-for-byte so the replay runs offline.

## Provenance

| Field | Value |
| --- | --- |
| Upstream repo | `microsoft/vscode-textmate` (`https://github.com/microsoft/vscode-textmate`) |
| Upstream commit | `faa1ee7be53fde034b8154f3f4269da2af3bc06a` |
| Upstream version | `9.4.0` — the exact version the Dart port declares at the top of `lib/src/monaco/textmate/textmate.dart` |
| Oracle package | published `vscode-textmate@9.4.0`, WebAssembly entry `vscode-textmate/wasm` (`release/wasm/vscode-textmate.wasm`, Oniguruma embedded) |
| Corpus | `test-cases/first-mate/tests.json` + `test-cases/suite1/tests.json` |
| Capture script | `capture_upstream_textmate.mjs` |

The fixtures were fetched from the upstream repository at that commit
(`https://codeload.github.com/microsoft/vscode-textmate/tar.gz/faa1ee7be53fde034b8154f3f4269da2af3bc06a`)
and copied unmodified under `test-cases/`. `oracle_meta.json` records a SHA-256
aggregate of every vendored fixture file, so a corrupted or drifted checkout is
detectable. The upstream MIT license is kept as `LICENSE-vscode-textmate.md`.

No expectation in `tokenize_golden.json` comes from the Dart implementation:
every `tokens` entry was produced by the published runtime. The `expected`
entries inside the golden are copied verbatim from the upstream `tests.json`;
they are a **second, independent** reference, asserted by the upstream suite
against the same runtime.

## Regenerating

Requires Node >= 18 (the capture was produced with Node 26.11.1).

```bash
# one-time: install the oracle exactly at the ported version
npm install --prefix /tmp/textmate-oracle vscode-textmate@9.4.0

# regenerate tokenize_golden.json from the vendored fixtures
node test/monaco/textmate/reference/capture_upstream_textmate.mjs

# check that the committed golden still equals a fresh oracle run
node test/monaco/textmate/reference/capture_upstream_textmate.mjs --verify
```

Environment / flags:

* `VSCODE_TEXTMATE_ORACLE=/tmp/textmate-oracle` — where `vscode-textmate` is
  installed (default `/tmp/textmate-oracle`).
* `TEXTMATE_UPSTREAM_ROOT=/tmp/ref-vscode-textmate` — replay the capture against
  an upstream checkout's `test-cases/` instead of the vendored copy (the Dart
  test accepts the same variable).
* `--fixtures <dir>`, `--out <file>`, `--verify`.

The last line written by `--verify` on success is:

```
OK: 86 cases from test-cases/first-mate/tests.json, test-cases/suite1/tests.json match vscode-textmate@9.4.0
```

## What the Dart tests use

`test/monaco/textmate/tokenize_replay_test.dart`:

* replays every golden case through the Dart port (`SyncRegistry`,
  `parseRawGrammar`, `Grammar.tokenizeLine`) and compares text + scopes token by
  token, including the exact token boundaries;
* re-derives the upstream `tests.json` expectations from the oracle token
  indices and asserts the two references agree on all 148 lines / 657 tokens
  (empty expected tokens are filtered exactly as `tokenization.test.ts` does).

## Coverage map

* `test-cases/first-mate/tests.json`: 64/64 cases.
* `test-cases/suite1/tests.json`: 22/22 cases.
* `test-cases/suite1/whileTests.json`: **not** part of the port's corpus
  (9 additional upstream `while`-rule cases). The upstream harness runs it as a
  third suite; the Dart replay does not, and this is recorded as a residual
  coverage gap rather than silently claimed.
* `test-cases/themes/` (11MB theme fixtures, upstream's `themes.test.ts`) are
  not used here; theme behaviour is covered by `theme_test.dart` and
  `theme_golden.json`.
