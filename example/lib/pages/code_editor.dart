// Editable editor demo. Exercises the M2 input path (platform text input, IME
// composition, clipboard, undo/redo and arrow-key navigation). Useful for the
// manual macOS/Web IME check that the widget tests cannot cover.
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

const String _sample = '''import 'dart:async';

/// Type, paste, undo and move the caret here.
class Greeter {
  Greeter(this.name);

  final String name;

  String greet() => 'Hello, \$name';
}

void main() {
  print(Greeter('world').greet());
}
''';

class CodeEditorPage extends StatefulWidget {
  const CodeEditorPage({super.key});

  @override
  State<CodeEditorPage> createState() => _CodeEditorPageState();
}

class _CodeEditorPageState extends State<CodeEditorPage> {
  bool _dark = false;
  String _status = '点击编辑器后输入；支持选区、复制/剪切/粘贴与撤销重做';
  Selection? _selection;

  @override
  Widget build(BuildContext context) {
    final SemiCodeTheme theme = _dark ? SemiCodeTheme.vsDark : SemiCodeTheme.vs;
    return ColoredBox(
      color: theme.colors.background,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                'SemiCodeEditor（M2 输入桥）',
                style: TextStyle(color: theme.colors.foreground, fontSize: 16),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => setState(() => _dark = !_dark),
                child: Text(
                  _dark ? '切换到亮色' : '切换到暗色',
                  style: TextStyle(
                    color: theme.colors.foreground.withValues(alpha: 0.7),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _status,
            style: TextStyle(
              color: theme.colors.foreground.withValues(alpha: 0.65),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 460,
            decoration: BoxDecoration(
              border: Border.all(color: theme.colors.foreground.withValues(alpha: 0.15)),
            ),
            child: SemiCodeEditor(
              text: _sample,
              theme: theme,
              onChanged: (String value) {
                setState(() {
                  _status = '文本长度 ${value.length}；光标 ${_selection ?? ''}';
                });
              },
              onSelectionChanged: (Selection selection) {
                setState(() {
                  _selection = selection;
                  _status = '选区 ${selection.getStartPosition()} → ${selection.getPosition()}';
                });
              },
            ),
          ),
        ],
      ),
    );
  }
}
