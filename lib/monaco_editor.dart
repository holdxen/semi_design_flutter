// Public entry point for the Flutter Monaco editor.
//
// This barrel is intentionally narrower than the internal `src/monaco` tree:
// it exposes the controller, options and the high-level widgets, not the
// renderer internals. Existing deep imports keep working; new host code should
// import this library instead.
export 'src/monaco/codicon/codicon.dart';
export 'src/monaco/commands/keybinding.dart';
export 'src/monaco/commands/default_keybindings.dart';
export 'src/monaco/commands/command_catalog.dart';
export 'src/monaco/commands/keybinding_label.dart';
export 'src/monaco/commands/structural_diff_command.dart';
export 'src/monaco/controller/clipboard.dart';
export 'src/monaco/controller/editor_options.dart';
export 'src/monaco/controller/options_registry.dart';
export 'src/monaco/controller/monaco_editor_controller.dart';
export 'src/monaco/find/find_controller.dart';
export 'src/monaco/language/language_configuration.dart';
export 'src/monaco/language/language_features.dart';
export 'src/monaco/language/completion.dart';
export 'src/monaco/language/signature_help.dart';
export 'src/monaco/language/formatting.dart';
export 'src/monaco/language/rename.dart';
export 'src/monaco/language/code_action.dart';
export 'src/monaco/language/snippet.dart';
export 'src/monaco/language/snippet_session.dart';
export 'src/monaco/language/hover.dart';
export 'src/monaco/language/navigation.dart';
export 'src/monaco/language/document_symbol.dart';
export 'src/monaco/language/document_highlight.dart';
export 'src/monaco/language/document_range_semantic_tokens.dart';
export 'src/monaco/language/folding_range.dart';
export 'src/monaco/language/linked_editing.dart';
export 'src/monaco/language/new_symbol_name.dart';
export 'src/monaco/language/on_type_formatting.dart';
export 'src/monaco/language/selection_range.dart';
export 'src/monaco/language/workspace_symbol.dart';
export 'src/monaco/language/semantic_tokens.dart';
export 'src/monaco/language/inlay_hint.dart';
export 'src/monaco/language/code_lens.dart';
export 'src/monaco/language/document_link.dart';
export 'src/monaco/language/color.dart';
export 'src/monaco/language/inline_completion.dart';
export 'src/monaco/language/structural_diff.dart';
export 'src/monaco/language/marker_service.dart';
export 'src/monaco/editor_view/semi_code_view.dart';
export 'src/monaco/editor_view/semi_code_editor.dart';
export 'src/monaco/editor_view/context_menu_labels.dart';
export 'src/monaco/editor_view/editor_layout_info.dart';
export 'src/monaco/editor_view/editor_decoration.dart';
export 'src/monaco/editor_view/editor_scroll_state.dart';
export 'src/monaco/editor_view/line_heights.dart';
export 'src/monaco/editor_view/view_zones.dart';
export 'src/monaco/editor_view/syntax_highlighter.dart';
export 'src/monaco/editor_view/editor_glyph_margin.dart';
export 'src/monaco/editor_view/monaco_content_widget.dart';
export 'src/monaco/editor_view/monaco_overlay_widget.dart';
export 'src/monaco/diff/editor/semi_diff_editor.dart';
export 'src/monaco/standalone/monaco.dart';
export 'src/monaco/textbuffer/document.dart';
export 'src/monaco/textbuffer/folding_model.dart';
export 'src/monaco/textbuffer/position.dart';
export 'src/monaco/textbuffer/range.dart';
export 'src/monaco/textbuffer/selection.dart';
// The language runtime (the port's `ILanguageFeaturesService` /
// `IModelService` owner) — `MonacoLanguageRuntime`, `MonacoLanguageServiceSet`,
// `runtime.services.structuralDiff` — exported from the root barrel since
// wave174; hosts previously had to deep-import
// `package:semi_design_flutter/src/monaco/runtime/runtime.dart`.
export 'src/monaco/runtime/runtime.dart';
