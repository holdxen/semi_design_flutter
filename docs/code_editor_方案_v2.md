# Monaco Editor for Flutter — 方案 v2

> v1 已全部删除。本文先诊断 v1 为什么失败，再给出 v2 的架构与阶段。
> v1 的完整代码在提交 `1c57f3f15`，可作为代码参考，但**架构不可复用**。

---

## 1. v1 为什么失败

### 1.1 规模失控

| 项目 | 规模 |
|---|---|
| 移植引擎（`lib/src/monaco`） | 1661 文件 / **57.5 万行** |
| 组件层（`lib/monaco_flutter`） | 73 文件 / 1 万行 |
| 真值录制工具（`tool/ts2dart`） | 2103 文件 |
| 测试 | 976 文件 |

57.5 万行里，**大部分是 DOM 渲染代码**（`view.ts`、`textAreaEditContext`、`listWidget`、`minimap` 的 canvas 绘制…），而 Flutter 完全不需要这些——Flutter 有 `TextPainter`、`Canvas`、`Widget` 树。

### 1.2 双轨陷阱：引擎从未真正上线

v1 建了 `EngineAdoption { compat, hybrid, engine }` 开关，默认 `compat`。结果是：

- 组件层（自建）和引擎层（移植）**各有一套完整实现**
- 966 个引擎测试全绿，但默认路径根本不走引擎
- 切换默认值时 32 个测试失败、耗时从 2:52 涨到 12:50
- 最终结论：**"默认值保持 compat"** —— 等于引擎白写

这是 v1 最根本的错误：**同时维护两份实现，且没有强制任何一份下线**。

### 1.3 移植 ≠ 适配

1:1 移植要求「不改结构、不改命名、不改算法」。但 TypeScript 的很多设计是**为浏览器 DOM 服务的**：

- `ViewModel` 用 `late final` 字段，Dart 里重入就炸（v1 踩了 2 次）
- `Range`/`Position` 是结构类型的隐式契约，Dart 没有结构类型（v1 踩了 1 次）
- 稀疏数组返回 `undefined`，Dart 抛 `RangeError`（v1 踩了 1 次）
- `||` vs `??`、`!!x` vs `x != null` 等 JS 语义（v1 踩了多次）

每次都是一样的模式：**移植忠实 → Dart 语义不等价 → 运行时炸 → 打补丁**。补丁越多，越偏离「1:1」。

### 1.4 测试策略投入产出失衡

v1 用「真值回放」：录真实 TS 执行结果 → 用 Dart 重放。这确实抓出了 12+ 个真实缺陷，但代价是 976 个测试文件、2103 个录制工具文件。

更严重的是：**这些测试验证的是「移植是否忠实」，而不是「编辑器是否好用」**。当产品需求是「一个好的 Flutter 代码编辑器」时，这个方向本身就有偏差。

### 1.5 最终形态不可用

即便投入如此，v1 结束时：

- 多光标迁移尝试 2 次，都失败
- IME 未接管
- Diff 双栏未接管
- 渲染层仍是组件层自建，引擎的 `ViewModel` 只被用来读行数

---

## 2. v2 的核心判断

### 2.1 不要移植，要建造

**Monaco 的真正价值是几个算法，不是它的渲染架构。**

| Monaco 的东西 | v2 是否采用 | 理由 |
|---|---|---|
| 文本缓冲区（PieceTree） | **借鉴** | 增量编辑 + 行索引，算法扎实 |
| Monarch 语法高亮 | **借鉴** | 状态机 + 正则，设计好 |
| 换行算法（`MonospaceLineBreaksComputer`） | **借鉴** | 断词规则与列映射 |
| Diff（Myers + pretty-diff） | **借鉴** | 现成算法 |
| `ViewModel` / `LinesLayout` | ❌ 不用 | 为 DOM 服务的间接层 |
| `View` / `RenderLine` / `DOM` 层 | ❌ 不用 | Flutter 有自己的渲染管线 |
| `CursorCollection` / `CursorsController` | ❌ 不用 | 为浏览器事件模型设计 |
| DI / `IInstantiationService` | ❌ 不用 | Flutter 有 Widget/InheritedWidget |
| 命令与 keybinding 注册表 | **简化借鉴** | 只保留命令表，不要 DI |

### 2.2 先评估现成包

**在写第一行代码之前，必须先评估现成方案。** 这是 v1 最大的资源浪费——花了几周重建一个已有开源实现。

候选（按优先级）：

| 包 | 特点 | 评估要点 |
|---|---|---|
| `re_editor` | 纯 Dart，支持代码编辑、语法高亮、查找 | 覆盖度、性能、可定制性 |
| `flutter_code_editor` | 包装 `highlight`,支持只读高亮 | 更像高亮查看器而非编辑器 |
| `code_text_field` | 简单，基于 `highlight` | 功能太少，参考价值有限 |
| `super_editor` | 富文本编辑框架 | 偏富文本，代码场景需裁剪 |

**决策规则**：
1. 若某个包覆盖 ≥ 70% 需求 → **直接用**，不足部分用扩展/PR 补齐
2. 若覆盖 40–70% → **fork**，改动量 < 自建
3. 若 < 40% → 自建，但**只建缺的那部分**

