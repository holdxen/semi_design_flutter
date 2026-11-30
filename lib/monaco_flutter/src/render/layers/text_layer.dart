import 'package:flutter/rendering.dart'
    show Color, Offset, TextDirection, TextPainter, TextSpan;

import '../../engine/render_target.dart';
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

    final EditorRenderTarget? renderTarget = ctx.controller.renderTarget;
    if (renderTarget != null) {
      _paintFromEngine(ctx, renderTarget);
      ctx.canvas.restore();
      return;
    }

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

  /// Paints rows straight from the engine's view model.
  ///
  /// The component layer's row model is one row per *model* line; the engine's
  /// is one row per *view* line, so wrapped lines arrive as several rows whose
  /// `content` slices concatenate to the model line. Rows are painted at their
  /// own vertical index rather than at the row of the model line.
  void _paintFromEngine(MonacoPaintContext ctx, EditorRenderTarget renderTarget) {
    final int rowCount = renderTarget.getLineCount();
    final SyntaxHighlighter? highlighter = ctx.controller.highlighter;
    for (int row = 0; row < rowCount; row++) {
      final EditorRenderLine line = renderTarget.renderLine(row + 1);
      if (line.content.isEmpty) continue;
      final double y = ctx.padding + row * ctx.lineHeight;
      if (y > ctx.textArea.bottom) break;
      if (y + ctx.lineHeight < ctx.textArea.top) continue;

      if (highlighter == null) {
        final TextPainter tp = TextPainter(
          text: TextSpan(text: line.content, style: ctx.textStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        tp.paint(ctx.canvas, Offset(ctx.textLeft, y));
        tp.dispose();
        continue;
      }

      final TextPainter tp = TextPainter(
        text: TextSpan(
            children: _spansForContent(
                ctx, line.content, highlighter)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      tp.paint(ctx.canvas, Offset(ctx.textLeft, y));
      tp.dispose();
    }
  }

  /// Same span construction as [_spans], for text that is already wrapped.
  ///
  /// The engine already expanded tabs into the slice, so no
  /// `origToExpanded` mapping applies here.
  List<TextSpan> _spansForContent(
      MonacoPaintContext ctx, String content, SyntaxHighlighter highlighter) {
    final List<MonacoToken> tokens = highlighter.tokenizeLine(content);
    final List<TextSpan> spans = <TextSpan>[];
    int pos = 0;
    for (final MonacoToken t in tokens) {
      final int start = t.start.clamp(0, content.length);
      final int end = t.end.clamp(0, content.length);
      if (start > pos) {
        spans.add(TextSpan(
            text: content.substring(pos, start), style: ctx.textStyle));
      }
      if (end > start) {
        spans.add(TextSpan(
          text: content.substring(start, end),
          style: ctx.textStyle
              .copyWith(color: _colorFor(ctx, t.type, scope: t.scope)),
        ));
      }
      pos = end > pos ? end : pos;
    }
    if (pos < content.length) {
      spans.add(
          TextSpan(text: content.substring(pos), style: ctx.textStyle));
    }
    return spans;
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
