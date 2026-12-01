// 语法高亮 demo：用一份手写的 Dart TextMate grammar + 两套主题，展示
// `SemiCodeView` 的分词、着色与深/浅色适配。
//
// 真正的产品里 grammar 来自完整的 .tmLanguage.json（Dart 官方语法 ~100KB），这里为了
// 示例自包含，手写了一个覆盖注释 / 字符串 / 数字 / 关键字 / 类型 / 注解 / 标点的精简
// grammar。可以切换 Highlight 开关，直接对比「无高亮」的纯文本形态。
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// 演示代码：注释、字符串、数字、关键字、类型、注解都齐全。
const String _dartSample = r'''
/// A tiny service locator used by the demo.
///
/// Instances are created eagerly; lookups are a map read.
@immutable
class Registry {
  static const int version = 2;

  final Map<Type, Object> _instances = <Type, Object>{};

  // Registers an instance under its runtime type.
  void register<T extends Object>(T instance) {
    _instances[T] = instance;
  }

  /// Returns the instance for [T], or null.
  T? maybeFind<T extends Object>() {
    final Object? found = _instances[T];
    return found is T ? found : null;
  }

  T find<T extends Object>() {
    final T? instance = maybeFind<T>();
    if (instance == null) {
      throw StateError('No instance registered for T');
    }
    return instance;
  }
}

Future<void> main() async {
  final Registry registry = Registry()..register<Registry>(Registry());
  for (int i = 0; i < 3; i++) {
    print('line $i -> ${registry.maybeFind<Registry>() != null}');
  }
}
''';

/// 精简版 Dart grammar（TextMate / Oniguruma）。
const String _dartGrammarJson = r'''
{
  "scopeName": "source.dart",
  "patterns": [
    { "include": "#comments" },
    { "include": "#strings" },
    { "include": "#annotations" },
    { "include": "#numbers" },
    { "include": "#keywords" },
    { "include": "#types" },
    { "include": "#punctuation" }
  ],
  "repository": {
    "comments": {
      "patterns": [
        { "match": "//.*$", "name": "comment.line.double-slash.dart" },
        { "begin": "/\\*", "end": "\\*/", "name": "comment.block.dart" }
      ]
    },
    "strings": {
      "patterns": [
        {
          "begin": "'",
          "end": "'",
          "name": "string.quoted.single.dart",
          "patterns": [
            { "match": "\\\\.", "name": "constant.character.escape.dart" }
          ]
        },
        {
          "begin": "\"",
          "end": "\"",
          "name": "string.quoted.double.dart",
          "patterns": [
            { "match": "\\\\.", "name": "constant.character.escape.dart" }
          ]
        }
      ]
    },
    "annotations": {
      "match": "@[A-Za-z_][A-Za-z0-9_]*",
      "name": "meta.annotation.dart"
    },
    "numbers": {
      "match": "\\b\\d+(?:\\.\\d+)?\\b",
      "name": "constant.numeric.dart"
    },
    "keywords": {
      "match": "\\b(?:abstract|as|assert|async|await|break|case|catch|class|const|continue|default|do|else|enum|extends|false|final|finally|for|if|implements|import|in|is|late|library|mixin|new|null|on|part|required|return|sealed|static|super|switch|this|throw|true|try|typedef|var|void|while|with|yield)\\b",
      "name": "keyword.control.dart"
    },
    "types": {
      "match": "\\b[A-Z][A-Za-z0-9_]*\\b",
      "name": "entity.name.type.dart"
    },
    "punctuation": {
      "match": "[{}\\[\\]();,.]",
      "name": "punctuation.dart"
    }
  }
}
''';

/// VS Code Dark+ 常用配色的精简版。
const String _darkThemeJson = r'''
{
  "settings": [
    { "settings": { "foreground": "#D4D4D4", "background": "#1E1E1E" } },
    { "scope": "comment", "settings": { "foreground": "#6A9955" } },
    { "scope": "string", "settings": { "foreground": "#CE9178" } },
    { "scope": "constant.numeric", "settings": { "foreground": "#B5CEA8" } },
    { "scope": "constant.language", "settings": { "foreground": "#569CD6" } },
    { "scope": "constant.character.escape", "settings": { "foreground": "#D7BA7D" } },
    { "scope": "keyword", "settings": { "foreground": "#C586C0" } },
    { "scope": "entity.name.type", "settings": { "foreground": "#4EC9B0" } },
    { "scope": "meta.annotation", "settings": { "foreground": "#DCDCAA" } },
    { "scope": "punctuation", "settings": { "foreground": "#808080" } }
  ]
}
''';

