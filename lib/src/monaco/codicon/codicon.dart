/// Codicon icon system for the Flutter Monaco port.
///
/// This library is self-contained and not yet wired into the editor UI:
///
/// * [Codicon] / [codiconIcons] / [codiconCodepoints] expose the renderable
///   VS Code HEAD codicon mapping. The bundled font is
///   `@vscode/codicons@0.0.46-51` (the build VS Code HEAD copies into its tree;
///   659 cmap code points in `U+EA60..U+ECFB`, Version 1.15) and covers every
///   one of the 789 HEAD names / 658 code points, so the renderable mapping is
///   complete (90 alias groups / 131 alias names).
/// * [codiconHeadCodepoints] exposes the full HEAD name -> code point mapping
///   (789 names / 658 code points). [codiconUnavailableCodepoints] /
///   [codiconUnavailableNames] are kept as diagnostics for font downgrades and
///   are empty for the bundled font: no HEAD name resolves to `null` in
///   [Codicon.byName] any more. Unknown names still resolve to `null`, so
///   [CodiconIcon] keeps using its fallback instead of drawing tofu.
/// * [CodiconIcon] renders a glyph with the `codicon` font, optional
///   size/color/semantics, and [CodiconModifier] spin/rotation/opacity rules.
///
/// Font provenance and licensing: `assets/fonts/README.md`.
library;

export 'codicon_data.dart';
export 'codicon_modifier.dart';
export 'codicon_widget.dart';
