// 括号对着色（Monaco 的 bracket pair colorization / "rainbow brackets"）。
//
// 思路和 [SyntaxHighlighter] 一样是「按行顺序、有状态、带缓存」：
//   * 默认按总嵌套深度取色槽（`nestingLevel`）；当
//     [BracketColorizer.independentColorPoolPerBracketType] 为 true 时按同类
//     开括号的独立嵌套层级取色槽（`nestingLevelOfEqualBracketType`）；
//   * 与它配对的闭括号复用开括号的颜色，于是同一对括号同色、不同层不同色；
//   * 跨行成立，因为深度会跨行累积。
//
// 这里只产出「字符偏移 → 颜色槽位（int）」，真正的 ARGB 由调用方用当前主题的调色板
// 解析（见 [applyBracketColors]）。这样切换深/浅色主题不需要清空缓存。
//
// 已知简化：不区分字符串/注释里的括号（没有标准 token 类型信息），一律按结构着色。
// 对演示和大多数结构化代码足够；真要严格，可后续把 token 的 standardTokenType 一起
// 从 `_spansFromBinary` 里带出来。
import 'dart:ui' show Color;

import 'syntax_highlighter.dart' show SyntaxSpan;

/// 深色主题下的一组括号颜色（VS Code 风格）。
const List<int> kBracketPaletteDark = <int>[
  0xFFFFD700, // gold
  0xFFDA70D6, // orchid
  0xFF179FFF, // dodger blue
  0xFF4EC9B0, // teal
  0xFFCE9178, // orange
  0xFFC586C0, // purple
];

/// 浅色主题下的一组括号颜色（提高白底可读性）。
const List<int> kBracketPaletteLight = <int>[
  0xFFB08600,
  0xFFAF00DB,
  0xFF0070C1,
  0xFF267F99,
  0xFFA31515,
  0xFF795E26,
];

/// 根据背景亮度选一套括号调色板。
List<int> bracketPaletteFor(Color background) =>
    background.computeLuminance() < 0.5
        ? kBracketPaletteDark
        : kBracketPaletteLight;

class _OpenBracket {
  const _OpenBracket(this.char, this.colorIndex);

  /// 开括号字符的 code unit：`(` / `[` / `{`。
  final int char;

  /// 该括号使用的颜色槽位。
  final int colorIndex;
}

/// 为一篇文档计算每个括号的颜色槽位，逐行缓存、可增量失效。
class BracketColorizer {
  static const int _openParen = 0x28; // (
  static const int _closeParen = 0x29; // )
  static const int _openBracket = 0x5B; // [
  static const int _closeBracket = 0x5D; // ]
  static const int _openBrace = 0x7B; // {
  static const int _closeBrace = 0x7D; // }

  static bool _isOpen(int c) =>
      c == _openParen || c == _openBracket || c == _openBrace;

  static bool _isClose(int c) =>
      c == _closeParen || c == _closeBracket || c == _closeBrace;

  static int _matchingOpen(int close) => switch (close) {
        _closeParen => _openParen,
        _closeBracket => _openBracket,
        _closeBrace => _openBrace,
        _ => -1,
      };

  bool _independentColorPoolPerBracketType = false;

  /// `editor.bracketPairColorization.independentColorPoolPerBracketType`（默认 false）。
  ///
  /// false：按总嵌套深度取色槽（upstream `BracketInfo.nestingLevel`）；
  /// true：按相同开括号类型的嵌套层级取色槽（upstream
  /// `BracketInfo.nestingLevelOfEqualBracketType`，0 起算），使 `(`、`[`、`{`
  /// 各自拥有独立的颜色池。切换时清空行缓存以便下一帧整体重算。
  bool get independentColorPoolPerBracketType =>
      _independentColorPoolPerBracketType;

  set independentColorPoolPerBracketType(bool value) {
    if (_independentColorPoolPerBracketType == value) return;
    _independentColorPoolPerBracketType = value;
    invalidateAll();
  }

