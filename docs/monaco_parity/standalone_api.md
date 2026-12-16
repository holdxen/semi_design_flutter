# Monaco standalone editor exports

Source: `~/Documents/Code/Html/vscode` @ `bfbf12b35b9` (2026-11-21), `src/vs/editor/standalone/browser/standaloneEditor.ts`

| Export | Line |
|---|---|
| create | 49 |
| onDidCreateEditor | 59 |
| onDidCreateDiffEditor | 70 |
| getEditors | 80 |
| getDiffEditors | 88 |
| createDiffEditor | 98 |
| createMultiFileDiffEditor | 103 |
| ICommandDescriptor | 111 |
| addCommand | 125 |
| addEditorAction | 135 |
| IKeybindingRule | 187 |
| addKeybindingRule | 197 |
| addKeybindingRules | 204 |
| createModel | 225 |
| setModelLanguage | 240 |
| setModelMarkers | 249 |
| removeAllMarkers | 259 |
| getModelMarkers | 269 |
| onDidChangeMarkers | 278 |
| getModel | 286 |
| getModels | 294 |
| onDidCreateModel | 303 |
| onWillDisposeModel | 312 |
| onDidChangeModelLanguage | 321 |
| createWebWorker | 335 |
| colorizeElement | 342 |
| colorize | 353 |
| colorizeModelLine | 363 |
| tokenize | 386 |
| defineTheme | 407 |
| setTheme | 415 |
| remeasureFonts | 423 |
| registerCommand | 430 |
| ILinkOpener | 434 |
| registerLinkOpener | 444 |
| ICodeEditorOpener | 460 |
| registerEditorOpener | 479 |
| createMonacoEditorAPI | 502 |

## Flutter widget integration

`SemiCodeEditor(monaco: facade)` uses that facade's registered commands, keybindings,
and markers; omitting `monaco` uses `Monaco.instance`. An explicit `markers` service
takes precedence. Keybinding subscriptions update mounted editors on the next frame;
disposing a subscription removes its binding. When the editor's controller shares a
registered model's `Document`, `setModelLanguage` also updates its language ID.

This does not implement the full upstream lifecycle: disposing a command registration
does not yet unregister it from existing controllers, and widget-attached editors are
not enumerated by `Monaco.getEditors()` unless created through the facade.
