// The layered view: one layer per visual concern, painted in a fixed order.
//
// Port of the layer breakdown in vscode `src/vs/editor/browser/view.ts`:
//
//   contentViewOverlays:  CurrentLineHighlight → Selections → IndentGuides
//                         (→ Decorations → Whitespace → WordWrapIndicator)
//   ViewLines
//   ViewCursors
//
// Paint order is declared once in [EditorLayerKind] and enforced by
// [EditorLayerStack], because Flutter has no z-index to fall back on.

export 'caret_animation.dart';
export 'bracket_pair_colorizer.dart';
export 'editor_cursor_style.dart';
export 'editor_decoration.dart';
export 'editor_cursors.dart';
export 'editor_layer.dart';
export 'editor_line.dart';
export 'editor_line_metrics.dart';
export 'editor_layout_info.dart';
export 'editor_row_source.dart';
export 'editor_row_window.dart';
export 'editor_layer_metrics_bridge.dart';
export 'editor_scroll_state.dart';
export 'editor_scrollbar.dart';
export 'editor_viewport.dart';
export 'line_heights.dart';
export 'text_model.dart';
export 'view_layout.dart';
export 'view_model.dart';
export 'view_zones.dart';
export 'lib_text_metrics.dart';
export 'monaco_editor_view.dart';
export 'monaco_builtin_themes.dart';
export 'semi_code_view.dart';
export 'semi_code_editor.dart';
export 'editor_gutter.dart';
export 'editor_glyph_margin.dart';
export 'monaco_content_widget.dart';
export 'monaco_overlay_widget.dart';
export 'selection_controller.dart';
export 'cursor_movement.dart';
export 'syntax_highlighter.dart';
export 'textmate_code_theme.dart';
export 'editor_lines_viewport.dart';
export 'editor_layer_stack.dart';
export 'layers/background_layer.dart';
export 'layers/content_decorations_layer.dart';
export 'layers/indent_guides_layer.dart';
export 'layers/selections_layer.dart';
export 'layers/view_cursors_layer.dart';
export 'layers/view_lines_layer.dart';