这一阶段产出：一份评估报告 + 一个 spike（每个候选包跑同一个 demo：10 万行文件、中文输入、语法高亮、查找）。

### 2.3 单一实现，无开关

**v2 不允许任何「双轨」设计。**

- 不建 `EngineAdoption`
- 不保留「旧实现」作为 fallback
- 新功能直接替换，不留并行路径

如果某个改动风险大，用**功能开关（feature flag）控制默认值**，但**只有一份代码**。

### 2.4 规模预算

| 层 | 预算 | 说明 |
|---|---|---|
| 文本缓冲 | 1.5–2K 行 | Piece tree 或 rope + 行索引 |
| 渲染 | 2–3K 行 | 虚拟化 + 行缓存 + 装饰层 |
| 输入 | 1.5–2K 行 | IME + 键盘 + 剪贴板 |
| 高亮 | 1.5–2K 行 | Monarch 风格状态机 |
| 查找/替换 | 1K 行 | |
| 折叠 / 多光标 | 1.5K 行 | |
| 公共 API / 控制器 | 1–1.5K 行 | |
| **合计** | **10–14K 行** | 对比 v1 的 58.5 万行 |

**硬约束**：任何单文件超过 1500 行，先拆分再继续。

---

## 3. v2 架构

### 3.1 分层

```
┌─────────────────────────────────────┐
│  MonacoEditor (Widget)              │  ← 唯一对外入口
├─────────────────────────────────────┤
│  MonacoEditorController             │  ← 状态 + 命令，ChangeNotifier
├─────────────────────────────────────┤
│  Document          Selection        │  ← 纯数据
│  (buffer+lines)    (ranges)         │
├─────────────────────────────────────┤
│  LineLayoutCache   DecorationModel  │  ← 派生状态
├─────────────────────────────────────┤
│  TextPainter / Canvas               │  ← Flutter 原生
└─────────────────────────────────────┘
```

**关键约束**：`Document` 及以上不 import `package:flutter`。这让核心逻辑可以纯 Dart 单测，不依赖 widget 测试。

### 3.2 文本缓冲

```
Document
├── PieceTree            // 不可变片段 + 新增文本
├── LineIndex            // 行首偏移的前缀和，O(log n) 的 offset↔line
└── version              // 单调递增，供缓存失效
```

**为什么用 piece tree**：编辑大文件时不用整体重建。但如果第一版只支持 < 1MB 文件，**先用 `String` + `LineIndex` 也够**，piece tree 作为第二阶段优化。

> v1 教训：不要在能跑之前先优化。

### 3.3 渲染

**核心：不用 `Text` widget 列表，用一个 `CustomPainter` + 逐行 `TextPainter` 缓存。**

```
RenderMonacoEditor (RenderBox)
├── 可见行窗口计算（scroll → firstLine/lastLine）
├── 每行 TextPainter（LRU 缓存，key = line + version + style）
├── 装饰层（背景色、下划线、行内标记）
├── 选择/光标层
└── 行号栏
```

**为什么不用 `ListView` + `Text`**：
- `ListView` 的 item 复用与滚动同步开销大
- 代码编辑器需要**像素级**控制（光标位置、装饰对齐、折行偏移）
- Monaco 的整个 `View` 层就是为了这个，v2 用 `CustomPainter` 直接做，不引入中间层

**文字测量**：用 `TextPainter.layout()`，缓存 `LineMetrics`。不要自己实现 shaping。

### 3.4 输入

```
MonacoTextInput (Widget)
└── TextInputClient 实现
    ├── updateEditingValue → diff → Document 编辑
    ├── composing range 跟踪 → 合并 undo
    └── 键盘事件 → 命令表
```

**不接管浏览器事件模型**，直接用 Flutter 的 `TextInputClient`。v1 的组件层这部分其实做对了（`text_input_bridge.dart` + `editing_value_diff.dart`），可以复用思路。

### 3.5 高亮

```
MonarchTokenizer
├── LanguageDefinition (tokenizer 规则)
├── StateStack (跨行状态)
└── Token[] per line
```

**借鉴 Monarch 的状态机设计**，但用 Dart 的 `RegExp` 直接实现，不移植 Monaco 的 `monarchCompile`（那是为动态注入语言设计的）。

### 3.6 命令与快捷键

```dart
class Command {
  final String id;
  final bool Function(EditorContext) canRun;
  final void Function(EditorContext) run;
}

class Keybinding {
  final KeySet keys;
  final String command;
  final String? when;   // context key 表达式
}
```

**保留命令表 + keybinding 表**，去掉 Monaco 的 `Registry` / `InstantiationService`。用 `EditorContext`（含 controller + 视口信息）作为唯一的执行上下文。

---

## 4. 阶段划分

每个阶段**必须可交付**：能跑、能用、有测试。

### Phase 0 — 选型（3–5 天）

**产出**：
- `docs/monaco_editor_选型报告.md`：现有包的能力矩阵
- 每个候选包跑同一个 demo：10 万行文件滚动、中文 IME、语法高亮、查找
- **决策**：用 / fork / 自建

