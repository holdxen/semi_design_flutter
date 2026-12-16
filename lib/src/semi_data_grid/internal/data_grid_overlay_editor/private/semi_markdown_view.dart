import 'package:flutter/widgets.dart';

import '../../../../theme/semi_theme.dart';

/// A small, dependency-free Markdown preview for the overlay editor.
///
/// Upstream renders markdown with `marked` (`MarkdownDiv`). Flutter has no
/// bundled Markdown renderer, so this covers the common block and inline
/// forms while keeping the widget tree lightweight.
class SemiMarkdownView extends StatelessWidget {
  const SemiMarkdownView({super.key, required this.data, this.onLinkTap});

  final String data;
  final void Function(String url)? onLinkTap;

  @override
  Widget build(BuildContext context) {
    final baseStyle = DefaultTextStyle.of(context).style;
    final base = baseStyle.fontSize == null
        ? baseStyle.copyWith(fontSize: 14)
        : baseStyle;
    final semi = SemiTheme.of(context);
    final linkColor = semi.colors.colorPrimary;
    final codeBackground = semi.colors.colorFill0;
    final lines = data.replaceAll('\r\n', '\n').split('\n');
    final blocks = <Widget>[];
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      if (line.trim().isEmpty) {
        i++;
        continue;
      }
      final trimmedLeft = line.trimLeft();
      if (trimmedLeft.startsWith('```')) {
        i++;
        final code = <String>[];
        while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
          code.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: codeBackground,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              code.join('\n'),
              style: base.copyWith(fontFamily: 'monospace'),
            ),
          ),
        );
        continue;
      }

      final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
      if (heading != null) {
        final level = heading.group(1)!.length;
        final scale = (1.6 - (level - 1) * 0.1).clamp(1.0, 1.6);
        final style = base.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: base.fontSize! * scale,
        );
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text.rich(
              TextSpan(
                style: style,
                children: _inline(
                  heading.group(2)!,
                  style,
                  linkColor,
                  codeBackground,
                  onLinkTap,
                ),
              ),
            ),
          ),
        );
        i++;
        continue;
      }

      final list = RegExp(r'^(\s*)([-*+]|\d+\.)\s+(.*)$').firstMatch(line);
      if (list != null) {
        final indent = list.group(1)!.length * 8.0;
        final marker = list.group(2)!;
        final prefix = marker.endsWith('.') ? marker : '•';
        blocks.add(
          Padding(
            padding: EdgeInsets.only(left: indent, top: 1, bottom: 1),
            child: Text.rich(
              TextSpan(
                style: base,
                children: [
                  TextSpan(text: '$prefix '),
                  ..._inline(
                    list.group(3)!,
                    base,
                    linkColor,
                    codeBackground,
                    onLinkTap,
                  ),
                ],
              ),
            ),
          ),
        );
        i++;
        continue;
      }

      final paragraph = <String>[];
      while (i < lines.length) {
        final next = lines[i];
        if (next.trim().isEmpty ||
            next.trimLeft().startsWith('```') ||
            RegExp(r'^(#{1,6})\s+').hasMatch(next) ||
            RegExp(r'^(\s*)([-*+]|\d+\.)\s+').hasMatch(next)) {
          break;
        }
        paragraph.add(next.trim());
        i++;
      }
      final text = paragraph.join(' ');
      blocks.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Text.rich(
            TextSpan(
              style: base,
              children: _inline(
                text,
                base,
                linkColor,
                codeBackground,
                onLinkTap,
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }
}

final RegExp _inlinePattern = RegExp(
  r'\*\*(.+?)\*\*|__(.+?)__|\*(.+?)\*|_(.+?)_|`([^`]+)`|\[([^\]]+)\]\(([^)]+)\)',
);

List<InlineSpan> _inline(
  String text,
  TextStyle base,
  Color linkColor,
  Color codeBackground,
  void Function(String url)? onLinkTap,
) {
  final spans = <InlineSpan>[];
  var index = 0;
  for (final match in _inlinePattern.allMatches(text)) {
    if (match.start > index) {
      spans.add(TextSpan(text: text.substring(index, match.start)));
    }
    final strong = match.group(1) ?? match.group(2);
    final emphasis = match.group(3) ?? match.group(4);
    final code = match.group(5);
    final linkText = match.group(6);
    final linkUrl = match.group(7);
    if (strong != null) {
      spans.add(
        TextSpan(
          text: strong,
          style: base.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    } else if (emphasis != null) {
      spans.add(
        TextSpan(
          text: emphasis,
          style: base.copyWith(fontStyle: FontStyle.italic),
        ),
      );
    } else if (code != null) {
      spans.add(
        TextSpan(
          text: code,
          style: base.copyWith(
            fontFamily: 'monospace',
            backgroundColor: codeBackground,
          ),
        ),
      );
    } else if (linkText != null) {
      final linkStyle = base.copyWith(
        color: linkColor,
        decoration: TextDecoration.underline,
      );
      if (onLinkTap != null && linkUrl != null) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () => onLinkTap(linkUrl),
              child: Text(linkText, style: linkStyle),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: linkText, style: linkStyle));
      }
    }
    index = match.end;
  }
  if (index < text.length) {
    spans.add(TextSpan(text: text.substring(index)));
  }
  return spans;
}
