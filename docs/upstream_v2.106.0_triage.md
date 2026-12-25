# 上游 Semi Design v2.106.0 更新分诊

> 日期：2026-12-25（Asia/Shanghai）
>
> 移植基线（上一轮审计）：`v2.105.2` / `7db305200a2b0fd2b20f0559819f2fa55631e2ba`
>
> 上游最新：`v2.106.0` / `e87b11535de2bd3b91d671456c322e1739e23e5f`（2026-12-22）
>
> 方法：对 `v2.105.2..v2.106.0` 的 145 个提交逐项核对 runtime 行为 diff（`packages/semi-ui`、`semi-foundation`、`semi-animation`），再对照 Flutter 当前实现和 `docs/semi_*.md` 的既有偏差记录。首轮分诊为只读核对（少量行为用 `/tmp` 临时 widget/probe 测试确认）；随后按本表实施了 P1/P2，结果见下方「实施结果」。无障碍语义项仍建议真机读屏/手动 Tab 复核。**P1/P2 表中的 Flutter 行号/现状是分诊当时（改动前）的代码，改动后位置请以各组件 docs 为准。**

## 结论

- **2.106.0 是 patch 版本，没有新增组件**；公开 API 变化只有 `Slider` 新增 `aria-describedby`/`aria-errormessage`/`aria-invalid` 三个属性、`Avatar.onError` 的事件参数类型和 `Notification.useNotification` 的 tuple 类型，其余以修 bug 为主。
- 逐项筛完：**值得跟进的是 12 个 P1 + 5 个 P2**，集中在已移植组件的正确性与无障碍。缺失组件（AIChat*、Calendar、Chat、Sidebar、Table、VideoPlayer、MarkdownRender）和纯 JS 构建链的修复不用管。
- 建议顺序：先做「小改且能写死回归测试」的 P1（Slider、TimePicker、Navigation、Notification、Modal），再做无障碍 P1（Upload、Tooltip、Avatar、Slider-Form、AutoComplete），最后 P2 与 locale 重生成。

## 实施结果（2026-12-25）

本表 **12 个 P1 + 5 个 P2 已全部落地**（含对应回归测试与组件 docs）。
全量根级测试 `flutter test test/*.dart`：**3529 passed，0 failed**（[2026-12-25 日志](porting_audit/runs/2026-12-25-semi-v2.106.0-tests.log)）；变更 Dart 文件 `dart analyze` 仅剩原有 1 条 info（`semi_time_picker.dart` `use_null_aware_elements`），无 error；未动 `test/monaco`（未改 Monaco 相关源码）。

实施中相对本表结论的调整与限制：

- **#12 AutoComplete**：实际 Flutter 3.47.7 的 `SemanticsRole.comboBox` 枚举存在，但 `_DebugSemanticsRoleChecks` 把该 role 标为 `_unimplemented`，widget test/debug 设置即抛错。因此改为 `textField` 语义 + `expanded` + `controlsNodes`/`identifier` + 高亮 option `focused`；`docs/semi_autocomplete.md` 已如实记录，等 Flutter 实现 role 检查后再补 `role: comboBox`。读屏仍需真机手测。
- **#10 Tooltip**：按 Flutter 根因实现为 hover/custom 不进入 traversal；click/contextMenu/focus 仅当子树没有可遍历焦点时才由 wrapper 充当 Tab 目标（post-frame 探测 `traversalDescendants`）。弹层内容外只接冒泡 Esc 的 `Focus` 也退出 traversal/语义。已跑 28 个含 Tooltip/AutoComplete 的测试文件（1146 passed）。仍需真机 Tab 验证。
- **#17 locale**：重生成后除本表 43 个已有值和 3 个 `imageCrop` 外，还补齐了 55 个 locale 的 `selectTime`（基线生成器已映射 `DatePicker.selectTime`，但旧生成文件只有 zh/en 两份，属于生成产物落后于生成器）。生成器更新 `UPSTREAM_TAG` 为 `v2.106.0`、缓存按 tag 分目录，并允许 `Pagination.page` 显式空串保留，tr_TR 不再 fallback 成英文 “Page”。`ru_RU` 的唯一 AIChatInput 模板修改仍不涉及（组件未移植）。
- **#9 Upload**：只补了 focus、Enter/Space 激活与 button 语义，**未新增可见焦点环样式**（上游只加 tabIndex/aria-disabled）；已在 `docs/semi_upload.md` 记录。若后续做键盘可见焦点规范，可再统一加。
- **#14 Avatar**：`onImageError` 现在是 `bool Function(Object? error)`（`SemiAvatarImageErrorCallback`），旧无参回调是编译期破坏性改动；仓库内唯一调用点与文档已更新，保留“返回 false 保留图片位”的契约。
- **#8 Modal**：引擎路与区域路都按 per-install `visible` 信号在 hide 开始即停用 Esc/焦点并归还；重开重新进入焦点。SideSheet 的同一既有症状未改（非本次 v2.106 SideSheet 范围，且无多层弹层的前置焦点簿记，需另开）。
- **#16 Toast**：除 closed/prune guard 外，离场中同 id 复出改为复用同一 `_ToastItem` 与原槽位，通过 animation generation 防止旧 leave 的 dismissed 回调裁剪复出项；测试覆盖恢复进场、其他 pending leave 不受影响、每代 close 只通知一次。
- **#13 InputNumber**：`_pow10` 改用 double base（旧 `pow(10,300)` 在 Dart 会因 int 溢出得 0），`_jsRound` 改为 JS 口径，并移植 MAX_SAFE 守卫与 `plus` 字符串指数回移。上述极值回归已通过。