**这是唯一可以先不做代码的阶段，也是最重要的一阶段。**

### Phase 1 — 文档与渲染（1.5 周）

**产出**：只读代码查看器

- `Document`：`String` + `LineIndex`，offset↔position 双向换算
- `RenderMonacoEditor`：虚拟化 + 行缓存 + 滚动
- 行号栏、当前行高亮
- 选择范围渲染（不可编辑）

**验收**：10 万行文件滚动 60fps；行号与内容对齐；窗口缩放正确。

### Phase 2 — 编辑（2 周）

**产出**：可用的编辑器

- `TextInputClient` 接入 + IME 组合状态
- 光标绘制 / 闪烁 / 移动
- 键盘命令：方向、Home/End、PageUp/Down、选择扩展
- 撤销重做（命令合并）
- 剪贴板

**验收**：中文输入法完整工作；连续输入合并成一个 undo；选区替换正确。

### Phase 3 — 高亮与主题（1.5 周）

**产出**：带语法高亮的编辑器

- `MonarchTokenizer` + 状态栈
- 内置 3–5 种语言定义（dart / json / js / md / sql）
- 主题系统（token → 颜色）

**验收**：大文件高亮不卡；跨行注释/字符串状态正确。

### Phase 4 — 查找替换（1 周）

- 查找栏 UI
- 大小写 / 全词 / 正则
- 高亮所有匹配 + 当前匹配
- 替换单个 / 全部

**验收**：正则跨行匹配正确；替换后光标位置合理。

### Phase 5 — 进阶（2–3 周，按需）

按实际需求挑，不要全做：

- 折叠（缩进/括号）
- 多光标
- 自动缩进 / 括号补全
- 搜索替换的正则分组
- Diff 视图

**验收**：每项独立的 demo + 测试。

### 总计

| 阶段 | 工期 |
|---|---|
| Phase 0 选型 | 3–5 天 |
| Phase 1 渲染 | 1.5 周 |
| Phase 2 编辑 | 2 周 |
| Phase 3 高亮 | 1.5 周 |
| Phase 4 查找 | 1 周 |
| Phase 5 进阶 | 2–3 周（可选） |
| **核心（0–4）** | **6–7 周** |
| **含进阶** | **8–10 周** |

对比 v1 的：**57.5 万行 + 数月 + 最终不可用**。

---

## 5. 测试策略

### 5.1 三层

| 层 | 方式 | 数量级 |
|---|---|---|
| 纯逻辑（`Document` / 命令 / tokenizer） | 普通 `test()`，无 widget | 200–300 |
| 渲染 | `testWidgets` + 断言绘制记录（`_RecordingCanvas`） | 30–50 |
| 端到端场景 | golden 文件（截图对比） | 10–15 |

### 5.2 不做的事

- ❌ **不录 TS 真值**。v1 的 `tool/ts2dart` 投入 2103 文件，产出的是「移植是否忠实」的证明，不是「编辑器是否好用」的证明。
- ❌ **不为假想的场景写测试**。v1 写了 976 个测试文件，覆盖大量用户永远不会遇到的路径。
- ✅ **每个测试对应一个真实需求或一个真实 bug**。

### 5.3 性能测试要有

```
test('100k lines scroll at 60fps')
test('typing does not re-layout the whole document')
test('highlighting is incremental per line')
```

v1 完全没有性能测试——这正是「双轨默认切不动」的原因之一（切了之后耗时涨 4.5 倍，但没人提前发现）。

---

## 6. 明确的非目标

以下**v2 不做**，写下来是为了拒绝需求时有所依据：

- ❌ 完整 Monarch 语言定义库（200+ 语言）
- ❌ LSP / 智能补全 / 悬停提示（作为后续独立项目）
- ❌ Diff 编辑器（除非 Phase 5 明确要求）
- ❌ 多文档标签页（由使用方自己组合）
- ❌ 移动端触摸优化（先桌面/Web）
- ❌ 无障碍完整支持（先保证 Semantics 语义正确即可）

---

## 7. 与 Semi Design 的关系

当前仓库是 `semi_design_flutter`（组件库）。编辑器应该：

- **独立目录**：`lib/src/code_editor/`，不污染 `components/`
- **独立导出**：`lib/code_editor.dart`，不与组件库 barrel 混合
- **可选依赖**：编辑器不依赖 Semi 主题（但提供 Semi 主题适配器）

> v1 把编辑器放在 `lib/monaco_flutter/` 并混入主 barrel，导致删除时牵连 example 和 pubspec 描述。v2 从一开始就隔离。

---

## 8. 第一步

**不要写代码。** 先做 Phase 0：

1. 建 `docs/code_editor_选型报告.md` 骨架
2. 为 `re_editor` / `flutter_code_editor` / `code_text_field` 各写一个 50 行 spike，跑同一份需求清单
3. 填矩阵，做决策
4. **决策为「自建」再进入 Phase 1**

如果选型发现某个包够用，整个方案的后半部分可以作废——那是最好的结果。
