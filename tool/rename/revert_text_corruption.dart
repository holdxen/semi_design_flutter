// Reverts the collateral damage from fix_dirs.dart, which used plain
// `replaceAll('/dir/', '/new_dir/')` over whole files and therefore corrupted
// string CONTENT (protocol methods, TS source paths) in addition to imports.
//
// Strategy: for every camelCase directory that WAS renamed, restore its
// camelCase spelling inside string literals EXCEPT in import/export/part
// directives and except in `lib/src/monaco/...` file-path literals (those must
// stay snake_case).
import 'dart:io';

const String monacoRoot = 'lib/src/monaco';

/// camelCase -> snake_case pairs for directories that were renamed.
const Map<String, String> dirPairs = <String, String>{
  'semanticTokens': 'semantic_tokens',
  'virtualScheduling': 'virtual_scheduling',
  'observableInternal': 'observable_internal',
  'diffEditorViewZones': 'diff_editor_view_zones',
  'inlineEdits': 'inline_edits',
  'inlineEditsViews': 'inline_edits_views',
  'longDistanceHint': 'long_distance_hint',
  'ghostText': 'ghost_text',
  'viewLinesGpu': 'view_lines_gpu',
  'currentLineHighlight': 'current_line_highlight',
  'scrollDecoration': 'scroll_decoration',
  'indentGuides': 'indent_guides',
  'wordWrapIndicator': 'word_wrap_indicator',
  'overviewRuler': 'overview_ruler',
  'glyphMargin': 'glyph_margin',
  'marginDecorations': 'margin_decorations',
  'linesDecorations': 'lines_decorations',
  'lineNumbers': 'line_numbers',
  'blockDecorations': 'block_decorations',
  'editorScrollbar': 'editor_scrollbar',
  'viewCursors': 'view_cursors',
  'viewZones': 'view_zones',
  'overlayWidgets': 'overlay_widgets',
  'contentWidgets': 'content_widgets',
  'rulersGpu': 'rulers_gpu',
  'gpuMark': 'gpu_mark',
  'hoverColorPicker': 'hover_color_picker',
  'standaloneColorPicker': 'standalone_color_picker',
  'colorPickerParts': 'color_picker_parts',
  'hintsWidget': 'hints_widget',
  'bracketPairsTree': 'bracket_pairs_tree',
  'comment': 'comment',
  'viewLayout': 'view_layout',
  'viewModel': 'view_model',
  'codeEditor': 'code_editor',
  'smartSelect': 'smart_select',
  'iPadShowKeyboard': 'i_pad_show_keyboard',
  'documentSymbols': 'document_symbols',
  'placeholderText': 'placeholder_text',
  'toggleHighContrast': 'toggle_high_contrast',
  'cursorUndo': 'cursor_undo',
  'gotoError': 'goto_error',
  'toggleTabFocusMode': 'toggle_tab_focus_mode',
  'sectionHeaders': 'section_headers',
  'longLinesHelper': 'long_lines_helper',
  'quickHelp': 'quick_help',
  'linesOperations': 'lines_operations',
  'inspectTokens': 'inspect_tokens',
  'caretOperations': 'caret_operations',
  'inlineProgress': 'inline_progress',
  'unicodeHighlighter': 'unicode_highlighter',
  'floatingMenu': 'floating_menu',
  'middleScroll': 'middle_scroll',
  'fontZoom': 'font_zoom',
  'lineSelection': 'line_selection',
  'dropOrPasteInto': 'drop_or_paste_into',
  'codeAction': 'code_action',
  'readOnlyMessage': 'read_only_message',
  'quickOutline': 'quick_outline',
  'anchorSelect': 'anchor_select',
  'wordPartOperations': 'word_part_operations',
  'insertFinalNewLine': 'insert_final_new_line',
};

bool dryRun = false;

void main(List<String> args) {
  dryRun = args.contains('--dry-run');

  final List<File> files = <File>[
    ...Directory(monacoRoot).listSync(recursive: true).whereType<File>(),
    ...Directory('test').listSync(recursive: true).whereType<File>(),
    ...Directory('lib/monaco_flutter').listSync(recursive: true).whereType<File>(),
  ].where((File f) => f.path.endsWith('.dart')).toList();

  final RegExp directiveLine =
      RegExp(r"^\s*(import|export|part)\s+'", multiLine: true);
  final RegExp monacoPathLiteral =
      RegExp(r"lib/src/monaco/[A-Za-z0-9_/.\-]+\.dart");

  int touched = 0;
  for (final File f in files) {
    final String original = f.readAsStringSync();
    final List<String> lines = original.split('\n');
    bool changed = false;

    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      // Never touch directive lines: their paths must stay snake_case.
      if (directiveLine.hasMatch(line)) continue;
      // Never touch `lib/src/monaco/...` path literals.
      String working = line;
      final List<MapEntry<String, String>> protectedSpans =
          <MapEntry<String, String>>[];
      for (final RegExpMatch m in monacoPathLiteral.allMatches(line)) {
        protectedSpans.add(MapEntry<String, String>(
            '\u0000${protectedSpans.length}\u0000', m.group(0)!));
      }
      for (final MapEntry<String, String> p in protectedSpans) {
        working = working.replaceFirst(p.value, p.key);
      }

      for (final MapEntry<String, String> e in dirPairs.entries) {
        if (e.key == e.value) continue;
        // Restore camelCase where the snake form appears inside string text.
        working = working.replaceAll('/${e.value}/', '/${e.key}/');
      }

      for (final MapEntry<String, String> p in protectedSpans) {
        working = working.replaceFirst(p.key, p.value);
      }
      if (working != line) {
        lines[i] = working;
        changed = true;
      }
    }

    if (changed) {
      if (!dryRun) f.writeAsStringSync(lines.join('\n'));
      touched++;
    }
  }
  stdout.writeln('files restored: $touched');
}