## P1：建议更新

| # | 上游补丁 | Flutter 现状（证据） | 备注 / 建议 |
|---|---|---|---|
| 1 | `aa46f8ea7` Slider 从 `min` 起算步进、保留 `min` 小数；`6c40022ab` slider hunk 另加「取整后 clamp 到 max」 | `_finalize` 仍是 `(v / step).roundToDouble() * step`（[semi_slider.dart:361](../lib/src/components/semi_slider.dart#L361)）；`_round` 只取 step 小数（[:333](../lib/src/components/semi_slider.dart#L333)）。旧行为还被写进 [docs/semi_slider.md:23](../docs/semi_slider.md#L23)、[:152](../docs/semi_slider.md#L152) 和 [test/semi_slider_test.dart:673](../test/semi_slider_test.dart#L673) | 例：`min:5, step:10, tap≈16` 当前出 `20`，应出 `15`；`min:0.25, step:0.1` ArrowUp 当前 `0.4`，应 `0.35`；`max:3.75, step:0.1` 拖到最右当前 `3.8`，应 `3.75`。改行为时同步改 docs/test |
| 2 | `229a8d53c` 把校验 `aria-invalid`/`aria-describedby`/`aria-errormessage` 转发到 handle | `Semantics` 只有 `slider/enabled/value`（[semi_slider.dart:1106](../lib/src/components/semi_slider.dart#L1106)）；`SemiFormSlider` 构造 `SemiSlider` 时连 `validateStatus` 都没传（[semi_form.dart:3272](../lib/src/components/semi_form.dart#L3272)） | Form.Slider 校验失败对读屏不可见。映射 `aria-invalid → Semantics.validationResult`（参考 `semi_input.dart` 的做法），help/error 文案用 label/hint/合并语义表达；`aria-describedby` 无 1:1 API |
| 3 | `792a9c66b` TimePicker 动态改 `format`/`use12Hours` 后用已解析值重新格式化 | `didUpdateWidget` 会调 `_initFromProps()`（[semi_time_picker.dart:310](../lib/src/components/semi_time_picker.dart#L310)），但它重新读原始 `widget.value ?? widget.defaultValue`（[:465](../lib/src/components/semi_time_picker.dart#L465)），并用新 format 整串解析 String | **数据丢失**：`defaultValue:'10:20:30'`、`format:'HH:mm:ss'` → 改 `format:'HH:mm'` 后当前显示空、内部值也被清空（应显示 `10:20` 且不触发 `onChanged`）。修法：format 变化按当前已解析的 `_value` 重新格式化，不重解析 String seed |
| 4 | `7ee354163` disabled 时禁止面板选中 | `_handleSelect` 无 `widget.disabled` 早退（[semi_time_picker.dart:696](../lib/src/components/semi_time_picker.dart#L696)）；`disabled` 不在 `didUpdateWidget` 的关闭条件里，已打开的面板在变 disabled 后仍可点；`inline:true` 分支（[:766](../lib/src/components/semi_time_picker.dart#L766)）也不看 disabled | 在 `_handleSelect` 顶部 guard（并考虑 inline）。测试：`defaultOpen:true` → 原地重建 `disabled:true` → 点列，current 仍 `onChanged`/改文本 |
| 5 | `13639ddf9` Navigation 数字 `itemKey` 与字符串 `selectedKeys` 匹配 | `_buildSub` 用 `_selectedKeys.contains(item.itemKey)`（[semi_navigation.dart:919](../lib/src/components/semi_navigation.dart#L919)），Dart `1 == '1'` 为 false | `selectedKeys:['1']` + `itemKey:1` 的父级 Sub 当前不高亮。上游只在 SubNav title 判断加 `String(itemKey)` 回退；item 行仍严格（范围照上游） |
| 6 | `cf2870dbd` + `6c40022ab` Navigation 重渲染保留非受控展开态 | `didUpdateWidget` 的 items 分支（[semi_navigation.dart:345](../lib/src/components/semi_navigation.dart#L345)）无条件对所有 `_selectedKeys` 调 `_withAncestors`。`_selectedKeys` 含初始化自动补入的一级父 key | 复现：默认选中 → 自动展开 → 用户手动收起 → 父级传新 List（等价内容）重建 items → 菜单**又被打开**。需上游 `newlyResolvedSelectedKeys` 式的过滤；测试必须原地 rebuild |
| 7 | `341305438` + `6c40022ab` Notification 离场中忽略 close 按钮 | `_close()`（[semi_notification.dart:228](../lib/src/components/semi_notification.dart#L228)）不看 `widget.isClosing`，也没有本地 `_closing` 标志；close 按钮一直可点（[:413](../lib/src/components/semi_notification.dart#L413)） | 临时探针：打开 → 点 close → pump 1 帧 → 再点 close，`onClose`/`onCloseClick` 各触发 2 次（离场动画约 300ms，双击易命中）。用实例级 `_closing` 覆盖「点击后、props 重建前」的窗口 |
| 8 | `7cc5e4c03`（keepDOM 未移植）在 visible=false 即停键盘/还焦点 | 无 `keepDOM` 可移植；但 Flutter 离场动画期仍持有 Esc 处理与焦点：`_syncNow` 设 `_open=false` 后只 `_host.dismiss()`（[semi_modal.dart:1226](../lib/src/components/semi_modal.dart#L1226)），`_handleKey`（[:2199](../lib/src/components/semi_modal.dart#L2199)）仍可再触发 `onCancel`，焦点到 dispose 才还 | 临时探针：关闭（visible=false）后 1 帧再按 Esc，`onCancel` 从 1 变 2。应在 `visible=false` 当刻 disarm Esc 会话；SideSheet 有同样既有问题（不是本次新引入），可一起按同机制修 |
| 9 | `3d6c12e6a` Upload 图片墙 add 按钮支持键盘 focus + Enter/Space | `_UploadPictureAdd`（[semi_upload.dart:1699](../lib/src/components/semi_upload.dart#L1699)）只有 MouseRegion/Listener/GestureDetector，没有 `Focus`/`ActivateIntent`/`Semantics(button:true)` | 当前 Tab 到不了 add 卡、Enter/Space 不能打开选择文件，读屏也不知道它是按钮。补 focus + 语义 + 键盘激活（disabled 不聚焦），可复用 Semi 其他 trigger 做法 |
| 10 | `b341d96db` Tooltip 内 Checkbox 只保留一个键盘焦点 | 上游补丁本身（Checkbox 默认 `tabIndex:-1`）在 Flutter 不适用；但 **Flutter 根因对应问题仍在**：`SemiTooltip` 无条件把 child 包在默认 `FocusNode()` 的 `Focus` 里（[semi_tooltip.dart:878](../lib/src/components/semi_tooltip.dart#L878)，node 在 [:282](../lib/src/components/semi_tooltip.dart#L282) 默认 `canRequestFocus=true/skipTraversal=false`） | 静态推导：任何 Tooltip 目标都多一个 Tab 停点，Checkbox 包在 Tooltip 里时第一次 Tab 落在 Tooltip Focus，Space 不切换。需调 Tooltip 的 focus 策略（hover trigger 不应进入 traversal；child 已有 Focus 不可重复停点），并加 Tab/语义回归；**需真机 Tab 验证** |
| 11 | `1397ea657` + `6c40022ab` Avatar 每个 src 版本只报一次 onError | `_handleImageError` 先调 `onImageError` 再判 `_imgFailed`（[semi_avatar.dart:246](../lib/src/components/semi_avatar.dart#L246)）；`onImageError` 返回 `false`（保留图片位）时 `_imgFailed` 永远不置 true，errorBuilder 每次 rebuild 都再次回调（[:293](../lib/src/components/semi_avatar.dart#L293)） | 需按 src 版本去重（上游 `imageVersion`/`errorHandledForVersion` 的 Flutter 版）。测试：保留模式失败后父级 setState 两次，计数仍 1；换一个失败 provider 后变 2 |
| 12 | `353ef297a` AutoComplete combobox 语义关联 | 输入只透传 `semanticsLabel`（[semi_autocomplete.dart:660](../lib/src/components/semi_autocomplete.dart#L660)；`SemiInput` 语义是普通 textField）；选项行只有 enabled/selected（[:909](../lib/src/components/semi_autocomplete.dart#L909)），无 combobox role、expanded、controls、活动项 | 不是字面移 ARIA，而是映射到 Flutter Semantics：SDK 3.41 有 `SemanticsRole.comboBox`、`expanded`、`controlsNodes`、`identifier`、`focused`（本项目 `semi_select.dart:1341` 已用 `expanded`）。高亮项与 listbox 的关联方式要设计，且 loading 时不要留下指向不存在 option 的关系；需读屏手测 |

## P2：可排后

| # | 上游补丁 | Flutter 现状 | 备注 |
|---|---|---|---|
| 13 | `c127f4e33` + `6c40022ab` number/step：指数、MAX_SAFE、非有限回退 | `_precLenOf` 已 exponent-aware（[semi_input_number.dart:487](../lib/src/components/semi_input_number.dart#L487)），普通 `1e-7 + 2e-7` 已过；但 `_numPlus` 还是旧的 pow/round/divide（[:477](../lib/src/components/semi_input_number.dart#L477)），step 也直接 `_jsRound(cur * scale + step * scale) / scale`（[:872](../lib/src/components/semi_input_number.dart#L872)） | 极端值才出错：`1e-300 + 2e-300` 当前 NaN；`1e307 + 1e-7` 当前 Infinity；`12345.6789 + 123456789012345` 有最后位误差；`step:1e-7` 从 `1e307` 走会 Infinity。移植 v2.106.0 最终的 `utils/number.ts plus`（字符串指数回写 + MAX_SAFE guard + fallback）及 step hunk。普通量级不受影响 |
| 14 | `fc4f791b5` Avatar `onError` 收到图片事件参数 | 公共回调是 `final bool Function()? onImageError`（[semi_avatar.dart:193](../lib/src/components/semi_avatar.dart#L193)），`errorBuilder` 的 error/stack 被丢弃（[:299](../lib/src/components/semi_avatar.dart#L299)） | 属 API parity：可转发 Flutter 的 image exception（保留「返回 false 不回落」约定）。不是运行时错误，单独做价值低 |
| 15 | `6c40022ab` Upload paste pending 加固 | ① 错误路径只查 `mounted`，没查 disabled/addOnPasting（[semi_upload.dart:667](../lib/src/components/semi_upload.dart#L667)）；② `_handlePasting` 无 pending/version token（[:656](../lib/src/components/semi_upload.dart#L656)），两次 Ctrl+V 重叠时两次 `onPasteFiles` 结果都会 `_handleChange` | ① 读取 pending 时被禁用/关闭后 completeError，当前仍报 `onPastingError`；② 只应保留最新 pending，旧读取及其错误都作废。可达性低，改动小 |
| 16 | Toast `71f51407f`/`c1b8c55c1` 的 closed guard + `orderedIds` 槽位 | 大多已覆盖；缺口一：`startCloseTimer` 的 timer 只捕获 id（[semi_toast.dart:462](../lib/src/components/semi_toast.dart#L462)），`prune` 不 cancel；hover close 后在离场中移出 → 给旧 item 排 timer → 重新 `show(同 id)` → 旧 timer 到点误关新 toast（临时探针确认）。缺口二：离场中同 id 复出在 `upsert` 里 removeAt+add（[:494](../lib/src/components/semi_toast.dart#L494)），移到队尾；上游 `orderedIds` 保留原槽位 | 加 `leaving/closed` guard 并 `prune` 时 cancel timer；是否保留原槽位按上游新行为同步。其余（离场原位保留、pending leaves 不丢、重复 close 只通知一次）已覆盖 |
| 17 | 5 个 locale 修复：`64ac00a7b`(ar)、`cc868ba4b`(hi_IN)、`4875a57da`(tr_TR)、`2a92ceddb`(ko_KR)、`34a705c4f`(ru_RU/AIChatInput) | 57 个 pack 重算：影响 **ar 13、hi_IN 4、ko_KR 5、tr_TR 21** 个已有 getter 值 + 3 个新增 `imageCrop`（ar/ko/tr）+ 1 个 tr `page` 变空；`ru_RU` 0（只改未移植的 AIChatInput）。共 47 个 `(locale,key)` cell | 机械低风险，值得做。重生成：改 [generate_localizations.py:46](../tool/generate_localizations.py#L46) 的 `UPSTREAM_TAG` 并清 temp 缓存（缓存 key 只有 code，不含 tag），或走 `--upstream`。**注意**：生成器跳过空串（[:307](../tool/generate_localizations.py#L307)），tr_TR 上游把 `Pagination.page` 设为 `''`，重生成后会 fallback 成 `en_US` 的 “Page”；要对齐上游空串需允许该 key 显式空值，不能盲目重生成 |

## 已覆盖 / N/A（不用跟进）

**Flutter 已有等价实现（但可补回归测试）：**

- Form.ArrayField reset 快照 `86f55b86b`：reset 已经 `_deepCopyValue`（[semi_form.dart:775](../lib/src/components/semi_form.dart#L775)），注册时也是 deep copy；现有 test 只缺 ArrayField reset 回归。
- Typography copy success `ab65acf2a`：只有 `Clipboard.setData` 成功才 `_copied=true`（[semi_copyable.dart:101](../lib/src/components/typography/semi_copyable.dart#L101)）；已有失败测试。顺带：[:110](../lib/src/components/typography/semi_copyable.dart#L110) 的注释还说“upstream shows success regardless”，已过时，是**文档清理**项。
- Tooltip unmount pending callbacks `e06172930`：`_disposed` guard 覆盖 `_timer`/post-frame/位置回调，已有等价实现。
- ImagePreview unmount `36c5c0a2f`：`dispose` 已移除 overlay、cancel timer（[semi_image.dart:1026](../lib/src/components/semi_image.dart#L1026)），无 body scroll lock 对应物。
- Navigation items 晚到后自动展开父级 `c850ed17a`；TimePicker `format=undefined`/默认列数 `1b608f7c5`/`585addc0b`：已覆盖（Dart 的 `String?` 天然无「显式 undefined」语义；列显隐读 `_formatToken`）。
- Select `74f1e8dc8`：无手写 outside listener，`open()` 幂等早退（[semi_select.dart:669](../lib/src/components/semi_select.dart#L669)）。
- OverflowList `744969a42`：只算下标、不 clone/reverse items，无 getter-only 深拷贝概念（[semi_overflow_list.dart:315](../lib/src/components/semi_overflow_list.dart#L315)）。
- Divider `c5ad7a9ec`：Flutter 是 `String? text` / `Widget? child`，没有 JS 数字 0 truthiness 路径（`text:'0'`、`child: Text('0')` 均能渲染）。
- InputNumber currency 三条（`343a9fa21`、`5e6a6d401`、`6c40022ab` 的 currency 部分）：Flutter 没有 currency/Intl 模式；普通 `precision:0` 用 null 判空本来正确。
- AutoComplete `id`（`6969df21a`）及 loading/active descendant 后续：无 DOM id 概念，N/A（只有做 #12 的语义关联才需顺带设计）。
- Avatar 其它：无 DOM probe/stale probe、无 wrapper 双层 hover 回调、文本缩放是声明式 `FittedBox`（size/gap/src 改变自然重排），结构不适用；无 `imgAttr`。
- Upload：crop 未移植，无 permissions API；原生 paste/keydown 双路径不存在（`e1bcc6323`、`b6b7afec2`、`e9884404f`、`78e00618d` 均 N/A）；我们的单一 `onPasteFiles` Promise 契约覆盖「失败抛错、空列表不报错」。
- DatePicker/TimePicker DST `72c94fdff`、`bc5733747`：无 `timeZone` 能力、无 zoned/instant 转换链（[docs/semi_time_picker.md:104](../docs/semi_time_picker.md#L104)）；等 `timeZone` 进入范围再说。
- Navigation `6ddc81abd`：无 JSX `children` API，祖先展开直接递归 `items`。
- semi-animation `Event.ts` `a542741e1`：无 semi-animation 包移植、无订阅集合 emitter，用 `AnimationController`/`ChangeNotifier`，N/A。
- 私有工具 `pullAll` `5db3c7fd3`：唯一调用者是未移植的 Table，N/A。
- ResizeObserver `da9c57275`/`3a86f66a6`：DOM ref/SVG 观察专用；OverflowList/Cropper 等用布局测量驱动，N/A。
- Feedback `e360852c4`：CSS 全局 keyframes 命名冲突，Flutter 是本地 `AnimationController`，N/A。
- Modal/SideSheet 的 body scroll lock `83011e033`/`d8def0efc`/`6c40022ab`：Flutter 没有 `document.body` overflow 锁/共享计数，靠 overlay barrier 吸手势，N/A。keepDOM 本身也未移植（但见 #8 离场窗问题）。
- Modal keepDOM 焦点/按钮 autofocus 的其余细节：无 keepDOM/autofocus，不适用。
- Checkbox 自身 `tabIndex` 默认 `-1` 的其它细节：Flutter Checkbox 自身只有一个 Focus、disabled 不聚焦，N/A（Tooltip 多余焦点见 #10）。
- Notification.useNotification tuple `5f6711916`：纯 TS 类型，Flutter 无 hook，N/A。
- 两个 dead-code refactor `63ef409ff`、`85e1e127d`：删除的是未使用的内部字段/分支/空方法，无公开 API 或可观察行为变化，**不需要镜像**。

**组件缺失 / 纯 JS 构建链（直接忽略）：**

- 缺失组件：AIChatDialogue/Input（`e2724504d`、`cbf707f53`、`66a5dd32c`、`32c8137ce`、`9118d211b` 等）、Calendar（`8cf81d4c1`）、Chat（含 copy feedback、keys）、Sidebar（`618fcd42c` 等）、Table（`0bd7409b7`）、VideoPlayer（`2a8826cd8`、`7e852b326`、`e9d203955`）。
- JS 打包/安全/lint：`mdast-util-to-hast` UMD CVE 只在 yarn.lock、semi-webpack/semi-rspack 插件（theme.include、omitCss、Web Component 样式）、eslint-plugin ESLint 10、package 版本 bump。Flutter 无对应物。
- 注：`6c40022ab` 是批量加固 follow-up，多个 hunk 已散落到上面各行（slider max clamp、avatar 去重、navigation newlyResolved、notification local flag、upload pending、toast closed guard、tooltip 等），changelog 没有单独条目。

## 落地注意

1. **测试要触发 `didUpdateWidget`**：`test/semi_navigation_test.dart:25` 和 `test/semi_time_picker_test.dart:18` 的 `host()` 每次用 `UniqueKey()` 包 child，再次 `pumpHost()` 会重挂载 State，**会掩盖 #3/#4/#6 这类更新期 bug**。新增回归要用 `StatefulBuilder`/`ValueNotifier` 原地重建同一个 State。
2. **改已固化的旧行为要同步 docs**：Slider 的「网格以 0 为原点」写在 `docs/semi_slider.md` 和旧测试里；`semi_copyable.dart:110` 有过时注释。其他组件 docs 若有旧口径按新上游更新。
3. **无障碍项有两类**：一类是能改写宿主机语义的（Slider validationResult、AutoComplete role/expanded/controls）；另一类要看实际 Focus 树（Tooltip 多余停点、Upload add Focus）。后者要 Tab + Space 手动过一遍；语义测试用 `SemanticsTester` 断言。`controlsNodes`/`identifier` 在 Flutter web 落 `flt-semantics-identifier`，不是 HTML id。
4. **Locale 重生成前先处理 tr_TR `page:''`**：生成器跳过空串会让该 key fallback 到英文，和上游空串不等价；需允许显式空值或决定接受 fallback。
5. 本分诊之后若要做，建议先落一个可复现失败的 widget test，再改；尤其 #4/#6/#8 需要「原位 rebuild + 离场窗口」的时序测试。
