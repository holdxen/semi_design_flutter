import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

/// Demo page: pure-Flutter Monaco editor + diff.
class MonacoEditorPage extends StatefulWidget {
  const MonacoEditorPage({super.key});

  @override
  State<MonacoEditorPage> createState() => _MonacoEditorPageState();
}

class _MonacoEditorPageState extends State<MonacoEditorPage> {
  late final MonacoEditorController _controller = MonacoEditorController(
    text: 'void main() {\n'
        '  final values = [1, 2, 3];\n'
        '  for (final v in values) {\n'
        '    print("value = \$v");\n'
        '  }\n'
        '}\n',
    languageId: 'dart',
    options: const MonacoEditorOptions(
      fontSize: 14,
      showMinimap: true,
      showIndentGuides: true,
      showStickyScroll: true,
      showSelectionHandles: true,
    ),
  );

  @override
  void initState() {
    super.initState();
    _controller.setHighlighter(const SimpleRegexHighlighter());
    _controller.setFoldingRegions(const <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 6),
    ]);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: SizedBox(
        height: 560,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0x33000000)),
          ),
          child: MonacoEditor(controller: _controller),
        ),
      ),
    );
  }
}
