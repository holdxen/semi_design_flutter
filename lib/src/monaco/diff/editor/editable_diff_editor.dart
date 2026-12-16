// Basic editable side-by-side diff (M11 WP11.1 first slice).
//
// Two external controllers are edited independently; a diff is recomputed on
// value changes and changed model lines are tinted. This intentionally does not
// yet implement spacer rows, accept/reject hunks or hide-unchanged regions — the
// read-only SemiDiffEditor remains the full-featured comparison view.
import 'package:flutter/widgets.dart';

import '../line_range.dart';
import '../range_mapping.dart' show DetailedLineRangeMapping;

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
  List<DetailedLineRangeMapping> _changes = const <DetailedLineRangeMapping>[];
  int _hunkIndex = 0;

  @override
  void initState() {
    super.initState();
    _scroll = widget.scrollState ?? EditorScrollState();
    _ownsScroll = widget.scrollState == null;
    widget.originalController.addListener(_onControllerChanged);
    widget.modifiedController.addListener(_onControllerChanged);
    _recompute();
  }

  @override
  void didUpdateWidget(EditableDiffEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.originalController, widget.originalController)) {
      oldWidget.originalController.removeListener(_onControllerChanged);
      widget.originalController.addListener(_onControllerChanged);
      _lastOriginal = '';
    }
    if (!identical(oldWidget.modifiedController, widget.modifiedController)) {
      oldWidget.modifiedController.removeListener(_onControllerChanged);
      widget.modifiedController.addListener(_onControllerChanged);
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
    widget.originalController.removeListener(_onControllerChanged);
    widget.modifiedController.removeListener(_onControllerChanged);
    if (_ownsScroll) _scroll.dispose();
    super.dispose();
  }

  void _onControllerChanged(MonacoEditorChange change) {
    _recompute();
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
    _changes = diff.changes;
    if (_hunkIndex >= _changes.length) _hunkIndex = _changes.isEmpty ? 0 : _changes.length - 1;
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

  List<String> _splitText(String value) =>
      value.split(RegExp(r'\r\n|\r|\n'));

  String _joinText(String originalValue, List<String> lines) {
    final String eol = originalValue.contains('\r\n') ? '\r\n' : '\n';
    return lines.join(eol);
  }

  void _applyHunk({required bool fromOriginal}) {
    if (_changes.isEmpty) return;
    if (_hunkIndex < 0 || _hunkIndex >= _changes.length) return;
    final DetailedLineRangeMapping change = _changes[_hunkIndex];
    final MonacoEditorController source =
        fromOriginal ? widget.originalController : widget.modifiedController;
    final MonacoEditorController destination =
        fromOriginal ? widget.modifiedController : widget.originalController;
    final LineRange sourceRange = fromOriginal ? change.original : change.modified;
    final LineRange destinationRange =
        fromOriginal ? change.modified : change.original;
    final List<String> sourceLines = _splitText(source.value);
    final List<String> destinationLines = _splitText(destination.value);
    final List<String> replacement = sourceLines.sublist(
      (sourceRange.startLineNumber - 1).clamp(0, sourceLines.length),
      (sourceRange.endLineNumberExclusive - 1).clamp(0, sourceLines.length),
    );
    final int start = (destinationRange.startLineNumber - 1)
        .clamp(0, destinationLines.length);
    final int end = (destinationRange.endLineNumberExclusive - 1)
        .clamp(0, destinationLines.length);
    final List<String> next = <String>[
      ...destinationLines.take(start),
      ...replacement,
      ...destinationLines.skip(end),
    ];
    destination.value = _joinText(destination.value, next);
  }

  void _stepHunk(int delta) {
    if (_changes.isEmpty) return;
    setState(() {
      _hunkIndex = (_hunkIndex + delta + _changes.length) % _changes.length;
    });
  }

  Widget _buildHunkBar(SemiDiffTheme diffTheme) {
    final Color fg = widget.theme.colors.foreground;
    final TextStyle style = TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12);
    Widget action(String key, String label, VoidCallback onTap) {
      return GestureDetector(
        key: ValueKey<String>(key),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(label, style: style),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: widget.theme.colors.background,
        border: Border(bottom: BorderSide(color: diffTheme.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              _changes.isEmpty
                  ? '无差异'
                  : '差异 ${_hunkIndex + 1}/${_changes.length}',
              key: const ValueKey<String>('editable-diff-hunk-count'),
              style: style,
            ),
          ),
          if (_changes.isNotEmpty) ...<Widget>[
            action('editable-diff-prev', '上一个', () => _stepHunk(-1)),
            action('editable-diff-next', '下一个', () => _stepHunk(1)),
            action('editable-diff-accept-left', '采用左侧',
                () => _applyHunk(fromOriginal: true)),
            action('editable-diff-accept-right', '采用右侧',
                () => _applyHunk(fromOriginal: false)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    return Column(
      children: <Widget>[
        _buildHunkBar(diffTheme),
        Expanded(
          child: Row(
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
          ),
        ),
      ],
    );
  }
}
