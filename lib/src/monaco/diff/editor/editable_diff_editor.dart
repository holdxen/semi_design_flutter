// Basic editable side-by-side diff (M11 WP11.1 first slice).
//
// Two external controllers are edited independently; a diff is recomputed on
// value changes and changed model lines are tinted. This intentionally does not
// yet implement spacer rows, accept/reject hunks or hide-unchanged regions — the
// read-only SemiDiffEditor remains the full-featured comparison view.
import 'package:flutter/widgets.dart';

import '../../controller/editor_options.dart';
import '../../controller/monaco_editor_controller.dart';
import '../../editor_view/editor_decoration.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/semi_code_editor.dart';
import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;
import '../../textbuffer/range.dart';
import 'diff_theme.dart';
import 'diff_view_model.dart';

class EditableDiffEditor extends StatefulWidget {
  const EditableDiffEditor({
    super.key,
    required this.originalController,
    required this.modifiedController,
    this.theme = SemiCodeTheme.vs,
    this.diffTheme,
    this.ignoreTrimWhitespace = true,
    this.maxComputationTimeMs = 5000,
    this.options,
    this.scrollState,
  });

  final MonacoEditorController originalController;
  final MonacoEditorController modifiedController;
  final SemiCodeTheme theme;
  final SemiDiffTheme? diffTheme;
  final bool ignoreTrimWhitespace;
  final int maxComputationTimeMs;
  final MonacoEditorOptions? options;
  final EditorScrollState? scrollState;

  @override
  State<EditableDiffEditor> createState() => _EditableDiffEditorState();
}

class _EditableDiffEditorState extends State<EditableDiffEditor> {
  late EditorScrollState _scroll;
  bool _ownsScroll = false;
  String _lastOriginal = '';
  String _lastModified = '';
  List<EditorDecoration> _originalDecorations = const <EditorDecoration>[];
  List<EditorDecoration> _modifiedDecorations = const <EditorDecoration>[];
  late final void Function(MonacoEditorChange) _listener =
      (MonacoEditorChange change) => _recompute();

  @override
  void initState() {
    super.initState();
    _scroll = widget.scrollState ?? EditorScrollState();
    _ownsScroll = widget.scrollState == null;
    widget.originalController.addListener(_listener);
    widget.modifiedController.addListener(_listener);
    _recompute();
  }

  @override
  void didUpdateWidget(EditableDiffEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.originalController, widget.originalController)) {
      oldWidget.originalController.removeListener(_listener);
      widget.originalController.addListener(_listener);
      _lastOriginal = '';
    }
    if (!identical(oldWidget.modifiedController, widget.modifiedController)) {
      oldWidget.modifiedController.removeListener(_listener);
      widget.modifiedController.addListener(_listener);
      _lastModified = '';
    }
    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      if (_ownsScroll) _scroll.dispose();
      _scroll = widget.scrollState ?? EditorScrollState();
      _ownsScroll = widget.scrollState == null;
    }
    _recompute();
  }

  @override
  void dispose() {
    widget.originalController.removeListener(_listener);
    widget.modifiedController.removeListener(_listener);
    if (_ownsScroll) _scroll.dispose();
    super.dispose();
  }

  List<String> _lines(String value) =>
      value.split(RegExp(r'\r\n|\r|\n'));

  void _recompute() {
    final String original = widget.originalController.value;
    final String modified = widget.modifiedController.value;
    if (original == _lastOriginal && modified == _lastModified) return;
    _lastOriginal = original;
    _lastModified = modified;
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    final DiffModel diff = DiffModel.compute(
      originalLines: _lines(original),
      modifiedLines: _lines(modified),
      ignoreTrimWhitespace: widget.ignoreTrimWhitespace,
      maxComputationTimeMs: widget.maxComputationTimeMs,
    );
    final List<EditorDecoration> originalDecorations = <EditorDecoration>[];
    final List<EditorDecoration> modifiedDecorations = <EditorDecoration>[];
    for (final DiffRow row in diff.rows) {
      if (row.originalLine != null &&
          (row.kind == DiffRowKind.deleted ||
              row.kind == DiffRowKind.modified)) {
        originalDecorations.add(EditorDecoration.line(
          range: Range(row.originalLine!, 1, row.originalLine!, 1),
          color: diffTheme.removedLine,
        ));
      }
      if (row.modifiedLine != null &&
          (row.kind == DiffRowKind.inserted ||
              row.kind == DiffRowKind.modified)) {
        modifiedDecorations.add(EditorDecoration.line(
          range: Range(row.modifiedLine!, 1, row.modifiedLine!, 1),
          color: diffTheme.insertedLine,
        ));
      }
    }
    if (!mounted) return;
    setState(() {
      _originalDecorations = originalDecorations;
      _modifiedDecorations = modifiedDecorations;
    });
  }

  @override
  Widget build(BuildContext context) {
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: SemiCodeEditor(
            controller: widget.originalController,
            theme: widget.theme,
            options: widget.options,
            scrollState: _scroll,
            decorations: _originalDecorations,
          ),
        ),
        Container(width: 1, color: diffTheme.border),
        Expanded(
          child: SemiCodeEditor(
            controller: widget.modifiedController,
            theme: widget.theme,
            options: widget.options,
            scrollState: _scroll,
            decorations: _modifiedDecorations,
          ),
        ),
      ],
    );
  }
}
