# SemiText 使用说明

从 `package:semi_design_flutter/semi_design_flutter.dart` 导入。只依赖 Flutter widgets 和 `SemiTheme.of(context)`，不要求 MaterialApp、Material 或 Material Theme。普通文本在 Directionality 中即可使用；键盘 Tab 遍历需要 WidgetsApp 或宿主提供相应焦点遍历动作。

```dart
SemiText('普通正文');
SemiText('次要小字', type: SemiTextType.secondary, size: SemiTextSize.small);
SemiText('强调代码', strong: true, code: true);
SemiText('打开详情', underline: true,
  link: SemiTextLink(onTap: () { /* 由应用导航或打开 URL */ }));
SizedBox(width: 160, child: SemiText('有限宽度中的长文本……',
  maxLines: 1, overflow: TextOverflow.ellipsis));
SemiText('可以被选中的文本', selectable: true,
  onCopy: (text) { /* 复制提示 */ });
SemiText('一键复制整段', copyable: true);
```

## React 映射与 API

| React Typography.Text | Flutter |
| --- | --- |
| 字符串 children | 必填位置参数 `SemiText(String data)` |
| type | `SemiTextType.primary`（默认正文 text0）、secondary/text1、tertiary/text2、quaternary/text3、warning、danger、success、inherit（跟随外层 `DefaultTextStyle` 的文字颜色） |
| size | `SemiTextSize.normal`（默认 14/20）、small（12/16）、inherit（DefaultTextStyle 的字号和行高） |
| weight / strong | `FontWeight? weight`；`strong` 默认 false，使用 600；显式 weight 优先 |
| disabled / mark / code / underline / delete | 同名 bool，默认 false |
| style | `TextStyle? style`，最后合并，覆盖已指定的文字外观属性 |
| icon | `Widget? icon`，前缀与正文间隔 4，按文字方向布局；图标不单独朗读 |
| link | `SemiTextLink(onTap: ..., visited: false)`；visited 由调用方维护，不自动记录访问 |
| ellipsis | `maxLines` + `TextOverflow.ellipsis`，父级必须提供有限宽度 |
| 文本布局 / 无障碍 | textAlign、textDirection、softWrap、maxLines、overflow、semanticsLabel |
| （无对应） | `selectable`（默认 false）与 `onCopy`（`ValueChanged<String>?`）：移植扩展，见「选中文本」 |
| copyable | `true`/`false` 或 `SemiCopyableConfig`（上游 `CopyableConfig` 或 `boolean`），默认 null；见「一键复制」 |

所有可空布局参数默认 null，交给 Flutter Text/DefaultTextStyle 处理；maxLines 必须大于零。字号与行高使用逻辑像素和比例，响应系统文字缩放。`size: inherit` 只继承字号/行高，常规字重仍为 400；链接或 strong 为 600。`size: inherit` 保留 DefaultTextStyle 的字体家族与 fallback；normal/small 使用主题字体，但默认 decoration 明确清空，避免祖先下划线泄漏；使用 `style.decoration` 可最终替换或清除装饰。`TextStyle(inherit: false, ...)` 遵循 Flutter merge 的整份替换语义，可能同时取消组件默认字号/颜色。

## 外观优先级与差异

颜色优先级是 type → code → link → disabled → 显式 style。

`type: inherit` 是移植扩展（上游 Typography 没有该 type）：用于文字落在**有色表面**上的场景，例如 Tooltip 气泡——气泡只在自己内部套一层 `DefaultTextStyle`（深色底 + 白字），而 SemiText 默认按 type 自解正文色并以 `inherit: false` 写死，会盖掉表面配色。`inherit` 取外层 `DefaultTextStyle` 的颜色，取不到时回落到正文色（text0）；字号档位仍由 `size` 决定，字重、链接等语义不受影响。

链接静止用 link/visited，hover 用 linkHover，按下用 linkActive。普通禁用文本使用 disabledTextColor；禁用链接使用 linkDisabledColor，忠于 Sass 默认引用 colorLink，仍不可交互。所有相关颜色均可通过组件主题覆盖，style 可覆盖文字颜色但不能恢复交互。

code 使用整块 1px border、2px 圆角、垂直 2/水平 4 padding。这是有意区别于浏览器逐行 inline code 片段的布局；多行 code 只有一个外框。code 与 mark 同时启用时，code 的 fill1 背景优先；style.backgroundColor 可以覆盖文字背景，但不改变外框背景。单独 mark 用 primaryLightDefault 文字背景。delete 与 underline 可组合；链接 underline 仅 hover/pressed 时出现，禁用时隐藏。

链接支持点击、Enter、Space 和单一 Semantics link/tap，禁用时无法激活。键盘焦点使用 focusBorder 的可见外框，不通过外部 FocusNode 管理生命周期。无链接的文本不创建交互控件。链接 onTap 只负责通知应用，无 URL 插件，也不提供浏览器原生地址、上下文菜单或 visited 历史行为。

