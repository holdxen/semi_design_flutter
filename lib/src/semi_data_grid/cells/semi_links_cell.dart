import 'package:flutter/widgets.dart';

import '../../components/icon/semi_icon.dart';
import '../../components/icon/semi_icons.dart';
import '../../components/semi_button.dart';
import '../../components/semi_input.dart';
import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

enum SemiLinksNavigateOn { click, controlClick }

/// `{title, href?, onClick?}` entry of `LinksCellProps` (`links-cell.tsx:18-24`).
@immutable
class SemiLinkItem {
  const SemiLinkItem({required this.title, this.href, this.onClick});

  final String title;
  final String? href;
  final void Function()? onClick;

  SemiLinkItem copyWith({String? title, String? href}) => SemiLinkItem(
    title: title ?? this.title,
    href: href ?? this.href,
    onClick: onClick,
  );
}

/// `LinksCellProps` (`links-cell.tsx:10-25`).
@immutable
class SemiLinksCellData {
  const SemiLinksCellData({
    required this.links,
    this.underlineOffset = 5,
    this.maxLinks,
    this.navigateOn = SemiLinksNavigateOn.controlClick,
  });

  final List<SemiLinkItem> links;
  final double underlineOffset;
  final int? maxLinks;
  final SemiLinksNavigateOn navigateOn;

  SemiLinksCellData copyWith({List<SemiLinkItem>? links}) => SemiLinksCellData(
    links: links ?? this.links,
    underlineOffset: underlineOffset,
    maxLinks: maxLinks,
    navigateOn: navigateOn,
  );
}

/// `LinksCell` (`links-cell.tsx:27`).
class SemiLinksCell extends SemiCustomCell<SemiLinksCellData> {
  const SemiLinksCell({
    required SemiLinksCellData data,
    bool readonly = false,
    super.allowOverlay,
    super.lastUpdated,
    super.style,
    super.themeOverride,
    super.span,
    super.contentAlign,
    super.cursor,
    super.activationBehaviorOverride,
  }) : super(data: data, copyData: '', readonly: readonly);

  @override
  SemiLinksCell withSpan(SemiSpan span) => SemiLinksCell(
    data: data,
    readonly: readonly,
    allowOverlay: allowOverlay,
    lastUpdated: lastUpdated,
    style: style,
    themeOverride: themeOverride,
    span: span,
    contentAlign: contentAlign,
    cursor: cursor,
    activationBehaviorOverride: activationBehaviorOverride,
  );
}

class _LinkHit {
  const _LinkHit(this.index, this.link);
  final int index;
  final SemiLinkItem link;
}

_LinkHit? _linkAt(SemiCellEventArgs args, {required bool cellLocal}) {
  final cell = args.cell as SemiCustomCell<SemiLinksCellData>;
  final data = cell.data;
  final useCtrl = data.navigateOn != SemiLinksNavigateOn.click;
  if (useCtrl != args.ctrlKey) return null;
  final theme = args.theme;
  final metrics = SemiTextMetrics();
  final padX = theme.cellHorizontalPadding;
  var drawX = args.bounds.x + padX;
  final hoverX = cellLocal ? args.bounds.x + args.posX : args.posX;
  for (var i = 0; i < data.links.length; i++) {
    final link = data.links[i];
    final needsComma = i < data.links.length - 1;
    final width = metrics.width(link.title, theme.baseTextStyle);
    final commaWidth = needsComma
        ? metrics.width('${link.title},', theme.baseTextStyle)
        : width;
    if (hoverX > drawX && hoverX < drawX + width) {
      return _LinkHit(i, link);
    }
    drawX += commaWidth + 4;
  }
  return null;
}

/// `LinksCell` renderer (`links-cell.tsx:62-196`).
class SemiLinksCellRenderer extends SemiCustomRenderer<SemiLinksCellData> {
  const SemiLinksCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool get needsHover => true;

  @override
  bool get needsHoverPosition => true;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiLinksCellData;

  @override
  SemiLinksCellData? onPasteData(String toPaste, SemiLinksCellData data) {
    final split = toPaste.split(',');
    for (var i = 0; i < data.links.length; i++) {
      if (i >= split.length || split[i] != data.links[i].title) return null;
    }
    return data.copyWith(
      links: [for (final title in split) SemiLinkItem(title: title)],
    );
  }

  @override
  void onSelect(SemiCellEventArgs args) {
    if (_linkAt(args, cellLocal: true) != null) args.preventDefault?.call();
  }

