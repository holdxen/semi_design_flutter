# Monaco 对拍状态

> 最后更新：2026-12-16（M0–M7 完成，M8 进行中；自动清单见 `options.md`/`commands.md`/`contribs.md`/`view_parts.md`/`providers.md`/`standalone_api.md`）。
> 本表于 M8 按实际代码重新校准；逐条 backlog 与验收证据以 `docs/monaco_parity/gaps.md`（当前 **76 verified / 0 in_progress / 2 open**）为准。
> 上游基线：VS Code `bfbf12b35b9`（1.148.0）/ monaco-editor `85549d05`（0.57.0）。

## 里程碑

| 里程碑 | 状态 | 证据 |
|---|---|---|
| M0 基线/清单/参考快照 | 完成 | `reference/`、`tool/monaco_parity/`、baseline 测试 |
| M1 主题与默认外观 | 完成 | G-1.x verified；`reference_defaults_test`、主题测试 |
| M2 完整主题系统 | 完成 | 4 主题、431 色表、`MonacoThemes.defineTheme/setTheme` |
| M3 几何/字体/滚动 | 完成 | 字宽/行高/gutter/滚动条/minimap/缩进参考线/wrap/rulers/zoom |
| M4 编辑行为 | 完成 | 自动闭合/缩进、多光标、剪贴板、IME preedit、snippet、注释/行操作 |
| M5 命令/键位/上下文 | 完成 | KeyChord、默认核心键位、列选、Alt+点击、when 上下文与只读 |
| M6 鼠标/滚动/触摸/焦点 | 完成 | 触摸滚动、按下即定位、拖放、边缘自动滚动、滚轮、minimap、ruler、滚动通知 |
| M7 浮层/语言 UI | 完成 | Find、Suggest、Picker、Code Action/Rename、Hover/Signature、InlineCompletion、Diff、折叠/颜色/链接、a11y、InlayHint/CodeLens（含 §8 例外） |
| M8 选项与公开 API | 进行中 | 180-key 注册表（58 implemented / 122 explicit exceptions）、值域/zoom/tabSize、readOnly/aria、standalone facade 38 导出、options 0 diff、API smoke；待：G-7.2 收尾、G-7.5 文档/CHANGELOG |
| M9 回归/性能/发布 | 部分 | 全量测试/CI/benchmark/options 0 diff/漂移检查/发布材料已完成；真实设备矩阵与 IME 手测未执行（人工项） |

## 能力状态（按实际代码）

| 领域 | 状态 | 说明 / 已知例外 |
|---|---|---|
| 文本模型/piece tree/undo | 已支持 | 最小 diff、undo 分组/恢复选区 |
| 多光标/列选/smart select | 已支持 | Alt/Ctrl 修饰键可配；列选按 model column；触摸长按/手柄未实现 |
| 输入桥/IME/clipboard | 部分 | 单光标 IME preedit 暂存；多光标 composition 即时分发；真实设备矩阵未跑 |
| 命令/键位/context key | 部分 | 核心键位/KeyChord/when 完整子集；379 条全量快照与 F1/F5 等留待后续校准 |
| 编辑行为 | 已支持 | 自动闭合/缩进/overtype/surround、注释、行/词操作、snippet；拖拽文本无 ghost/边缘滚动 |
| 查找/替换 | 已支持 | 419 宽/替换折叠/Ctrl+H、Alt+Enter 全选、Enter/全部替换、多选区范围、独立历史、无结果红色；选项快捷键未做 |
| Suggest | 已支持 | 虚拟列表/上下翻转/详情侧栏/range/commit/filterText/Enter 策略/触发字符；部分 suggest.* 选项为显式例外 |
| Hover/Signature | 已支持 | hover 多 provider/翻转/交互/延迟关闭；Ctrl+Shift+Space、重载切换、参数文档 |
| Picker/Code Action/Rename | 已支持 | 单结果直达/过滤/空态/分组/disabled/preferred/command；Rename prepare/preview/校验；无 peek |
| 浮层可访问性 | 部分 | 按钮/菜单/行语义与焦点环、输入框 focusBorder；列表 Tab 逐项焦点未做 |
| InlayHint | 已支持（有例外） | 注入行文本占位/列映射/主题色；折行续行不注入 |
| CodeLens | 已支持（有例外） | resolveCodeLens；顶部 lens 条展示，未实现按行 view zone |
| 文档颜色/链接 | 部分 | 色块+下划线、链接 tooltip/悬停高亮；取色器为 §8 例外 |
| InlineCompletion | 已支持 | range/filterText/部分接受；IME 组合输入未单独覆盖 |
| Diff | 部分 | 只读 SemiDiffEditor 完整；EditableDiff 支持导航/采用/隐藏未变更/对齐预览，编辑态无 spacer |
| 折叠/括号 | 部分 | gutter 折叠控件、宿主 `foldingRegions`；无内置折叠 provider；括号匹配高亮/彩虹着色 |
| 选项体系 | 部分 | 180 key 全部注册/默认值对齐；58 行为接入、122 显式例外（见 `options_matrix.md`） |
| 公开 API / standalone | 部分 | barrel、controller、widgets、语言服务、38 导出 facade、API smoke；`createWebWorker`/`colorizeElement` 显式 UnsupportedError |

## 已知限制与 §8 例外

- 颜色取色器未实现（仅色块/下划线）；折叠区域由宿主 `foldingRegions` 提供。
- CodeLens 以顶部 lens 条展示，不实现按行 `CodeLensViewZone`；InlayHint 折行续行不注入。
- EditableDiff 编辑态无 spacer；触摸长按/选区手柄、pen 选字未实现；真实设备 IME 矩阵未执行。
- 默认键位仅核心子集，未与 379 条快照做全量 diff；F1/F5 等占位键位待补。
- 122 个选项为显式例外，不静默忽略；可通过 `extraOptions` 存取并在 `optionValue`/矩阵中查看。