排版字号、行高、字体与字重由 SemiThemeData.typography 提供；其来源为上游 `packages/semi-foundation/typography/variables.scss`、`typography.scss` 和 `packages/semi-theme-default/scss/variables.scss`/`_font.scss`；这些是 Sass 派生组件度量，不属于现有 383 个生成 CSS 变量。

## 选中文本（selectable）

`selectable: true` 让文本可以被选中并复制，`onCopy(text)` 在触发复制时回调。这是移植扩展：上游 Typography 是普通 DOM 文本，选中由浏览器负责，没有可对照的上游行为。SemiParagraph、SemiTitle 同样提供这两个参数；`SemiTextSelection(child: ...)` 可以直接包住任意内容。

实现使用 widgets 层的 `SelectableRegion`，不依赖 Material。

- **选中**：拖拽、双击选词、三击选段、Shift+点击扩展、Ctrl/Cmd+A 全选，由 Flutter 框架提供。
- **菜单**：桌面右键、触摸长按显示 Semi 菜单，外观与 `SemiContextMenu` 相同（同一套 `SemiMenuSurface`/`SemiMenuRow` 和菜单 token），只有「复制」和「全选」两项；菜单在选区或指针上方，放不下时到下方，并限制在视口内。文案来自 `SemiLocalizations` 的 `typographyCopy`（上游 `Typography.copy`）和 `typographySelectAll`（上游 `Transfer.selectAll`）。
- **复制**：菜单「复制」和 Ctrl/Cmd+C 写入系统剪贴板的都是实际选中的文字。没有选中内容时快捷键不做任何事，不会用空字符串覆盖剪贴板（框架默认行为会覆盖）。`onCopy` 在触发复制时调用，剪贴板写入本身是异步的。
- **关闭菜单**：在菜单和文本之外按下、在文本内按下、Escape、复制之后。菜单外按下只关闭菜单和手柄，选区保留。全选在桌面平台关闭菜单，在移动平台重新显示菜单（此时「复制」可用）。
- **选中背景**：主色 40% 透明，与 SemiInput 的选区一致；上游没有选区 token。
- **手柄**：Android、iOS、Fuchsia 显示主色水滴手柄，桌面平台不显示手柄；没有放大镜。

限制：

- 需要 `Overlay` 祖先（`SemiApp`、`WidgetsApp` 满足），键盘快捷键需要宿主提供 `DefaultTextEditingShortcuts`。
- Web 上框架默认把右键交给浏览器原生菜单，复制由浏览器完成，`onCopy` 不会触发；应用调用 `BrowserContextMenu.disableContextMenu()` 后才显示 Semi 菜单。本组件不会全局关闭浏览器菜单。
- 菜单只响应指针点击，不接管键盘焦点（接管会让选区被清空）。键盘用户使用 Ctrl/Cmd+C、Ctrl/Cmd+A 和 Escape。
- 与 `link` 同时使用时，点击触发链接，拖拽选中；双击链接会激活链接并选中单词。
- 与 `SemiContextMenu` 同时使用时，两者都会响应右键。
- 菜单打开期间不跟随主题或语言变化刷新。
- 与 `copyable` 同时使用时，复制图标在选区之外，复制互不影响。

## 一键复制（copyable）

`copyable` 在文字后显示复制图标，点击后把整段文字写入剪贴板，并显示成功状态。对应上游 `copyable?: CopyableConfig | boolean`（`packages/semi-ui/typography/copyable.tsx`）。SemiParagraph、SemiTitle 同样提供这个参数。

```dart
SemiText('一键复制整段', copyable: true);
SemiText('复制其他内容', copyable: SemiCopyableConfig(
  content: 'other',
  onCopy: (content, success) { /* success 为剪贴板是否写入成功 */ },
));
```

- **参数**：`copyable` 接受 `true`、`false` 或 `SemiCopyableConfig`，其他类型在 debug 下断言失败。
- **复制**：点击图标，或聚焦后按 Enter、空格。写入成功后图标换成对勾加「复制成功」，文字颜色取 `copiedTextColor`（默认 text2），对勾颜色取 `copiedIconColor`（默认 success）。`duration` 默认 3 秒，到时恢复图标；再次复制重新计时；卸载时取消计时器。
- **提示**：图标悬停显示「复制」（SemiTooltip，hover 触发）；触摸设备上点按也会切换提示。
- **位置**：图标在文字之后，位于链接、code 外框和选区之外；左边距取 `copyIconMarginLeft`（默认 4，RTL 下在起始侧），内边距取 `copyIconPadding`（默认 0）。
- **布局**：有限宽度下文字占满图标以外的宽度，`textAlign` 仍然生效；无限宽度下收缩到内容。

`SemiCopyableConfig` 字段对应上游 `CopyableConfig`：

