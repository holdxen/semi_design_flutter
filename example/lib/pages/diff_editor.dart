// Diff editor demo: side-by-side, aligned spinner rows, inline highlights,
// gutter markers, overview ruler and collapsible unchanged regions.
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

const String _original = r'''
class Greeter {
  final String name;

  Greeter(this.name);

  String greet() {
    return 'Hello, $name';
  }

  void shout() {
    print(greet().toUpperCase());
  }
}

// A long unchanged section. Collapse unchanged regions hides the middle of it
// and shows a "N hidden lines" band; double-tap the band to expand it.
int add(int a, int b) => a + b;
int sub(int a, int b) => a - b;
int mul(int a, int b) => a * b;
int div(int a, int b) => a ~/ b;
int mod(int a, int b) => a % b;
int max(int a, int b) => a > b ? a : b;
int min(int a, int b) => a < b ? a : b;
int abs(int a) => a < 0 ? -a : a;
int sign(int a) => a == 0 ? 0 : (a > 0 ? 1 : -1);
int clamp(int value, int low, int high) => min(max(value, low), high);
int square(int a) => a * a;
int cube(int a) => a * a * a;
// end of the unchanged section

void main() {
  final Greeter greeter = Greeter('world');
  greeter.greet();
  greeter.shout();
}
''';

const String _modified = r'''
class Greeter {
  final String name;
  final String punctuation;

  Greeter(this.name, {this.punctuation = '!'});

  String greet() {
    return 'Hello, $name$punctuation';
  }

  void shout() {
    final String message = greet().toUpperCase();
    print(message);
  }
}

// A long unchanged section. Collapse unchanged regions hides the middle of it
// and shows a "N hidden lines" band; double-tap the band to expand it.
int add(int a, int b) => a + b;
int sub(int a, int b) => a - b;
int mul(int a, int b) => a * b;
int div(int a, int b) => a ~/ b;
int mod(int a, int b) => a % b;
int max(int a, int b) => a > b ? a : b;
int min(int a, int b) => a < b ? a : b;
int abs(int a) => a < 0 ? -a : a;
int sign(int a) => a == 0 ? 0 : (a > 0 ? 1 : -1);
int clamp(int value, int low, int high) => min(max(value, low), high);
int square(int a) => a * a;
int cube(int a) => a * a * a;
// end of the unchanged section

void main() {
  final Greeter greeter = Greeter('world', punctuation: '.');
  greeter.greet();
  greeter.shout();
  greeter.greet();
}
''';

class DiffEditorPage extends StatefulWidget {
  const DiffEditorPage({super.key});

  @override
  State<DiffEditorPage> createState() => _DiffEditorPageState();
}

class _DiffEditorPageState extends State<DiffEditorPage> {
  bool _dark = true;
  bool _collapse = true;
  bool _sideBySide = true;

  @override
  Widget build(BuildContext context) {
    final Color fg = _dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1E);
    final Color muted = _dark
        ? const Color(0xFF9A9A9A)
        : const Color(0xFF6B6B6B);

    return ColoredBox(
      color: _dark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Diff editor', style: TextStyle(fontSize: 20, color: fg)),
            const SizedBox(height: 4),
            Text(
              'side-by-side · 行/字符级高亮 · 空行对齐 · overview ruler · 折叠未修改区域',
              style: TextStyle(fontSize: 12, color: muted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: <Widget>[
                _Toggle(
                  label: 'Dark',
                  value: _dark,
                  dark: _dark,
                  onChanged: (bool v) => setState(() => _dark = v),
                ),
                _Toggle(
                  label: 'Collapse unchanged',
                  value: _collapse,
                  dark: _dark,
                  onChanged: (bool v) => setState(() => _collapse = v),
                ),
                _Toggle(
                  label: 'Side by side',
                  value: _sideBySide,
                  dark: _dark,
                  onChanged: (bool v) => setState(() => _sideBySide = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Follow the window: the diff editor takes the remaining height and
            // resizes with it instead of being locked to a fixed 560px.
            Expanded(
              child: _Frame(
                color: _dark
                    ? const Color(0xFF333333)
                    : const Color(0xFFE0E0E0),
                child: SemiDiffEditor(
                  originalText: _original,
                  modifiedText: _modified,
                  languageId: 'dart',
                  theme: _dark ? SemiCodeTheme.vsDark : SemiCodeTheme.vs,
                  hideUnchangedRegions: _collapse,
                  renderSideBySide: _sideBySide,
                  // 本示例的开关必须“说了算”。Monaco 的
                  // `diffEditor.useInlineViewWhenSpaceIsLimited` 默认是 on：当
                  // `renderSideBySide` 为 on、且编辑器宽度 <=
                  // `diffEditor.renderSideBySideInlineBreakpoint`（默认 900）时，
                  // 宽度回退会强制 inline（`DiffEditorOptions.couldShowInlineViewBecauseOfSize`
                  // → `renderSideBySide`），于是点击 “Side by side” 只改了选项、
                  // 看不到任何变化。示例窗口默认 800×600、且带 240px 导航，编辑区
                  // 宽度小于 900，正好命中该回退；关掉回退（Monaco 为手动切换预留的
                  // 开关）后开关即可在任意宽度生效。
                  useInlineViewWhenSpaceIsLimited: false,
                  showOverviewRuler: true,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '左右两栏共用同一个滚动偏移，插入/删除用空行补齐，因此对应行始终水平对齐。'
              '点击中间的折叠条可以展开未修改区域。',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.dark,
  });

  final String label;
  final bool value;
  final bool dark;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final Color fg = dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1E);
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: fg.withValues(alpha: 0.4)),
              borderRadius: BorderRadius.circular(4),
              color: value
                  ? fg.withValues(alpha: 0.12)
                  : const Color(0x00000000),
            ),
            child: value
                ? Text('✓', style: TextStyle(fontSize: 12, color: fg))
                : null,
          ),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 13, color: fg)),
        ],
      ),
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child, required this.color});

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
