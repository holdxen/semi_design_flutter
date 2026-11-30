import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// Demo page: pure-Flutter Monaco editor + diff, with the ported Monarch
/// language definitions selectable at runtime.
class MonacoEditorPage extends StatefulWidget {
  const MonacoEditorPage({super.key});

  @override
  State<MonacoEditorPage> createState() => _MonacoEditorPageState();
}

const Map<String, String> _samples = <String, String>{
  'dart':
      'void main() {\n'
      '  final values = [1, 2, 3];\n'
      '  for (final v in values) {\n'
      '    print("value = \$v");\n'
      '  }\n'
      '}\n',
  'python':
      'def fib(n: int) -> int:\n'
      '    if n < 2:\n'
      '        return n\n'
      '    return fib(n - 1) + fib(n - 2)\n'
      '\n'
      'print(fib(10))  # 55\n',
  'javascript':
      'const values = [1, 2, 3];\n'
      'for (const v of values) {\n'
      '  console.log(`value = \${v}`);\n'
      '}\n',
  'typescript':
      'interface Point { x: number; y: number }\n'
      '\n'
      'function len(p: Point): number {\n'
      '  return Math.hypot(p.x, p.y);\n'
      '}\n',
  'rust':
      'fn main() {\n'
      '    let values = vec![1, 2, 3];\n'
      '    for v in &values {\n'
      '        println!("value = {}", v);\n'
      '    }\n'
      '}\n',
  'sql':
      'SELECT id, name\n'
      'FROM users\n'
      'WHERE active = true\n'
      'ORDER BY name;\n',
  'html':
      '<div class="card">\n'
      '  <h1>Hello</h1>\n'
      '</div>\n',
  'yaml':
      'name: monaco-flutter\n'
      'version: 0.1.0\n'
      'features:\n'
      '  - syntax-highlighting\n'
      '  - minimap\n',
  'markdown':
      '# Monaco Flutter\n'
      '\n'
      '- pure Flutter renderer\n'
      '- ported Monarch lexer\n',
  'cpp':
      '#include <vector>\n'
      '\n'
      'int main() {\n'
      '  std::vector<int> values{1, 2, 3};\n'
      '  return values.size();\n'
      '}\n',
};

const List<String> _languages = <String>[
  'dart',
  'python',
  'javascript',
  'typescript',
  'rust',
  'sql',
  'html',
  'yaml',
  'markdown',
  'cpp',
];

class _MonacoEditorPageState extends State<MonacoEditorPage> {
  late final MonacoEditorController _controller = MonacoEditorController(
    text: _samples['dart']!,
    languageId: 'dart',
    options: const MonacoEditorOptions(
      fontSize: 14,
      showMinimap: true,
      showIndentGuides: true,
      showStickyScroll: true,
      showSelectionHandles: true,
      cursorSmoothCaretAnimation: true,
    ),
  );

  String _languageId = 'dart';

  @override
  void initState() {
    super.initState();
    _controller.setHighlighter(MonarchHighlighter());
    _controller.setFoldingRegions(const <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 6),
    ]);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _selectLanguage(String id) {
    setState(() => _languageId = id);
    _controller.setLanguageId(id);
    _controller.setHighlighter(MonarchHighlighter(languageId: id));
    _controller.setText(_samples[id] ?? _samples['dart']!);
    _controller.setFoldingRegions(const <FoldingRegion>[]);
  }

  void _showPeek() {
    final String text = _controller.text;
    final int line = _controller.selection.active.lineNumber;
    final int lineCount = text.split('\n').length;
    final String ext = _languageId == 'python' ? 'py' : _languageId;
    _controller.showPeek(
      PeekState(
        title: 'Peek definition',
        locations: <PeekLocation>[
          PeekLocation(
            title: 'sample.$ext',
            text: text,
            line: line.clamp(1, lineCount),
            column: _controller.selection.active.column,
          ),
          PeekLocation(
            title: 'declarations.$ext',
            text: _samples[_languageId] ?? text,
            line: 1,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.max,
            children: <Widget>[
              SizedBox(
                width: 220,
                child: SemiSelect(
                  key: const ValueKey('monaco-language'),
                  value: _languageId,
                  options: <SemiSelectOption>[
                    for (final String id in _languages)
                      SemiSelectOption(
                        value: id,
                        label: id[0].toUpperCase() + id.substring(1),
                      ),
                  ],
                  onChanged: (Object? value) {
                    if (value is String) _selectLanguage(value);
                  },
                ),
              ),
              const SizedBox(width: 12),
              SemiButton('Peek definition', onPressed: _showPeek),
            ],
          ),
          const SizedBox(height: 12),
          // Expanded so the editor follows the window size instead of a fixed
          // 560px box (the demo shell gives this page a bounded height).
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0x33000000)),
              ),
              child: MonacoEditor(controller: _controller),
            ),
          ),
        ],
      ),
    );
  }
}
