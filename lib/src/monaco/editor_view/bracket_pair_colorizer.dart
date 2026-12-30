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
// 着色的括号集合由 [BracketColorizer.bracketPairs] 决定（默认语言无关的
// `()[]{}`）。带语言配置时接线层传入上游
// `languageBracketsConfiguration.ts:51-57` 解析出的 colorized 子集
// （`LanguageConfiguration.effectiveColorizedBracketPairs`：声明即用、未声明
// 回退 brackets 去掉 `<`...`>`）；集合外的括号完全不着色
// （upstream `bracketPairsTree.ts:342` 的 colorize 判定）。多字符括号按
// 「前缀更长者优先」匹配（upstream `brackets.ts:64-65` `keys.sort();
// keys.reverse()`），整段 token 的每个 code unit 都取同一色槽。
//
// 已知简化：不区分字符串/注释里的括号（没有标准 token 类型信息），一律按结构着色。
// 对演示和大多数结构化代码足够；真要严格，可后续把 token 的 standardTokenType 一起
// 从 `_spansFromBinary` 里带出来。
import 'dart:ui' show Color;

import '../language/language_configuration.dart' show CharacterPair;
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
  const _OpenBracket(this.pairIndex, this.colorIndex);

  /// 开括号在 [BracketColorizer.bracketPairs] 里的下标。
  final int pairIndex;

  /// 该括号使用的颜色槽位。
  final int colorIndex;
}

/// 集合里一个括号文本的扫描定义（文本 + 所属 pair 下标）。
class _BracketDef {
  const _BracketDef(this.text, this.pairIndex);

  final String text;
  final int pairIndex;
}

/// 为一篇文档计算每个括号的颜色槽位，逐行缓存、可增量失效。
class BracketColorizer {
  /// 无语言配置时的语言无关默认集合（保持本移植引入前的着色行为）。
  ///
  /// 上游没有这一层：`LanguageBracketsConfiguration` 对无配置语言（以及
  /// `languageConfigurationRegistry.ts:307-320` 注册的 plaintext，其
  /// `colorizedBracketPairs: []`）解析出空集合 → 完全不着色。本移植的默认
  /// registry 不注册 plaintext 的 brackets（已记录缺口），因此保留
  /// `()[]{}` 作为无配置回退；一旦调用方给出语言配置，接线层会传入
  /// `effectiveColorizedBracketPairs`，走上游子集语义。
  static const List<CharacterPair> defaultBracketPairs = <CharacterPair>[
    CharacterPair('(', ')'),
    CharacterPair('[', ']'),
    CharacterPair('{', '}'),
  ];

  BracketColorizer({List<CharacterPair>? bracketPairs}) {
    _pairs = bracketPairs == null
        ? defaultBracketPairs
        : List<CharacterPair>.unmodifiable(bracketPairs);
    _rebuildBracketIndex();
  }

  List<CharacterPair> _pairs = defaultBracketPairs;
  List<_BracketDef> _openDefs = const <_BracketDef>[];
  List<_BracketDef> _closeDefs = const <_BracketDef>[];
  late Map<String, int> _firstOpenIndexForClose;

  /// 参与着色的括号对集合（上游「colorized brackets」：
  /// `languageBracketsConfiguration.ts:51-57` 解析出的子集）。
  List<CharacterPair> get bracketPairs => _pairs;

  /// 替换着色集合：集合变化时重建扫描索引并整体失效缓存
  /// （与 [independentColorPoolPerBracketType] 切换同一失效语义）；同值
  /// 重设是 no-op，不清缓存。
  set bracketPairs(List<CharacterPair> value) {
    if (_samePairs(_pairs, value)) return;
    _pairs = List<CharacterPair>.unmodifiable(value);
    _rebuildBracketIndex();
    invalidateAll();
  }

