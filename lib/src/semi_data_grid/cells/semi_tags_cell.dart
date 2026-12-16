import 'package:flutter/material.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `{tag, color}` option of `TagsCellProps` (`tags-cell.tsx:22-25`).
@immutable
class SemiTagOption {
  const SemiTagOption({required this.tag, required this.color});

  final String tag;
  final Color color;
}

/// `TagsCellProps` (`tags-cell.tsx:19-25`).
@immutable
class SemiTagsCellData {
  const SemiTagsCellData({required this.tags, required this.possibleTags});

  final List<String> tags;
  final List<SemiTagOption> possibleTags;

  SemiTagsCellData copyWith({List<String>? tags}) =>
      SemiTagsCellData(tags: tags ?? this.tags, possibleTags: possibleTags);
}

/// `TagsCell` (`tags-cell.tsx:27`).
class SemiTagsCell extends SemiCustomCell<SemiTagsCellData> {
  const SemiTagsCell({
    required SemiTagsCellData data,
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
  SemiTagsCell withSpan(SemiSpan span) => SemiTagsCell(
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

/// `TagsCell` renderer (`tags-cell.tsx:29-166`).
class SemiTagsCellRenderer extends SemiCustomRenderer<SemiTagsCellData> {
  const SemiTagsCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiTagsCellData;

  @override
  SemiTagsCellData? onPasteData(String toPaste, SemiTagsCellData data) {
    final values = toPaste.split(',').map((s) => s.trim()).toSet();
    return data.copyWith(
      tags: [
        for (final option in data.possibleTags)
          if (values.contains(option.tag)) option.tag,
      ],
    );
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiTagsCellData>;
    final data = cell.data;
    final theme = args.theme;
    final rect = args.rect;
    final metrics = args.metrics ?? SemiTextMetrics();
    final drawArea = SemiRectangle(
      x: rect.x + theme.cellHorizontalPadding,
      y: rect.y + theme.cellVerticalPadding,
      width: rect.width - 2 * theme.cellHorizontalPadding,
      height: rect.height - 2 * theme.cellVerticalPadding,
    );
    final tagHeight = theme.bubbleHeight;
    final innerPad = theme.bubblePadding;
    final rows = (drawArea.height / (tagHeight + innerPad)).floor().clamp(
      1,
      1000,
    );
    var x = drawArea.x;
    var row = 1;
    var y =
        drawArea.y +
        (drawArea.height - rows * tagHeight - (rows - 1) * innerPad) / 2;
    final textStyle = theme.baseTextStyle.copyWith(fontSize: 12);
    for (final tag in data.tags) {
      Color? color;
      for (final option in data.possibleTags) {
        if (option.tag == tag) {
          color = option.color;
          break;
        }
      }
      final width = metrics.width(tag, textStyle) + innerPad * 2;
      if (x != drawArea.x &&
          x + width > drawArea.x + drawArea.width &&
          row < rows) {
        row++;
        y += tagHeight + innerPad;
        x = drawArea.x;
      }
      args.canvas.drawPath(
        roundedRectPath(
          SemiRectangle(x: x, y: y, width: width, height: tagHeight),
          theme.roundingRadius ?? tagHeight / 2,
        ),
        Paint()..color = color ?? theme.bgBubble,
      );
      final painter = metrics.painter(
        tag,
        textStyle.copyWith(color: theme.textDark),
      );
      painter.paint(
        args.canvas,
        Offset(x + innerPad, y + tagHeight / 2 - painter.height / 2),
      );
      x += width + 8;
      if (x > drawArea.x + drawArea.width && row >= rows) break;
    }
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiCustomCell<SemiTagsCellData>;
      final data = value.data;
      final readonly = value.readonly;
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final option in data.possibleTags)
              GestureDetector(
                onTap: readonly
                    ? null
                    : () {
                        final selected = data.tags.contains(option.tag);
                        final tags = selected
                            ? [
                                for (final tag in data.tags)
                                  if (tag != option.tag) tag,
                              ]
                            : [...data.tags, option.tag];
                        props.onChange(
                          value.copyWith(data: data.copyWith(tags: tags)),
                        );
                      },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!readonly)
                      Checkbox(
                        value: data.tags.contains(option.tag),
                        onChanged: null,
                      ),
                    Container(
                      margin: const EdgeInsets.only(
                        left: 8,
                        right: 6,
                        bottom: 6,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: data.tags.contains(option.tag)
                            ? option.color
                            : option.color.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(option.tag),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    });
  }
}
