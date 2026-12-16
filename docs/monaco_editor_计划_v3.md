# Monaco Editor for Flutter — 续写计划 v3

> **已过时**：本文已被 `monaco_editor_计划_v4.md` 取代（v4 基于对 VS Code / Monaco 源码的逐模块对照，范围和排期更完整）。本文仅保留作历史记录。
>
> 本文取代 `code_editor_方案_v2.md` 的第 4 节路线。v2 的诊断（不搬 DOM、不做双轨、规模预算、先可用后完备）仍然有效；
> 但 v2 写于 "只读查看器" 之前，现在已有 textbuffer / textmate / editor_view / diff 四块基础，
> 需要按**实际代码**重新排期，而不是从 Phase 1 重跑。

## 1. 现状盘点（2026-12-16）

已完成并有测试覆盖：

- `textbuffer/`：piece tree、Document 编辑/撤销重做、装饰、折叠模型、区间树、查找模型（`text_model_search.dart`）。
- `textmate/`：vscode-textmate 9.4.0 移植、Oniguruma 后端、语法注册表、主题、86 例回放语料。
- `editor_view/`：虚拟化行渲染、图层分解、行号栏、选择/光标绘制与键盘导航（方向、Home/End、PageUp/Down、Shift 扩展、Cmd/Ctrl+A）、拖动选择、自动滚动、折行、折叠渲染、括号着色、缩进参考线、滚动条、内置主题、`SyntaxHighlighter`。
- `diff/`：Myers/启发式 diff、`SemiDiffEditor` 只读双栏及内联视图、概览标尺、隐藏未改动区域。
- `SemiCodeView`（只读）与 `MonacoEditorView` 已从 `lib/semi_design_flutter.dart` 导出。

**关键缺口（与 Monaco 的差距按影响排序）**：

1. **没有"可编辑"入口**。没有 `TextInputClient`、IME/composing、剪贴板、撤销与输入合并，也没有任何公开的可编辑 Widget。
2. **没有命令/快捷键层**。导航键直接写在 `monaco_editor_view.dart` 里，几十行 `if (key == ...)`，无法配置、无法扩展，也难测试。
3. **编辑语义缺失**：自动缩进、Tab/Shift+Tab、括号补全与跳过、注释切换、移动/复制行、多光标。
4. **查找替换只有模型**（`text_model_search.dart`），没有 UI、当前匹配/全部匹配高亮、替换单个/全部。
5. **diff 只读**，没有编辑同步、接受/拒绝块。
6. 视图细节：小地图、粘性滚动、当前行/括号匹配高亮、命令面板、转到行、无障碍完整语义未做。
7. 性能：大文件基准散落在各测试里，没有统一的滚动/输入/高亮性能门槛。

结论：**当前产品定位是"高亮查看器 + diff 查看器"，下一步的核心是把它变成编辑器**，不是继续加渲染特性。

## 2. 目标与非目标

### 目标（下一里程碑）

一个单实现的、跨桌面/Web 的**可编辑代码编辑器**，满足：

- 中文 IME 输入正确，组合期间不破坏选区、不错误合并 undo；
- 键盘和鼠标编辑体验接近 Monaco（导航、选择、剪贴板、缩进、注释、注释块、撤销重做）；
- 查找替换可用；
- 10 万行文件滚动与输入保持流畅；
- 现有只读 API（`SemiCodeView`）与 diff 查看器不回归。

### 非目标（本阶段明确不做）

- LSP / 智能补全 / 悬停 / 诊断 / 代码操作；
- 完整 Monarch 语言库（继续走 TextMate 语法 + 主题）；
- 多文档标签页、工作区/文件树；
- 移动端触摸优化（先桌面/Web，保留可扩展性）；
- 完整无障碍（先保证 Semantics 与键盘可达）。

## 3. 架构决策

1. **单一实现**：可编辑能力直接在现有 `MonacoEditorView` / `Document` 上做，不新建第二套编辑器，不引入 `compat`/`engine` 开关。
2. **分层新增**：
   - `editor_controller.dart`（新增，纯 Dart 优先）：持有 `Document`、光标/选区集合、undo 栈、命令执行入口；向 UI 发通知。
   - `input/` 目录（新增）：`TextInputClient` 实现、编辑值 ↔ 模型 diff、IME composing、剪贴板；
   - `commands/`：命令表 + keybinding 表 + context 判断（平台修饰键），替换散落在 Widget 里的按键判断；
   - UI 层只做事件转发与渲染，不直接改文档。
3. **模型保持纯 Dart**：`textbuffer/` 不 import Flutter；新增控制器也尽量不依赖 Flutter，便于单测。
4. **公开入口**：新增可编辑 Widget（建议 `SemiCodeEditor`，与 `SemiCodeView` 并列；是否合并为同一 Widget 的 `readOnly` 开关在 P0 拍板），继续从主 barrel 导出。
5. **测试策略沿 v2**：不录 TS 真值；每个测试对应真实场景；补性能基准。

## 4. 阶段与验收

工期按 1 名熟悉 Flutter 的开发者全职估算，含测试与必要文档，不等于交付承诺。

### P0 — 基线与规格（3–5 天）

- 跑通 `flutter analyze` 与 `flutter test test/monaco`，记录当前基线（耗时、跳过项）；建 `docs/monaco_editor_基线.md`。
- 盘点现有 `MonacoEditorView` 键盘/鼠标逻辑，列出需要迁入命令层的所有键位。
- 写可编辑 Widget 的最小 API 规格：`controller`/`text` 受控 vs 非受控、选区回调、只读、主题、高亮器、`onChanged`、错误与 dispose 语义；参考 Flutter `TextField` 与 Monaco `IStandaloneCodeEditor`。
- 建统一性能基准：10 万行打开、滚动 1000 帧、每帧输入、高亮增量、查找 1 万命中；先记录数字不做优化。
- 决定：`SemiCodeEditor` 新类 vs `SemiCodeView` + `readOnly`；diff 是否下一里程碑纳入编辑。

