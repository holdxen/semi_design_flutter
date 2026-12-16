# Codicon icon font

This directory holds the icon font used by the Monaco port's codicon system
(`lib/src/monaco/codicon/`).

## Files

| File | What it is |
| --- | --- |
| `codicon.ttf` | Icon font, 140,956 bytes, 612 cmap code points, 604 glyphs (including `.notdef`), SHA-256 `cc2472e239e17062e7760af87f8f5997720cc0d94aa014a615c418baaf6333a8`. |
| `LICENSE-CC-BY-4.0.txt` | License of the icon glyphs / font (`CC-BY-4.0`), copied from `@vscode/codicons@0.0.46-22` `LICENSE` (CRLF normalized to LF), SHA-256 `021d878cca575352b2610aee14308dc9b6bf4f453b9a2286b6ffd42f4c8f8670`. |
| `LICENSE-MIT.txt` | License of the upstream code / CSS / mapping (`MIT`), copied from `@vscode/codicons@0.0.46-22` `LICENSE-CODE` (CRLF normalized to LF), SHA-256 `c2cfccb812fe482101a8f04597dfc5a9991a6b2748266c47ac91b6a5aae15383`. |

## Provenance

* **Font source in this repo:** copied byte-for-byte from the Monaco 0.57.0
  checkout at
  `node_modules/monaco-editor-core/esm/vs/base/browser/ui/codicons/codicon/codicon.ttf`
  (`monaco-editor` `0.57.0`, `monaco-editor-core`
  `0.56.0-dev-20260625`).
* **Identified upstream package:** `@vscode/codicons` `0.0.46-21` and
  `0.0.46-22` both ship a byte-identical `dist/codicon.ttf` with SHA-256
  `cc2472e239e17062e7760af87f8f5997720cc0d94aa014a615c418baaf6333a8`
  (package metadata `"fontVersion": "1.15"`). Both packages have identical
  `dist/` contents.
  Tarballs:
  <https://registry.npmjs.org/@vscode/codicons/-/codicons-0.0.46-21.tgz> and
  <https://registry.npmjs.org/@vscode/codicons/-/codicons-0.0.46-22.tgz>.
* **Font metadata:** `name` table `Version 1.15`; `maxp.numGlyphs = 604`;
  603 distinct glyph ids are reachable from the `cmap`; the cmap maps 612 code
  points in `U+EA60..U+ECCC` (9 code points in that range have no glyph:
  `U+EA89`, `U+EA8D..U+EA8E`, `U+EAC8`, `U+EACA..U+EACB`, `U+EB0A`, `U+EB4F`,
  `U+EC5F`). Multiple code points can share a glyph id (for example `U+EA68`
  and `U+EC6F` both map to glyph 119).
