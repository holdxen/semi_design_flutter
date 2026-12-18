# VS Code HEAD codicon mapping fixtures

These files are byte-for-byte snapshots of the VS Code checkout used as the
source of truth for the Flutter codicon mapping. They are vendored so the
generator and tests do not depend on a local VS Code checkout being present.

| File | Upstream path | SHA-256 |
| --- | --- | --- |
| `codiconsLibrary.ts` | `src/vs/base/common/codiconsLibrary.ts` | `338dd5c8dac64e5a444a5874dbcb4505b1436980a82fd1acb3cb035f94b724ef` |
| `codicons.ts` | `src/vs/base/common/codicons.ts` | `4a2923326fcb9cfa815f751f45aa11ff0b8851a5da8c45e20d5960ac4ad7fdcc` |

* **Repository:** <https://github.com/microsoft/vscode>
* **Commit:** `bfbf12b35b9978b92b2d341e81ade49f2b18c68c` (short `bfbf12b35b9`, 2026-11-21, VS Code `1.148.0`)
* **License:** MIT (Microsoft Corporation); see `assets/fonts/LICENSE-MIT.txt`.

`codiconsLibrary.ts` contains 764 `register('<name>', 0x<cp>)` entries.
`codicons.ts` adds `codiconsDerived` with 32 entries, 18 of which reference a
library icon by name and 14 of which carry a numeric code point. The effective
`Codicon` object is `{ ...codiconsLibrary, ...codiconsDerived }`: derived entries
override library entries with the same identifier.

`test/monaco/codicon/tools/generate_codicon_data.dart` and
`test/monaco/codicon/head_codicons_reference.dart` parse these snapshots with
independent parsers.

The bundled font matches this mapping: VS Code HEAD depends on
`@vscode/codicons@^0.0.46-51`, whose 659 cmap code points cover all 658 HEAD
code points (`U+EA60..U+ECFB`), including the 47 glyphs (`U+ECCD..U+ECFB`)
that the previous Monaco 0.57.0 font (`@vscode/codicons@0.0.46-21/22`) lacked.
Nothing is tracked as unavailable for this font. See `assets/fonts/README.md`.
