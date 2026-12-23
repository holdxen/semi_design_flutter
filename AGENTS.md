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
- An external process snapshots the working tree into commits while you work (HEAD advances mid-session). Do not commit yourself, and keep the tree green at rest: an in-progress state can be captured.
- Do not `dart format` whole legacy files such as `lib/src/monaco/editor_view/semi_code_editor.dart` (hundreds of pre-existing drift lines); format only the hunks you changed.