* **Author / attribution:** Microsoft Corporation — Visual Studio Code
  Codicons (<https://github.com/microsoft/vscode-codicons>).
* **License:** the package declares `CC-BY-4.0` (`LICENSE`) for icon glyphs and
  font, and ships code under `MIT` (`LICENSE-CODE`); both license texts are
  copied here (only CRLF line endings were normalized to LF). When
  redistributing the font, keep these files and this attribution.

## Mapping source: VS Code HEAD

The Dart mapping is generated from the VS Code HEAD codicon source, not from
the font release:

* **Repository:** <https://github.com/microsoft/vscode>
* **Commit:** `bfbf12b35b9978b92b2d341e81ade49f2b18c68c` (short `bfbf12b35b9`,
  2026-11-21, VS Code `1.148.0`).
* **Files:** `src/vs/base/common/codiconsLibrary.ts` and
  `src/vs/base/common/codicons.ts` (`codiconsDerived`). The helpers are in
  `codiconsUtil.ts`; the effective object is
  `Codicon = { ...codiconsLibrary, ...codiconsDerived }`, so derived entries
  override library entries with the same identifier.
* **Snapshots:** `test/monaco/codicon/fixtures/vscode-head/codiconsLibrary.ts`
  and `.../codicons.ts` (byte-for-byte copies; hashes in
  `fixtures/vscode-head/SOURCE.md`).
* **Size:** 764 library identifiers + 32 derived identifiers = 793 identifiers,
  789 unique names / 658 unique code points.
* **Derived overrides:** 3 identifiers (`gitFetch`, `chatImport`,
  `chatExport`) are re-registered by `codiconsDerived`; 7 names collide
  (`export`, `newline`, `thumbsdown-filled`, `thumbsup-filled`, `git-fetch`,
  `chat-import`, `chat-export`). Only `git-fetch` changes code point:
  `U+ECB2` (library, `@vscode/codicons@0.0.46-22`) -> `U+EC1D` (derived, the
  same glyph as `repo-fetch`). The other six keep the same code point; four of
  them also keep an extra derived identifier field (`exportIcon`, `newLine`,
  `thumbsDownFilled`, `thumbsUpFilled`).

### Font/HEAD gap and zero-tofu policy

The Monaco 0.57 font is from `@vscode/codicons@0.0.46-21/22`, while VS Code
HEAD depends on `@vscode/codicons@^0.0.46-51` (659 cmap code points up to
`U+ECFB`). Consequently 47 HEAD code points (`U+ECCD..U+ECFB`, contiguous) and
their 47 names have no glyph in the bundled font:

* `mic-download`, `mic-download-compact`, `voice-mode-download`,
  `voice-mode-download-compact`, `google-gemini`, `kimi`, `microsoft`,
  `fish1-happy` .. `fish4-very-sad` (16 fish icons), `person-voice`,
  `person-voice-compact`, `person-voice-filled`,
  `person-voice-filled-compact`, `cloud-download-compact`,
  `cloud-upload-compact`, `mic-compact`, `arrow-up-compact`, `xai`,
  `arrow-circle-up-sparkle`, `close-small`, `book-compact`, `mic-off`,
  `mic-off-compact`, `copilot-dot`, `copilot-dot-compact`,
  `layout-density-compact`, `layout-density-default`, `gripper-corner`,
  `metered-connection`, `report-question`, `trophy`, `compare`,
  `git-branch-checkout`.
* In particular the new HEAD derived icons `compare` (`U+ECFA`) and
  `git-branch-checkout` (`U+ECFB`) are unavailable.

The upgrade keeps **every mapped code point renderable**:

* `codiconCodepoints` / `codiconIcons` contain only HEAD names whose code point
  has a glyph in `codicon.ttf`: **742 names / 611 code points**, covering
  **90 alias groups / 131 alias names**. Every value is present in the font
  cmap (verified by the tests).
* The 47 missing HEAD names are tracked as data in
  `codiconUnavailableCodepoints` and `codiconUnavailableNames` (and
  `Codicon.unavailableCodepoints` / `unavailableNames`). `Codicon.byName` and
  `Codicon.codepointOf` return `null` for them, so `CodiconIcon` renders its
  fallback/empty box instead of tofu. `Codicon.headCodepointOf(name)` still
  returns the HEAD code point, and `Codicon.isUnavailable(name)` /
  `unavailableNamesForCodepoint(cp)` allow diagnostics.
* One font glyph, `U+ECB2`, is not reachable from the effective HEAD mapping
  (the old `git-fetch` glyph replaced by `U+EC1D`). It is reported in
  `codiconFontOnlyCodepoints` / `Codicon.fontOnlyCodepoints` and is not
  exposed as a name; `Codicon.hasCodepoint(0xecb2)` is `false`.
* `codiconHeadCodepoints` / `Codicon.headCodepoints` still expose the complete
  HEAD name -> code point mapping (789 names / 658 code points) for
  diagnostics or future font upgrades.

The old `@vscode/codicons@0.0.22` mapping (465 names / 376 code points) is no
longer the source of truth, but all 465 legacy names remain renderable. Four
legacy names were remapped by upstream to newer glyphs and now follow HEAD:

| Legacy name | 0.0.22 | HEAD |
| --- | --- | --- |
| `git-branch`, `git-branch-create`, `git-branch-delete` | `U+EA68` | `U+EC6F` |
| `file-text` | `U+EA7B` | `U+EC5E` |

`U+EA68` is now `source-control` and `U+EA7B` is now `file`. All 376 legacy
code points still exist in the HEAD mapping and in the 1.15 font.

## Test fixtures

| Fixture | Origin | SHA-256 |
| --- | --- | --- |
| `test/monaco/codicon/fixtures/vscode-head/codiconsLibrary.ts` | VS Code `bfbf12b35b9`, `src/vs/base/common/codiconsLibrary.ts` | `338dd5c8dac64e5a444a5874dbcb4505b1436980a82fd1acb3cb035f94b724ef` |
| `test/monaco/codicon/fixtures/vscode-head/codicons.ts` | VS Code `bfbf12b35b9`, `src/vs/base/common/codicons.ts` | `4a2923326fcb9cfa815f751f45aa11ff0b8851a5da8c45e20d5960ac4ad7fdcc` |
| `test/monaco/codicon/fixtures/codicon-modifiers.css` | VS Code `bfbf12b35b9`, `src/vs/base/browser/ui/codicons/codicon/codicon-modifiers.css` | `9c55edb401956cae8fb84a135618593296af23c0c84bfd807e1b8056a86f45f6` |
| `test/monaco/codicon/fixtures/codicon-0.0.22.css` | `@vscode/codicons@0.0.22` `dist/codicon.css`; retained only for legacy compatibility tests | `3cecee52bcf4c436a8335fc90cb11251209a9deca9726d53c39e4e47a19db245` |

`codicon_mapping_test.dart` parses the HEAD snapshots with its own independent
parser (`head_codicons_reference.dart`) and checks the font cmap with
`ttf_cmap.dart`; it does not trust the generator or `codicon_data.dart`.

## Regenerating the mapping

```sh
dart run test/monaco/codicon/tools/generate_codicon_data.dart
```

The generator reads the HEAD snapshots, `codicon-modifiers.css` and the cmap of
`assets/fonts/codicon.ttf`, then rewrites
`lib/src/monaco/codicon/codicon_data.dart`. To upgrade the font or the HEAD
snapshots later:

1. Replace `assets/fonts/codicon.ttf` and update the hashes/license notes here.
2. Replace the two `fixtures/vscode-head/*.ts` snapshots (and `SOURCE.md`).
3. Re-run the generator and `flutter test test/monaco/codicon`.
4. If the new font covers the previously unavailable code points they move
   from `codiconUnavailableCodepoints` into the renderable mapping
   automatically; the tests assert the partition against the font cmap.

## Flutter font registration

`pubspec.yaml` registers the font family `codicon`. Because this is a
package, Flutter exposes the family to consuming apps as
`packages/semi_design_flutter/codicon`; every generated `IconData` therefore
sets `fontFamily: 'codicon'` and `fontPackage: 'semi_design_flutter'`.

When running `flutter test` inside this package itself, Flutter's root-package
manifest lists the family unprefixed (`codicon`). Widget tests that want to
render real glyphs load `assets/fonts/codicon.ttf` under the packaged family
name with `FontLoader` (see `test/monaco/codicon/codicon_font_test.dart`).

## Mapping and modifiers

* Names/code points: `codiconCodepoints`, `codiconIcons`,
  `codiconNamesByCodepoint`, `codiconIconsByCodepoint`,
  `codiconHeadCodepoints`, `codiconUnavailableCodepoints`,
  `codiconUnavailableNames`, `codiconFontOnlyCodepoints`;
  `Codicon.<identifier>` (for example `Codicon.add`, `Codicon.gitFetch`,
  `Codicon.exportIcon`), `Codicon.byName`, `Codicon.codepointOf`,
  `Codicon.headCodepointOf`, `Codicon.byCodepoint`, `Codicon.aliasesOf`,
  `Codicon.namesForCodepoint`, `Codicon.isUnavailable`,
  `Codicon.unavailableCodepointOf`, `Codicon.unavailableNamesForCodepoint`.
* The existing public API (`Codicon.byName` / `codepointOf` / `byCodepoint` /
  `hasIcon` / `hasCodepoint` / `namesForCodepoint` / `aliasesOf` /
  `isDefaultSpin` / `isModifierSpin`, `CodiconIcon`, `CodiconModifier`) is
  preserved.
* Modifiers: `CodiconModifier` / `CodiconIcon` — spin (`1.5s`, `steps(30)`,
  one turn), default spin for `loading` (and its derived alias
  `tree-item-loading`), disabled opacity `0.4`, wrench subaction opacity `0.5`,
  static rotation in degrees.
* The upstream `codicon-modifiers.css` selects
  `sync`/`loading`/`gear`/`notebook-state-executing` for explicit spin and
  `loading`/`tree-item-loading` for default spin. `tree-item-loading` is now
  available as a derived alias of `loading`; `notebook-state-executing` does
  not exist in VS Code HEAD and remains unmapped.
