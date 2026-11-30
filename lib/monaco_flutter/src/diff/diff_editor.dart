import 'package:flutter/widgets.dart';

import '../widget/monaco_editor.dart';
import 'diff_editor_controller.dart';

/// Side-by-side diff view: original (read-only) on the left, modified on the
/// right, with added/removed lines highlighted via decorations.
class DiffEditor extends StatelessWidget {
  const DiffEditor({super.key, required this.controller});

  final DiffEditorController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: MonacoEditor(controller: controller.originalController),
        ),
        SizedBox(
          width: 1,
          child: ColoredBox(
            color: controller.originalController.theme.lineNumberForeground
                .withValues(alpha: 0.25),
          ),
        ),
        Expanded(
          child: MonacoEditor(controller: controller.modifiedController),
        ),
      ],
    );
  }
}
