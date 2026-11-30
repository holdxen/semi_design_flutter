import 'package:flutter/rendering.dart'
    show Color, Offset, TextDirection, TextPainter, TextSpan;

import '../text_measurement.dart';
import '../tokens.dart';
import 'layer.dart';

/// Paints the visible slice of the document text, one visual line at a time.
///
/// When the controller has a [SyntaxHighlighter], each line is painted as
/// colored spans; otherwise the cached plain [TextPainter] is reused.
class TextLayer extends MonacoLayer {
  const TextLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (ctx.visibleLines.isEmpty) return;

    ctx.canvas.save();
    ctx.canvas.clipRect(ctx.textArea);

    final SyntaxHighlighter? highlighter = ctx.controller.highlighter;
    for (final int line in ctx.visibleLines) {
      final String content = ctx.controller.lineAt(line);
      if (content.isEmpty) continue;
      final double y = ctx.lineTop(line);

      final LineTextMetrics metrics = ctx.lineMetrics(line);
      if (highlighter == null) {
        metrics.painter.paint(ctx.canvas, Offset(ctx.textLeft, y));
        continue;
      }

      final TextPainter tp = TextPainter(
        text: TextSpan(
            children: _spans(ctx, content, metrics, highlighter)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      tp.paint(ctx.canvas, Offset(ctx.textLeft, y));
      tp.dispose();
    }

    ctx.canvas.restore();
  }

  List<TextSpan> _spans(MonacoPaintContext ctx, String content,
      LineTextMetrics metrics, SyntaxHighlighter highlighter) {
    final String expanded = metrics.expanded;
    String slice(int from, int to) {
      final int a = metrics.origToExpanded[from.clamp(0, content.length)];
      final int b = metrics.origToExpanded[to.clamp(0, content.length)];
      return expanded.substring(a.clamp(0, expanded.length), b.clamp(0, expanded.length));
    }

    final List<MonacoToken> tokens = highlighter.tokenizeLine(content);
    final List<TextSpan> spans = <TextSpan>[];
    int pos = 0;
    for (final MonacoToken t in tokens) {
      final int start = t.start.clamp(0, content.length);
      final int end = t.end.clamp(0, content.length);
      if (start > pos) {
        spans.add(TextSpan(text: slice(pos, start), style: ctx.textStyle));
      }
      if (end > start) {
        spans.add(TextSpan(
          text: slice(start, end),
          style: ctx.textStyle
              .copyWith(color: _colorFor(ctx, t.type, scope: t.scope)),
        ));
      }
      pos = end > pos ? end : pos;
    }
    if (pos < content.length) {
      spans.add(TextSpan(text: slice(pos, content.length), style: ctx.textStyle));
    }
    return spans;
  }

  Color _colorFor(MonacoPaintContext ctx, MonacoTokenType type,
      {String? scope}) {
    final String s = scope ?? _scopeOf(type);
    // Monaco themes register compound scopes (`keyword.control`,
    // `entity.name.function`); walk the dot segments so a real Monarch scope
    // resolves to the most specific available colour.
    String probe = s;
    while (true) {
      final Color? themed = ctx.theme.tokenColors[probe];
      if (themed != null) return themed;
      final int dot = probe.lastIndexOf('.');
      if (dot < 0) break;
      probe = probe.substring(0, dot);
    }
    switch (type) {
      case MonacoTokenType.keyword:
        return ctx.theme.tokenKeyword;
      case MonacoTokenType.string:
        return ctx.theme.tokenString;
      case MonacoTokenType.comment:
        return ctx.theme.tokenComment;
      case MonacoTokenType.number:
        return ctx.theme.tokenNumber;
      case MonacoTokenType.plain:
        return ctx.theme.foreground;
    }
  }

  static String _scopeOf(MonacoTokenType type) => switch (type) {
        MonacoTokenType.keyword => 'keyword',
        MonacoTokenType.string => 'string',
        MonacoTokenType.comment => 'comment',
        MonacoTokenType.number => 'number',
        MonacoTokenType.plain => 'plain',
      };
}
