# 全量移植结构对比（port_compare）

`tool/ts2dart/port_verify.cjs` 校验的是「账本 + 上游哈希 + 真值回放」；`port_compare.cjs`
补上最后一块：**逐个文件把上游 TypeScript 的结构和 Dart 移植体的结构对齐**，用于发现
「测试通过但少了一整块 API / 常量值写错 / 类成员被悄悄删掉」这类问题。

```bash
# 全量扫描（生成 docs/port-results/port_compare.json）
node tool/ts2dart/port_compare.cjs

# 只看有 error 的文件；或只看某个模块
node tool/ts2dart/port_compare.cjs --errors-only
node tool/ts2dart/port_compare.cjs --filter editor/common/

# CI 闸门：出现新的（相对已提交 baseline 的）发现即失败
node tool/ts2dart/port_compare.cjs --strict --fail-on-new
```

## 实现

| 侧 | 解析方式 |
|---|---|
| TypeScript | TypeScript Compiler API（`createSourceFile`），抽取 class/interface/enum/type/namespace/顶层 function/变量/const 对象，成员含方法/属性/getter/setter/构造器，方法记录必填/总参数个数；`const` 与 `const enum` 记录字面量值，`let/var` 不参与常量对比 |
| Dart | `package:analyzer`（`parseString`）遍历 AST，抽取 class/mixin/enum/typedef/顶层函数/顶层变量、类成员、`static const` 字面量值。脚本：`tool/ts2dart/dart_decls.dart`，由 Node 一次性 spawn，路径经 stdin 传入 |

对比口径（`--json` 输出中的 `counts`）：

| kind | 含义 | 严重级 |
|---|---|---|
| `missing-decl` | 上游顶层声明在 Dart 文件中「完全找不到」（名字也没被引用/作为 map key/带前缀改名） | warning（多为 DOM/platform 适配或未移植 backlog） |
| `missing-member` | 上游类成员在对应 Dart 类中不存在，且该标识符在整个文件里都没出现 | warning |
| `member-count` | 一个类被上游声明的成员覆盖率 < 70% | warning |
| `short` | 上游 ≥100 行，而 Dart 文件不到其 40% | warning |
| `stub` | Dart 含 `UnimplementedError` / `UnsupportedError(` / `TODO` / `placeholder` / `noop` 等标记，而上游没有 | warning |
| `const-value` | 同名 `const`/`const enum` 字面量值不一致 | **error** |
| `scanner` | 解析器自身异常 | **error** |

已内置的「语言差异豁免」，避免把合理的适配当成缺口：

- TS 名义类型标记 `_xxxBrand`、`Symbol.iterator` / `Symbol.toStringTag` 不参与对比；
- Dart enum 值大小写/下划线归一（`ScanError.None` → `ScanError.none`）；
- `with` 关键字改名（`Dimension.with` → `withDimension` / `with_`）、`_name`/`name_` 变体；
- `Set` 方法名差异（`has`→`contains`、`size`→`length`、`keys`→`iterator`、`delete`→`remove`）；
- 事件辅助函数前缀化（`Event.defer` → `eventDefer`）；
- 语言定义数据（如 `wgsl.ts` 的 `keywords`）以 Dart map key 形式落地；
- `.d.ts` 与 `*.test.ts` 不参与结构对比（环境声明/测试脚手架）。

## 当前快照（1693 行账本）

```
scanned files      : 1262（pending/无上游/测试与 .d.ts 共跳过 431）
files w/ findings  : 267
errors / warnings  : 0 / 1350
by kind            : stub=35, missing-decl=488, missing-member=723, short=15, member-count=89
```

error 为 0：不存在常量值漂移。剩余 warning 按层分布（Top）：

| 层 | missing-member | missing-decl | member-count | short | stub |
|---|---:|---:|---:|---:|---:|
| editor | 437 | 289 | 58 | 13 | 24 |
| platform | 186 | 33 | 18 | 1 | 5 |
| base | 88 | 81 | 8 | 1 | 6 |
| monaco | 7 | 80 | 4 | 0 | 0 |
| vs | 5 | 5 | 0 | 0 | 0 |

## 本轮由对比发现并修复的真实缺陷

1. `editor/contrib/find/browser/findController.dart`
   `SEARCH_STRING_MAX_LENGTH` 误写为 **512**，上游是 **524288**。
   该常量决定「选区文本超过阈值就不自动带入搜索框」的边界，512 会让中等选区错误地
   不填充搜索框。已修正并加回归测试。
2. `base/common/charCode.dart`
   上游 `const enum CharCode` 有 **292** 个成员，Dart 只有 **105**，缺少全部 Unicode
   combining 常量（`U_Combining_*` 等 187 个）。已按上游顺序补齐，注释保留
   `U+XXXX` 说明；`test/monaco_flutter_port_compare_test.dart` 对抽样值做断言。

回归测试：

```bash
flutter test test/monaco_flutter_port_compare_test.dart
```

## 剩余 backlog 分类（按优先级）

1. **大块控制器仍未 1:1**（`short` + `member-count` 高优先）
   - `editor/browser/coreCommands.ts`（Dart 356 行 / 上游 2179）
   - `editor/browser/services/abstractCodeEditorService.ts`（249 / 890）
   - `editor/common/model.ts`（357 / 1634）
   - `editor/contrib/suggest/browser/suggestModel.ts`（257 / 845）
   - `editor/contrib/multicursor/browser/multicursor.ts`（473 / 1216）
   - `editor/contrib/inlayHints/browser/inlayHintsController.ts`、`unicodeHighlighter`、
     `copyPasteController`、`contentHoverRendered`、`standaloneCodeEditor`
   - `base/common/observableInternal/base.ts`（78 / 211）
2. **平台/DOM 接口被裁剪**（预期，但调用方需确认）
   - `platform/environment/common/argv.ts`（CLI 参数接口 112 项）
   - `platform/files/common/files.ts` 的 `IFileSystemProvider`
   - `base/browser/contextmenu.ts` 的 `IContextMenuDelegate`
   - `editor/browser/view/viewController.ts` 的 `IMouseDispatchData` 与 `dispatchMouse` 系列
     （Flutter 端由 `input/mouse_adapter.dart` 承接，但与 1:1 移植仍有差距）
3. **明确的占位实现**（`stub`，需逐个确认为「宿主 hook」还是「未完成」）
   - `editor/contrib/suggest/browser/suggestWidgetStatus.ts`
   - `editor/contrib/gotoSymbol/browser/peek/referencesController.ts`
   - `editor/contrib/gotoError` / `rename` / `inlayHints` / `stickyScroll` 的控制器
   - `platform/quickinput/browser/quickInputService.ts`
   - `base/browser/ui/{actionbar,radio,selectBox,tree}` 的 DOM 视图
4. **语言数据文件**（`languages/definitions/*`）只影响语法着色数据完整性，
   其结构已按 map key 对齐，可按需补全。

## 与 port_verify 的关系

- `port_verify`：账本完整性、上游文件哈希锁、truth/replay 结果、Dart 文件覆盖。
- `port_compare`：逐文件结构差异 + 常量值一致性，回答「有没有少东西 / 值写错」。
- 两者都通过后，才认为「移植、验证、结构」三条线一致：

```bash
node tool/ts2dart/port_verify.cjs --strict
node tool/ts2dart/port_compare.cjs --strict --fail-on-new
```