**验收**：基线可复现；API 规格评审通过；性能基准可一键运行。

### P1 — 可编辑核心（2 周）

- `TextInputClient` 接入：`updateEditingValue`、选区/文本 diff、`setEditingState`、焦点获得/失去。
- IME：composing 区间渲染（下划线）、组合期间延迟写模型、提交时合并为一次 undo。
- 剪贴板：复制/剪切/粘贴（含多行与换行一致性）。用 Flutter `Clipboard`，注意平台差异。
- 编辑命令：插入文本、删除（Backspace/Delete，含单词粒度）、换行、撤销/重做、全选。
- 光标位置与选区在编辑后保持/修正；undo 分组边界（连续输入合并、命令单独成组）。
- 受控 `text` 更新、`Document` 变更监听与重绘；只读路径保持零回归。
- 测试：纯逻辑单元测试 + `testWidgets` 输入事件测试 + IME composing 场景。

**验收**：中文输入法完整可用；连续输入合并为一次 undo；选区替换/删除正确；复制粘贴、撤销重做与 Monaco 行为一致；现有 238 个 editor_view 测试全部通过。

### P2 — 编辑体验（1.5 周）

- 命令/快捷键层落地：方向/Home/End/PageUp/Down、Cmd/Ctrl 组合、可配置映射；迁移现有硬编码按键。
- 自动缩进（回车继承缩进、冒号/括号后加缩进）、Tab/Shift+Tab、保留缩进粘贴（基础版）。
- 括号/引号自动闭合与跳过、成对删除；注释切换（行注释，语言配置提供符号）。
- 移动行（Alt+Up/Down）、复制行（Shift+Alt+Down）、删除行。
- 当前行高亮、括号匹配高亮；转到行（Ctrl/Cmd+G）。
- 测试：每个命令一个用例；快捷键冲突表；平台修饰键矩阵。

**验收**：日常代码编辑肌肉记忆可用；所有编辑命令可经命令接口调用，不再在 Widget 中硬编码。

### P3 — 查找替换 UI（1 周）

- 查找栏浮层：输入、上一个/下一个、匹配计数、大小写/全词/正则开关、Esc 关闭、循环查找。
- 匹配高亮（全部 + 当前）、滚动到当前匹配、选区预填。
- 替换：单个/全部，替换后光标与选区位置合理；零宽/跨行正则边界。
- 复用 `text_model_search.dart`，补"文档变更时匹配失效/重算"。

**验收**：1 万命中文件查找无卡顿；替换后 undo 一次可回退；正则边界用例通过。

### P4 — 多光标与折叠编辑（1–1.5 周，按需）

- 多光标模型（`EditorCursors` 已有多选区基础）：Alt+Click、Ctrl/Cmd+D 选中相同词、列选择基础版；所有编辑命令按光标集合应用并合并 undo。
- 折叠交互：行号栏折叠按钮、快捷键折叠/展开、折叠区编辑行为。
- 若需求不强，本阶段可整体后移，不阻塞 P1–P3 交付。

**验收**：多光标输入/删除/粘贴行为一致；折叠编辑不产生越界位置。

### P5 — Diff 编辑与收尾（1.5–2 周）

- 可编辑 diff：两侧编辑同步、行级重算（增量或防抖）、接受/拒绝块、跳转改动。
- 视图细节按实测缺口补：小地图、粘性滚动、命令面板（可选）。
- Semantics/焦点/快捷键在桌面与 Web 的回归；性能基准纳入 CI 阈值。
- 文档：公开 API 示例页（example 增加可编辑 demo）、README 更新、已知限制。

**验收**：可编辑 diff 的编辑不会丢改动；性能门槛通过；示例可演示全部 P1–P3 能力。

### 建议排期

| 阶段 | 工期 | 累计 |
|---|---|---|
| P0 | 3–5 天 | 1 周 |
| P1 | 2 周 | 3 周 |
| P2 | 1.5 周 | 4.5 周 |
| P3 | 1 周 | 5.5 周 |
| P4（按需） | 1–1.5 周 | 7 周 |
| P5 | 1.5–2 周 | 8.5–9 周 |

**最小可用里程碑 = P0 + P1 + P2**（约 4.5 周）：能编辑、能中文输入、撤销正常、常用快捷键可用。P3 紧随其后。

## 5. 风险与对策

| 风险 | 对策 |
|---|---|
| 桌面/Web IME 行为差异大（组合、按键顺序） | 先写事件级测试与手动清单；把平台差异隔离在 `input/`，模型只收最终编辑 |
| 受控/非受控 API 设计反复 | P0 先写规格并对照 Flutter `TextField` 语义；实现后不改公开语义 |
| 文档变更后选区/折叠/匹配失效 | 统一"编辑 → 校正位置 → 通知"管道，禁止 UI 直接改 Document |
| 性能回归（每次按键重建全量 view model） | P0 建基准，P1 起每次合并都跑阈值；增量失效优先于全量 |
| 范围蔓延（LSP、小地图、移动端） | 本文非目标清单即拒绝依据；P4/P5 按需裁剪 |
| 与 `SemiCodeView` / diff 行为分叉 | 共用 Document/渲染层；只读路径由现有测试锁定 |

## 6. 下一步（本周）

1. 执行 P0：基线、API 规格、性能基准；
2. 拍板 `SemiCodeEditor` 的公开入口与受控语义；
3. 建 `editor_controller.dart` + `input/` 骨架，先打通"键盘输入 → Document → 重绘"最窄纵切，再接 IME。