  /// 每行结束时的括号栈（1-based；索引 0 占位）。
  final List<List<_OpenBracket>?> _lineEndStack = <List<_OpenBracket>?>[null];

  /// 每行「字符偏移 → 颜色槽位」（1-based；索引 0 占位）。
  final List<Map<int, int>?> _lineColors = <Map<int, int>?>[null];

  /// 第一行失效位置；null 表示全部有效。初始视为第 1 行起全部待算。
  int? _staleFrom = 1;

  bool _isStale(int lineNumber) {
    final int? from = _staleFrom;
    return from != null && lineNumber >= from;
  }

  /// [lineNumber] 行每个括号的「字符偏移 → 颜色槽位」。
  ///
  /// [lineText] 读取模型行文本（不含换行）；[totalLines] 限制向前计算的范围。
  Map<int, int> colorsFor(
    int lineNumber,
    String Function(int line) lineText, {
    required int totalLines,
  }) {
    final int target = lineNumber < 1
        ? 1
        : (lineNumber > totalLines ? totalLines : lineNumber);

    while (_lineEndStack.length <= target) {
      _lineEndStack.add(null);
      _lineColors.add(null);
    }

    if (_isStale(target) || _lineColors[target] == null) {
      if (!_isStale(target)) {
        _staleFrom = _firstUnknownAtOrBefore(target);
      }
      _retokenize(lineText, target);
    }
    return _lineColors[target] ?? const <int, int>{};
  }

  int _firstUnknownAtOrBefore(int target) {
    int line = target;
    while (line >= 1) {
      if (_lineEndStack[line] != null) return line + 1;
      line--;
    }
    return 1;
  }

  void _retokenize(String Function(int line) lineText, int target) {
    int line = _staleFrom ?? 1;
    if (line < 1) line = 1;

    while (line <= target) {
      final String text = lineText(line);
      final List<_OpenBracket>? previous =
          line > 1 ? _lineEndStack[line - 1] : null;
      final List<_OpenBracket> stack =
          previous == null ? <_OpenBracket>[] : List<_OpenBracket>.of(previous);
      final List<_OpenBracket>? previousEnd = _lineEndStack[line];
      final Map<int, int> colors = <int, int>{};
      // 同类开括号计数（仅 independentColorPoolPerBracketType 为 true 时使用）。
      // 计数只取决于栈内各开括号的 char 序列，因此 `_sameStack`（比较 char 与
      // colorIndex）相等时也必然有相同的 per-type 计数，提前结束缓存依然正确。
      final Map<int, int>? openCountByChar = _independentColorPoolPerBracketType
          ? <int, int>{}
          : null;
      if (openCountByChar != null) {
        for (final _OpenBracket b in stack) {
          openCountByChar[b.char] = (openCountByChar[b.char] ?? 0) + 1;
        }
      }

      for (int i = 0; i < text.length; i++) {
        final int c = text.codeUnitAt(i);
        if (_isOpen(c)) {
          final int colorIndex = openCountByChar != null
              ? (openCountByChar[c] ?? 0)
              : stack.length;
          colors[i] = colorIndex;
          stack.add(_OpenBracket(c, colorIndex));
          if (openCountByChar != null) {
            openCountByChar[c] = colorIndex + 1;
          }
        } else if (_isClose(c)) {
          final int open = _matchingOpen(c);
          if (stack.isNotEmpty && stack.last.char == open) {
            colors[i] = stack.removeLast().colorIndex;
            if (openCountByChar != null) {
              final int next = (openCountByChar[open] ?? 1) - 1;
              openCountByChar[open] = next < 0 ? 0 : next;
            }
          } else {
            // 没有配对的闭括号：用当前深度（或当前同类深度）取色，避免它「无色」。
            // 与 upstream 的 UnexpectedClosingBracket 专用 unexpected-closing-bracket
            // 色不同，port 沿用既有「栈不弹栈」模型给未配对闭括号分配色槽。
            colors[i] = openCountByChar != null
                ? (openCountByChar[open] ?? 0)
                : stack.length;
          }
        }
      }

      _lineColors[line] = colors;
      _lineEndStack[line] = stack;

      if (previousEnd != null && _sameStack(stack, previousEnd)) {
        // 结束栈与上次一致 → 其后的行状态不变，缓存仍然可信。
        _staleFrom = null;
        return;
      }
      line++;
    }

    _staleFrom = (target + 1 < _lineEndStack.length) ? target + 1 : null;
  }

