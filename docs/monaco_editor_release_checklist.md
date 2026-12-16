# Monaco 编辑器发布检查清单（M11 进行中）

> 更新：2026-12
> 测试基线：`flutter test test/monaco` = 991 passed / 118 skipped / 0 failed
> 分析：`flutter analyze lib/src/monaco test/monaco` = 0 errors（3 warnings、81 infos 为历史）

## 已满足

- [x] 核心编辑：输入桥、IME composition、剪贴板、撤销重做、多光标、查找替换
- [x] 视图：折叠、minimap、sticky scroll、rulers、glyph margin、placeholder、右键菜单、goto line
- [x] 语言平台基础：provider registry、hover、completion/suggest、signature、snippet、markers、inline completion
- [x] 导航与操作：definition/reference/symbol/workspace symbol picker、rename、formatDocument/formatSelection、code action
- [x] M10 基础渲染：semantic tokens 文本/下划线、inlay hints、document color、code lens、document links
- [x] M11 基础：`registerCommand`、`extraKeybindings`、`Monaco` standalone facade、语言服务示例页、基础 `EditableDiffEditor`
- [x] barrel 导出：controller/options/widgets/language services/commands/keybindings/diff/models
- [x] public API smoke 测试（`test/monaco/public_api_test.dart`）
- [x] 性能基准：100k 行 identity 增量路径单次更新 47.09ms → 0.13ms

## 仍需完成 / 发布前处理

- [ ] 真实 macOS/Web IME 手测与平台差异矩阵（example `codeEditor`；清单见 docs/monaco_editor_ime_checklist.md）
- [ ] `EditableDiffEditor`：spacer 行（已支持 hunk 导航/采用、全部采用、行内采用按钮、hideUnchangedRegions 折叠）
- [ ] M10 细节：view zone/block decoration、inlay hint 布局占位、inline completion 回退、semantic tokens 增量/修饰符
- [ ] M6 细节：view zone、block decoration、完整右键菜单项
- [ ] hover markdown 渲染、completion 触发字符/完整图标、snippet mirror/transform
- [x] 公开 API 扩展导出与 API 文档公开扩展点校对
- [ ] changelog 最终整理
- [x] benchmark 回归阈值断言（benchmark/monaco_benchmark_test.dart）
- [x] 本地/CI 验证脚本 `tool/monaco_ci.sh`（test/analyze/benchmark）
- [ ] 可选：LSP adapter、multi-diff

## 命令

```bash
flutter test test/monaco
flutter analyze --no-fatal-warnings --no-fatal-infos lib/src/monaco test/monaco
flutter test benchmark/monaco_benchmark_test.dart
```
