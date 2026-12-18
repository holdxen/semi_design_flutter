# Codicon icon font

This directory holds the icon font used by the Monaco port's codicon system
(`lib/src/monaco/codicon/`).

## Files

| File | What it is |
| --- | --- |
| `codicon.ttf` | Icon font, 154,520 bytes, 659 cmap code points, 651 glyphs (including `.notdef`), SHA-256 `64027d2f24db48f81abe77f68c82e6aa70ee50e4827e1b6c3dd2b99170100a14`. |
| `LICENSE-CC-BY-4.0.txt` | License of the icon glyphs / font (`CC-BY-4.0`), copied from `@vscode/codicons@0.0.46-51` `LICENSE` (CRLF normalized to LF), SHA-256 `021d878cca575352b2610aee14308dc9b6bf4f453b9a2286b6ffd42f4c8f8670`. |
| `LICENSE-MIT.txt` | License of the upstream code / CSS / mapping (`MIT`), copied from `@vscode/codicons@0.0.46-51` `LICENSE-CODE` (CRLF normalized to LF), SHA-256 `c2cfccb812fe482101a8f04597dfc5a9991a6b2748266c47ac91b6a5aae15383`. |

## Provenance

* **Font source in this repo:** copied byte-for-byte from
  `@vscode/codicons@0.0.46-51` `dist/codicon.ttf` (SHA-256
  `64027d2f24db48f81abe77f68c82e6aa70ee50e4827e1b6c3dd2b99170100a14`,
  tarball
  <https://registry.npmjs.org/@vscode/codicons/-/codicons-0.0.46-51.tgz>).
  VS Code HEAD `bfbf12b35b9` declares `"@vscode/codicons": "^0.0.46-51"` and
  copies this `dist/codicon.ttf` into
  `src/vs/base/browser/ui/codicons/codicon/` at compile time (the font is not
  checked into the VS Code git checkout). Monaco 0.57.0 instead bundles
  `@vscode/codicons@0.0.46-21/22` (`U+EA60..U+ECCC`, 612 cmap code points);
  this asset was upgraded because the HEAD mapping needs the 47 newer
  code points `U+ECCD..U+ECFB`.
* **Previous font:** the Monaco 0.57.0 copy was byte-identical to
  `@vscode/codicons@0.0.46-21/22` `dist/codicon.ttf` (SHA-256
  `cc2472e239e17062e7760af87f8f5997720cc0d94aa014a615c418baaf6333a8`).
* **Font metadata:** `name` table `Version 1.15` (the package metadata still
  declares `"fontVersion": "1.15"`; this release only adds glyphs);
  `maxp.numGlyphs = 651`; 650 distinct glyph ids are reachable from the
  `cmap`; the cmap maps 659 code points in `U+EA60..U+ECFB`. The 9 code points
  in the legacy range that never had a glyph are still unmapped: `U+EA89`,
  `U+EA8D..U+EA8E`, `U+EAC8`, `U+EACA..U+EACB`, `U+EB0A`, `U+EB4F`,
  `U+EC5F`. Multiple code points can share a glyph id (for example `U+EA68`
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

### Font/HEAD coverage and zero-tofu policy

The bundled font is now the `@vscode/codicons@0.0.46-51` build that VS Code
HEAD depends on (`659` cmap code points up to `U+ECFB`), so there is no
font/HEAD gap: every one of the `658` HEAD code points has a real glyph.
The 47 names (`U+ECCD..U+ECFB`) that the old Monaco 0.57 font could not
render are now part of the renderable mapping:

* `codiconCodepoints` / `codiconIcons` now contain all **789 HEAD names /
  658 code points**, covering **90 alias groups / 131 alias names**. Every
  value is present in the font cmap (verified by the tests), so no mapped
  name can render as tofu.
* In particular the HEAD derived icons `compare` (`U+ECFA`) and
  `git-branch-checkout` (`U+ECFB`) now render.
* `codiconUnavailableCodepoints` / `codiconUnavailableNames` (and
  `Codicon.unavailableCodepoints` / `unavailableNames`) remain part of the
  public API but are now empty: `Codicon.byName` and `Codicon.codepointOf`
  return `null` only for names that are not in the HEAD mapping at all.
  [CodiconIcon] still renders its fallback/empty box for unknown or null
  icons instead of tofu.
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
