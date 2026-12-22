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

> **移植状态提示：** 独立审计见 [PORTING_AUDIT.md](PORTING_AUDIT.md) 与
> [PORTING_MONACO_MANIFEST.json](PORTING_MONACO_MANIFEST.json)。Monaco 专项 86 条
> （84 条行为项 + 2 条 support 库存项）中目前
> 29 条 VERIFIED（含 Upstream 行为参考测试；2026-12-16 确认：不要求 JS API 形状兼容；
> 但功能/行为等价仍需验收）；
> 本节的“支持/提供”只说明存在对应实现，不代表与 Upstream 行为等价。
> 后续补齐与验收计划见 [MONACO_GAP_CLOSURE_PLAN.md](MONACO_GAP_CLOSURE_PLAN.md)。

本包内含一个纯 Dart 的 Monaco 风格编辑内核与 Flutter 视图：

- `SemiCodeEditor`：可编辑代码编辑器（输入桥/IME、撤销重做、多光标/列选、查找替换、注释/缩进、自动闭合、折叠、minimap、sticky scroll、rulers、右键菜单、goto line、rename、code action、snippet、hover/suggest/signature、CodeLens/InlayHint/颜色/链接等）。
- `SemiCodeView`：只读代码查看器，与编辑器共享模型/渲染管线。
- `SemiDiffEditor`：只读并排/内联 diff（可编辑 diff 组件已移除，原因见 CHANGELOG）。
- Diff editor 维护约定：以后只更新维护 `SemiDiffEditor`；上游没有 `EditableDiffEditor`（可编辑性只是 `readOnly` / `originalEditable` 选项），只有上游确实存在其他独立 diff 组件（如 `MultiDiffEditorWidget`）时才新增对应实现。详见 [AGENTS.md](AGENTS.md)。
- 示例页：example 的 `codeEditor`、`codeEditorLanguage`、`diffEditor`。
- 语言平台：`LanguageFeatureRegistry`、hover、completion/suggest、signature help、snippet、definition/reference、symbol picker、rename、formatDocument/formatSelection、code action、marker、semantic tokens、inlay hints、inline completion、links、document color、code lens 等 provider/service。
- 选项：`MonacoEditorOptions` 对 180 个上游 editor option key 建注册表（`monacoOptionSpecs` 实测 82 implemented / 17 partial / 81 explicitException；另有 7 个模型/派生 key：4 implemented / 1 partial / 2 explicitException，以及 2 个 standalone config key：1 implemented / 1 partial / 0 explicitException，合计 189 specs：87 implemented / 19 partial / 83 explicitException；见 `docs/monaco_parity/options_matrix.md`），支持值域校验、`optionValue` 上游形态映射与 `extraOptions`。`implemented` 不等于行为等价，详见审计。
- 公开 API：`Monaco` standalone facade 以 Dart 方法提供 standalone API 的一部分（模型/编辑器/diff/命令/键位/主题/markers/tokenize/colorize/openers/事件）。API 形状兼容不是验收目标（用户 2026-12-16 确认），但功能等价尚未验证。

公开 API 从 `package:semi_design_flutter/monaco_editor.dart` 导入。审计清单见 `PORTING_MONACO_MANIFEST.json`；当前 API 文档见 `docs/monaco_editor_api.md`；历史对拍记录见 `docs/monaco_parity/gaps.md`、`docs/monaco_parity/status.md`、`docs/monaco_parity/options_matrix.md`（这些记录不是本轮审计结论）。

已知限制：真实 macOS/Windows/Linux/Android/iOS/Web IME 设备矩阵仍未执行；EditableDiff 编辑态尚无 spacer 行；颜色取色器、CodeLens 按行 view zone、InlayHint 折行续行注入、触摸长按/选区手柄未实现；LSP 适配器未提供；详见 `docs/monaco_editor_api.md` §9 与计划 §8。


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

更多说明见 [docs/monaco_editor_api.md](docs/monaco_editor_api.md)、[docs/monaco_editor_migration.md](docs/monaco_editor_migration.md)、[docs/monaco_parity/status.md](docs/monaco_parity/status.md) 与 [docs/monaco_editor_ime_checklist.md](docs/monaco_editor_ime_checklist.md)。

## Additional information

TODO: Tell users more about the package: where to find more information, how to
contribute to the package, how to file issues, what response they can expect
from the package authors, and more.
