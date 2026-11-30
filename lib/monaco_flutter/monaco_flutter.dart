// Monaco for Flutter — public API barrel.
//
// This package is the Flutter-facing layer that drives the ported Monaco engine
// (`lib/src/monaco/**`). M0 established the contracts/controller/theme and a
// minimal renderable editor; M1 adds a virtualized RenderBox renderer.

export 'src/host/i_monaco_host.dart';
export 'src/host/viewport_coordinates.dart';
export 'src/engine/engine_adoption.dart';
export 'src/engine/engine_binding.dart';
export 'src/engine/text_model_engine_binding.dart';
export 'src/engine/cursor_target.dart';
export 'src/engine/decorations_api.dart';
export 'src/engine/engine_decoration_store.dart';
export 'src/engine/engine_view_model_host.dart';
export 'src/engine/flutter_view.dart';
export 'src/engine/folding_ranges.dart';
export 'src/engine/render_target.dart';
export 'src/engine/view_model_target.dart';
export 'src/engine/word_wrap_projector.dart';
export 'src/controller/monaco_editor_options.dart';
export 'src/controller/monaco_theme.dart';
export 'src/theme/monaco_theme_bridge.dart';
export 'src/controller/monaco_editor_controller.dart';
export 'src/controller/editor_command.dart';
export 'src/controller/keybinding.dart';
export 'src/find/search_match.dart';
export 'src/find/search_model.dart';
export 'src/find/find_controller.dart';
export 'src/overlays/find_bar.dart';
export 'src/overlays/peek_view.dart';
export 'src/services/scroll_bridge.dart';
export 'src/services/scroll_inertia.dart';
export 'src/services/context_menu_bridge.dart';
export 'src/input/clipboard.dart';
export 'src/input/cursor_command.dart';
export 'src/input/editing_value_diff.dart';
export 'src/input/ime_composition.dart';
export 'src/input/keyboard_adapter.dart';
export 'src/input/mouse_adapter.dart';
export 'src/input/input_adapter.dart';
export 'src/input/text_input_bridge.dart';
export 'src/render/viewport_math.dart';
export 'src/render/line_layout_cache.dart';
export 'src/render/editor_layout.dart';
export 'src/render/text_measurement.dart';
export 'src/render/decorations.dart';
export 'src/render/tokens.dart';
export 'src/render/monarch_highlighter.dart';
export 'src/render/monarch_language_registry.dart';
export 'src/render/overlays.dart';
export 'src/render/layers/layer.dart';
export 'src/render/layers/indent_guides_layer.dart';
export 'src/render/layers/bracket_pairs_layer.dart';
export 'src/render/layers/gutter_layer.dart';
export 'src/render/layers/scrollbar_layer.dart';
export 'src/render/layers/selection_cursor_layer.dart';
export 'src/render/monaco_editor_painter.dart';
export 'src/render/monaco_editor_render_object.dart';
export 'src/widget/monaco_editor.dart';
export 'src/diff/diff_model.dart';
export 'src/diff/diff_editor_controller.dart';
export 'src/diff/diff_editor.dart';
export 'src/diff/multi_diff.dart';
export 'src/diff/multi_diff_editor.dart';
