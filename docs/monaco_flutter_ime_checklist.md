# Monaco for Flutter — 真机 IME 验收清单

自动化已覆盖组合输入状态机（`monaco_flutter_m2_ime_matrix_test.dart`，VM + Chrome）。
以下为**真机**人工验收项，需在目标平台逐项勾选。

## 环境矩阵
| 平台 | 输入法 | 状态 |
|---|---|---|
| macOS | 系统拼音（简体） | ⬜ |
| macOS | 系统日文（罗马字） | ⬜ |
| macOS | 系统韩文（2-beolsik） | ⬜ |
| Windows | 微软拼音 | ⬜ |
| Web(Chrome) | 系统拼音 | ⬜ |
| Web(Chrome) | 日文/韩文 | ⬜ |

## 用例
1. **基础组合**：输入 `nihao` → 候选「你好」→ 上屏，文本正确，光标在词后。
2. **组合取消**：输入预编辑后按 Esc / 点击别处 → 预编辑消失，文档不变。
3. **组合内回退**：预编辑中退格逐字减少候选，最终取消不残留。
4. **单次撤销**：一次「预编辑 + 上屏」后 `Cmd/Ctrl+Z` 应整体撤销为组合前状态。
5. **光标/候选窗定位**：候选窗出现在光标附近（`MonacoTextInputBridge.updateCaretRect`）。
6. **混合输入**：中文上屏后紧接英文 `a`，为独立撤销步骤。
7. **多行**：在行中组合、跨行组合（若输入法支持）位置正确。
8. **选区替换**：选中文本后组合上屏，替换选区。
9. **只读**：`readOnly: true` 时 IME 不改变文本。
10. **焦点切换**：失焦再聚焦，组合状态清空、无重复连接。

## 记录
- 失败项需记录：平台/输入法版本、操作步骤、预期 vs 实际、截图。
- 组合相关回归可先跑：`flutter test test/monaco_flutter_m2_ime_matrix_test.dart` 与
  `flutter test --platform chrome test/monaco_flutter_m2_ime_matrix_test.dart`。
