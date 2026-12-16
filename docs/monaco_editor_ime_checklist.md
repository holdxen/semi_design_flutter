# Monaco 编辑器 IME / 平台手测清单

> 状态：**未完成**（当前自动化测试只覆盖 Widget 级 TextInputClient 模拟；真实 macOS/Web 输入法需要人工验证）。

## 准备

1. `cd example && flutter run -d macos`（或 `flutter run -d chrome`）。
2. 打开“编辑器 → CodeEditor 可编辑代码编辑器”。
3. 依次执行下列场景，记录平台、输入法、Flutter 版本与结果。

## 场景

- [ ] 中文拼音组合输入：输入拼音但不上屏时，preedit 显示在光标处，文档值不被提前修改。
- [ ] 候选上屏：提交候选后，最终文本正确，preedit 清除，undo 一次只回到提交前。
- [ ] 组合中 Backspace/方向键：不破坏组合状态，不产生多余提交。
- [ ] 多行粘贴：保留换行、EOL 统一为文档 EOL，undo 一步。
- [ ] 选区复制/剪切/粘贴；空选区时复制/剪切整行行为。
- [ ] Enter 自动缩进；Tab 缩进/选区缩进；Shift+Tab 反缩进。
- [ ] 自动闭合：`{`、`(`、`"` 补全与跳过闭合符，删除成对。
- [ ] Ctrl/Cmd+Z / Shift+Z 撤销重做，选区恢复。
- [ ] 鼠标拖拽选区、双击选词、Alt/Option+点击多光标。
- [ ] 输入 `a` 触发 suggest 后按 Enter/Tab；Esc 关闭。
- [ ] hover provider 演示页（`codeEditorLanguage`）悬停显示 tooltip。

## 结果记录

| 平台 | 输入法 | 结果 | 备注 |
|---|---|---|---|
| macOS | 系统拼音 | 待测 | |
| Chrome | 系统输入法 | 待测 | |
