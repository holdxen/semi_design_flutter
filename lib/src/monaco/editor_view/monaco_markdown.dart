// Small Markdown renderer for hover and suggestion documentation. It
// supports fenced code, ATX headings, quotes, flat lists, and basic inline
// formatting. Images, nested lists, and tables are unsupported.
import 'package:flutter/painting.dart';

final RegExp _lineEnding = RegExp(r'\r\n?|\n');
final RegExp _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final RegExp _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*)|$)');
final RegExp _closingHashes = RegExp(r'(?:^|[ \t]+)#+$');
final RegExp _quote = RegExp(r'^ {0,3}>[ \t]?(.*)$');
final RegExp _listItem = RegExp(r'^( {0,3})([-+*]|[0-9]{1,9}[.)])[ \t]+(.*)$');
final RegExp _inlineLink = RegExp(
  r'\[([^\[\]\r\n]+)\]\(((?:[^()\s<>]|\([^()\s<>]*\))+)\)',
);

InlineSpan parseMonacoMarkdown(String source, {required TextStyle baseStyle}) {
  final List<InlineSpan> spans = <InlineSpan>[];
  final List<String> lines = source.split(_lineEnding);
  final List<String> prose = <String>[];
  final TextSpan lineBreak = TextSpan(text: '\n', style: baseStyle);

  for (int lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    final String line = lines[lineIndex];
    final RegExpMatch? fence = _fence.firstMatch(line);
    final String? fenceMarker = fence?.group(1);
    final bool opensFence =
        fenceMarker != null &&
        (fenceMarker[0] == '~' || !fence!.group(2)!.contains('`'));
    final RegExpMatch? heading = _heading.firstMatch(line);
    final RegExpMatch? quote = _quote.firstMatch(line);
    final RegExpMatch? item = _listItem.firstMatch(line);

    if (!opensFence && heading == null && quote == null && item == null) {
      prose.add(line);
      continue;
    }
    if (prose.isNotEmpty) {
      _appendInline(spans, prose.join('\n'), baseStyle);
      spans.add(lineBreak);
      prose.clear();
    }

    if (opensFence) {
      final int codeStart = lineIndex + 1;
      lineIndex = codeStart;
      while (lineIndex < lines.length) {
        final RegExpMatch? closingFence = _fence.firstMatch(lines[lineIndex]);
        final String? closingMarker = closingFence?.group(1);
        if (closingMarker != null &&
            closingMarker[0] == fenceMarker[0] &&
            closingMarker.length >= fenceMarker.length &&
            closingFence!.group(2)!.trim().isEmpty) {
          break;
        }
        lineIndex++;
      }
      spans.add(
        TextSpan(
          text: lines.sublist(codeStart, lineIndex).join('\n'),
          style: _codeStyle(baseStyle),
        ),
      );
    } else if (heading != null) {
      final int level = heading.group(1)!.length;
      final String title = (heading.group(2) ?? '')
          .trimRight()
          .replaceFirst(_closingHashes, '')
          .trimRight();
      _appendInline(
        spans,
        title,
        baseStyle.copyWith(
          fontWeight: FontWeight.bold,
          fontSize: (baseStyle.fontSize ?? 14) + 7 - level,
        ),
      );
    } else if (quote != null) {
      final TextStyle quoteStyle = baseStyle.copyWith(
        fontStyle: FontStyle.italic,
      );
      spans.add(TextSpan(text: '│ ', style: quoteStyle));
      _appendInline(spans, quote.group(1)!, quoteStyle);
    } else if (item != null) {
      final String marker = item.group(2)!;
      final String displayMarker = marker.length == 1 ? '•' : marker;
      spans.add(
        TextSpan(text: '${item.group(1)}$displayMarker ', style: baseStyle),
      );
      _appendInline(spans, item.group(3)!, baseStyle);
    }

    if (lineIndex + 1 < lines.length) spans.add(lineBreak);
  }

  _appendInline(spans, prose.join('\n'), baseStyle);
  if (spans.isEmpty) return TextSpan(text: '', style: baseStyle);
  return TextSpan(children: spans);
}

TextStyle _codeStyle(TextStyle baseStyle) => baseStyle.copyWith(
  fontFamily: 'monospace',
  backgroundColor:
      baseStyle.color?.withValues(alpha: 0.12) ?? const Color(0x1F808080),
);

void _appendInline(List<InlineSpan> spans, String source, TextStyle baseStyle) {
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
        spans.add(
          TextSpan(
            text: source.substring(i + 1, close),
            style: _codeStyle(baseStyle),
          ),
        );
        i = close + 1;
        continue;
      }
    }
    if (source.startsWith('**', i)) {
      final int close = source.indexOf('**', i + 2);
      if (close != -1 && close > i + 2) {
        flushPlain();
        spans.add(
          TextSpan(
            text: source.substring(i + 2, close),
            style: baseStyle.copyWith(fontWeight: FontWeight.bold),
          ),
        );
        i = close + 2;
        continue;
      }
    }
    if (source[i] == '*' && (i + 1 >= source.length || source[i + 1] != '*')) {
      final int close = source.indexOf('*', i + 1);
      if (close != -1 && close > i + 1) {
        flushPlain();
        spans.add(
          TextSpan(
            text: source.substring(i + 1, close),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
        i = close + 1;
        continue;
      }
    }
    if (source[i] == '[' && (i == 0 || source[i - 1] != '!')) {
      final Match? link = _inlineLink.matchAsPrefix(source, i);
      if (link != null) {
        flushPlain();
        _appendInline(
          spans,
          link.group(1)!,
          baseStyle.copyWith(
            decoration: TextDecoration.combine(<TextDecoration>[
              if (baseStyle.decoration case final TextDecoration decoration)
                decoration,
              TextDecoration.underline,
            ]),
          ),
        );
        // The documentation span API has no link activation callback.
        spans.add(TextSpan(text: ' (${link.group(2)})', style: baseStyle));
        i = link.end;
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
}
