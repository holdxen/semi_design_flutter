# Local source checkouts

The user keeps local checkouts of VS Code and Monaco Editor on this machine:

- VS Code: `$HOME/Documents/Code/Html/vscode`
  - Git repo; editor core lives in `src/vs/editor/`
  - Last checked: HEAD `bfbf12b35b9` (2026-11-21), version `1.148.0`
- Monaco Editor: `$HOME/Documents/Code/Html/monaco-editor`
  - Git repo; mostly packaging/build scaffolding, real editor sources come from VS Code's `src/vs/editor/`
  - Last checked: HEAD `85549d05` (2026-11-13), version `0.57.0`

When the user asks about VS Code or Monaco Editor source code, look in these directories first.
