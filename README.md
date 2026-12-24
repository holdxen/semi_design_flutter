# Semi Design Flutter

基于 [Semi Design](https://semi.design/) 设计体系的 Flutter 组件库，并内置对标 [Monaco Editor](https://microsoft.github.io/monaco-editor/) 的代码编辑器。编辑器使用 Dart 内核与 Flutter 视图实现，不依赖 WebView 或 JS 运行时。

> **项目状态**：当前版本 `0.1.0`，仍在持续移植与行为对齐，**尚未发布到 pub.dev**。仓库中已有大量可用组件和编辑器能力，但部分组件、选项和行为仍与上游存在差异；“已实现”不等于“已验证等价”。选型或升级前，请查看 [Monaco 对齐状态](docs/monaco_parity/status.md)、[Monaco API 与已知例外](docs/monaco_editor_api.md) 和具体组件文档。

## 特性

- **Semi Design 组件**：提供 Button、Input、Select、DatePicker、Form、Tabs、Navigation、Modal、Toast、Tooltip、Tree、Transfer、Upload 等常用组件。
- **应用壳、主题和本地化**：`SemiApp` 直接基于 `WidgetsApp`，无需 `MaterialApp`/`Scaffold`；`SemiThemeData` 提供亮/暗主题、token 与组件级主题覆盖；`SemiLocalizations` 内置 57 个 locale。
- **数据表格**：`SemiDataEditor` / `SemiDataGrid` 提供画布渲染、虚拟滚动、冻结行列、分组表头、选区、键盘导航、编辑浮层与剪贴板。
- **Monaco 风格编辑器**：`SemiCodeEditor`、`SemiCodeView` 和只读 `SemiDiffEditor` 覆盖编辑、查看与差异对比场景，支持 TextMate 语法高亮和可插拔的语言服务。

## 环境要求

- Flutter `>= 3.41.0`
- Dart `^3.13.5`

## 安装

包尚未发布到 pub.dev，请先在 `pubspec.yaml` 中通过 Git 引入：

```yaml
dependencies:
  semi_design_flutter:
    git:
      url: https://github.com/holdxen/semi_design_flutter.git
      ref: main
```

然后运行：

```sh
flutter pub get
```

本地联调时可将 Git 依赖换成 `path: ../semi_design_flutter`；生产环境建议将 `ref` 固定到具体 commit。

## 快速开始

`semi_design_flutter.dart` 导出组件、主题和本地化。下面的应用不需要 `MaterialApp`：

```dart
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  runApp(
    const SemiApp(
      title: 'Semi Design Flutter',
      themeMode: SemiThemeMode.system,
      home: DemoPage(),
    ),
  );
}

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          const SemiTitle('Hello, Semi Design'),
          SemiButton(
            '点击了 $_count 次',
            type: SemiButtonType.primary,
            variant: SemiButtonVariant.solid,
            onPressed: () => setState(() => _count += 1),
          ),
        ],
      ),
    );
  }
}
```

## Monaco 风格编辑器

编辑器的主入口是 `package:semi_design_flutter/monaco_editor.dart`，它导出控制器、选项、命令/键位、语言服务、编辑/查看/Diff Widget 和 `Monaco` standalone facade。

```dart
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

class CodeEditorExample extends StatefulWidget {
  const CodeEditorExample({super.key});

  @override
  State<CodeEditorExample> createState() => _CodeEditorExampleState();
}

class _CodeEditorExampleState extends State<CodeEditorExample> {
  late final MonacoEditorController _controller;

  @override
  void initState() {
    super.initState();
    _controller = MonacoEditorController(
      text: 'void main() {\n  print("Hello, Monaco!");\n}\n',
      languageId: 'dart',
      options: MonacoEditorOptions(
        fontSize: 14,
        wordWrap: MonacoWordWrap.on,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 360,
      child: SemiCodeEditor(controller: _controller),
    );
  }
}
```

`SemiCodeEditor` 需要位于有明确约束的布局中。由宿主创建并传入的 `controller` 由宿主负责 `dispose()`；不传 `controller` 时，Widget 会创建并管理自己的控制器。

`SemiCodeEditor` 提供输入/IME、撤销重做、多光标/列选、查找替换、自动闭合/缩进、折叠、minimap、sticky scroll、rulers、右键菜单、goto line、rename、code action 和 snippet 等编辑能力，并可接入 `CompletionService`、`HoverService`、`DefinitionService`、`RenameService`、`CodeActionService`、`InlayHintService`、`SemanticTokensService` 等语言服务。另有只读的 `SemiCodeView` 和 `SemiDiffEditor`（并排/内联）。

完整能力、公共 API 和已知例外见 [Monaco Editor API](docs/monaco_editor_api.md)；选项支持情况见 [选项矩阵](docs/monaco_parity/options_matrix.md)。

## 运行示例

`example/` 是完整的组件画廊，包含组件页面、亮暗主题切换、`SemiDataEditor` 数据表格，以及 `SemiCodeView`、`SemiCodeEditor`、`SemiDiffEditor` 和语言服务示例：

```sh
cd example
flutter pub get
flutter run
```

按提示选择目标设备。Web 运行需加 `--no-tree-shake-icons`，以绕过 example 依赖中的 CupertinoIcons 图标 tree-shaking 问题：

```sh
cd example
flutter run -d chrome --no-tree-shake-icons
```

## 文档

| 内容 | 入口 |
| --- | --- |
| 组件文档 | [docs/](docs/)（例如 [SemiApp](docs/semi_app.md)、[SemiButton](docs/semi_button.md)、[SemiForm](docs/semi_form.md)） |
| Monaco 编辑器 API、能力与例外 | [Monaco Editor API](docs/monaco_editor_api.md) |
| Monaco 对齐进度与剩余差异 | [对齐状态](docs/monaco_parity/status.md)、[剩余差异](docs/monaco_upstream_remaining_diff.md)、[阶段 2 backlog](docs/monaco_parity/phase2_backlog.md) |
| Monaco 选项支持矩阵 | [选项矩阵](docs/monaco_parity/options_matrix.md) |
| 从 0.0.1 升级 | [迁移指南](docs/monaco_editor_migration.md) |
| 数据表格与 Glide Data Grid 对照 | [功能对照](docs/semi_data_grid_glide_parity.md) |
| 版本变更 | [CHANGELOG](CHANGELOG.md) |

## 已知限制

- 本项目仍处于移植阶段，并非 Semi Design React 或 Monaco Editor 的完整等价实现，也尚未移植全部 Semi 组件。
- Monaco 模块的真实设备 IME 矩阵尚未执行；触摸长按/选区手柄、颜色取色器、CodeLens 按行 view zone、InlayHint 折行续行注入和 LSP 适配器尚未完成。`SemiDiffEditor` 目前为只读，部分 editor option 被列为显式例外。
- `example` 的 Web 构建需要 `--no-tree-shake-icons`。

完整列表和逐项说明请以 [Monaco Editor API](docs/monaco_editor_api.md) 及各组件文档为准。

## 开发与测试

在仓库根目录运行：

```sh
flutter pub get
flutter analyze
flutter test
flutter test test/monaco
```

## 参与贡献

欢迎通过 [Issues](https://github.com/holdxen/semi_design_flutter/issues) 反馈问题，或提交 Pull Request。

1. 提交 issue 前先搜索是否已有相同问题，并附上最小复现、Flutter/Dart 版本和运行平台。
2. 行为改动请补充相应测试，并运行 `flutter analyze` 及相关测试；Monaco 相关改动请运行 `flutter test test/monaco`。
3. 用户可见的能力或行为变化请同步更新对应文档和 [CHANGELOG](CHANGELOG.md)。
