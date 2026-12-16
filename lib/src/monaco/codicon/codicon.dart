/// Codicon icon system for the Flutter Monaco port.
///
/// This library is self-contained and not yet wired into the editor UI:
///
/// * [Codicon] / [codiconIcons] / [codiconCodepoints] expose the renderable
///   subset of the VS Code HEAD codicon mapping (742 names / 611 glyph code
///   points, 90 alias groups) that is covered by the bundled
///   `@vscode/codicons@0.0.46-21/22` font (612 cmap code points, Version 1.15).
/// * [codiconHeadCodepoints] / [codiconUnavailableCodepoints] and
///   [codiconUnavailableNames] record the full HEAD mapping (789 names / 658
///   code points): 47 HEAD names (U+ECCD..U+ECFB) have no glyph in the bundled
///   font and are therefore not renderable. They resolve to `null` in
///   [Codicon.byName] so [CodiconIcon] can use its fallback instead of drawing
///   tofu.
/// * [CodiconIcon] renders a glyph with the `codicon` font, optional
///   size/color/semantics, and [CodiconModifier] spin/rotation/opacity rules.
///
/// Font provenance and licensing: `assets/fonts/README.md`.
library;

export 'codicon_data.dart';
export 'codicon_modifier.dart';
export 'codicon_widget.dart';
