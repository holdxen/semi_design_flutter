<!--
This README describes the package. If you publish this package to pub.dev,
this README's contents appear on the landing page for your package.

For information about how to write a good package README, see the guide for
[writing package pages](https://dart.dev/tools/pub/writing-package-pages).

For general information about developing packages, see the Dart guide for
[creating packages](https://dart.dev/guides/libraries/create-packages)
and the Flutter guide for
[developing packages and plugins](https://flutter.dev/to/develop-packages).
-->

TODO: Put a short description of the package here that helps potential users
know whether this package might be useful for them.

## Features

TODO: List what your package can do. Maybe include images, gifs, or videos.

## Getting started

TODO: List prerequisites and provide or point to information on how to
start using the package.

## Usage

TODO: Include short and useful examples for package users. Add longer examples
to `/example` folder.

```dart
const like = 'sample';
```


## Monaco 编辑器模块

本包内含一个纯 Dart 的 Monaco 风格编辑内核与 Flutter 视图：

- `SemiCodeEditor`：可编辑代码编辑器（输入桥/IME、撤销重做、多光标、查找替换、注释/缩进、自动闭合、折叠、minimap、sticky scroll、rulers、右键菜单、goto line、rename、code action、snippet 等）。
- `SemiCodeView`：只读代码查看器，与编辑器共享模型/渲染管线。
- `SemiDiffEditor`：只读并排/内联 diff；`EditableDiffEditor`：基础双 controller 可编辑 diff。
- 示例页：example 的 `codeEditor`、`codeEditorLanguage`、`diffEditor`、`editableDiff`。
- 语言平台：`LanguageFeatureRegistry`、hover、completion/suggest、signature help、snippet、definition/reference、symbol picker、rename、formatDocument/formatSelection、code action、marker、semantic tokens、inlay hints、inline completion、links、document color、code lens 等 provider/service。

公开 API 从 `package:semi_design_flutter/monaco_editor.dart` 导入。详细进度、架构决策与限制见 `docs/monaco_editor_计划_v4.md`、`docs/monaco_editor_api.md`、`docs/monaco_editor_baseline.md`。

已知限制：真实 macOS/Web IME 仍建议在 example 中手动验证；可编辑 diff 尚未具备 spacer/接受拒绝/隐藏未变更区域；markdown hover、部分 language provider 渲染与 LSP 适配器未完成。


### 快速使用

```dart
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

final MonacoEditorController controller =
    MonacoEditorController(text: 'void main() {}', languageId: 'dart');
final CompletionService completion = CompletionService();
final HoverService hover = HoverService();
final MarkerService markers = MarkerService();

SemiCodeEditor(
  controller: controller,
  completionService: completion, // 可选
  hoverService: hover,           // 可选
  markers: markers,              // 可选
);

// 宿主拥有 controller 时，记得在页面销毁时 dispose。
```

Web 示例构建可通过 `tool/build_example_web.sh` 执行（当前示例依赖存在 icon tree-shaking 兼容问题）。

更多说明见 [docs/monaco_editor_api.md](docs/monaco_editor_api.md) 与 [docs/monaco_editor_ime_checklist.md](docs/monaco_editor_ime_checklist.md)。

## Additional information

TODO: Tell users more about the package: where to find more information, how to
contribute to the package, how to file issues, what response they can expect
from the package authors, and more.
