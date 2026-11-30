import 'package:flutter/material.dart';

import 'diff_editor.dart';
import 'diff_editor_controller.dart';
import 'multi_diff.dart';

/// Shows a vertical list of per-file diffs, each with a header (name + added /
/// removed counts) above a side-by-side [DiffEditor].
class MultiDiffEditor extends StatefulWidget {
  const MultiDiffEditor({super.key, required this.files, this.fileHeight = 220});

  final List<FileDiffEntry> files;
  final double fileHeight;

  @override
  State<MultiDiffEditor> createState() => _MultiDiffEditorState();
}

class _MultiDiffEditorState extends State<MultiDiffEditor> {
  late List<DiffEditorController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = _buildControllers();
  }

  List<DiffEditorController> _buildControllers() => <DiffEditorController>[
        for (final FileDiffEntry f in widget.files)
          DiffEditorController(original: f.original, modified: f.modified),
      ];

  @override
  void didUpdateWidget(covariant MultiDiffEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.files, widget.files)) {
      for (final DiffEditorController c in _controllers) {
        c.dispose();
      }
      _controllers = _buildControllers();
    }
  }

  @override
  void dispose() {
    for (final DiffEditorController c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListView(
      children: <Widget>[
        for (int i = 0; i < widget.files.length; i++)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                color: theme.colorScheme.surfaceContainerHighest,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        widget.files[i].fileName,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '+${_controllers[i].model.added} '
                      '-${_controllers[i].model.removed}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: widget.fileHeight,
                child: DiffEditor(controller: _controllers[i]),
              ),
              const Divider(height: 1),
            ],
          ),
      ],
    );
  }
}