  static bool _samePairs(List<CharacterPair> a, List<CharacterPair> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].open != b[i].open || a[i].close != b[i].close) return false;
    }
    return true;
  }

  /// 按当前 [_pairs] 重建开/闭文本扫描表。
  ///
  /// 排序对齐上游 `BracketTokens.getRegExpStr`（`brackets.ts:64-65`：
  /// `keys.sort(); keys.reverse()`）——倒序字典序使前缀更长的文本先被匹配
  /// （`<<` 先于 `<`、`>>` 先于 `>`）；Dart 用稳定排序按长度降序实现同一
  /// 前缀语义，同长保持配置顺序。空文本对（上游 `filterValidBrackets`
  /// 已在配置解析层丢弃，这里再兜底）不进表。开表先于闭表匹配，对应
  /// `getBracketRegExp` 的 opening-keys-first 顺序
  /// （`languageBracketsConfiguration.ts:98-99`）。
  void _rebuildBracketIndex() {
    final List<_BracketDef> opens = <_BracketDef>[];
    final List<_BracketDef> closes = <_BracketDef>[];
    final Map<String, int> firstOpenForClose = <String, int>{};
    for (int i = 0; i < _pairs.length; i++) {
      final CharacterPair pair = _pairs[i];
      if (pair.open.isNotEmpty) opens.add(_BracketDef(pair.open, i));
      if (pair.close.isNotEmpty) {
        closes.add(_BracketDef(pair.close, i));
        // 未配对闭括号取色用「首个共享该闭文本的开括号」，对齐上游
        // `BracketToken.bracketId = bracketIds.first`
        // （`brackets.ts` createFromLanguage）。
        firstOpenForClose.putIfAbsent(pair.close, () => i);
      }
    }
    int byLengthDesc(_BracketDef a, _BracketDef b) =>
        b.text.length - a.text.length;
    opens.sort(byLengthDesc);
    closes.sort(byLengthDesc);
    _openDefs = List<_BracketDef>.unmodifiable(opens);
    _closeDefs = List<_BracketDef>.unmodifiable(closes);
    _firstOpenIndexForClose = firstOpenForClose;
  }

  /// 在 [text] 的 [index] 处尝试匹配 [defs] 里的某个文本（长者优先），
  /// 返回 pair 下标，无匹配返回 -1。
  static int _matchAt(List<_BracketDef> defs, String text, int index) {
    for (int k = 0; k < defs.length; k++) {
      if (text.startsWith(defs[k].text, index)) return defs[k].pairIndex;
    }
    return -1;
  }

  bool _independentColorPoolPerBracketType = false;

  /// `editor.bracketPairColorization.independentColorPoolPerBracketType`（默认 false）。
  ///
  /// false：按总嵌套深度取色槽（upstream `BracketInfo.nestingLevel`）；
  /// true：按相同开括号类型的嵌套层级取色槽（upstream
  /// `BracketInfo.nestingLevelOfEqualBracketType`，0 起算），使每种开括号
  /// 文本（默认 `(`/`[`/`{`）各自拥有独立的颜色池。切换时清空行缓存以便
  /// 下一帧整体重算。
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
      // 计数只取决于栈内各开括号的 pair 下标序列，因此 `_sameStack`（比较
      // pairIndex 与 colorIndex）相等时也必然有相同的 per-type 计数，提前结束
      // 缓存依然正确。
      final Map<String, int>? openCountByOpen =
          _independentColorPoolPerBracketType ? <String, int>{} : null;
      if (openCountByOpen != null) {
        for (final _OpenBracket b in stack) {
          final String open = _pairs[b.pairIndex].open;
          openCountByOpen[open] = (openCountByOpen[open] ?? 0) + 1;
        }
      }

      int i = 0;
      while (i < text.length) {
        final int openIndex = _matchAt(_openDefs, text, i);
        if (openIndex >= 0) {
          final String open = _pairs[openIndex].open;
          final int colorIndex = openCountByOpen != null
              ? (openCountByOpen[open] ?? 0)
              : stack.length;
          // 多字符开括号整段 token 同色（上游着色装饰覆盖整个 bracket range）。
          for (int j = 0; j < open.length; j++) {
            colors[i + j] = colorIndex;
          }
          stack.add(_OpenBracket(openIndex, colorIndex));
          if (openCountByOpen != null) {
            openCountByOpen[open] = colorIndex + 1;
          }
          i += open.length;
          continue;
        }
        final int closeIndex = _matchAt(_closeDefs, text, i);
        if (closeIndex >= 0) {
          final String close = _pairs[closeIndex].close;
          if (stack.isNotEmpty &&
              _pairs[stack.last.pairIndex].close == close) {
            final _OpenBracket popped = stack.removeLast();
            for (int j = 0; j < close.length; j++) {
              colors[i + j] = popped.colorIndex;
            }
            if (openCountByOpen != null) {
              final String open = _pairs[popped.pairIndex].open;
              final int next = (openCountByOpen[open] ?? 1) - 1;
              openCountByOpen[open] = next < 0 ? 0 : next;
            }
          } else {
            // 没有配对的闭括号：用当前深度（或首个共享该闭文本的开括号的
            // 同类深度）取色，避免它「无色」。与 upstream 的
            // UnexpectedClosingBracket 专用 unexpected-closing-bracket 色不同，
            // port 沿用既有「栈不弹栈」模型给未配对闭括号分配色槽。
            final String open = _pairs[_firstOpenIndexForClose[close]!].open;
            final int colorIndex = openCountByOpen != null
                ? (openCountByOpen[open] ?? 0)
                : stack.length;
            for (int j = 0; j < close.length; j++) {
              colors[i + j] = colorIndex;
            }
          }
          i += close.length;
          continue;
        }
        i++;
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
      if (a[i].pairIndex != b[i].pairIndex ||
          a[i].colorIndex != b[i].colorIndex) {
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