  static bool _sameStack(List<_OpenBracket> a, List<_OpenBracket> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].char != b[i].char || a[i].colorIndex != b[i].colorIndex) {
        return false;
      }
    }
    return true;
  }

  /// 标记从 [lineNumber] 起失效（编辑后调用）。
  void invalidateFrom(int lineNumber) {
    final int from = lineNumber < 1 ? 1 : lineNumber;
    if (from >= _lineEndStack.length) return;
    final int? current = _staleFrom;
    _staleFrom = current == null || from < current ? from : current;
  }

  /// 全部失效（文档整体替换后调用）。
  void invalidateAll() {
    _lineEndStack
      ..clear()
      ..add(null);
    _lineColors
      ..clear()
      ..add(null);
    _staleFrom = 1;
  }

  /// 裁剪缓存到前 [lineCount] 行（删除后调用）。
  void truncateTo(int lineCount) {
    final int keep = lineCount + 1;
    if (_lineEndStack.length > keep) {
      _lineEndStack.removeRange(keep, _lineEndStack.length);
      _lineColors.removeRange(keep, _lineColors.length);
    }
    final int? from = _staleFrom;
    if (from != null && from >= keep) _staleFrom = 1;
  }
}

/// 把括号颜色叠加到一行的 [spans] 上，返回新的 span 列表。
///
/// 逐字符确定「有效前景色」（括号字符用调色板色，否则沿用所在语法 span 的颜色，未覆盖
/// 处用 [baseColor]），再把相邻同样式片段合并成一个 [SyntaxSpan]。背景色、字体样式
/// 与 CSS 相关字段（字号/字体/装饰/光标/内边距盒与圆角）都沿用语法 span。
List<SyntaxSpan> applyBracketColors(
  List<SyntaxSpan> spans,
  int length,
  Map<int, int> colorIndexes,
  List<int> palette,
  int baseColor,
) {
  if (colorIndexes.isEmpty || length <= 0 || palette.isEmpty) return spans;

  final List<SyntaxSpan> out = <SyntaxSpan>[];
  int spanIndex = 0;
  int runStart = 0;
  SyntaxSpan? runTemplate;
  bool started = false;

  void flush(int end) {
    if (end <= runStart) return;
    final SyntaxSpan? template = runTemplate;
    out.add(
      template == null
          ? SyntaxSpan(start: runStart, end: end, foreground: baseColor)
          : template.withOffsets(runStart, end),
    );
    runStart = end;
  }

  for (int i = 0; i < length; i++) {
    while (spanIndex < spans.length && spans[spanIndex].end <= i) {
      spanIndex++;
    }
    final SyntaxSpan? span =
        (spanIndex < spans.length && spans[spanIndex].start <= i)
            ? spans[spanIndex]
            : null;

    final int bracketIndex = colorIndexes[i] ?? -1;
    final int color = bracketIndex >= 0
        ? palette[bracketIndex % palette.length]
        : (span?.foreground ?? baseColor);
    // The effective style of this cell: the covering grammar span with the
    // bracket colour applied, or a plain base-style span. Comparing the whole
    // style (not only foreground/background/fontStyle) keeps spans whose CSS
    // fields differ apart and reuses the covering span as the run template, so
    // all CSS-facing fields survive colourisation.
    final SyntaxSpan effective = span == null
        ? SyntaxSpan(start: 0, end: 0, foreground: color)
        : span.withForeground(color);

    if (!started) {
      runTemplate = effective;
      started = true;
    } else if (!(runTemplate?.sameStyle(effective) ?? false)) {
      flush(i);
      runTemplate = effective;
    }
  }
  flush(length);
  return out;
}
