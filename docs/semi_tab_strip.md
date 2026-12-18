# SemiTabStrip

页签条（从 [SemiTabs] 复制）：**只管理并显示 tab 条**，不管理也不显示 content（页签内容区）。用于「只想要条、内容由调用方自己在别处渲染」的场景；需要「条 + 内容区」的完整页签请直接用 [SemiTabs]。

上游对应 `packages/semi-ui/tabs/TabBar.tsx`（纯条）+ `TabItem.tsx`，去掉 `TabPane.tsx` / `index.tsx` 的内容区。条相关的形态、尺寸、方向、选中、禁用、可关闭、图标、溢出折叠、更多下拉、附加/中间插槽、键盘导航、RTL 与主题解析与 SemiTabs 完全一致。

## API

`SemiTabStrip({tabList: const [], activeKey, defaultActiveKey, type: line, size: large, tabPosition: top, collapsible: false, more, renderMoreTrigger, tabBarExtraContent, tabBarMiddleContent, onChange, onTabClick, onTabClose})`。

tabList `List<SemiTabStripData>`。activeKey `String?`（非 null 即受控：点击/键盘只回调、不内部切换）。defaultActiveKey `String?`（非受控初始值；缺省首个非禁用项）。type `SemiTabStripType`（line/card/button/slash）。size `SemiTabStripSize`（small/medium/large）。tabPosition `SemiTabStripPosition`（top/left）。collapsible `bool`（横条滚动 + 两端箭头）。more `int?`（保留前 `length - more` 项，其余进「更多」下拉；collapsible 优先；`more: 0` 按上游真值语义不折叠——不渲染触发器、全部平铺）。renderMoreTrigger `Widget Function()?`（自定义「更多」触发器）。tabBarExtraContent `Widget?`（贴栏右端）。tabBarMiddleContent `Widget?`（标签条与 extra 之间、撑满剩余宽度、内容靠左；仅 `tabPosition: top` 且 `collapsible: false` 生效）。onChange `ValueChanged<String>?`（仅变化时）。onTabClick `ValueChanged<String>?`（每次点击，禁用不触发）。onTabClose `ValueChanged<String>?`（关闭按钮/Delete 键；不自动删项）。

`SemiTabStripData({required itemKey, tab, icon, disabled: false, closable: false})`。itemKey `String`；tab `Object?`（String | Widget）；icon `Widget?`；disabled `bool`；closable `bool`。**无 `content` 字段**（这是与 `SemiTabData` 的唯一数据差异）。

## 与 SemiTabs 的差异

| 项 | SemiTabs | SemiTabStrip |
|---|---|---|
| 渲染内容区（pane） | 是 | **否** |
| `SemiTabData.content` | 有 | **无** |
| `keepDOM` / `lazyRender` | 有 | **无** |
| `tabPaneMotion` / `fillContent` | 有 | **无** |
| pane 切换动效（`_TabsPaneMotion`） | 有 | **无** |
| 条相关逻辑（选中/键盘/溢出/形态/主题） | 有 | 与 SemiTabs 完全一致 |

## 行为

条的行为（选中、关闭、条样式、溢出、附加/中间插槽、键盘、RTL）与 [SemiTabs] 的「条」部分逐条一致，见 `docs/semi_tabs.md` 的「条 / 溢出 / 键盘 / RTL」章节；本组件不涉及「内容」章节。组件整体高度即条高（不含任何内容区 padding）。

## 主题

复用 `SemiTabsTheme` / `SemiTabsThemeData`（与 SemiTabs 同一份主题）。card 形态的描边/遮线绘制复用 `SemiTabsCardPainter` / `SemiTabsCardMaskSide`（同一份 CSS 盒模型实现，避免两份 painter 漂移）。
