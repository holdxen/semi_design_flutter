// Basic editable diff demo: two live controllers, hunk actions, inline adopt
// buttons and folding-based hidden unchanged regions.
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

const String _originalSample = '''class Greeter {
  final String name;

  Greeter(this.name);

  String greet() => 'Hello, \$name';
}

void main() {
  print(Greeter('world').greet());
}
''';

const String _modifiedSample = '''class Greeter {
  final String name;
  final String punctuation;

  Greeter(this.name, {this.punctuation = '!'});

  String greet() => 'Hello, \$name\$punctuation';
}

void main() {
  print(Greeter('world', punctuation: '!').greet());
}
''';

class EditableDiffPage extends StatefulWidget {
  const EditableDiffPage({super.key});

  @override
  State<EditableDiffPage> createState() => _EditableDiffPageState();
}

class _EditableDiffPageState extends State<EditableDiffPage> {
  final MonacoEditorController _original =
      MonacoEditorController(text: _originalSample, languageId: 'dart');
  final MonacoEditorController _modified =
      MonacoEditorController(text: _modifiedSample, languageId: 'dart');

  @override
  void dispose() {
    _original.dispose();
    _modified.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final SemiCodeTheme theme = SemiCodeTheme.vs;
    return ColoredBox(
      color: theme.colors.background,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Editable diff（基础版）',
              style: TextStyle(color: theme.colors.foreground, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              '两侧可直接编辑；工具栏支持 hunk 导航、采用左/右侧、全部采用与隐藏未变更区域。',
              style: TextStyle(
                color: theme.colors.foreground.withValues(alpha: 0.65),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: EditableDiffEditor(
                originalController: _original,
                modifiedController: _modified,
                theme: theme,
                hideUnchangedRegions: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