/// VS Code Light+ 常用配色的精简版。
const String _lightThemeJson = r'''
{
  "settings": [
    { "settings": { "foreground": "#24292F", "background": "#FFFFFF" } },
    { "scope": "comment", "settings": { "foreground": "#6A737D" } },
    { "scope": "string", "settings": { "foreground": "#A31515" } },
    { "scope": "constant.numeric", "settings": { "foreground": "#098658" } },
    { "scope": "constant.language", "settings": { "foreground": "#0000FF" } },
    { "scope": "constant.character.escape", "settings": { "foreground": "#795E26" } },
    { "scope": "keyword", "settings": { "foreground": "#AF00DB" } },
    { "scope": "entity.name.type", "settings": { "foreground": "#267F99" } },
    { "scope": "meta.annotation", "settings": { "foreground": "#795E26" } },
    { "scope": "punctuation", "settings": { "foreground": "#6E7781" } }
  ]
}
''';

class SyntaxHighlightingPage extends StatefulWidget {
  const SyntaxHighlightingPage({super.key});

  @override
  State<SyntaxHighlightingPage> createState() => _SyntaxHighlightingPageState();
}

class _SyntaxHighlightingPageState extends State<SyntaxHighlightingPage> {
  bool _dark = true;
  bool _highlight = true;
  bool _brackets = true;

  /// 每种模式编译一次；grammar 编译是这里的昂贵开销。
  late final TextMateCodeTheme? _darkTheme = _buildTheme(_darkThemeJson);
  late final TextMateCodeTheme? _lightTheme = _buildTheme(_lightThemeJson);

  TextMateCodeTheme? _buildTheme(String themeJson) {
    try {
      return TextMateCodeTheme.fromJson(
        grammarJson: _dartGrammarJson,
        themeJson: themeJson,
        scopeName: 'source.dart',
      );
    } catch (_) {
      // 示例页面不因 grammar 出错而崩溃：退回无高亮形态即可。
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    // 触发懒构建，让编译失败在初始化阶段暴露（并被上面的 try/catch 吞掉）。
    _darkTheme;
    _lightTheme;
  }

  @override
  void dispose() {
    _darkTheme?.dispose();
    _lightTheme?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextMateCodeTheme? tm = _dark ? _darkTheme : _lightTheme;
    final bool highlighting = _highlight && tm != null;

    // 有高亮时，编辑器 chrome 跟着 grammar 主题的底色走；否则用编辑器自带调色板。
    final SemiCodeTheme chrome = highlighting
        ? tm.semiTheme
        : (_dark ? SemiCodeTheme.dark : SemiCodeTheme.light);

    final Color fg = _dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1E);
    final Color muted = _dark ? const Color(0xFF9A9A9A) : const Color(0xFF6B6B6B);

    return ColoredBox(
      color: _dark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Text('Syntax highlighting', style: TextStyle(fontSize: 20, color: fg)),
          const SizedBox(height: 4),
          Text(
            tm == null
                ? 'grammar failed to compile'
                : '手写 Dart grammar + 主题 · 括号对着色 · 滚动条 / 滚轮 / 拖拽选中',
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
                label: 'Highlight',
                value: _highlight,
                dark: _dark,
                onChanged: (bool v) => setState(() => _highlight = v),
              ),
              _Toggle(
                label: 'Brackets',
                value: _brackets,
                dark: _dark,
                onChanged: (bool v) => setState(() => _brackets = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 520,
            child: _Frame(
              color: _dark ? const Color(0xFF333333) : const Color(0xFFE0E0E0),
              child: SemiCodeView(
                text: _dartSample,
                languageId: 'dart',
                theme: chrome,
                highlighter: highlighting ? tm.highlighter : null,
                bracketPairColorization: _brackets,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '注释 · 字符串 · 数字 · 关键字 · 类型 · 注解 · 标点 —— 各 scope 由 TextMate '
            'grammar 匹配，颜色来自上面的 theme。',
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ),
    );
  }
}

/// 一个简单的勾选开关，示例避免依赖 Material。
class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.dark,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final Color fg = dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1E);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: value ? const Color(0xFF0064FA) : const Color(0x00000000),
              border: Border.all(
                color: value
                    ? const Color(0xFF0064FA)
                    : (dark ? const Color(0xFF6B6B6B) : const Color(0xFFC0C0C0)),
              ),
              borderRadius: BorderRadius.circular(3),
            ),
            child: value
                ? const Icon(IconData(0x2713, fontFamily: 'MaterialIcons'),
                    size: 12, color: Color(0xFFFFFFFF))
                : null,
          ),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontSize: 13, color: fg)),
        ],
      ),
    );
  }
}

/// 一像素描边，让编辑器边界在页面底色上可见。
class _Frame extends StatelessWidget {
  const _Frame({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}