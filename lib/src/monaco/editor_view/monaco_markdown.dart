// Tiny markdown-ish inline renderer for hover/suggestion documentation.
//
// Supported: `inline code`, **bold**, *italic*, and line breaks. This is
// deliberately not a full markdown parser; it covers the shapes language
// providers commonly return without adding a dependency.
import 'package:flutter/painting.dart';

InlineSpan parseMonacoMarkdown(
  String source, {
  required TextStyle baseStyle,
}) {
  final List<InlineSpan> spans = <InlineSpan>[];
  final StringBuffer plain = StringBuffer();

  void flushPlain() {
    if (plain.isEmpty) return;
    spans.add(TextSpan(text: plain.toString(), style: baseStyle));
    plain.clear();
  }

  int i = 0;
  while (i < source.length) {
    if (source.startsWith('`', i)) {
      final int close = source.indexOf('`', i + 1);
      if (close != -1) {
        flushPlain();
        spans.add(TextSpan(
          text: source.substring(i + 1, close),
          style: baseStyle.copyWith(
            fontFamily: 'monospace',
            backgroundColor: baseStyle.color?.withValues(alpha: 0.12),
          ),
        ));
        i = close + 1;
        continue;
      }
    }
    if (source.startsWith('**', i)) {
      final int close = source.indexOf('**', i + 2);
      if (close != -1 && close > i + 2) {
        flushPlain();
        spans.add(TextSpan(
          text: source.substring(i + 2, close),
          style: baseStyle.copyWith(fontWeight: FontWeight.bold),
        ));
        i = close + 2;
        continue;
      }
    }
    if (source[i] == '*' && (i + 1 >= source.length || source[i + 1] != '*')) {
      final int close = source.indexOf('*', i + 1);
      if (close != -1 && close > i + 1) {
        flushPlain();
        spans.add(TextSpan(
          text: source.substring(i + 1, close),
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
        i = close + 1;
        continue;
      }
    }
    if (source[i] == '\n') {
      flushPlain();
      spans.add(TextSpan(text: '\n', style: baseStyle));
      i++;
      continue;
    }
    plain.write(source[i]);
    i++;
  }
  flushPlain();
  if (spans.isEmpty) return TextSpan(text: source, style: baseStyle);
  return TextSpan(children: spans);
}