| 上游 | Flutter | 说明 |
| --- | --- | --- |
| content | `content`（`String?`） | 写入剪贴板的内容，默认是组件文字 |
| copyTip | `copyTip`（`Widget?`） | 图标提示内容，默认「复制」 |
| successTip | `successTip`（`Widget?`） | 复制成功后的内容，默认对勾加「复制成功」 |
| icon | `icon`（`Widget?`） | 自定义复制图标 |
| onCopy(e, content, res) | `onCopy(content, success)` | 写入完成后回调，`success` 表示是否成功 |
| render(copied, doCopy, configs) | `builder(context, copied, doCopy)` | 完全自定义复制区域，`doCopy` 触发同样的复制 |
| duration（秒，默认 3） | `duration`（默认 `Duration(seconds: 3)`） | 成功状态持续时间 |

与上游的差异：

- 写入剪贴板失败时不显示成功状态，`onCopy` 的 `success` 为 false；上游无论成败都显示。
- `builder` 比上游的 `render` 多一个 `BuildContext` 参数。
- 成功提示里对勾和文字之间有 4px 间距（取 `iconPrefixMarginRight`），上游没有显式间距。
- 上游在启用 copyable 时改用 JS 截断以保证图标可见；本移植用 Row 布局，图标始终可见。

提示框需要 `Overlay` 祖先。

## 主题定制

```dart
SemiTheme(
  data: const SemiThemeData.light(
    colors: SemiColors(
      colorText0: Color(0xff203040),
      colorLink: Color(0xff006644),
      colorLinkHover: Color(0xff008855),
      colorLinkActive: Color(0xff004422),
      colorLinkVisited: Color(0xff663399),
      colorPrimaryLightDefault: Color(0xffe4f4ee),
    ),
  ),
  child: const SemiText('主题正文'),
);
// 将 data 替换为 SemiThemeData.dark()，或 copyWith(colors: ...)，即可刷新子树。
```

仅支持 String 和末尾省略，不实现富文本 children、中间截断、suffix、展开或 tooltip。标题和段落分别使用 SemiTitle 与 [SemiParagraph](semi_paragraph.md)。原有 Title 占位保持不变。测试验证布局与行为，不保证不同平台字体、emoji 字形及浏览器 inline 逐像素一致。

## 排版主题

`SemiThemeData.typography` 使用强类型不可变 `SemiTypographyTokens`。默认字体为 Inter，fallback 按上游 `$font-family-regular` 保留顺序；字号 small/regular 为 12/14，heading1..6 为 32/28/24/20/18/16；对应逻辑像素行高为 16/20 与 44/40/32/28/24/22。light/regular/bold 字重为 200/400/600。字号、字重和字体来源是 `packages/semi-theme-default/scss/variables.scss`；行高来源是 `_font.scss` 对应 mixin 的字面量，没有独立 Sass 变量。这些配置不加入 383 个 CSS token 的 manifest。

```dart
final base = const SemiThemeData.light();
final customized = base.copyWith(
  typography: base.typography.copyWith(
    fontFamily: 'MyAppFont',
    fontFamilyFallback: ['PingFang SC', 'Arial'],
    fontSizeRegular: 16,
    lineHeightRegular: 24,
    fontSizeHeading2: 30,
    lineHeightHeading2: 42,
    fontWeightBold: FontWeight.w700,
  ),
);
SemiTheme(data: customized, child: const SemiTitle('主题标题', heading: 2));
SemiTheme(data: customized, child: const SemiText('主题正文'));
final dark = customized.copyWith(dark: true); // 保留全部排版覆盖
```

字号与行高是独立 token；只改字号仍保留该级别的逻辑像素行高，Flutter `TextStyle.height` 为 `lineHeight / fontSize`。显式 style 最后合并（其 inherit:false 遵循 Flutter 整份替换语义）；显式 weight 优先于 strong/主题默认字重。标题 regular/normal 权重不改变主题字号与行高。SemiText 的 size:inherit 保留 DefaultTextStyle 的字号、行高、字体及 fallback，常规字重仍使用主题 regular。

fallback 在构造和 copyWith 时防御性复制且不可修改。copyWith 的 null 表示保留；要清除字体族，使用 `SemiTypographyTokens(fontFamily: null)` 替换整组。默认组可用 `const SemiTypographyTokens.defaults()`，因此 const light/dark 仍可使用。自定义构造为保证 fallback 防御性复制使用非 const 构造。

这里只提供字体配置，不下载或打包字体、不修改 pubspec，也不自动翻译 `-apple-system`、`BlinkMacSystemFont`、`sans-serif` 等平台别名。宿主负责安装或注册字体，并按目标平台需要覆盖字体名称。局部主题可从 `SemiTheme.of(context).copyWith(typography: ...)` 派生；相同亮暗模式下修改任意排版值同样通知子树。

## Typography 组件颜色

`SemiThemeData.components.typography` 提供应用级 19 个颜色及 75 个度量可空覆盖，`SemiTypographyTheme(data: ..., child: ...)` 提供可嵌套局部补丁；颜色统一通过 `SemiTypographyTheme.resolve(context)` 解析。未覆盖度量实时引用 `SemiThemeData.typography`，组件级覆盖优先。应用和局部例子、全部 Sass 映射、优先级及 null/reset 边界见 [组件排版主题](typography_theme.md)。禁用链接默认使用 colorLink，仍不可激活。
