# Local source checkouts

The user keeps local checkouts of VS Code and Monaco Editor on this machine:

- VS Code: `$HOME/Documents/Code/Html/vscode`
  - Git repo; editor core lives in `src/vs/editor/`
  - Last checked: HEAD `bfbf12b35b9` (2026-11-21), version `1.148.0`
- Monaco Editor: `$HOME/Documents/Code/Html/monaco-editor`
  - Git repo; mostly packaging/build scaffolding, real editor sources come from VS Code's `src/vs/editor/`
  - Last checked: HEAD `85549d05` (2026-11-13), version `0.57.0`

When the user asks about VS Code or Monaco Editor source code, look in these directories first.

# Component gestures

- Use `SemiGestureDetector` for new or updated component call sites instead of invoking Flutter's `GestureDetector` directly. It never registers a native `DoubleTapGestureRecognizer`: every primary tap fires `onTap` immediately after winning the arena, and every non-overlapping pair (within `doubleTapTimeout` / `doubleTapSlop`, honouring `doubleTapMinTime`) additionally fires `onDoubleTap` / `onDoubleTapDown` / `onDoubleTapCancel` on the even-numbered tap. Ordinary tap competition applies, so independently tappable children keep priority. The serial counting lives in `CustomSerialTapGestureRecognizer` (`lib/src/components/custom_serial_tap_gesture_recognizer.dart`).

# Diff editor maintenance policy

- Upstream has exactly one diff editor widget: `DiffEditorWidget` in VS Code (`src/vs/editor/browser/widget/diffEditor/diffEditorWidget.ts`), exposed as `createDiffEditor` / `IStandaloneDiffEditor` in the Monaco standalone API. Its editability is an **option** (`readOnly`, `originalEditable`), not a separate widget.
- `EditableDiffEditor` was a port-invented name with no upstream counterpart. The maintainer (zhouguiqing) removed it on 2026-12-17; do not reintroduce it.
- Maintain only `SemiDiffEditor` (`lib/src/monaco/diff/editor/semi_diff_editor.dart`) for diff editor work. Do not add another standalone diff widget.
- Exception: only when upstream genuinely has a *different* diff component and that component is being ported (currently `EmbeddedDiffEditorWidget` — a `DiffEditorWidget` subclass — and `MultiDiffEditorWidget` for multi-file diffs), add it under the upstream name and structure.
- If editable diff behavior is needed later, implement it as `readOnly` / `originalEditable` options on `SemiDiffEditor` (upstream's single-widget model), not as a new widget.

# Monaco audit workflow (wave-based)

"继续 Monaco 审计" means: find the last wave, finish any unrecorded bookkeeping, then run the next wave.

- Where the state lives (all git-ignored local files): `MONACO_GAP_CLOSURE_PLAN.md` §0.4 (one `第 N 轮实现` entry per wave plus the running `flutter test test/monaco` count), `tool/porting_audit/audit_monaco.py` (hand-maintained per-entry records; regenerates `PORTING_MONACO_MANIFEST.json` and `docs/porting_audit/monaco_summary.md`), and one full-suite log per wave in `docs/porting_audit/runs/<date>-monaco-tests-after-waveN.log`. The runs directory is the fastest way to see the last wave; the plan log may lag behind it.
- One wave: pick one concrete gap of a PARTIAL entry → read the upstream source → implement with an upstream-derived test → full `flutter test test/monaco` saved as the wave log → update the entry in `audit_monaco.py` → `python3 tool/porting_audit/audit_monaco.py` and `python3 tool/porting_audit/check_monaco_audit.py` → plan log entry and the baseline line in `MONACO_PORTING_AUDIT.md`.
- Report scripts import Flutter, so they run as test targets: `flutter test tool/monaco_parity/options_report.dart` and `flutter test tool/monaco_parity/parity_report.dart` (plain `dart run` cannot load them). Option notes and `coveredBy` live in `tool/monaco_parity/build_options_reference.py` and `lib/src/monaco/controller/options_registry.dart`; rerun the Python script after changing them.
- **Sandbox test runner** (wave167 lesson): under `danger-full-access` plain `flutter test` works directly; under restrictive file sandbox (`workspace-write`), the `flutter` wrapper fails writing `$FLUTTER_ROOT/bin/cache/engine.stamp` — run tests/analyze via `"$FR/bin/cache/dart-sdk/bin/dart" --packages="$FR/packages/flutter_tools/.dart_tool/package_config.json" "$FR/bin/cache/flutter_tools.snapshot" test ...` with `FR=/Users/zhouguiqing/fvm/versions/stable`, `FLUTTER_ALREADY_LOCKED=true`, **without** exporting `FLUTTER_ROOT`/`DART_SDK`, and `dart-sdk/bin` first on `PATH` (so LSP stdio tests' `_findDart()` picks real `dart` rather than `$FLUTTER_ROOT/bin/dart`). Also `tool/` is git-ignored: `git diff` from agent clones never includes `tool/monaco_parity/build_options_reference.py` edits — copy/merge that file explicitly before rerunning it.
- An external process snapshots the working tree into commits while you work (HEAD advances mid-session). Do not commit yourself, and keep the tree green at rest: an in-progress state can be captured.
- Do not `dart format` whole legacy files such as `lib/src/monaco/editor_view/semi_code_editor.dart` (hundreds of pre-existing drift lines); format only the hunks you changed.
- **Parallel dispatch (default, user request 2026-12-27)**: a wave runs several independent gaps at once via parallel subagents (3–4), one gap per agent. Before dispatching, the main session creates one isolated clone per agent (`/tmp/waveN-agent-<X>` from `git clone --shared .` at the wave's starting HEAD, plus a copy of git-ignored `tool/`, `docs/porting_audit/` without `runs/`, and the plan files), writes a per-agent brief (upstream file:line evidence, allowed source files, forbidden bookkeeping files, targeted tests + analyze convention, report format), and tells each agent to never touch the original working tree or commit. Agents that must edit a shared legacy file (`semi_code_editor.dart`) report exact hunk line ranges; the main session merges all agent diffs into the main tree, resolves overlaps, rebuilds options when notes change, runs targeted + full `flutter test test/monaco` → wave log, then does the single `audit_monaco.py` update, `audit_monaco.py` / `check_monaco_audit.py` runs, plan §0.4 entry and the baseline-doc sync. Each agent's deliverable is a `wave162_report.md`-style report (files changed, upstream evidence, tests + counts, analyze counts, remaining gaps, suggested audit text).
