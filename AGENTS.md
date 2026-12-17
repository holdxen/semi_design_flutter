# Local source checkouts

The user keeps local checkouts of VS Code and Monaco Editor on this machine:

- VS Code: `$HOME/Documents/Code/Html/vscode`
  - Git repo; editor core lives in `src/vs/editor/`
  - Last checked: HEAD `bfbf12b35b9` (2026-11-21), version `1.148.0`
- Monaco Editor: `$HOME/Documents/Code/Html/monaco-editor`
  - Git repo; mostly packaging/build scaffolding, real editor sources come from VS Code's `src/vs/editor/`
  - Last checked: HEAD `85549d05` (2026-11-13), version `0.57.0`

When the user asks about VS Code or Monaco Editor source code, look in these directories first.

# Diff editor maintenance policy

- Upstream has exactly one diff editor widget: `DiffEditorWidget` in VS Code (`src/vs/editor/browser/widget/diffEditor/diffEditorWidget.ts`), exposed as `createDiffEditor` / `IStandaloneDiffEditor` in the Monaco standalone API. Its editability is an **option** (`readOnly`, `originalEditable`), not a separate widget.
- `EditableDiffEditor` was a port-invented name with no upstream counterpart. The maintainer (zhouguiqing) removed it on 2026-12-17; do not reintroduce it.
- Maintain only `SemiDiffEditor` (`lib/src/monaco/diff/editor/semi_diff_editor.dart`) for diff editor work. Do not add another standalone diff widget.
- Exception: only when upstream genuinely has a *different* diff component and that component is being ported (currently `EmbeddedDiffEditorWidget` — a `DiffEditorWidget` subclass — and `MultiDiffEditorWidget` for multi-file diffs), add it under the upstream name and structure.
- If editable diff behavior is needed later, implement it as `readOnly` / `originalEditable` options on `SemiDiffEditor` (upstream's single-widget model), not as a new widget.
