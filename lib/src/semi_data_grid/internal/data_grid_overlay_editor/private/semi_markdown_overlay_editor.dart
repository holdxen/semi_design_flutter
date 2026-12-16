// Port of `packages/core/src/internal/data-grid-overlay-editor/private/
// markdown-overlay-editor.tsx`.
import 'package:flutter/material.dart';

import '../../../cells/semi_cell_types.dart';
import '../../growing_entry/semi_growing_entry.dart';
import 'semi_markdown_view.dart';

/// `MarkdownOverlayEditor` (`markdown-overlay-editor.tsx:27-64`).
///
/// Web previews through `MarkdownDiv`; the Flutter port renders a small
/// built-in Markdown view ([SemiMarkdownView]) until the cell is edited.
class SemiMarkdownOverlayEditor extends StatefulWidget {
  const SemiMarkdownOverlayEditor({
    super.key,
    required this.value,
    required this.onChange,
    required this.onFinishedEditing,
    required this.forceEditMode,
    this.targetWidth,
    this.validatedSelection,
    this.markdownViewBuilder,
    this.onLinkTap,
  });

  final SemiMarkdownCell value;
  final ValueChanged<String> onChange;
  final void Function(SemiMarkdownCell newValue) onFinishedEditing;
  final bool forceEditMode;
  final double? targetWidth;
  final SemiSelectionRange? validatedSelection;
  final Widget Function(String markdown)? markdownViewBuilder;
  final void Function(String url)? onLinkTap;

  @override
  State<SemiMarkdownOverlayEditor> createState() =>
      _SemiMarkdownOverlayEditorState();
}

class _SemiMarkdownOverlayEditorState extends State<SemiMarkdownOverlayEditor> {
  late bool _editMode;

  @override
  void initState() {
    super.initState();
    _editMode = widget.value.data.isEmpty || widget.forceEditMode;
  }

  @override
  Widget build(BuildContext context) {
    if (_editMode) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: (widget.targetWidth ?? 320) - 40,
            child: SemiGrowingEntry(
              value: widget.value.data,
              onChange: widget.onChange,
              highlight: false,
              autoFocus: true,
              altNewline: false,
              validatedSelection: widget.validatedSelection,
            ),
          ),
          GestureDetector(
            onTap: () => widget.onFinishedEditing(widget.value),
            child: const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.check, size: 16),
            ),
          ),
        ],
      );
    }

    final readonly = widget.value.readonly;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(
              child:
                  widget.markdownViewBuilder?.call(widget.value.data) ??
                  SemiMarkdownView(
                    data: widget.value.data,
                    onLinkTap: widget.onLinkTap,
                  ),
            ),
          ),
        ),
        if (!readonly) ...[
          const SizedBox(width: 12),
          GestureDetector(
            onTap: () => setState(() => _editMode = true),
            child: const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.edit, size: 16),
            ),
          ),
        ],
      ],
    );
  }
}
