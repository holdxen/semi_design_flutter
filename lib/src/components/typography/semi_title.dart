import 'package:flutter/widgets.dart';

import 'semi_text.dart';
import '../../theme/semi_typography_theme.dart';

/// String-only Semi Typography.Title, composed with [SemiText].
///
/// Source: packages/semi-ui/typography/title.tsx and
/// packages/semi-foundation/typography/{typography,variables}.scss.
/// Explicit [weight] wins over [strong]; [style] is merged last.
class SemiTitle extends StatelessWidget {
  const SemiTitle(
    this.data, {
    super.key,
    this.heading = 1,
    this.type = SemiTextType.primary,
    this.weight,
    this.strong = false,
    this.disabled = false,
    this.mark = false,
    this.underline = false,
    this.delete = false,
    this.style,
    this.link,
    this.textAlign,
    this.textDirection,
    this.softWrap,
    this.maxLines,
    this.overflow,
    this.semanticsLabel,
    this.selectable = false,
    this.onCopy,
    this.copyable,
  }) : assert(heading >= 1 && heading <= 6),
       assert(maxLines == null || maxLines > 0);

  final String data;
  final int heading;
  final SemiTextType type;
  final FontWeight? weight;
  final bool strong, disabled, mark, underline, delete;
  final TextStyle? style;
  final SemiTextLink? link;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final bool? softWrap;
  final int? maxLines;
  final TextOverflow? overflow;
  final String? semanticsLabel;

  /// Whether the text can be selected and copied (port extension). Requires
  /// an [Overlay] ancestor.
  final bool selectable;

  /// Called with the text copied from the selection. Only used when
  /// [selectable] is true.
  final ValueChanged<String>? onCopy;

  /// One-click copy of the whole text: `true` or a [SemiCopyableConfig].
  final Object? copyable;

  @override
  Widget build(BuildContext context) {
    final t = SemiTypographyTheme.resolve(context);
    final size = [
      t.fontSizeHeading1,
      t.fontSizeHeading2,
      t.fontSizeHeading3,
      t.fontSizeHeading4,
      t.fontSizeHeading5,
      t.fontSizeHeading6,
    ][heading - 1];
    return Semantics(
      header: true,
      child: Padding(
        padding: [
          t.titleH1Margin,
          t.titleH2Margin,
          t.titleH3Margin,
          t.titleH4Margin,
          t.titleH5Margin,
          t.titleH6Margin,
        ][heading - 1],
        child: SemiText(
          data,
          type: type,
          weight:
              weight ??
              (strong
                  ? t.strongFontWeight
                  : [
                      t.title1FontWeight,
                      t.title2FontWeight,
                      t.title3FontWeight,
                      t.title4FontWeight,
                      t.title5FontWeight,
                      t.title6FontWeight,
                    ][heading - 1]),
          strong: strong,
          disabled: disabled,
          mark: mark,
          underline: underline,
          delete: delete,
          // No fixed line-height: inherit from DefaultTextStyle.
          style: TextStyle(fontSize: size).merge(style),
          link: link,
          textAlign: textAlign,
          textDirection: textDirection,
          softWrap: softWrap,
          maxLines: maxLines,
          overflow: overflow,
          semanticsLabel: semanticsLabel,
          selectable: selectable,
          onCopy: onCopy,
          copyable: copyable,
        ),
      ),
    );
  }
}
