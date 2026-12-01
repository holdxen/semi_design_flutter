# `monaco` — the editor

Everything the code editor needs, from raw text bytes to painted glyphs. The directory is
one folder so the editor can be read, replaced, or moved as a unit; nothing outside it
depends on its internals except the single public export in `lib/semi_design_flutter.dart`.

## Layers, bottom to top

```
textbuffer/          storage, undo, decorations, folding
  piece_tree_*         the red-black piece tree holding the text
  document             the assembled buffer: edits, undo stack, decorations
  text_model_search    find/replace
  folding_model        fold regions as tracked decorations

textmate/            syntax highlighting (vscode-textmate port)
  onig_lib             the regex-engine seam (no implementation)
  oniguruma_dart_*     that seam, backed by oniguruma_dart
  plist / parse_raw_*  grammar files
  theme                scope path -> colour
  rule / grammar       compiled rules and the tokenizer hub
  tokenize_string      the state machine
  registry             grammars + theme for one editor

editor_view/         the Flutter widgets
  text_model / view_model / view_layout   model -> view-line projection
  editor_row_source    view lines -> rendered rows (spans re-sliced)
  editor_line          one row as a RenderBox
  editor_viewport      virtualisation window
  monaco_editor_view   rows + overlay layers assembled
  semi_code_view       the public widget: text, gutter, theme, highlighter
  syntax_highlighter   tokenization + colour cache
  textmate_code_theme  grammar + theme -> highlighter, in one call
```

## Which file to read first

For how text is stored and edited: `textbuffer/document.dart`.
For how a document becomes rows on screen: `editor_view/view_model.dart`, then
`editor_view/editor_row_source.dart`, then `editor_view/editor_viewport.dart`.
For syntax highlighting: `editor_view/syntax_highlighter.dart` is the contract; the
machinery behind it is `textmate/`.

## Ported from

`textbuffer/` is a port of [microsoft/vscode-textbuffer](https://github.com/microsoft/vscode-textbuffer);
`textmate/` is a port of [microsoft/vscode-textmate](https://github.com/microsoft/vscode-textmate)
v9.4.0 at `faa1ee7b`. Each file carries a `// Port of <path> @<commit>` header, and every
deliberate divergence is documented at its definition.

`editor_view/` is original: it reproduces Monaco's *layer decomposition* (see
`lib/src/monaco/editor_view/editor_view.dart` and `editor_layer.dart`) rather than porting
its TypeScript, because the rendering primitives are different — Flutter has render
objects, not DOM nodes.

## Tests

`test/monaco/` mirrors this tree one-to-one.

The `textmate/` tests replay an 86-case corpus from the upstream repository and compare
token-for-token against output from the original TypeScript. That corpus lives outside this
repository (it is ~1.5MB of grammar files); when it is absent those tests skip rather than
fail, so the suite stays green on a bare checkout.