  @override
  SemiGridCell? onClick(SemiCellEventArgs args) {
    final hit = _linkAt(args, cellLocal: true);
    if (hit != null) {
      hit.link.onClick?.call();
      args.preventDefault?.call();
    }
    return null;
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiLinksCellData>;
    final data = cell.data;
    final theme = args.theme;
    final rect = args.rect;
    final metrics = args.metrics ?? SemiTextMetrics();
    final padX = theme.cellHorizontalPadding;
    final hoverX = args.hoverX ?? -100;
    var drawX = rect.x + padX;
    final rectHoverX = rect.x + hoverX;
    final style = theme.baseTextStyle.copyWith(color: theme.textDark);
    final haloColor = args.highlighted
        ? Color.alphaBlend(theme.accentLight, theme.bgCell)
        : theme.bgCell;
    for (var i = 0; i < data.links.length; i++) {
      final link = data.links[i];
      final needsComma = i < data.links.length - 1;
      final text = needsComma ? '${link.title},' : link.title;
      final titleWidth = metrics.width(link.title, style);
      final commaWidth = metrics.width(text, style);
      final isHovered = rectHoverX > drawX && rectHoverX < drawX + titleWidth;
      if (isHovered) {
        args.overrideCursor?.call(SystemMouseCursors.click);
        final painter = metrics.painter(text, style);
        final lineMetrics = painter.computeLineMetrics();
        final ascent = lineMetrics.isEmpty
            ? painter.height
            : lineMetrics.first.ascent;
        final baseline = rect.y + rect.height / 2 - painter.height / 2 + ascent;
        final underlineY =
            (baseline + data.underlineOffset).floorToDouble() + 0.5;
        args.canvas.drawLine(
          Offset(drawX, underlineY),
          Offset(drawX + titleWidth, underlineY),
          Paint()
            ..color = theme.textDark
            ..strokeWidth = 1,
        );
        final haloPainter = metrics.painter(
          text,
          style.copyWith(color: haloColor),
        );
        for (final offset in const [-2.0, -1.0, 1.0, 2.0]) {
          haloPainter.paint(
            args.canvas,
            Offset(
              drawX + offset,
              rect.y + rect.height / 2 - painter.height / 2,
            ),
          );
        }
      }
      final painter = metrics.painter(text, style);
      painter.paint(
        args.canvas,
        Offset(drawX, rect.y + rect.height / 2 - painter.height / 2),
      );
      drawX += commaWidth + 4;
    }
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) => _SemiLinksEditor(props: props));
  }
}

class _SemiLinksEditor extends StatefulWidget {
  const _SemiLinksEditor({required this.props});

  final SemiEditorProps props;

  @override
  State<_SemiLinksEditor> createState() => _SemiLinksEditorState();
}

class _SemiLinksEditorState extends State<_SemiLinksEditor> {
  late final SemiCustomCell<SemiLinksCellData> _cell;
  late final List<SemiLinkItem> _links;
  late final List<TextEditingController> _titleControllers;
  late final List<TextEditingController> _urlControllers;

  @override
  void initState() {
    super.initState();
    _cell = widget.props.value as SemiCustomCell<SemiLinksCellData>;
    _links = List.of(_cell.data.links);
    _titleControllers = [
      for (final link in _links) TextEditingController(text: link.title),
    ];
    _urlControllers = [
      for (final link in _links) TextEditingController(text: link.href ?? ''),
    ];
  }

  @override
  void dispose() {
    for (final c in _titleControllers) {
      c.dispose();
    }
    for (final c in _urlControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _emit() {
    widget.props.onChange(
      _cell.copyWith(data: _cell.data.copyWith(links: List.of(_links))),
    );
  }

  void _add() {
    final max = _cell.data.maxLinks;
    if (max != null && _links.length >= max) return;
    setState(() {
      _links.add(const SemiLinkItem(title: ''));
      _titleControllers.add(TextEditingController());
      _urlControllers.add(TextEditingController());
    });
    _emit();
  }

  void _remove(int index) {
    if (_links.length <= 1) return;
    setState(() {
      _links.removeAt(index);
      _titleControllers.removeAt(index).dispose();
      _urlControllers.removeAt(index).dispose();
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final max = _cell.data.maxLinks;
    final canAdd = max == null || _links.length < max;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _links.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 120,
                  child: SemiInput(
                    controller: _titleControllers[i],
                    placeholder: 'Title',
                    size: SemiInputSize.small,
                    onChanged: (text) {
                      _links[i] = _links[i].copyWith(title: text);
                      _emit();
                    },
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 160,
                  child: SemiInput(
                    controller: _urlControllers[i],
                    placeholder: 'URL',
                    size: SemiInputSize.small,
                    onChanged: (text) {
                      _links[i] = _links[i].copyWith(href: text);
                      _emit();
                    },
                  ),
                ),
                if (_links.length > 1)
                  SemiButton(
                    null,
                    icon: const SemiIcon(SemiIcons.delete, customSize: 16),
                    onPressed: () => _remove(i),
                    type: SemiButtonType.tertiary,
                    variant: SemiButtonVariant.borderless,
                    size: SemiButtonSize.small,
                  ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: SemiButton(
            'Add link',
            onPressed: canAdd ? _add : null,
            type: SemiButtonType.primary,
            variant: SemiButtonVariant.borderless,
            size: SemiButtonSize.small,
          ),
        ),
      ],
    );
  }
}
